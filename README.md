# Controller · Flutter

Controller 是一个基于 Flutter 的 OpenAI 兼容流式聊天客户端：一套 Dart 代码覆盖 Android、iOS、Windows、macOS、Linux 与 Web。界面采用 Material You（Material Design 3）设计，支持系统动态取色、浅色与深色主题以及 Google Sans Flex 字体；提供按工作区分类的聊天会话、模型文件工具（目录浏览、读取、写入、编辑与搜索）、独立设置页面、显式保存配置、模型思考等级、自定义上下文长度与全功能 Markdown 聊天体验。

当前发布版本为 `2.0.0-rc1`。主分支 `main` 已切换为 Flutter 版本，原 Kotlin Android Agent 版本完整归档在 `archive/kotlin` 分支。

<img src="docs/icon_concepts/01-mint-command-c.png" width="148" alt="Controller 应用图标：薄荷指令 C">

| 桌面端浅色 | 桌面端深色 |
| --- | --- |
| ![桌面端浅色截图](docs/screenshot_desktop.png) | ![桌面端深色截图](docs/screenshot_desktop_dark.png) |

| 桌面端设置 | 移动端对话 | 移动端设置 |
| --- | --- | --- |
| ![桌面端设置截图](docs/screenshot_desktop_settings.png) | ![移动端截图](docs/screenshot_mobile.png) | ![移动端设置截图](docs/screenshot_mobile_settings.png) |

| 桌面端文件页 | 桌面端附件输入 | 移动端文件页 |
| --- | --- | --- |
| ![桌面端文件页截图](docs/screenshot_desktop_files.png) | ![桌面端附件截图](docs/screenshot_desktop_attachment.png) | ![移动端文件页截图](docs/screenshot_mobile_files.png) |

| 移动端工作区抽屉 |
| --- |
| ![移动端工作区抽屉截图](docs/screenshot_mobile_workspace.png) |

## 功能特性

- 自定义 Base URL、API Key、模型名称，兼容任意 OpenAI 兼容 `/chat/completions` 服务。
- 工作区与会话：宽屏左侧栏、窄屏抽屉按工作区归类聊天；每个工作区可绑定一个本地文件夹；支持新建聊天、切换聊天、重命名 / 删除聊天，以及添加、重命名、删除工作区；会话消息、工具调用记录与当前选择自动持久化，重启后恢复。
- 工作区文件工具：绑定文件夹后，会向模型提供 OpenAI function calling 工具 `list_directory`、`read_file`、`write_file`、`edit_file`、`search_files`，自动执行多轮工具调用并把结果回传模型；所有路径限定在工作区根目录内，拒绝绝对路径、盘符路径与 `..` 越界；工具执行状态与结果显示在聊天气泡的卡片中。
- 文件操作：独立「文件」页面支持打开本地文本 / 代码文件、多文件切换、在线编辑、未保存标记、关闭前确认、保存、另存为、`Ctrl+S` / `Cmd+S` 快捷键，并可把当前文件内容一键添加到对话；当前工作区绑定文件夹时，右上角文件按钮会先列出工作区文件并直接打开编辑。
- 附件与导出：输入区可通过回形针按钮添加最多 5 个文本文件附件、查看文件 chip 并移除；发送时把附件名与完整内容注入 user 消息上下文；右上角「导出对话」可把当前对话与附件导出为 Markdown 文件。
- 模型思考等级：主页面输入区与独立设置页面均可选择自动、低、中、高；在主页面切换后立即保存，非自动时作为 `reasoning_effort` 发送，自动时不发送该字段，保持对普通模型的兼容。
- 上下文长度：由用户自行填写正整数 token 数，默认 32768；发送前按该预算从最新消息向前保留历史并裁剪较早消息，始终保留当前用户消息，裁剪后不会以 assistant 消息开头。
- Markdown 全功能渲染：助手回复支持标题、粗体、斜体、删除线、行内代码、带语法高亮与复制按钮的代码块、有序 / 无序 / 任务 / 嵌套列表、引用、带对齐的表格、链接、图片、分隔线、脚注、GitHub Alerts、自动链接与 Emoji；链接使用系统浏览器打开，图片支持网络与 data URI 并提供加载 / 失败占位。
- SSE 流式输出：支持 `delta.content`、`reasoning_content` / `reasoning`、增量 `delta.tool_calls`、`[DONE]` 与流内错误对象。
- 服务端忽略 `stream=true` 时自动回退解析完整 JSON 响应。
- HTTP 状态码 ≥ 400 时原样展示状态码与响应体；未收到任何内容就失败时回滚用户消息并回填输入框。
- 多轮对话上下文、停止生成、清空对话、出错气泡与系统提示。
- 配置保存：主页面切换思考等级时立即保存；独立设置页面提供明确的「保存配置」按钮，保存成功显示「配置已保存」并弹出提示，失败给出错误提示；编辑时仍会防抖自动保存，发送时立即保存，应用切后台与销毁时再次保存，启动时自动载入。
  - Base URL、模型、思考等级与上下文长度存入 `shared_preferences`。
  - API Key 存入系统安全存储 `flutter_secure_storage`：Android 走 Keystore，iOS / macOS 走 Keychain，Windows 走凭据保护，Linux 走 libsecret。系统安全存储不可用时回退到偏好设置存储，此时不具备加密保护。
