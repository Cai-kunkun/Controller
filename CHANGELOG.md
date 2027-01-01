# Changelog

## 未发布

- 新增按工作区分类的聊天侧栏 / 抽屉：支持新建聊天、切换聊天、重命名 / 删除聊天，以及添加、重命名、删除工作区。
- 工作区可绑定本地文件夹；聊天会话、消息与工具调用记录持久化到本地偏好存储，重启后恢复。
- 新增 OpenAI function calling 文件工具：`list_directory`、`read_file`、`write_file`、`edit_file`、`search_files`，支持多轮工具调用、结果回传、正文下方工具卡片与工作区路径越界防护。
- 工作区绑定文件夹后，文件按钮会列出工作区文件并直接打开编辑器；保留原有手动打开 / 新建 / 另存为与添加到对话流程。
- SSE 与非流式响应解析支持 `tool_calls`；上下文裁剪会把 assistant tool_calls 与对应 tool 结果成组保留。

## 2.0.0-rc1

- 主分支切换为 Flutter 版 Controller，支持 Android、iOS、Windows、macOS、Linux 与 Web。
- 原 Kotlin Android Agent 版本归档到 `archive/kotlin` 分支，保留完整提交历史。
- 引入 Material You 界面、动态取色、浅色 / 深色主题与 Google Sans Flex，并应用「薄荷指令 C」应用图标。
- 支持独立设置页面、显式保存配置、模型思考等级 `reasoning_effort`、自定义上下文长度与历史裁剪。
- 支持 Markdown 全功能渲染、语法高亮代码块、独立文件页、聊天附件与对话 Markdown 导出。
- 主页面输入区可直接切换思考等级并立即保存；移除 AppBar 副标题、状态徽标、输入区快捷键提示与设置页辅助说明文字。
- 所有平台构建产物统一使用 `2.0.0-rc1` 版本号；iOS 构建不签名，Android APK 使用开发签名，macOS / Linux 构建未签名。

## 1.0.0

- 初始版本（历史）：
  - Kotlin Android Agent 版本位于 `archive/kotlin` 分支。
  - Flutter Material You 聊天客户端首个提交位于 `flutter-material-you` 分支历史中。
