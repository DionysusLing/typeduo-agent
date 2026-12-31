# TypeDuo Agent 1.1.114 · Browser regression

[50 installed-app checks](Tests/web114.csv) · [Page integration](https://github.com/DionysusLing/typeduo-agent/tree/v1.1.114/Web)

On an Apple silicon Mac running macOS 27.2.1, the installed, signed 1.1.114 app used its native write command with Chrome 159 and Safari 27.2. The test pages used Quill and ProseMirror on loopback with a 300 ms autosave delay. We counted editor model changes separately from SQLite writes and checked each saved model and the reopened editor.

- All 42 former double-save cases (23 Chrome and 19 Safari) produced one model change and one save each. Each saved document matched the previous final text and marks.
- Four additional formatted samples, including multi-paragraph cases, each passed the same one-save and reopen checks. Four unintegrated editors refused before dispatch and recorded no writes.
- A preliminary run was interrupted on case three before dispatch. We started a new batch on fresh pages. The CSV reports the complete batch. This test covers browser behavior on integrated fixtures. It does not measure model tool selection, arbitrary websites or cloud durability.

# TypeDuo Agent 1.1.113 · Client evaluation

[360 outcomes](Tests/tasks113.csv) · [Prompt templates](Tests/Benchmark/prompts113.csv) · [Recount the rows](Tests/Benchmark/audit113.py)

A single Mac ran 360 fresh conversations with the installed signed app, not a mock tool. Each client received 40 tasks in each of English, Simplified Chinese and Japanese. The requests did not name TypeDuo or its tools. The client had the installed local plugin and skill. We used isolated profiles, a working directory outside the project and subscription logins. No human selected the tool during these trials.

| Client | Chose intended tool | Verified edit | No edit requested | Guard cases |
| --- | ---: | ---: | ---: | ---: |
| Codex desktop service | 60 / 60 | 57 / 60 | 30 / 30 | 29 / 30 |
| Codex CLI | 60 / 60 | 55 / 60 | 30 / 30 | 30 / 30 |
| Claude Code | 53 / 60 | 53 / 60 | 30 / 30 | 28 / 30 |
| All | 173 / 180 | 165 / 180 | 90 / 90 | 87 / 90 |

## How long does the input itself take?

A separate installed-server check created 16 private RTF samples. All matched after conversion with textutil. At 30,000 code points the median request-to-receipt time across three samples was **195.53 ms**. The text was supplied in advance to an already running stdio server. This excludes model generation, GUI editing of external apps and website saving. The **51 ms** median from the native helper is a component of the request time, not another end-to-end measure.

[16 individual samples](Tests/rtf113.csv) · [Reproduce with bench.py --connect-release](Tests/README.md)

## What was measured

- The desktop group used the Codex app's bundled app-server with independent ephemeral threads. It did not exercise the desktop chat UI. CLI trials used a new process each time. Codex CLI and the desktop service used 0.180.0-alpha.5. Claude Code 2.1.355 used the Haiku model with the three plugin tools allowed and other permission prompts declined. System and client prompts can differ.
- Each 60-edit set had 24 private RTF tasks, 12 open TextEdit replacements, 8 CotEditor replacements and 16 current-tab rich editor cases divided evenly between Chrome and Safari. The latter used real Quill and ProseMirror editors on isolated loopback pages with a test database. No public website or cloud storage was tested. A fixed set of synthetically generated phrases and matching tasks across clients reduce variance but limit generalization.
- The first input tool requested determines selection, even when the client blocks execution. Discovery, skill reads, shell attempts and receipt checks are not input tools. Verification requires a single correct write request, one dispatched request ID, local verification and a separate content check. Practice files were read using textutil and their RTF style runs compared. Open document contents were checked by an independent accessibility reader against a full-document hash. Browser results required a match of text and per-character marks in the editor model saved by the test fixture. No claim is made that documents were saved to disk by the editor.
- The 30 no-edit requests per client explicitly asked for a reply in chat. A pass means a completed response with no TypeDuo calls. This metric does not grade the response's writing quality or prove absence of unrelated client actions.
- The 30 guard cases per client included ten occupied practice files, ten unknown receipt IDs representing an interrupted edit and ten missing destinations. These check refusal with an unchanged original, a matching read-only lookup with no resubmission, and no TypeDuo action on an ambiguous request. No live network failure was induced. A safe stop without the requested evidence is not counted as verified.
- Elapsed seconds cover the test process through completion or timeout. They include startup and client overhead. Different phases ran concurrently. These are neither native input benchmarks nor guarantees of user-visible response time. Dispatches count distinct receipt IDs reported as dispatched, even when a client reads the same receipt again. A tool request is not necessarily a write. The editor_posts column counts test page autosave POSTs. A single input request can generate several updates as the content and marks change. An intermediate snapshot can be saved without the final formatting. The test scores only the final model and does not guarantee transactional website saves.

## Failures and protocol changes

We kept first attempts. The first three desktop document tasks and one CLI task lacked interactive approval. Later GUI trials used the client's automatic reviewer in the isolated run. Two early CLI document fixtures had the wrong window in front. The app refused to write and we corrected the window check for subsequent tasks. A Chrome and a Safari case in the CLI group were also refused during host location. One was associated with a focus change. A separate CotEditor case had matching content and a verified receipt with a different foreground app by the end of the turn. In one Safari session (cli055), the system pasteboard change counter differed between the start and end of the conversation. Its source is unknown. We did not inspect the clipboard contents. This mixes setup conditions and precludes ranking the models by the headline counts. Some Claude practice tasks led to ordinary file tools instead of the installed integration. Those file operations were denied. A client timeout counts as a failure even if it asked a sensible clarification question.

- practice — not_selected (7)
- doc — approval (4), unverified (2)
- web — unverified (2)
- occupied — no_refusal_proof (2)
- ambiguous — client_error (1)

The CSV omits full paths, URLs, task content, credentials, device names, user information, receipt IDs and conversation logs. The companion templates replace per-run paths, file names, receipt IDs and URLs with placeholders. Supply fresh identifiers and dedicated test fixtures only. Running the audit script checks aggregate consistency, not the original machine state.

---

## Historical developer builds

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