- Material You 主题：由 `ColorScheme` 统一驱动；Android 12+ 与 Windows / macOS / Linux 通过 `dynamic_color` 读取系统动态色，不支持时回退到种子色生成的 Material 3 Expressive 色调，并自动跟随系统浅色 / 深色模式。
- 字体：Latin 字母与数字使用随应用打包的 Google Sans Flex（SIL OFL 1.1），中文回退到 Microsoft YaHei UI、PingFang SC、Noto Sans CJK；排版采用 Material 3 2025 字阶与强调样式，按钮启用 Expressive 形状与尺寸。
- 响应式布局：宽度 ≥ 960 时聊天主界面左侧常驻工作区侧栏，更窄时收进抽屉；对话内容最大宽度 980，宽度 < 600 时采用紧凑排版。连接与模型设置仍是独立页面。宽屏支持 `Enter` 发送、`Shift+Enter` 换行，手机端使用发送按钮。
- Material 3 组件：使用 `AppBar`、`FilledButton`、`TextButton`、`IconButton`、`Card.filled`、`LoadingIndicator`、`DropdownButtonFormField` 等原生组件；气泡和输入区使用 tonal surface 与圆角形状表达层次，不使用投影。
- 对话气泡、推理内容块、流式 Morphing LoadingIndicator、输入区思考等级选择器、空状态引导、Markdown 富文本选择复制与中文输入法支持；界面不展示多余的说明与状态提示文字。
- 工作区、聊天会话、消息与工具调用记录保存在本机偏好存储中；API Key 仍单独走系统安全存储。

## 架构

项目采用「界面 → 状态 → 服务 → 模型」的分层结构，依赖方向单向，界面不直接处理网络与持久化细节，服务层不依赖界面，便于替换实现与编写测试。

