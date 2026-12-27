import { createServer } from 'node:http'
import { request } from 'node:https'
import { constants, createHash, createPrivateKey, sign, timingSafeEqual } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

const app = 'com.roooyhe.toona'
const endpoint = '/_matrix/push/v1/notify'
const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url')
const digest = value => createHash('sha256').update(value).digest()

export function signer(account) {
  if (!account.key_id || !account.sub_account) throw new Error('Missing Huawei service account fields')
  const key = createPrivateKey(account.private_key)
  if (key.asymmetricKeyType !== 'rsa') throw new Error('Expected a Huawei RSA service account key')
  const header = encode({ alg: 'PS256', typ: 'JWT', kid: account.key_id })
  let expires = 0
  let token
  return () => {
    const now = Math.floor(Date.now() / 1000)
    if (now < expires - 120) return token
    const payload = encode({
      iss: account.sub_account, aud: 'https://oauth-login.cloud.huawei.com/oauth2/v3/token',
      iat: now, exp: now + 3600
    })
    const input = header + '.' + payload
    const signature = sign('sha256', Buffer.from(input), {
      key, padding: constants.RSA_PKCS1_PSS_PADDING, saltLength: 32
    })
    token = input + '.' + signature.toString('base64url')
    expires = now + 3600
    return token
  }
}

export function huaweiSender(projectId, jwt) {
  if (!/^\d+$/.test(projectId || '')) throw new Error('Invalid HUAWEI_PROJECT_ID')
  return body => new Promise((resolve, reject) => {
    const req = request({
      hostname: 'push-api.cloud.huawei.com', path: '/v3/' + projectId + '/messages:send',
      method: 'POST', signal: AbortSignal.timeout(8000),
      headers: { 'Content-Type': 'application/json', 'push-type': '0', Authorization: 'Bearer ' + jwt() }
    }, res => {
      let result = ''
      res.setEncoding('utf8')
      res.on('error', reject)
      res.on('data', chunk => {
        result += chunk
        if (result.length > 65536) res.destroy(new Error('Oversized response'))
      })
      res.on('end', () => {
        try {
          if (res.statusCode !== 200) throw new Error('Push API unavailable')
          resolve(String(JSON.parse(result).code))
        } catch (error) { reject(error) }
      })
    })
    req.on('error', reject)
    req.end(JSON.stringify(body))
  })
}

function validId(value, prefix) {
  return typeof value === 'string' && value.startsWith(prefix) && value.length > 1 &&
    Buffer.byteLength(value) <= 255 && !/[\s\x00-\x1f]/.test(value)
}

export function gateway(secret, send) {
  if (!secret || secret.length < 32) throw new Error('Set a random GATEWAY_SECRET of at least 32 characters')
  const expected = digest(secret)
  const delivered = new Map()
  const active = new Map()
  async function deliver(device, room, event) {
    const token = device.pushkey
    const binding = device.data?.binding
    if (device.app_id !== app || typeof token !== 'string' || !/^[!-~]{1,512}$/.test(token) ||
        typeof binding !== 'string' || !/^[a-f0-9]{32}$/.test(binding)) return false
    const id = digest(JSON.stringify([token, binding, room, event])).toString('hex')
    if (delivered.get(id) > Date.now()) return true
    if (active.has(id)) return active.get(id)
    if (active.size >= 64) throw new Error('Busy')
    const pending = (async () => {
      const code = await send({
        payload: { notification: {
          category: 'IM', title: 'Toona', body: '你有一条新消息',
          clickAction: { actionType: 0, data: { toonaRoom: room, toonaBinding: binding } }
        } },
        target: { token: [token] }
      })
      if (code === '80300007') return false
      if (code !== '80000000') throw new Error('Push not accepted')
      if (delivered.size >= 10000) delivered.delete(delivered.keys().next().value)
      delivered.set(id, Date.now() + 600000)
      return true
    })()
    active.set(id, pending)
    try { return await pending } finally { active.delete(id) }
  }
  return createServer({ requestTimeout: 15000, headersTimeout: 10000 }, async (req, res) => {
    const reply = (status, data = {}) => {
      res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' })
      res.end(JSON.stringify(data))
    }
    if (req.method !== 'POST' || req.url !== endpoint) return reply(404)
    if (!timingSafeEqual(expected, digest(req.headers['x-toona-ingress'] || ''))) return reply(403)
    let notice
    try {
      let size = 0
      const chunks = []
      for await (const chunk of req) {
        size += chunk.length
        if (size > 262144) return reply(413)
        chunks.push(chunk)
      }
      notice = JSON.parse(Buffer.concat(chunks).toString()).notification
    } catch { return reply(400) }
    if (!Array.isArray(notice?.devices) || notice.devices.length > 128 ||
        notice.devices.some(d => typeof d?.pushkey !== 'string')) return reply(400)
    // Matrix can also send badge-only updates with no room or event.
    if (!notice.room_id && !notice.event_id && notice.counts) return reply(200, { rejected: [] })
    if (!validId(notice.room_id, '!') || !validId(notice.event_id, '$')) return reply(400)
    const rejected = new Set()
    try {
      for (let i = 0; i < notice.devices.length; i += 8) {
        await Promise.all(notice.devices.slice(i, i + 8).map(async device => {
          if (!await deliver(device, notice.room_id, notice.event_id)) rejected.add(device.pushkey)
        }))
      }
      reply(200, { rejected: Array.from(rejected) })
    } catch { reply(503) }
  })
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const account = JSON.parse(readFileSync(process.env.HUAWEI_KEY_FILE, 'utf8'))
  const server = gateway(process.env.GATEWAY_SECRET, huaweiSender(process.env.HUAWEI_PROJECT_ID, signer(account)))
  server.listen(Number(process.env.PORT || 8090), '127.0.0.1')
}
