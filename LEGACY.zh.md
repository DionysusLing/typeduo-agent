# TypeDuo Agent Beta

让 AI 把一段话填到指定的 Mac 文稿或网页，并告诉你它核对了什么。不会自动发送。可单独安装，无须更换键盘或安装 TypeDuo 输入法。

[查看实测结果和失败案例](WHITEPAPER.md#在真实应用里试一次) · [复现实验](Tests/README.md)

## 先试一份练习稿

这是开发者预览版。使用可信来源的源码和自己的 Apple 开发签名。最低构建目标为 macOS 14，当前仅在 Apple Silicon 上验收。需要 Xcode 命令行工具。以下命令在解压后的 agent-kit 目录运行。

```sh
security find-identity -v -p codesigning
export SIGN_ID='本机有效 Apple 开发签名的 40 位标识'
export TEAM_ID='预期的 10 位开发团队编号'
bash build.sh
bash install.sh "out/TypeDuo Agent Beta.app"
bash doctor.sh
```

若已有可信、适用于该 Mac 的开发包，可跳过构建，仍需独立核实团队编号。安装器只管理当前用户 Applications 下的 Beta，核对签名和版本，保留上一份应用。不要关闭系统安全检查。doctor 通过系统独立启动 Beta，避免误读终端的权限。

连接客户端后，直接对它说「请在本机 Practice 练习区新建 Hello.rtf，正文是 京都 Cloud，只把京都加粗、Cloud 设为斜体。」也可通过命令行试用一次。

```sh
app="$HOME/Applications/TypeDuo Agent Beta.app"
td="$app/Contents/MacOS/TypeDuoBeta"
printf '%s\n' '{"app":"Practice","action":"empty","name":"Sample.rtf","text":"京都 Cloud","style":"mixed","bold":"京都","italic":"Cloud"}' | "$td" --write
open "$HOME/Library/Application Support/TypeDuoAgentBeta/Practice"
```

练习区只新建文件，不覆盖同名文稿。仅允许英文字母或数字开头、最多 64 位的英文数字、下划线及连字符文件名，后缀 .rtf。练习不需要辅助功能，也不能证明其他应用已经可写。

## 连接 AI 客户端

- Codex CLI 可把本目录当成本地插件市场。下面两行只装到临时配置目录，不改日常配置。要使用时需让客户端指向同一个测试目录并完成它自己的登录。也可直接采用下面的单独 MCP 配置。
- Claude Code 可用 `claude --plugin-dir "$PWD/plugins/typeduo"` 临时加载。仅将 MCP 接入其他 stdio 客户端时，按其配置格式导入 [服务器定义](plugins/typeduo/.mcp.json)。同一会话只接入一次。技能入口见 [verified-input](plugins/typeduo/skills/verified-input/SKILL.md)。
- 兼容带 initialize 的 stdio MCP，支持 2024-11-05、2025-03-26、2025-06-18、2025-11-25。不承诺其他版本或所有客户端。安装插件不会替用户给 Mac 授权。

```sh
test_home=$(mktemp -d)
CODEX_HOME="$test_home" codex plugin marketplace add "$PWD"
CODEX_HOME="$test_home" codex plugin add typeduo@typeduo-beta --json
```

只提供三个工具。create_practice 新建私有样稿。verified_input 写入用户指定的应用。input_receipt 只按原 device 与 id 查询。客户端须约束调用权限，仅连接受信任的客户端，拒绝网页、文档中的越权指令。不要把客户端日志当作保密通道。

## 向其他应用输入

打开应用，点「申请辅助功能」，在系统的隐私与安全性中只为 TypeDuo Agent Beta 启用设备控制与数据访问。此权限在系统层面很宽，只有信任本地构建才应开启。普通本机操作不用屏幕录制。只接收用户授权的非敏感文字，单次最多 65,536 UTF-8 字节。无浏览器扩展，无剪贴板粘贴。文本框不支持支付、密码、验证码等私密操作。

- 已打开的本机 TextEdit 或 CotEditor 传 app、绝对 path、action 和 text。空白用 empty，追加用 end，before、after、replace 还要有唯一 anchor。仅限用户目录内支持的文稿，排除隐藏路径、符号链接和多重硬链接。TextEdit 的 RTF 仅做统一格式的单处替换。核对的是编辑区，未承诺保存到磁盘。
- Chrome 或 Safari 使用当前标签的完整可信 HTTPS 地址、compose、唯一 field 和 text。拒绝凭据、查询串和片段。HTTP 仅留给 127.0.0.1 测试。允许定位光标且仅有一个空富文本编辑器时可省略 field，指定 style 为 bold、italic 或 mixed，后者用 bold 和 italic 指定互不重叠、各自唯一的原文片段。只识别可验证的 Quill 和 ProseMirror。富文本最多 8192 个 UTF-16 单元和 64 段，Chrome 的 ProseMirror 仅单段，Quill 多段中间需恰好一空行。无法核验即停。
- 仅明确要求后台时传 scope=background。目标必须本来就在后台。窗口条件、编辑器及系统版本会限制可用性。不保证最小化可用。当前源码仅向已接入 TypeDuo 2 的网页一次投递正文和格式，未接入则拒绝。网站自身可能自动保存。
- 仅用户明确允许在前台重开同一安全草稿网址核验时传 verifySave=reopen。state=verified 只代表已核对内容。富文本还需 format=verified 且段数一致。persistence=reopened-match 仅证明同浏览器重读一致。unconfirmed 表示保存没核实。
- 遇到 refused 即停。遇到 unknown 只查原回执，绝不补写。可在首次调用前指定大写 UUID 作为 id，避免客户端故障丢失查询依据。不要更换应用、改文件或用粘贴补救。

## 可选的第二台 Mac

默认未配对、不监听。此版本的双机流程属于实验功能，在两台 Mac 上已完成一次空白 TXT 写入与独立回执查询。共享窗口的控制按钮目前依赖英文辅助功能标签，其他语言环境尚待测试。两端各自安装、核对发布者并授权辅助功能。控制端另需屏幕录制，用于检查指定可控制的屏幕共享窗口。两端可能请求本地网络许可，接收端还可能请求入站许可。只在可信局域网和支持安全隔区的设备上使用。

1. 分别运行 `"$td" --identity`。当面或经独立可信渠道核对对方的完整指纹、私有 IPv4 和共享窗口精确标题。
2. 双方分别执行 `"$td" --pair "$peer_ip" "$peer_fingerprint" "$share_title"`。同一时间只认一台，不能覆盖原配对。IP 或设备变化时先停止接收并在双方运行 `"$td" --revoke`。
3. 在接收端打开 Beta 数据目录 Documents 中的一个空白 .txt，保持 TextEdit 在前台。执行 `open -n -g "$app" --args --receive`，出现接收面板才可使用。只监听 TCP 54782。控制端保持正确共享窗口可见、可控制，明确指定已配对的机器，使用 device=paired、app=TextEdit、action=empty、name 和 text。视觉码只用于核对这次会话。
4. 用完关闭接收面板。中断、锁屏、暂停或对象不明时停止，绝不换机。临时使用时，两端各运行一次 `"$td" --revoke`，再用 `bash doctor.sh` 确认 paired 为 no。取消配对不等于撤销系统权限。

## 停用与回退

双击应用可暂停新输入。退出接收端和 MCP 客户端，移除测试客户端中的插件或 MCP 配置。在系统设置里单独撤销 Beta 权限。执行 `bash install.sh --uninstall`，程序会移到显示的私有恢复位置。回退时退出客户端，先卸载当前版本，再用同一安装脚本安装原先保留的 previous.app。

用户数据留在 `~/Library/Application Support/TypeDuoAgentBeta/`。练习稿含正文。回执存操作摘要、状态及核验元数据，不保存正文，摘要并非匿名化。配对资料、密钥封装和文稿都不要分享，不要在结果未知时删除回执。工具在用户账户权限内运行，不是跨进程的安全沙箱。

详见 [复现步骤](Tests/README.md) 与 [技术说明](WHITEPAPER.md)。源码按 Apache-2.0 提供。