```text
lib/
  main.dart                        启动入口：读取配置，启动应用
  src/
    app.dart                       DynamicColorBuilder、MaterialApp 深浅主题与本地化
    app_config.dart                应用显示名称 Controller
    theme.dart                     Material 3 主题：ColorScheme、Google Sans Flex、形状、间距、组件主题
    models/                        纯数据模型，无外部依赖
      settings.dart                Settings、ReasoningEffort，自定义整数 contextLength
      chat_models.dart             ChatKind / ChatMessage / ChatTurn
                                    + ChatAttachment、LlmToolCall、ChatToolCallRecord
      workspace_models.dart        Workspace / ChatSession / WorkspaceState 与会话 JSON
    services/                      平台与网络能力
      endpoint.dart                Base URL 拼接与校验
      context_window.dart          近似 token 估算与上下文长度裁剪
      file_service.dart            文件选择、UTF-8 校验、读取、保存与另存为
      workspace_store.dart         工作区与会话的本地持久化
      workspace_file_api.dart      工作区文件服务抽象与路径规范化
      workspace_file_service*.dart 平台条件导入：IO 实现 / Web 占位实现
      workspace_tools.dart         文件工具定义、系统提示与执行器
      chat_exporter.dart           对话导出为 Markdown
      sse_parser.dart              SSE 行解析、非流式响应解析
      llm_client.dart              LlmClient 抽象 + HttpLlmClient
      settings_store.dart          SettingsStore 抽象
      device_settings_store.dart   shared_preferences + flutter_secure_storage
    state/
      chat_controller.dart         ChangeNotifier：工作区/会话、消息、历史、流式与工具循环
    screens/
      chat_screen.dart             聊天主界面与设置入口
      settings_screen.dart         独立设置页面、自定义上下文长度与显式保存配置
      files_screen.dart            独立文件页：打开、新建、编辑、保存、另存为、添加到对话
    widgets/                       展示组件
      chat_bubble.dart             用户/助手/错误气泡、思考块、工具调用卡片与 LoadingIndicator
      markdown_view.dart           Markdown 全功能渲染器与代码语法高亮
      input_card.dart              tonal 输入区、附件 chips、添加文件按钮与思考等级选择器
      workspace_sidebar.dart       工作区分类、聊天列表、新建聊天与工作区管理入口
assets/fonts/
  GoogleSansFlex-Variable.ttf       Google Sans Flex 可变字体
  GoogleSansFlex-OFL.txt            字体授权文件（SIL OFL 1.1）
assets/branding/
  app_icon.svg                      薄荷指令 C 矢量源文件
  app_icon_fullbleed.svg            全出血矢量源文件
  app_icon_1024.png                 1024px 透明圆角母版
  app_icon_fullbleed_1024.png       1024px 不透明全出血母版
build.bat                         Windows 交互式编译脚本
build.sh                          macOS / Linux 交互式编译脚本
.github/workflows/release.yml     多平台 Release 自动构建与上传
CHANGELOG.md                      版本变更记录
test/
  support/fakes.dart               FakeLlmClient、MemorySettingsStore、FakeFileService、
                                    MemoryWorkspaceStore、FakeWorkspaceFileService
  sse_parser_test.dart             端点与解析测试
  llm_client_test.dart             本地 HttpServer 集成测试
  chat_controller_test.dart        状态机与持久化测试
  chat_controller_workspace_test.dart 工作区/聊天生命周期与多轮文件工具循环测试
  context_window_test.dart         token 估算与上下文裁剪测试
  device_settings_store_test.dart  设置持久化与回退测试
  file_service_test.dart           文本解码、附件合成与对话导出测试
  files_screen_test.dart           文件页打开、编辑、保存、另存为与关闭确认测试
  workspace_file_service_test.dart 目录树、按行读取、编辑、搜索与越界防护测试
  workspace_tools_test.dart        文件工具执行、错误回传与参数解析测试
  workspace_store_test.dart        工作区/会话 JSON 往返与持久化测试
  workspace_ui_test.dart           工作区侧栏/抽屉、新建聊天、添加工作区与工具卡片测试
  markdown_view_test.dart          Markdown 语法、代码复制、链接与图片回退测试
  theme_test.dart                  色板、字体、Expressive 按钮与深色主题测试
  widget_test.dart                 宽窄屏组件交互测试
docs/
  icon_concepts/                    5 款图标概念稿、总览与导出预览
  screenshot_desktop.png           桌面端浅色截图
  screenshot_desktop_dark.png      桌面端深色截图
  screenshot_desktop_settings.png  桌面端设置页面截图
  screenshot_desktop_files.png     桌面端文件页面截图
  screenshot_desktop_attachment.png 桌面端附件输入截图
  screenshot_mobile.png            移动端对话截图
  screenshot_mobile_workspace.png  移动端工作区抽屉截图
  screenshot_mobile_settings.png   移动端设置页面截图
  screenshot_mobile_files.png      移动端文件页面截图
android/ ios/ windows/ macos/ linux/ web/   各平台工程
```

