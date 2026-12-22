# ReceiptBatch（iOS 13/14 rootful）

这是可编译的 Theos 应用工程，安装到 `/Applications/ReceiptBatch.app`。附带样本 AltSign 的副本，通过运行时加载接入收据接口。原始样本和 IDA 数据库没有修改。

已经实现：配置/任务/认证数据编辑界面，单设备串行队列，本地任务与后台轮询，认证服务适配接口，AltSign 会话与收据调用，停止任务，本地结果、失败回传重试、结果导出，以及可独立运行的预览模式。

**目前是可填配置的工程，不是已经验证可获取真实收据的成品。** OpenSSL 依赖缺失，设备认证数据提供器和登录后台需要填写；未在 iPhone 上验证。未实现注入 tweak、账户商店初始化、自动双重认证、自动切换代理或自行生成 Anisette/FairPlay 材料。需要这些能力时，可在本工程的服务接口后实现。

## 1. 编译与安装

```sh
cd /Users/ww/Desktop/Decompile/PZ/ReceiptBatch
export THEOS=/opt/theos
make package
```

生成 `packages/local.receiptbatch_0.1.0_iphoneos-arm.deb`。将 deb 复制到目标设备后，在设备终端执行：

```sh
dpkg -i /path/to/local.receiptbatch_0.1.0_iphoneos-arm.deb
```

安装脚本刷新桌面图标。需要时手动运行 `uicache -p /Applications/ReceiptBatch.app`。不需要安装 CydiaSubstrate 来启动这个应用；本工程没有自动部署原样本 Apple.dylib。

本工程使用 Theos iPhoneOS14.5 SDK，最低部署 iOS13.0，arm64，rootful。样本 AltSign 标记最低 iOS12.0，但 SDK 为 26.0，这不能保证其所有运行路径在 iOS13/14 上兼容。

## 2. 先验证界面与队列

默认 `mode=preview`。打开“收据任务”，点击“开始”，会顺序执行两个示例任务并保存明确标为 preview 的结果。**示例字符串不是 App Store 收据。** 预览模式不加载 AltSign、不请求 Apple、不访问任何配置服务器，也不上传结果。

在应用里可直接编辑三个 JSON 文件。首次启动从 bundle 复制默认文件到应用 Documents/ReceiptBatch；后续安装更新不会覆盖已填写的配置。界面日志显示实际目录，里面有 `results` 和 `pending`。

## 3. 要填写的配置位置

初始配置文件：`Resources/config.json`。设备已启动后，使用应用内“填写接口配置”修改 Documents 中的副本。

| 字段 | 用途 |
|---|---|
| mode | preview 或 live；填完后切换 live |
| taskURL | 留空使用本地 tasks.json；填写后 GET 轮询你的后台 |
| authenticationURL | 你的登录服务 POST 地址；已有 session 的任务不调用登录服务 |
| anisetteURL | 每个任务 POST 获取最新设备认证数据；留空使用 task.anisette 或 anisette.json |
| resultURL | 结果 POST 地址；留空仅本地保存 |
| backendBearerToken | 仅附加到 taskURL/resultURL 的 Authorization 请求头 |
| requestTimeoutSeconds | 自有服务请求超时，1–120 秒 |
| pollIntervalSeconds | 没任务/后台错误时等待秒数，1–300 秒 |
| maxTasks | 每次运行最多处理任务数；0 为不限制；本地任务仍会耗尽退出 |
| maxReceiptRetries | AltSign 内部最大重试数，限制为 1–5 |
| anisetteMaxAgeSeconds | 数据最大年龄，默认 90 秒，限制为 1–300 秒 |

远程接口使用 HTTPS；本机回环服务可使用 HTTP。保持系统 TLS 验证，不接受跨来源重定向。后台需正确提供 JSON Content-Type 和响应格式。若 localhost 明文连接被系统 ATS 拦截，使用 HTTPS 本机服务或在 Info.plist 为具体本机服务配置例外后重编译。

### 任务接口

GET taskURL 返回一个任务：

```json
{
  "data": {
    "taskId": "unique-task-id",
    "appId": "目标应用的数字 App Store ID",
    "country": "us",
    "username": "获授权账户",
    "password": "账户密码"
  }
}
```

没有任务返回 `{"data": null}`。本地 tasks.json 为同样任务对象的数组。**taskId 必须唯一**：客户端本轮去重，后台应使用领取/租约机制避免多设备重复执行。客户端结果回传失败时会继续下一任务，并保留待上传结果，后台应依据 resultId 幂等处理。

可以绕过登录服务，直接为任务提供：

```json
"session": { "dsid": "", "authToken": "", "cookie": "", "adsid": "" }
```

用 `examples/tasks.live.json` 填写自己的真实数据。**走 authenticationURL 时删除整个 session 字段**；保留空 session 会走会话模式并报缺字段。任务里的密码只发给所配置登录服务，不写入结果文件；本地 tasks.json 本身会保存你填写的内容。

