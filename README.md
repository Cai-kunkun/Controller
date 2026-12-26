# Controller

Controller is an Android-native Agent Harness. It can work in a selected project
workspace, run commands through the selected Root (`su`), **Shizuku**, or **ADB
wireless debugging** backend, and operate the Android UI through screenshots and
device actions. The model connects through an OpenAI-compatible `chat/completions`
endpoint.

Core loop: **task → model → one or more tools → results → model** until the task
completes, reaches its configured tool-call limit, or the user stops it.

**Status: 1.0.0-rc17** — release candidate ([CHANGELOG](CHANGELOG.md)).

## Features

- **Three execution modes**: run actions as **root** (`su`, KernelSU / Magisk),
  through **Shizuku** (authorize once, no root needed), or over **ADB wireless
  debugging** (pair with the port and 6-digit code). Pick one in
  Settings → Execution mode; every shell call goes through it.
- **One conversation, two behaviours**: plain text for chat, or a `device_action`
  tool call to drive the phone — the model chooses per message, no mode switch.
- **Unified Agent Harness**: filesystem, terminal, device and enabled plugin tools
  share one registration, schema, permission and execution path. A response can
  invoke multiple tools in one turn.
- **Project workspace**: select a folder through Android's document picker. Controller
  imports it into an app-managed local mirror for shell/build access, scopes file tools
  to that mirror, and copies changed files back after writes and terminal runs.
- **Filesystem tools**: list, read bounded ranges, write, exact-block edit, delete,
  create directories, move, copy, find names and search text.
- **Terminal sessions**: run commands with bounded output and exit status, start
  background commands, inspect status/output and terminate sessions.
- **Persistent task notes**: keep project paths, discoveries and outstanding tasks
  across context compaction.
- **DSML + native tool calling**: DeepSeek V4's `<｜DSML｜tool_calls>` envelope is
  parsed (including malformed double-bar variants), and OpenAI-compatible native
  `tool_calls` are supported. Bare JSON replies are not treated as tool calls.
- **Streaming replies** rendered as Markdown (headings, emphasis, lists, quotes,
  code, links); `tokens/s` is measured over the decode phase.
- **Agent workbench UI** with a selected workspace bar, current task status and Stop
  control, and distinct timeline cards for tool calls, output and failures.
- **Agent loop** with a configurable 1–500 tool-call limit, cancellation, a floating
  status banner and a foreground-service Stop action.
- **Actions**: `tap`, `double_tap`, `long_press`, `swipe`, `text`, `key`, `wait`,
  `tap_text` (tap a UI element by its accessibility label), `done`, `ask`.
- **Multi-action steps**: a step may be a `sequence` that chains several actions and runs
  them in order (nested up to 2 levels, 6 actions per chain), cutting the step count on
  long deterministic flows. The chain stops at the first failing action and names it in
  the next screenshot's context, and it is interruptible by the Stop button.
- **Reliable text input**: ASCII via `input text`; any language (Chinese, emoji, …) via the
  clipboard + a synthetic paste.
- **Coordinate grid** drawn on every screenshot (labeled 0-1000) so the model can ground
  taps precisely — works even in apps that hide their accessibility tree (WeChat, games, …).
- **Memory**: a `notes` scratchpad plus conversation history are carried across steps.
  Only the three newest live screenshots remain attached to the active prompt; older
  visual payloads are dropped while their text/action history is retained.
- **Auto-compaction**: when the prompt reaches 90% of the configured context window,
  older screenshots and exchanges are replaced with a summary of the actions already
  taken (and the running notes), so long runs keep going without overrunning the model.
- **Cache & speed telemetry**: a strip above the input shows prompt-cache hits and
  misses, the hit rate, output tokens/second, and how full the context window is —
  read straight from the provider's `usage` block.
- **DeepSeek balance**: with the official `api.deepseek.com` endpoint, the remaining
  credit is shown in the stats header and under the API key field.
- **Thinking effort**: choose `reasoning_effort` (`none` / `low` / `high` / `max`) or
  leave it to the provider.
- **Chain of thought**: DeepSeek reasoning is kept with the message and shown as a
  collapsed block (tap to expand) in a smaller font.
- **Font**: bundled Google Sans Flex (SIL OFL) across the UI.
- **Declarative plugins**: JSON-defined tools (shell / HTTP / UI steps) exposed to
  the model as `plugin_<id>`; import, enable, disable and delete in Settings.
- **Custom persona**: append your own persona/instructions after the built-in
  tool-calling prompt; categorized settings and an in-app update check.
- **Attachments**: pick images or text files. Images are downscaled and sent to the
  vision model; text is inlined; other binaries are announced by name/type.
- **Encrypted API key**: stored only in Keystore-backed `EncryptedSharedPreferences`,
  with automatic migration from older plaintext builds. If secure storage is unavailable,
  the key is not written to plaintext preferences.
- **Chat UI** with conversation history, per-step screenshots, a collapsible stats
  card, and settings for any OpenAI-compatible endpoint.

## Project structure