各层职责：

- **界面层** `screens/` 与 `widgets/`：只负责渲染与收集用户输入。`ChatScreen` 持有输入框、附件草稿、工作区侧栏/抽屉与对话框；`WorkspaceSidebar` 按工作区展示聊天列表与操作菜单；`SettingsScreen` 是独立设置路由页；`FilesScreen` 是独立文件路由页，持有已打开文档的编辑控制器；`MarkdownView` 负责助手回复的 Markdown 解析与渲染；各组件通过注入的服务接口访问文件与持久化能力。
- **状态层** `state/chat_controller.dart`：聊天与工作区核心状态机。维护工作区列表、活动工作区与聊天、消息列表、多轮历史、`busy` 与状态文案，管理流式订阅、工作区文件工具的多轮执行循环、取消与错误回滚，以及配置和工作区快照保存。界面通过 `send`、`stop`、`clear`、`newChat`、`selectChat`、`addWorkspace`、`removeWorkspace`、`updateSettings`、`saveNow` 等方法驱动状态。
- **服务层** `services/`：`LlmClient` 抽象定义流式事件 `LlmEvent`，`HttpLlmClient` 负责构造 `/chat/completions` 请求（含 `tools`、`tool_choice`、`tool_calls` / `tool` 消息）并逐块读取 SSE；`SseParser` 把文本行解析为内容、推理、工具调用片段等语义事件；`FileService` 抽象文本文件选择、保存与目录选择；`WorkspaceFileService` 抽象工作区目录树、读取、写入、编辑与搜索，IO 平台使用 `dart:io` 实现并做路径越界校验，Web 使用提示性占位实现；`WorkspaceToolExecutor` 把模型工具调用分发到文件服务；`WorkspaceStore` 抽象工作区与会话快照持久化；`SettingsStore` / `DeviceSettingsStore` 管理配置与 API Key。
- **模型层** `models/`：只含不可变配置与聊天数据类，供所有层共享。

数据流：

```text
用户输入
  → ChatScreen._handleSendToggle
  → ChatController.send：写入用户消息与助手占位、立即保存配置
  → LlmClient.streamChat：按上下文长度裁剪历史，POST /chat/completions，stream=true
                        （思考等级非自动时附带 reasoning_effort；绑定文件夹时附带 tools 与系统提示）
  → HttpLlmClient 逐块读取 → SseParser → LlmEvent(content / reasoning / toolCalls / error / done)
  → ChatController 更新 ChatMessage 并 notifyListeners
  → 收到 toolCalls：写入 assistant tool_calls 历史 → WorkspaceToolExecutor.execute
                   → 更新 ChatToolCallRecord 卡片状态 → 追加 tool 结果历史 → 发起下一轮请求
  → ChatScreen 重建 → ChatItemView 显示气泡与思考过程，助手正文交给 MarkdownView 渲染
  → 最终 done：收尾、写入历史并保存会话；error：显示错误气泡并视情况回滚输入

文件操作
  → 工作区绑定文件夹：ChatScreen 文件按钮 → 工作区文件选择面板 → FilesScreen 直接打开编辑
  → 未绑定文件夹：ChatScreen 文件按钮 → FilesScreen：打开 / 新建 / 编辑 / 保存 / 另存为
  → 点击「添加到对话」→ 返回 ChatAttachment → 显示为输入区附件 chip
  → 发送时 buildUserContentWithAttachments 把附件内容注入 user 消息并随请求发送
  → 导出对话 → buildConversationMarkdown → FileService.saveText 写入 Markdown 文件

工作区与会话
  → WorkspaceSidebar：新建聊天 / 切换聊天 / 添加工作区 / 重命名 / 删除
  → ChatController 更新工作区、活动聊天与消息历史 → 立即或防抖写入 WorkspaceStore
  → DeviceWorkspaceStore → shared_preferences（工作区、聊天会话、消息、工具记录与活动选择）
  → 启动时 main 读取快照并传给 ChatController，恢复上次工作区与聊天

配置编辑
  → SettingsScreen.onChanged → ChatController.updateSettings（450ms 防抖）
  → 点击「保存配置」→ ChatController.saveNow 立即写入并反馈成功 / 失败
  → SettingsStore.save → shared_preferences（Base URL / 模型 / 思考等级 / 上下文长度）
                       + flutter_secure_storage（API Key）
```