### 设备认证数据接口

POST anisetteURL 的请求：`{"taskId":"...","appId":"...","country":"..."}`；不附带密码、账户会话或后台 bearer token。

响应为 `{"data": <认证数据对象>}` 或直接返回认证数据对象。模板在 `examples/anisette.template.json`。generatedAt 是数据生成时的 Unix 秒时间戳。machineID、oneTimePassword、kbsync、AMD 等必须来自正确的真实设备认证/签名流程，并与会话/请求匹配；填任意字符串只会失败。routingInfo 为数值。

使用 anisette.json 的方式适合调试；认证数据很快过期，批量运行应由 anisetteURL 动态提供。**本工程没有现成的设备数据生成服务**，该服务实现是预留项。

### 登录接口

POST authenticationURL：

```json
{
  "username": "...",
  "password": "...",
  "country": "us",
  "anisette": { "由上述提供器返回的字段": "..." }
}
```

返回 `{"session":{"dsid":"...","authToken":"...","cookie":"...","adsid":"..."}}` 或直接返回会话对象。应用不负责验证码挑战和新账户商店初始化；登录服务需要完成这些步骤，或直接提交已经可用的会话。

**没有调用样本中硬编码的 cloud-apple.com 登录方法，也没有填写样本任务/结果后台。** 仅复用 AltSign 的会话构造和收据接口。若以后选择调用原始库的登录方法，需要注意该版本内部硬编码第三方地址，无法通过这个 JSON 自动替换。复用的是不透明二进制，其内部请求、遥测和日志行为并未重新实现或全面审计。

### 结果接口与文件

POST resultURL：

```json
{
  "resultId": "每个结果的 UUID，后台幂等键",
  "taskId": "任务 ID",
  "appId": "数字 App Store ID",
  "createdAt": 0,
  "preview": false,
  "status": "success",
  "receipt": "Base64收据"
}
```

失败时 status=failed，并用 error 替代 receipt。返回 2xx 即认为后台确认；4xx/5xx、超时等保留 pending 文件，下次开始真实模式时重试。预览结果永不回传。

结果始终先保存到 results，再创建 pending 副本进行上传。停止时取消自有服务请求；AltSign 的内部同步调用不支持从外部可靠取消，因此会等待当前调用结束，保存结果后退出。应用没有常驻后台权限，批量运行时应保持应用前台；重启后不会恢复执行中的任务，需要后台租约重发。

## 4. 补齐 OpenSSL

所需安装位置：

```text
Resources/Frameworks/openssl.framework/openssl
```

推荐从同一原始 deb/app 的完整 Frameworks 目录取出对应 framework，保留 Info.plist 等内容。本机当前目录没有该依赖。AltSign 的加载命令要求 `@rpath/openssl.framework/openssl`，引用 BIO、BN、EVP、X509、PKCS12 等符号，包括旧接口 OPENSSL_add_all_algorithms_noconf。

macOS/Homebrew 的 OpenSSL 库不能用于 arm64 iOS；替换其他版本仅同名也不够。可以先检查候选文件：

```sh
python3 scripts/check_dependencies.py
python3 scripts/check_dependencies.py --openssl /path/to/openssl.framework/openssl
```

缺失依赖时脚本退出 2，符号不匹配退出 1。该检查不下载或修改任何文件。补齐后重新 `make package`。若候选 framework 没有签名，需要使用适合越狱设备的签名方式（如 ldid -S）签名其二进制；应用运行时会提示实际 dlopen 错误。还要检查候选 OpenSSL 自身依赖是否齐全。

原始 AltSign 可能把认证参数/收据写入系统日志，工程自己的界面日志不输出密码、令牌和收据全文。先在测试设备和获授权账户上验证库兼容性与收据内容。

## 5. 代码入口

| 文件 | 内容 |
|---|---|
| Sources/RBRunner.m | 任务领取、认证接口适配、队列、结果保存与回传 |
| Sources/RBAltSign.m | 动态库检查、构造 Anisette 和账户会话、调用收据接口 |
| Sources/RBSupport.m | JSON、HTTP、超时、重定向及文件存储 |
| Sources/RBViewController.m | 配置编辑、启停与结果导出 |

真实模式走的是样本的 buyProduct / createAppReceipt 路径。请求可能涉及应用获取/购买行为，应用没有核实商店实时价格的逻辑；不能把它视为通用的只读收据查询 API。返回内容只检查 Base64 格式，没有验证 Apple 签名、包名、设备绑定或内购项目。即使返回数据，也需另行校验用途与有效性。

## 6. 验证

```sh
sh scripts/test_preview.sh
```

使用 macOS Foundation 执行同一队列代码，验证预览模式忽略全部服务地址、无需加载样本库、重复 taskId 去重、结果明确标记为模拟、不创建待上传队列、错误配置停止。该测试不代替 iOS 界面、真实网络认证、购买/收据或库兼容性测试。
