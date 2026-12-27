import test from 'node:test'
import assert from 'node:assert/strict'
import { request } from 'node:http'
import { once } from 'node:events'
import { constants, generateKeyPairSync, verify } from 'node:crypto'
import { gateway, signer } from './server.mjs'

const secret = 'test-only'.repeat(5)
const binding = '0123456789abcdef'.repeat(2)
const device = { app_id: 'com.roooyhe.toona', pushkey: 'demo', data: { binding } }
const notification = {
  room_id: '!r:example.org', event_id: '$event', devices: [device], content: { body: 'private text' }
}

async function start(t, send) {
  const server = gateway(secret, send)
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  t.after(() => server.close())
  return (body, key = secret) => new Promise((resolve, reject) => {
    const req = request({
      hostname: '127.0.0.1', port: server.address().port, path: '/_matrix/push/v1/notify',
      method: 'POST', headers: { 'x-toona-ingress': key, 'Content-Type': 'application/json' }
    }, res => {
      let raw = ''
      res.on('data', chunk => { raw += chunk })
      res.on('end', () => resolve([res.statusCode, JSON.parse(raw)]))
    })
    req.on('error', reject)
    req.end(JSON.stringify({ notification: body }))
  })
}

test('reject unauthorized and malformed input, skip badge-only events', async t => {
  let calls = 0
  const post = await start(t, () => { calls++ })
  assert.equal((await post(notification, 'wrong'))[0], 403)
  assert.equal((await post({ devices: [] }))[0], 400)
  assert.equal((await post({ devices: [device], room_id: 'bad', event_id: '$e' }))[0], 400)
  assert.deepEqual(await post({ devices: [device], counts: { unread: 2 } }), [200, { rejected: [] }])
  assert.equal(calls, 0)
})

test('concurrent Matrix retries send a single generic alert per token', async t => {
  const calls = []
  const post = await start(t, async body => {
    calls.push(body)
    await new Promise(resolve => setTimeout(resolve, 25))
    return '80000000'
  })
  const results = await Promise.all([post(notification), post(notification)])
  assert.deepEqual(results, [[200, { rejected: [] }], [200, { rejected: [] }]])
  await post(notification)
  assert.equal(calls.length, 1)
  assert.deepEqual(calls[0].target.token, ['demo'])
  assert.deepEqual(calls[0].payload.notification.clickAction.data, { toonaRoom: notification.room_id, toonaBinding: binding })
  assert.ok(!JSON.stringify(calls).includes('private text'))
})

test('transient failure is retried, invalid tokens rejected individually', async t => {
  let tries = 0
  const post = await start(t, async body => {
    if (body.target.token[0] === 'expired') return '80300007'
    return ++tries === 1 ? '500' : '80000000'
  })
  const body = structuredClone(notification)
  const expired = structuredClone(device)
  expired.pushkey = 'expired'
  body.devices.push(expired)
  assert.equal((await post(body))[0], 503)
  assert.deepEqual(await post(body), [200, { rejected: ['expired'] }])
  assert.equal(tries, 2)
})

test('unknown applications and missing bindings never reach Huawei', async t => {
  let calls = 0
  const post = await start(t, () => { calls++ })
  const bad = structuredClone(notification)
  bad.devices[0].app_id = 'other'
  bad.devices.push({ app_id: device.app_id, data: {}, pushkey: 'missing' })
  assert.deepEqual(await post(bad), [200, { rejected: ['demo', 'missing'] }])
  assert.equal(calls, 0)
})

test('JWT uses PS256 and one-hour expiry, verified with ephemeral test keys', () => {
  const keys = generateKeyPairSync('rsa', { modulusLength: 2048 })
  const jwt = signer({ key_id: 'id', sub_account: 'account',
    private_key: keys.privateKey.export({ type: 'pkcs8', format: 'pem' }) })
  const parts = jwt().split('.')
  const header = parts[0]
  const claims = parts[1]
  const signature = parts[2]
  const payload = JSON.parse(Buffer.from(claims, 'base64url'))
  assert.equal(payload.iss, 'account')
  assert.equal(payload.exp - payload.iat, 3600)
  assert.equal(JSON.parse(Buffer.from(header, 'base64url')).alg, 'PS256')
  assert.ok(verify('sha256', Buffer.from(header + '.' + claims),
    { key: keys.publicKey, padding: constants.RSA_PKCS1_PSS_PADDING, saltLength: 32 }, Buffer.from(signature, 'base64url')))
})