测试通过 `FakeLlmClient`、`MemorySettingsStore`、`MemoryWorkspaceStore` 与 `FakeFileService` / `FakeWorkspaceFileService` 注入到 `ChatController` / `ChatScreen`，无需真实网络与平台插件即可验证状态机、工作区交互与工具卡片；`workspace_file_service_test.dart` 与 `workspace_tools_test.dart` 在系统临时目录中验证真实文件读写、搜索与路径越界防护；`llm_client_test.dart` 另外启动本地 `HttpServer` 验证真实 HTTP 流式读取与工具调用协议。

## 环境要求

- Flutter 3.50.4 stable / Dart 3.14.4（`pubspec.yaml` 约束 `sdk: ^3.14.4`，Material 组件来自 `material_ui` 包）。
- `material_ui` 1.14.0（含 Material 3 Expressive 按钮与 2025 字阶）、`dynamic_color` 2.1.0、`markdown` 7.4.0、`highlight` 0.7.0、`url_launcher` 6.3.3、`file_selector` 1.1.0。
- 各目标平台工具链：Android SDK、Xcode（iOS/macOS）、Visual Studio（Windows）、Linux 桌面开发依赖。
- Windows 桌面构建含插件时需要开启 Windows 开发者模式以支持符号链接；或直接使用下方的交互式编译脚本，它会自动用目录联接兜底。

## 运行与构建

```bash
flutter pub get

# 运行
flutter run -d windows      # 或 macos / linux / chrome / 设备 ID
flutter run -d chrome       # 浏览器预览，Web 端流式取决于浏览器实现

# 发布构建
flutter build apk --release
flutter build ios --release      # 需要 macOS 与签名配置
flutter build windows --release
flutter build macos --release
flutter build linux --release
flutter build web --release      # 产物位于 build/web
```

## 交互式编译脚本

仓库根目录提供两个等价的交互式编译脚本：Windows 使用 `build.bat`，macOS 与 Linux 使用 `build.sh`。运行后逐项询问编译选项（y/n），确认后调用 Flutter SDK 执行构建。

```bat
REM Windows：在项目根目录双击 build.bat，或执行
build.bat
```

```bash
# macOS / Linux：在项目根目录执行
chmod +x build.sh
./build.sh
# 或
bash build.sh
```

交互流程：

1. 按宿主平台列出可编译目标：Windows 提供 Windows 桌面应用、Web、Android APK；macOS 提供 macOS 桌面应用、iOS 应用（不签名）、Web、Android APK；Linux 提供 Linux 桌面应用、Web、Android APK。
2. 对每个目标回答 y（编译）或 n（跳过），输入其他内容会重新询问；`build.sh` 同时支持 `y/yes/是` 与 `n/no/否`。
3. 汇总所选目标并确认后，先执行 `flutter pub get` 同步依赖，再依次执行 `flutter build ... --release --no-pub`，输出每个目标的成功/失败结果与产物位置。
4. 未选择任何目标，或确认时选择不编译，脚本会直接退出。

补充说明：

- Flutter 查找：优先使用 `FLUTTER_BIN` 环境变量；其次 `FLUTTER_ROOT/bin/flutter`；再查找 `PATH` 中的 `flutter`；Windows 还会尝试常见安装目录，如 `%LOCALAPPDATA%\flutter` 与 `F:\tools\flutter`。
- Windows 未开启开发者模式时，Flutter 会因无法创建插件符号链接而报 `Building with plugins requires symlink support`；`build.bat` 会自动读取 `.flutter-plugins-dependencies`，为缺失的 Windows 插件链接退回创建不需要管理员权限的目录联接（junction），无需修改系统设置。
- 为避免 Windows 代码页与重定向输入问题，`build.bat` 使用英文提示且文件为 CRLF 换行；`build.sh` 使用 UTF-8 中文提示。

