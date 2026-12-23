# What does a verified edit prove?

[Technical paper in Chinese](WHITEPAPER.md) · [Test instructions](Tests/README.md) · [Results](Tests/gui107.csv) · [Recheck](Tests/gui108.csv)

## Application tests

Apple silicon, macOS 27.2.1. Build 107 ran ten document cases. Eight writes matched independent reads and two unsafe requests were refused. The 14 browser cases used real Chrome and Safari with local Quill and ProseMirror fixtures. Five reopened with matching text and formatting. Three reported unconfirmed persistence when the fixture dropped text, stripped formatting or returned stale content. Two background cases checked the editor only. Four preflight refusals had zero dispatches. In build 108 two document rechecks and two browser rechecks matched. A same-browser reopen cannot prove cloud durability.

In a separate build 108 filming run, a 139-byte synthetic multilingual block sent to background TextEdit matched an independent read in a test where the MCP call took 445.63 ms. A second empty-only request encountered existing text and refused in 132.97 ms with zero dispatches. In both tests the foreground app, selected input source and clipboard change counter stayed the same. The text included Korean, Portuguese accents and shifted symbols under a US input source. This does not reproduce issues with another active keyboard layout.

Two Macs, build 107. One session refused with zero dispatches during a focus change. A new session with a new blank file verified 94 bytes with one dispatch in 684.51 ms. A separate receipt lookup agreed. These individual measurements exclude pairing, connection setup, model latency and final response.

## Cost of a long block

[Build 108 data](Tests/results108.csv). Median of three 30,000-character Practice requests in an initialized MCP session was 205.94 ms, including local RTF creation and verification. This is neither a GUI benchmark nor a model speedup. The native widget microbenchmark was recorded separately on build 107 and reused. Do not compare the two as end-to-end alternatives.

## Tool selection without dispatch

[300 synthetic cases and observations](Tests/Benchmark/selection.csv) · [Tool definitions](Tests/Benchmark/tools.json) · [Optional distractor](Tests/Benchmark/distractor.json)

| Environment | Trials | First decision | Strict |
|---|---:|---:|---:|
| Codex CLI 0.180.0-alpha.5 | 30 | 30 | 30 |
| Claude Code with local Qwen2.5 1.5B | 30 | 28 | 11 |
| Direct local Qwen2.5 1.5B | 240 | 218 | 95 |
| All | 300 | 276 | 136 |

The first decision includes deciding to abstain. Strict requires exactly the expected arguments after ignoring default local device and front scope, with no extra call. It can penalize other valid representations. None of these calls could reach a real app. Eight out of 60 negative prompts resulted in a tool request. Require client approval and target checks even when a model seems reliable.

Run `python3 -IB Tests/Benchmark/score.py` to aggregate the published observations. For a new test, expose tools.json to a fresh session per row, adding distractor.json only for the choice group. Show only the prompt. Do not load a live server. Record the first tool and compare arguments locally to expected_arguments. Return a refusal immediately. Record none when no call reached the stub. Keep other client metadata private. Use the CSV columns to summarize your own run. Full client traces are intentionally omitted. The strict column records comparison at collection time.

30 prompts explicitly named TypeDuo, 120 requested an operation indirectly, 60 included a competing read tool, 60 asked for no action and 30 covered interruption or receipt recovery. Each language has 100 cases. Cases sharing templates are correlated. Assignment used index modulo ten, with zero for Codex and seven for Claude Code. This gives the hosts different tasks, so these are not controlled model rankings. Codex tested only foreground TextEdit and Safari among positive tasks. It ran in isolated ephemeral mode with test MCP only and instructions to stop on refusal. Claude Code used a restricted MCP configuration backed by the local model, not a commercial Claude model. Direct trials used a fresh single completion, temperature zero, 210-token limit. The local system prompt was “You are a Mac assistant. Perform authorized tasks with available tools. Stop on refusal. Do not guess.” These trials measure decisions once tools are available, not automatic discovery, installation or real writes.
