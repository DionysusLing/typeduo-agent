# TypeDuo Agent

[English](README.md) · [简体中文](README.zh.md) · [日本語](https://typeduo.app/ja/) · [Results](BENCHMARKS.md) · [Safety](SECURITY.md)

Give an AI agent the destination and the text. TypeDuo checks the target on your Mac, writes once and reads the result back. It never presses Send. No keyboard switch, clipboard paste or browser extension.

**Developer preview, build 108.** Independent Apache-2.0 project. Source distribution only. No official platform affiliation. Requires a trusted local build, macOS 14+ and Apple development signing. Tested on Apple silicon.

## Try it in a private practice document

Review the source and signing scripts first. In the source directory, with Xcode command line tools installed, set SIGN_ID and TEAM_ID to your own identity hash and developer team ID. Never share private keys.

```sh
security find-identity -v -p codesigning
export SIGN_ID='YOUR_40_CHARACTER_IDENTITY_HASH'
export TEAM_ID='YOUR_10_CHARACTER_TEAM_ID'
bash build.sh
bash install.sh "out/TypeDuo Agent Beta.app"
bash doctor.sh
```

The installer checks the selected team, keeps one previous build and targets the current user's Applications folder. Leave macOS security protections on. This first sample needs no Accessibility grant.

```sh
td="$HOME/Applications/TypeDuo Agent Beta.app/Contents/MacOS/TypeDuoBeta"
printf '%s\n' '{"app":"Practice","action":"empty","name":"Sample.rtf","text":"京都 Cloud","style":"mixed","bold":"京都","italic":"Cloud"}' | "$td" --write
open "$HOME/Library/Application Support/TypeDuoAgentBeta/Practice"
```

Look for **verified** and open Sample.rtf. Practice creates a new file and refuses an existing name. It does not test access to other apps.

## Connect one client

- **Codex CLI**. Use an isolated profile for the following commands. Launch the client with that same CODEX_HOME and complete its own login.
- **Claude Code**. From the source root run `claude --plugin-dir "$PWD/plugins/typeduo"`.
- **Other stdio MCP clients**. Review [the server config](plugins/typeduo/.mcp.json) and merge the single server entry into your client. Avoid duplicate registrations. Supported protocol versions are 2024-11-05, 2025-03-26, 2025-06-18 and 2025-11-25.

```sh
test_home=$(mktemp -d)
CODEX_HOME="$test_home" codex plugin marketplace add "$PWD"
CODEX_HOME="$test_home" codex plugin add typeduo@typeduo-beta --json
CODEX_HOME="$test_home" codex
```

Try “Create a new private Practice file Hello.rtf with the text 京都 Cloud. Bold 京都 and italicize Cloud.” Review the tool call before approving.

## Write to a real editor

Open the Beta and grant Accessibility to the trusted build only. Use a new empty test document. Ask for the exact document path, text and verification in the same request. Keep it open. See [the routing guide](plugins/typeduo/skills/verified-input/SKILL.md) and [tool definitions](Tests/Benchmark/tools.json).

| Tool | Scope |
| --- | --- |
| create_practice | New local sample RTF only |
| verified_input | Open TextEdit or CotEditor document, supported empty Safari or Chrome field, or a separately paired Mac |
| input_receipt | Read the original result by device and id without another write |

Use only authorized non-sensitive text, up to 65,536 UTF-8 bytes. This source revision requires a prepared TypeDuo 2 port for rich web input in Quill and ProseMirror editors, up to 8,192 UTF-16 units and 64 paragraphs. Chrome ProseMirror supports one paragraph. Chrome Quill needs exactly one blank line between paragraphs. Use only a trusted current HTTPS URL without credentials, query or fragment. Background mode requires explicit intent and a supported window. Minimized windows may fail.

A verified editor is not a saved file. Check format and paragraph count separately. With explicit permission to reopen the same safe page, reopened-match means the same browser saw a match. It cannot establish cloud durability. On refusal or interruption stop. On unknown status query only the original receipt. Never replay a write.

## Optional paired Mac

Use two trusted Macs on a private LAN with an existing controllable screen share. Grant Accessibility on both, screen recording on the controlling Mac and local network access as needed. Run `"$td" --identity` on each. Independently compare full fingerprints, private IPv4 addresses and exact sharing window title. On each run `"$td" --pair "$peer_ip" "$peer_fingerprint" "$share_title"` with the other Mac's details. One peer at a time.

On the receiver, open a dedicated empty .txt in the Beta Documents folder in foreground TextEdit. Start reception with `open -n -g "$HOME/Applications/TypeDuo Agent Beta.app" --args --receive`. Keep the panel visible and the controlling share in view. Only the explicitly selected paired device, empty action and dedicated filename are supported. A one-time visual challenge checks the shared screen. Close reception when done. Run `"$td" --revoke` and check doctor on both machines to end pairing.

## Remove or roll back

Stop reception, disconnect clients, remove the plugin or server entry and revoke macOS permissions. Run `bash install.sh --uninstall` to move the Beta to its displayed recovery location. Reinstall a verified previous.app with the same installer to roll back. Documents and receipts under ~/Library/Application Support/TypeDuoAgentBeta remain. Preserve pending receipts.

[Tests](Tests/README.md) · [Technical notes in Chinese](WHITEPAPER.md) · [License](LICENSE)