## 版本与发布

- 当前版本：`2.0.0-rc1`，`pubspec.yaml` 中写为 `2.0.0-rc1+1`；GitHub Release 使用标签 `v2.0.0-rc1`。
- Release 页面：<https://github.com/Cai-kunkun/Controller/releases/tag/v2.0.0-rc1>，标记为预发布版本。
- 分支说明：`main` 为 Flutter 版本；`archive/kotlin` 保存原 Kotlin Android Agent 版本完整历史；`flutter-material-you` 为 Flutter 功能的开发分支历史。
- Release 资产包含：
  - `Controller-2.0.0-rc1-windows-x64.zip`
  - `Controller-2.0.0-rc1-web.zip`
  - `Controller-2.0.0-rc1-android.apk`
  - `Controller-2.0.0-rc1-linux-x64.tar.gz`
  - `Controller-2.0.0-rc1-macos.zip`
  - `Controller-2.0.0-rc1-ios.zip`
- Windows 与 Web 在本机 Windows 环境构建并上传；Android、Linux、macOS、iOS 由 `.github/workflows/release.yml` 在 GitHub Actions 的对应系统 Runner 上构建并上传到同一个 Release。
- iOS 产物未签名，Android APK 使用 Flutter 模板的开发签名，macOS 与 Linux 产物未做开发者签名或公证；这些产物适合测试与自用，商店发布前需配置正式签名。
- 推送 `v*` 标签或手动触发 `Release Build` 工作流可重新生成 Android / Linux / macOS / iOS 资产；Windows 与 Web 需本机构建后使用 `gh release upload` 上传。

## 字体与设计资源

