# TypeDuo Agent for Mac

[Download for Mac](https://typeduo.app/releases/TypeDuo-Connect-114.dmg) · [简体中文](README.zh.md) · [日本語](https://typeduo.app/ja/) · [Evaluation](BENCHMARKS.md) · [Privacy](SECURITY.md)

Ask your AI to put text into an open document or an empty web editor. TypeDuo checks the destination, writes the text and reads it back. It can check bold and italic spans, stop on a changed target and look up an interrupted request without writing twice. It does not press Send.

**1.1.114** · macOS 14+ · Apple silicon and Intel · Apache-2.0. The universal disk image is signed and notarized. Hardware tests used Apple silicon. This is an independent project. No affiliation with the client vendors is implied.

## First draft in three steps

1. Open the [disk image](https://typeduo.app/releases/TypeDuo-Connect-114.dmg), double-click **TypeDuo Connect**, and choose **安装并打开** (install and open). The app installs in your personal Applications folder. No compiler, signing certificate or keyboard change required.
2. Leave both clients unchecked and choose **验证练习稿** (check a practice draft). The helper creates a new private RTF and checks the contents and formatting. **显示练习稿** reveals the file. This step needs no Accessibility permission or AI account.
3. Select an installed **Codex** or **Claude Code** client, then choose **连接并验证** (connect and check). Open a fresh conversation in the signed-in client. Restart it if the tools do not appear. Try **让 AI 试试看** for a fresh sample, or use this request with a new filename each time.

> Make a new private practice document named Lake42.rtf on this Mac. Write “京都 · Hello · Café” with Hello in bold and Café in italics. Verify the result. Do not overwrite an existing draft.

Check that the client called create_practice and reported verified text and formatting. If it proposes a file write or terminal command, stop and check the connection. Tool selection depends on the model, trust settings and approvals. The local self-test alone does not exercise an AI model.

## Connect one client

The Mac app recognizes supported signed clients. It installs a user-scoped local plugin, typeduo-input@typeduo-connect, with three tools and a routing skill. Plugin version 1.1.114 is independent of the Mac build. Installation does not sign in to a client. Client service charges and policies still apply.

- For Codex or Claude Code, use the checkboxes above. Keep the normal approval prompts enabled. A non-interactive client may refuse an edit if approval is unavailable.
- For a desktop client that supports MCPB, install the [connector](https://typeduo.app/releases/typeduo-agent.mcpb) after the Mac app. It checks the signature and starts the installed helper. [MCP Registry record](https://registry.modelcontextprotocol.io/v0.1/servers/app.typeduo%2Ftypeduo-agent/versions/1.1.114).
- For a stdio MCP client, select the executable `~/Applications/TypeDuo Connect.app/Contents/MacOS/TypeDuoConnect` using its absolute path. Pass `--mcp` as the sole argument. Register only once per client.

## Real editors

Grant Accessibility to TypeDuo Connect only when using other apps. This permission is broad. Use a new non-sensitive draft. Name the app, absolute open document path or trusted URL, exact text and formatting. Explicitly request background input if desired. Keep the target available.

| Tool | What to check |
| --- | --- |
| create_practice | One new private .rtf file. Never overwrites. |
| verified_input | Open TextEdit or CotEditor document, supported empty Safari or Chrome field, or a separately paired Mac. |
| input_receipt | Original device and request ID. Never repeat an uncertain write. |

Use only authorized, non-sensitive text up to 65,536 UTF-8 bytes. This source revision requires a [prepared TypeDuo 2 port](Web/README.md) for rich input. It refuses unintegrated pages before writing. Supported Quill and ProseMirror fields accept up to 8,192 UTF-16 units and 64 paragraphs. Chrome ProseMirror supports one paragraph. Chrome Quill needs exactly one blank line between paragraphs. Use only a trusted current HTTPS URL without credentials, query or fragment. A minimized or ambiguous window can prevent input.

A visible edit is separate from saving. Check the format and paragraph count. With explicit permission to reopen a safe draft, reopened-match confirms the same browser saw a match. It cannot establish cloud durability. Stop on refusal or interruption. If the result is unknown, check only the original receipt. Never paste, retry or switch targets to work around a refusal.

## Optional paired Mac

Use two trusted Macs on a private LAN with a controllable screen share. Grant Accessibility on both, screen recording on the controlling Mac and local network access as needed. Set `td="$HOME/Applications/TypeDuo Connect.app/Contents/MacOS/TypeDuoConnect"` on both Macs. Run `"$td" --identity` on each. Independently compare full fingerprints, private IPv4 addresses and exact sharing window title. On each run `"$td" --pair "$peer_ip" "$peer_fingerprint" "$share_title"` with the other Mac's details. One peer at a time.

On the receiver, open a new empty .txt file from `~/Library/Application Support/TypeDuoConnect/Documents` in foreground TextEdit. Start reception with `open -n -g "$HOME/Applications/TypeDuo Connect.app" --args --receive`. Keep the panel visible and the controlling share in view. Only the explicitly selected paired device, empty action and dedicated filename are supported. A one-time visual challenge checks the shared screen. Close reception when done. Run `"$td" --revoke` and check `"$td" --status` on both Macs to end pairing.

Upgrading from an older local plugin? Before updating, disconnect it with the old app. If a previous marketplace remains, quit the app and move only the TypeDuoConnect/Marketplace folder in your user Application Support directory to a backup location. Reconnect with 1.1.114. The installer does not migrate a different marketplace in place.

## Removal and source

Pause input with **暂停输入**. Check the relevant clients, click **断开所选** and confirm. Restart the clients. The local marketplace remains and can be removed through each client's plugin manager. Revoke permissions in System Settings. Quit and remove TypeDuo Connect. Review private documents, receipts and backups in `~/Library/Application Support/TypeDuoConnect` before removing any data.

[Release and rollback](Connect/README.md) · [Checksums](https://typeduo.app/releases/SHA256SUMS) · [Test instructions](Tests/README.md) · [Technical paper](WHITEPAPER.md) · [Contact](mailto:dev@typeduo.app)

Build the app from Sources and Connect using Connect/package.sh. The root build.sh, install.sh and static beta plugin manifests belong to the [separate developer preview](LEGACY.md). Do not mix those with the signed app's generated marketplace.

