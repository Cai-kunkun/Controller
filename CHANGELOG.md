# Changelog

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