- 界面字体为 [Google Sans Flex](https://fonts.google.com/specimen/Google+Sans+Flex)，字体文件取自 [google/fonts](https://github.com/google/fonts/tree/main/ofl/googlesansflex)，采用 SIL Open Font License 1.1，授权文本随仓库保存在 `assets/fonts/GoogleSansFlex-OFL.txt`。
- Google Sans Flex 负责 Latin 字母与数字，中文回退到平台无衬线字体；Material You 配色、字阶、形状与间距遵循 Material Design 3，并启用 `material_ui` 1.14 的 Expressive 按钮、2025 强调字阶与 Morphing `LoadingIndicator`。

## 应用图标

应用图标采用 01「薄荷指令 C」：深青渐变、奶油色 C 环与粉色光标。矢量源文件与母版位图位于 `assets/branding/`，概念过程稿与总览位于 `docs/icon_concepts/`。

- Windows：`windows/runner/resources/app_icon.ico` 包含 16 / 24 / 32 / 48 / 64 / 128 / 256 七个尺寸，并写入 `controller.exe` 资源。
- Android：`android/app/src/main/res/mipmap-*/ic_launcher.png` 已替换为 mdpi 到 xxxhdpi 五档 launcher 图标。
- iOS：`ios/Runner/Assets.xcassets/AppIcon.appiconset/` 全部 15 个尺寸已替换为不透明全出血图标，尺寸与 `Contents.json` 一致。
- macOS：`macos/Runner/Assets.xcassets/AppIcon.appiconset/` 的 16–1024 全部尺寸已替换，保留透明圆角。
- Web：`web/favicon.png`、`web/icons/Icon-192.png`、`Icon-512.png` 使用透明圆角版，`Icon-maskable-192.png`、`Icon-maskable-512.png` 使用不透明全出血版，manifest 与 `theme-color` 已同步为 `#0A6A57`。
- Linux：`linux/runner/resources/app_icon.png` 会随 bundle 安装到 `data/app_icon.png`，runner 启动时通过 GTK 设置窗口图标。

## 配置存储与安全说明

- Base URL、模型、思考等级与上下文长度：`shared_preferences`，各平台标准偏好存储；上下文长度以整数保存，并兼容迁移早期版本保存的枚举名称。
- 工作区、聊天会话、消息、工具调用记录与当前活动选择：`shared_preferences` 的 `llm_chat.workspace_state_v1` JSON 快照，启动时自动恢复；删除工作区或聊天只删除本地记录，不会删除磁盘文件。
- API Key：`flutter_secure_storage`，优先使用系统安全存储；若不可用则回退到偏好存储，此时为明文保存，建议仅在可信设备使用。
- 编辑时 450ms 防抖保存，设置页「保存配置」立即写入并反馈结果，发送时立即保存，应用切入后台与销毁时也会保存；启动时自动载入先前配置。
- 使用 `package:http`：在移动端与桌面端通过 `StreamedResponse` 逐块读取响应；Web 端受浏览器与 HTTP 实现限制，可能需要等完整响应返回后才显示内容。
- 为支持自定义 Base URL，Android 开启了 `usesCleartextTraffic`，iOS 配置了 `NSAllowsArbitraryLoads`；生产环境建议使用 HTTPS 并收紧这些配置。
- 发送失败且未收到内容时，界面会移除空的助手占位、回滚最后一条用户消息并把文本回填到输入框。
- 手动打开文件时只读取用户通过系统文件对话框选择的文件；工作区文件工具仅能访问用户添加的工作区根目录，拒绝绝对路径、盘符路径、`..` 与指向工作区外的符号链接，读取和写入单文件限制 1 MB，并拒绝二进制与无效 UTF-8 内容；单条用户消息最多附带 5 个文件附件。

## 测试与静态分析

```bash
flutter analyze
flutter test
```

- `test/sse_parser_test.dart`：端点拼接与校验、SSE 逐字符切分、CRLF、reasoning 别名、流内错误、尾行处理、非流式解析。
- `test/llm_client_test.dart`：真实本地 `HttpServer` 分块发送 SSE，验证请求头、模型、`stream` 与上下文；HTTP 401 原始错误；流内错误；非流式回退；不可解析响应；`tools` 请求体、`tool_calls` 分片参数拼接与 `tool` 消息序列化。
- `test/chat_controller_test.dart`：流式状态机、历史上下文、停止、出错回滚、配置即时保存与防抖保存、清空。
- `test/chat_controller_workspace_test.dart`：默认工作区、工作区/聊天创建切换删除与持久化、工具调用多轮循环、写入文件、工具错误回传、最大轮次保护与生成期间禁止切换。
- `test/context_window_test.dart`：CJK / ASCII token 估算、按预算裁剪历史、始终保留最新消息、裁剪后不以 assistant 开头、assistant tool_calls 与 tool 结果成组保留。
- `test/device_settings_store_test.dart`：思考等级与自定义上下文长度的保存 / 读取、旧枚举值迁移，以及无效或缺失值的默认回退。
- `test/file_service_test.dart`：UTF-8 / BOM、二进制与超限校验、附件提示词合成、对话 Markdown 导出与代码围栏转义。
- `test/files_screen_test.dart`：文件页打开、编辑、未保存标记、保存、另存为、关闭确认、新建文件、错误提示与移动端布局。
- `test/markdown_view_test.dart`：标题、行内样式、列表、任务清单、引用、表格、Alerts、脚注、代码块与复制按钮、无效图片回退与链接回调。
- `test/theme_test.dart`：Material 3 色彩角色、Google Sans Flex 与中文回退、Expressive 按钮、tonal surface 与深色主题。
- `test/widget_test.dart`：宽屏发送、回车发送、Markdown 回复渲染、错误气泡与输入回填、主页面思考等级选择与即时保存、独立设置页面、思考等级下拉选择、自定义上下文长度、显式保存、附件添加 / 移除 / 发送、文件页内容添加到对话、对话导出、移动端发送与停止、清空对话。
- `test/workspace_file_service_test.dart`：真实临时目录中的目录树、深度与条目上限、按行读取、完整读取、精确编辑 / 全量替换、文本搜索与 glob、二进制与超限拒绝、`..` 与绝对路径越界拒绝。
- `test/workspace_tools_test.dart`：五个文件工具的真实执行、中文错误结果、未知工具与非法 JSON 参数处理、工具展示辅助函数。
- `test/workspace_store_test.dart`：会话、消息、附件与工具记录 JSON 往返，设备端偏好存储读写与损坏数据回退。
- `test/workspace_ui_test.dart`：宽屏侧栏新建聊天、切换聊天、添加文件夹工作区、工具调用卡片、工作区文件面板打开文件并添加到对话，以及窄屏抽屉交互。

## 验证状态与已知限制

本机环境已实际验证：

- `flutter analyze`：0 个问题。
- `flutter test`：87 个测试全部通过。
- `flutter build web --release` 构建成功（包含工作区与工具调用改动），并已打包为 `Controller-2.0.0-rc1-web.zip`。
- `flutter build windows --release` 构建成功：产物位于 `build/windows/x64/runner/Release/controller.exe`，文件版本为 `2.0.0-rc1+1`，已做启动冒烟测试，窗口标题为 `Controller`，运行正常；包含工作区与文件工具改动的分发包已打包为 `dist/Controller-2.0.0-rc1-windows-x64.zip`。
- GitHub Actions `Release Build` 工作流运行成功：Android APK、Linux x64、macOS、iOS 四个构建任务全部通过，并将对应产物上传到 `v2.0.0-rc1` Release。
- GitHub Release `v2.0.0-rc1` 已包含 Windows x64、Web、Android APK、Linux x64、macOS 与 iOS 共六个平台资产。
- 注意：GitHub Release `v2.0.0-rc1` 的在线资产仍对应发布标签 `ff2491a`；工作区会话与文件工具改动尚未重新上传到该 Release，当前本地构建包已包含这些改动。
- 交互式编译脚本：`build.bat` 的无效输入重新询问、全部选 n 退出、确认取消、Web 构建与 Windows 桌面构建均通过；`build.sh` 通过 `bash -n` 语法检查，并在 Git Bash 中用假 flutter 验证了无效输入、选择目标、`flutter pub get`、`flutter build ... --release --no-pub`、全部跳过与取消流程。

本机 Windows 环境直接构建并验证了 Windows 与 Web；Android、Linux、macOS、iOS 由 GitHub Actions 的对应系统 Runner 构建成功并上传到 Release，本机未直接编译这四个平台。

已知限制：

- 仅支持 OpenAI 兼容的 `/chat/completions` 协议与标准 function calling 工具调用；模型或服务端必须支持 `tools` / `tool_calls`，未实现原生 Anthropic 协议与多模态工具。
- 当前工作区工具覆盖目录浏览、读取、写入、精确编辑与文本搜索，不会执行 shell 命令、运行测试或调用外部 MCP 工具；模型不能自动删除文件或目录。
- 工作区文件工具仅在桌面端与移动端等支持 `dart:io` 的平台可用，Web 端只能普通聊天，文件工具返回不支持提示。
- 工作区与会话快照保存在 `shared_preferences`，聊天记录很长时快照会随之增大；目前没有按会话分文件的存储或归档清理功能。
- 对话历史已在本地持久化，但删除应用数据或清除偏好设置会同时丢失工作区与聊天记录。
- Web 端流式体验取决于浏览器实现。
- 系统动态取色不可用时（如部分 Windows 10 或 Web 环境）会使用种子色生成的 Material You 配色；Google Sans Flex 不含中文字形，中文由系统无衬线字体回退显示。
- 上下文长度由客户端按近似 token 估算裁剪历史，不改变模型自身的最大上下文；`reasoning_effort` 仅对支持该字段的模型与服务端生效。
- Markdown 原始 HTML 以纯文本显示、不执行脚本；数学公式与滚动到脚注锚点未实现；远程图片需要设备可访问对应地址。
- 文件页与工作区工具只处理 UTF-8 文本与代码文件，单文件不超过 1 MB；附件以文本方式注入 user 消息，不是 OpenAI 多模态文件接口；Web 端保存会触发浏览器下载副本，无法原位覆盖已打开文件。
- Android 当前使用各密度 legacy launcher PNG，未额外拆分自适应图标前景 / 背景图层。
