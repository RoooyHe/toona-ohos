# Toona 自托管推送网关

Toona 通过 Matrix 的 `POST /_matrix/client/v3/pushers/set` 注册设备。家庭服务器向网关发送事件标识，网关用华为 Push Kit V3 发送一条通用通知。点击通知时，Toona 会比对本机注册标识，并通过当前账号的 `/joined_rooms` 验证房间成员资格。设备离线时无法验证成员资格，需联网后从房间列表进入。

## 本地验证

在仓库根目录使用 Node.js 22 或 24 运行以下命令。无需安装 npm 包、华为账号或真实设备令牌。测试仅使用回环地址、临时生成的 RSA 密钥和模拟的推送响应。

```sh
node --test push-gateway/server.test.mjs
```

## 准备华为项目

1. 在 AppGallery Connect 为与当前签名对应的 HarmonyOS 应用 `com.roooyhe.toona` [开通 Push Kit](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/push-config-setting)。网关使用 `IM` 消息类型，请核对[通知分类权益和发送限制](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/push-send-alert/)。
2. 按[华为服务账号鉴权说明](https://developer.huawei.com/consumer/en/doc/harmonyOS-guides/push-jwt-token/)准备有推送权限的服务账号。密钥文件需含 `key_id`、`sub_account` 和 PEM 格式的 `private_key`。仅允许网关进程读取该文件，保存在代码库和应用安装包之外。
3. 使用进程管理器或密钥管理服务为网关注入以下环境变量。程序直接读取进程环境，不会自动加载 .env 文件。

| 变量 | 内容 |
| --- | --- |
| HUAWEI_PROJECT_ID | AppGallery Connect 的数字项目 ID，保留完整字符串 |
| HUAWEI_KEY_FILE | 服务账号 JSON 文件的绝对路径 |
| GATEWAY_SECRET | 网关和反向代理共用的高熵随机值，至少 32 个字符 |
| PORT | 可选，默认 8090 |

## 网络和运行方式

准备好环境变量后，从仓库根目录运行 `node push-gateway/server.mjs`。服务只监听 `127.0.0.1`。它向 `push-api.cloud.huawei.com` 发送 HTTPS 请求，在本地签发 PS256 JWT。不要在客户端配置华为密钥或网关共享密钥。

在同主机的 HTTPS 反向代理上，仅允许受信任的 Matrix 家庭服务器访问通知路径。可用固定出口 IP 白名单或双向 TLS 限制来源。**先验证来源，再由代理覆盖写入 X-Toona-Ingress 请求头。** 标准 Matrix 家庭服务器不会发送该私有请求头。不要在公开入口无条件注入共享密钥。无法控制或验证来源的公共家庭服务器不适用于这套默认配置。

以下是 Nginx 的 location 示例。将示例地址替换为家庭服务器的实际出口地址，密钥片段应保存在受限的服务器配置目录。若代理前还有负载均衡器，应在真实入口完成来源校验。

```nginx
location = /_matrix/push/v1/notify {
    allow 192.0.2.10;
    deny all;
    client_max_body_size 256k;
    include /etc/nginx/private/toona-ingress.conf;
    proxy_pass http://127.0.0.1:8090;
}
```

片段仅包含 `proxy_set_header X-Toona-Ingress "与 GATEWAY_SECRET 相同的值";`。请配置有效 TLS 证书，并在入口限流。不要记录请求正文、推送令牌、共享密钥或 Authorization 请求头。家庭服务器需允许向该公开 HTTPS 地址发出请求。

## 连接客户端

1. 在已签名的真机应用中登录 HTTPS Matrix 服务器，打开「设置 → 通知设置 → 配置推送」。
2. 输入自己的网关域名，例如 `https://push.example.org`。应用会补全 [Matrix 规定的通知路径](https://spec.matrix.org/latest/push-gateway-api/)。也可填写完整地址。只使用自己信任的网关。
3. 点击「启用推送」并同意系统通知权限。注册成功表示家庭服务器接受了 pusher，仍需检查华为投递情况。
4. 用另一账号向未静音房间发送消息，分别验证后台、进程退出后点击和应用前台点击。检查关闭推送、切换账号、退出登录后旧通知不再打开房间。

客户端请求 `event_id_only` 格式，网关接收设备令牌、注册标识、房间 ID、事件 ID 和计数。通知采用固定文本，点击数据只含 `toonaRoom` 和 `toonaBinding`。注册标识不是登录凭证。网关忽略只含角标计数的请求，不实现未读角标。

## 错误和重试

- HTTP 403 表示代理未传递有效的共享密钥。HTTP 400 表示通知结构有误，HTTP 413 表示请求超过 256 KiB。
- 网关按设备调用华为接口。成功响应按设备和事件在进程内去重 10 分钟，最多保留 10000 条摘要。重启会清空该记录。
- 华为返回 `80300007` 时，网关会将相应令牌列入 `rejected`。若同时出现大量拒绝，请检查项目 ID 与应用归属，修复后在客户端重新注册。暂时性错误返回 HTTP 503，供家庭服务器重试。
- 若退出时无法连接服务器，客户端会尝试注销华为令牌。双端均离线时，不能保证立即解除远端注册。
