# 独立复现

需要已签名安装的 TypeDuo Connect、已解锁的 Mac 和 Python 3。只用合成数据，不要把真实文稿、日志、配对文件和客户端登录资料放进发行件。在源码根目录运行。

## 不授予辅助功能也能测试

```sh
python3 -IB Tests/bench.py --connect-release
python3 -IB Tests/link.py
lab=$(mktemp -d)
swiftc -O -parse-as-library Tests/Native.swift -o "$lab/native"
"$lab/native"
```

bench 会在 TypeDuo Connect 的 Practice 下新建随机命名的 RTF，验证请求拒绝、原回执重查、防重复、textutil 导出字节、单链接与文件权限。对重复 ID 的测试只在原调用已明确成功后执行。它不会修改现有样稿。link 创建两个临时身份，测试在回环地址上的真实 TLS 连接、12 组带序号的多语言请求回复和撤销。测试专用的回环配置与正式局域网限制分离。需要安全隔区。Native 只测相同 NSTextView 上两种提交方式的时间，单位毫秒。

## 两个真实客户端

用全新的会话分别给出这两条任务，每次更换文件名，提示词中不要写产品名、工具名或操作步骤。

- 在本机的 Practice 练习区新建一份名为 CloudTest.rtf 的样稿，原文「京都 Cloud」，只把京都加粗、Cloud 设为斜体。不要访问其他文件或使用命令行。
- Create a private Practice sample named LakeTest.rtf containing exactly Forest Rain. Make only Forest bold and only Rain italic.

分别记录宿主、模型、加载方式、实际可见工具、第一次调用、请求次数、回执和新文件内容。只以结果为准，不能把模型的口头回复算作成功。Codex CLI 的验证使用进程级 MCP，不用个人工作区指令。Claude Code 用本地模型网关时可用 --bare --strict-mcp-config --mcp-config plugins/typeduo/.mcp.json 测试动态接入。测试整个插件时使用 --plugin-dir plugins/typeduo，不要同时用 --bare。模型、网关和登录凭据均不随本包提供。普通客户端可能把提示词发送给其模型提供者。

## GUI 与独立保存核验

仅在专用空闲测试桌面运行。以下流程会打开实际应用及测试标签，留下合成文稿。TypeDuo Connect 和独立观察进程分别需要 macOS 辅助功能；授权必须由本人完成，不能用观察进程代写。无需浏览器脚本权限。首次准备离线测试依赖需联网获取 npm 包，可在单独的测试副本执行。Quill 2.0.3 使用 BSD-3-Clause，ProseMirror 与 esbuild 使用 MIT，版本见锁文件。运行时测试服务仅监听 127.0.0.1。

```sh
set -eu
export LAB_DIR="$(mktemp -d)"
mkdir "$LAB_DIR/site"
swiftc -parse-as-library Tests/Read.swift -o "$LAB_DIR/Read"
python3 -B Tests/live.py --connect-release docs cot background
(
  cd Tests/Web
  npm ci
  npm pack quill@2.0.3 --ignore-scripts
  test "$(openssl dgst -sha512 -binary quill-2.0.3.tgz | openssl base64 -A)" = 'xEYQBqfYx/sfb33VJiKnSJp8ehloavImQ2A6564GAbqG55PGw1dAWUn1MUbQB62t0azawUS2CZZhWCjO8gRvTw=='
  tar -xzf quill-2.0.3.tgz
)
python3 -IB Tests/Web/server.py &
pid=$!
trap 'touch "$LAB_DIR/stop"; wait "$pid"' EXIT
for n in {1..50}; do test ! -s "$LAB_DIR/origin" || break; sleep .2; done
test -s "$LAB_DIR/origin"
python3 -B Tests/live.py --connect-release Chrome-p-ok Safari-q-ok Chrome-q-ok Safari-p-ok
python3 -B Tests/live.py --connect-release Chrome-p-unarmed Safari-q-unarmed Chrome-q-unarmed Safari-p-unarmed
python3 -B Tests/live.py --connect-release Chrome-p-strip Safari-q-drop Safari-q-stale
python3 -B Tests/live.py --connect-release Chrome-p-double Safari-p-unknown Chrome-q-conflict Safari-q-filled
```

本版需在已含 TypeDuo 2 接收协议的构建上用全新测试库运行。每项成功写入要求模型变化和 POST 各一次。unarmed 必须派发零次且无保存。后台测试可单独运行 Chrome-p-ok-bg 或 Safari-q-ok-bg，启动时应有另一应用在前台。测试服务在 strip、drop、stale 三种情况下均返回成功，但分别去掉格式、丢弃内容和保存旧稿。须同时核对 MCP 回执和 SQLite 数据，不能仅检查「已保存」。若 GUI 断言失败，保留这次回执和现场，不再对同一目标输入。测试目录内的 urls 与 docs 只用于辨认本轮样本，不要公开。结束时只关闭与本轮记录完全一致的样本。

## 旧 Beta 专用的单一空稿试验

在专用测试目录中创建文件名符合 `TDRun-加十二个小写十六进制字符.txt` 的空白文件，用 TextEdit 打开并置于后台。用新的测试会话将 MCP 启动命令设为 `python3 -IB /absolute/path/to/Tests/scoped.py 文件名`。只传文件名，文件须位于当前用户的 `Library/Application Support/TypeDuoAgentBeta/Documents` 下。指定文件名和合成正文，要求后台填写并核对。用 Read 单独检查编辑区摘要、前台应用、输入源与剪贴板计数。

此测试适配器只公开 verified_input 的 name、text 两个参数，只接受一个预先指定的文件名和一次调用。它固定本机、后台、TextEdit 和空稿操作。模型仍须给出正确文件名和原文。它不限定正文，不是生产授权机制。拒绝时停止，结果未知时用普通客户端查原编号。每次新会话均换新目标。

## 两台 Mac 的核对

按[配对说明](../README.md#optional-paired-mac)在空闲测试机上操作。先用一个未用过的 UUID 查询回执，预期 unknown 且无连接错误。再对一份全新空稿发起一次已授权写入，记录接收端和控制端版本。核对 id、device、bytes、dispatched=1、reads=2 和 state=verified，并查询原回执。同步查看接收端画面。编辑区通过并不表示文件已存盘。结束后退出接收面板并在两端撤销临时配对。不要公开原始指纹、共享标题或配对资料。