```
app/src/main/java/dev/arrbrants/controller/
├── MainActivity.kt          chat UI, streaming, attachments, stats panel
├── SettingsActivity.kt      category list of settings screens
├── PluginsActivity.kt       plugin import / enable / delete
├── agent/                   device automation and execution backends
│   ├── AgentService.kt      foreground task host + notifications
│   ├── AgentProtocol.kt     device action parsing and DSML compatibility
│   ├── ActionExecutor.kt    taps, typing, sequences
│   ├── PluginExecutor.kt    runs shell / HTTP / UI plugin steps
│   ├── AgentOverlay.kt      floating status banner
│   ├── Shell.kt             root / Shizuku / ADB dispatcher
│   ├── RootShell.kt         su command helper
│   ├── ShizukuBackend.kt    shell through Shizuku
│   ├── AdbBackend.kt        shell through ADB wireless debugging
│   ├── AdbManager.kt        LibADB connection + persisted ADB key
│   ├── ScreenCapture.kt     screencap + coordinate grid
│   ├── ShotThumbs.kt        thumbnail cache
│   └── UiDump.kt            uiautomator label lookup
├── agent/harness/           shared Agent Runtime and tool system
│   ├── AgentRuntime.kt      model/tool loop, cancellation and compaction
│   ├── AgentTool.kt         tool contracts, permissions and results
│   ├── AgentToolRegistry.kt schema registration and dispatch
│   ├── WorkspaceTools.kt    scoped filesystem tools
│   ├── TerminalTools.kt     command and process tools
│   ├── TerminalSessionStore.kt process/session lifecycle
│   ├── DeviceActionTool.kt  phone UI as a registered tool
│   └── WorkspaceStore.kt    SAF project import and mirror sync
├── data/                    models + persistence
│   ├── AppPrefs.kt          typed preference access
│   ├── SecurePrefs.kt       Keystore-backed API key
│   ├── ConversationStore.kt per-conversation history store + legacy migration
│   ├── ChatMessage.kt, Attachment.kt
│   ├── AttachmentStore.kt   picked files → prompt parts
│   ├── Plugin.kt, PluginStore.kt
│   └── UsageStats.kt        cache/context counters
├── llm/                     provider I/O
│   ├── LlmClient.kt         chat completions, SSE, tools, usage
│   ├── MessageMapper.kt     ChatMessage → prompt messages
│   └── TokenBudget.kt       token estimates + formatting
└── ui/                      recycler adapters
    ├── ChatAdapter.kt
    ├── ConversationAdapter.kt
    └── PluginAdapter.kt
```

## Requirements

- One way to run shell commands with elevated privileges:
  - **Root** (KernelSU / Magisk) — grant root to Controller in the manager, or
  - **Shizuku** — start Shizuku and authorize Controller, or
  - **ADB wireless debugging** — Android 11+, pair once from Settings.
- An OpenAI-compatible `chat/completions` endpoint with a vision model
  (e.g. `deepseek-flash`).
- Android 7.0+ (`minSdk 24`).

## Install

Download the signed APK from the
[latest release](https://github.com/Cai-kunkun/Controller/releases):

```bash
adb install -r app-release.apk
```

Root, Shizuku or ADB wireless debugging is required; grant one in
**Settings → Execution mode**.

## Build

```bash
./gradlew assembleDebug
# APK: app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

`local.properties` needs `sdk.dir=/path/to/Android/sdk`.

### Release build

Create `keystore.properties` in the repo root (gitignored):

```properties
storeFile=/absolute/path/controller-release.jks
storePassword=…
keyAlias=controller
keyPassword=…
```

Then:

```bash
./gradlew assembleRelease
# APK: app/build/outputs/apk/release/app-release.apk
```

Without `keystore.properties` the release APK is produced unsigned.

## Usage

1. Open **Settings** and set your base URL, API key and model.
2. Just type a message. The model decides what it is:
   - a question or chat → the answer streams into the bubble;
   - something that needs the phone (open an app, tap, type, read the screen) →
     the app moves itself to the background and starts operating, showing every
     step (screenshot + action + reasoning) in the conversation.
3. Stop anytime from the notification or the toolbar.

The model never needs a mode switch: to act it replies with a DSML tool call (or
a native `tool_calls` entry when native tool calling is enabled), and to chat it
replies in plain text. A `look` action asks for the current screen without
touching anything, so it can decide with full information.

## Known limitations

- One of root, Shizuku or ADB wireless debugging is required; ADB pairing needs
  Android 11+ and wireless debugging kept on.
- Binary attachments are announced by name/type; their content is not uploaded.
- SAF project folders are mirrored into app-managed storage so the selected backend
  can access them. File tools are scoped to the mirror. Terminal commands run through
  the selected backend and may have that backend's privileges.
- Before a task begins, Controller explains workspace, command and screenshot access.
  Workspace writes and terminal commands require confirmation. Review each command.
- The Stop action disconnects active model/plugin requests, stops terminal sessions,
  and interrupts device commands.
- Validated against DeepSeek V4.1 Flash through an OpenAI-compatible endpoint;
  other providers may differ in tool-call behaviour.

## Safety

Root, Shizuku or ADB wireless debugging powers terminal commands and phone automation.
Commands run with the selected backend's privileges. Controller asks before commands and
workspace writes; use Stop to cancel active work and review commands before confirming.
## 中文简介

Controller：截屏 → 视觉大模型分析 → 通过 root、Shizuku 或 ADB 无线调试执行操作
（点击/双击/长按/滑动/输入），还能在选定的项目工作区读写文件、搜索代码并通过 Root、Shizuku
或 ADB 执行命令。统一的 Agent Harness 允许模型在一个任务中组合文件、终端、插件和手机工具。
文本工具调用使用 DSML，也支持 OpenAI 兼容原生 tool_calls；不再把裸 JSON 当作工具调用。执行方式在
设置 → 执行方式中选择：root（KernelSU/Magisk）、Shizuku 授权，或 Android 11+ 的
ADB 无线调试配对。还需要一个支持视觉的 OpenAI 兼容接口（如 `deepseek-flash`）。支持中文
输入、坐标网格、持久任务便签，微信/游戏等隐藏无障碍树的 App 也能操作。可选 SAF 项目目录会
导入到应用工作区镜像，修改和终端输出会回写。每个任务工具调用上限可在上下文设置中配置。
