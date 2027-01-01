import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/settings.dart';
import '../models/workspace_models.dart';
import '../services/chat_exporter.dart';
import '../services/file_service.dart';
import '../services/workspace_file_service.dart';
import '../state/chat_controller.dart';
import '../theme.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/input_card.dart';
import '../widgets/workspace_sidebar.dart';
import 'files_screen.dart';
import 'settings_screen.dart';

enum _ChatMenuAction { files, export, clear }

/// 响应式聊天主界面。
///
/// 只承载聊天；连接与模型设置通过独立的设置页面打开。
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.controller,
    this.fileService,
    this.workspaceFileService,
  });

  final ChatController controller;
  final FileService? fileService;
  final WorkspaceFileService? workspaceFileService;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  static const double _compactBreakpoint = 600;
  static const double _sidebarBreakpoint = 960;

  late final FileService _fileService =
      widget.fileService ?? const DeviceFileService();
  late final WorkspaceFileService _workspaceFileService =
      widget.workspaceFileService ?? createWorkspaceFileService();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  final List<ChatAttachment> _attachments = <ChatAttachment>[];
  bool _autoScroll = true;
  bool _attaching = false;
  String _lastActiveChatId = '';

  ChatController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c.addListener(_onControllerChanged);
    _lastActiveChatId = _c.activeChatId;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c.removeListener(_onControllerChanged);
    unawaited(_c.saveNow());
    unawaited(_c.saveWorkspacesNow());
    _inputCtrl.dispose();
    _inputFocus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_c.saveNow());
      unawaited(_c.saveWorkspacesNow());
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (_c.activeChatId != _lastActiveChatId) {
      _lastActiveChatId = _c.activeChatId;
      _attachments.clear();
      _inputCtrl.clear();
      _autoScroll = true;
    }
    final msgs = _c.messages;
    if (msgs.isNotEmpty && msgs.last.kind == ChatKind.user) {
      _autoScroll = true;
    }
    setState(() {});
    _scheduleScroll();
  }

  void _scheduleScroll() {
    if (!_autoScroll) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final ScrollPosition pos = _scrollCtrl.position;
      if (pos.hasContentDimensions && pos.maxScrollExtent > 0) {
        final double max = pos.maxScrollExtent;
        if ((pos.pixels - max).abs() > 1) {
          _scrollCtrl.jumpTo(max);
        }
      }
    });
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification ||
        notification is ScrollEndNotification) {
      final metrics = notification.metrics;
      if (metrics.hasPixels && metrics.hasContentDimensions) {
        _autoScroll = metrics.extentAfter <= 48;
      }
    }
    return false;
  }

  KeyEventResult _onInputKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    if (_inputCtrl.value.composing.isValid) return KeyEventResult.ignored;
    if (_c.busy) return KeyEventResult.handled;
    unawaited(_handleSendToggle());
    return KeyEventResult.handled;
  }

  Future<void> _handleSendToggle() async {
    if (_c.busy) {
      _c.stop();
      return;
    }
    final String text = _inputCtrl.text.trim();
    if (text.isEmpty && _attachments.isEmpty) {
      _inputFocus.requestFocus();
      return;
    }
    final List<ChatAttachment> sentAttachments = List<ChatAttachment>.of(
      _attachments,
    );
    final Future<SendOutcome> future = _c.send(
      text,
      attachments: sentAttachments,
    );
    if (_c.busy) {
      _inputCtrl.clear();
      setState(_attachments.clear);
      _autoScroll = true;
      _scheduleScroll();
    }
    final SendOutcome outcome = await future;
    if (!mounted) return;
    if (outcome == SendOutcome.failedNoOutput) {
      if (_inputCtrl.text.trim().isEmpty) {
        _inputCtrl.text = text;
        _inputCtrl.selection = TextSelection.collapsed(offset: text.length);
      }
      if (_attachments.isEmpty && sentAttachments.isNotEmpty) {
        setState(() => _attachments.addAll(sentAttachments));
      }
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  void _addAttachments(List<ChatAttachment> incoming) {
    if (incoming.isEmpty) return;
    const int maxAttachments = 5;
    int added = 0;
    int skipped = 0;
    bool duplicate = false;
    setState(() {
      for (final ChatAttachment attachment in incoming) {
        final bool exists = _attachments.any(
          (ChatAttachment item) =>
              item.name == attachment.name &&
              item.content == attachment.content,
        );
        if (exists) {
          duplicate = true;
          continue;
        }
        if (_attachments.length >= maxAttachments) {
          skipped++;
          continue;
        }
        _attachments.add(attachment);
        added++;
      }
    });
    if (skipped > 0) {
      _showSnack('最多添加 $maxAttachments 个附件，已忽略 $skipped 个文件');
    } else if (added > 0) {
      _showSnack('已添加 $added 个附件');
    } else if (duplicate) {
      _showSnack('文件已在附件列表中');
    }
  }

  Future<void> _handleAttachFiles() async {
    if (_attaching || _c.busy) return;
    setState(() => _attaching = true);
    try {
      final OpenTextFilesResult result = await _fileService.pickTextFiles();
      if (!mounted) return;
      _addAttachments(
        result.files
            .map((TextFileData file) => file.toChatAttachment())
            .toList(),
      );
      if (result.errors.isNotEmpty) {
        _showSnack(result.errors.take(3).join('\n'));
      }
    } on FileOperationException catch (e) {
      if (mounted) _showSnack(e.message);
    } catch (e) {
      if (mounted) _showSnack('选择文件失败：$e');
    } finally {
      if (mounted) setState(() => _attaching = false);
    }
  }

  void _removeAttachment(int index) {
    if (index < 0 || index >= _attachments.length || _c.busy) return;
    setState(() => _attachments.removeAt(index));
  }

  Future<void> _openFiles() async {
    FocusScope.of(context).unfocus();
    if (_c.canUseWorkspaceTools) {
      final String root = _c.activeWorkspaceRoot!.trim();
      final String? relative = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (BuildContext sheetContext) => _WorkspaceFilePickerSheet(
          rootPath: root,
          workspaceName: _c.activeWorkspace.name,
          service: _workspaceFileService,
        ),
      );
      if (!mounted || relative == null) return;
      TextFileData data;
      try {
        final String content = await _workspaceFileService.readWholeText(
          root,
          relative,
        );
        final String normalizedRoot = root.replaceAll('\\', '/');
        final String fullPath = normalizedRoot.endsWith('/')
            ? '$normalizedRoot$relative'
            : '$normalizedRoot/$relative';
        final List<String> parts = relative.split('/');
        data = TextFileData(
          name: parts.isEmpty ? relative : parts.last,
          path: fullPath,
          content: content,
          byteLength: utf8.encode(content).length,
        );
      } on WorkspaceFileException catch (e) {
        if (mounted) _showSnack(e.message);
        return;
      } catch (e) {
        if (mounted) _showSnack('读取工作区文件失败：$e');
        return;
      }
      if (!mounted) return;
      final ChatAttachment? attachment = await Navigator.of(context)
          .push<ChatAttachment>(
            MaterialPageRoute<ChatAttachment>(
              builder: (BuildContext context) =>
                  FilesScreen(fileService: _fileService, initialDocument: data),
            ),
          );
      if (!mounted || attachment == null) return;
      _addAttachments(<ChatAttachment>[attachment]);
      return;
    }
    final ChatAttachment? attachment = await Navigator.of(context)
        .push<ChatAttachment>(
          MaterialPageRoute<ChatAttachment>(
            builder: (BuildContext context) =>
                FilesScreen(fileService: _fileService),
          ),
        );
    if (!mounted || attachment == null) return;
    _addAttachments(<ChatAttachment>[attachment]);
  }

  Future<void> _handleExport() async {
    if (_c.messages.isEmpty) {
      _showSnack('暂无可导出的对话');
      return;
    }
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final String suggestedName =
        'controller-chat-${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}.md';
    try {
      final SavedTextFile? saved = await _fileService.saveText(
        suggestedName: suggestedName,
        content: buildConversationMarkdown(_c.messages, exportedAt: now),
        saveAs: true,
      );
      if (!mounted || saved == null) return;
      _showSnack('对话已导出：${saved.name}');
    } on FileOperationException catch (e) {
      if (mounted) _showSnack(e.message);
    } catch (e) {
      if (mounted) _showSnack('导出失败：$e');
    }
  }

  void _handleMenuAction(_ChatMenuAction action) {
    switch (action) {
      case _ChatMenuAction.files:
        unawaited(_openFiles());
      case _ChatMenuAction.export:
        unawaited(_handleExport());
      case _ChatMenuAction.clear:
        _handleClear();
    }
  }

  void _closeDrawer() {
    final ScaffoldState? state = _scaffoldKey.currentState;
    if (state != null && state.isDrawerOpen) {
      state.closeDrawer();
    }
  }

  void _resetChatUi() {
    if (!mounted) return;
    setState(() {
      _attachments.clear();
      _inputCtrl.clear();
      _autoScroll = true;
    });
    _inputFocus.unfocus();
    _scheduleScroll();
  }

  Future<String?> _showNameDialog({
    required String title,
    required String initialName,
    required String confirmLabel,
  }) async {
    return showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => _NameDialog(
        title: title,
        initialName: initialName,
        confirmLabel: confirmLabel,
      ),
    );
  }

  void _handleNewChat([String? workspaceId]) {
    if (_c.busy) {
      _showSnack('正在生成回复，请先停止');
      return;
    }
    final ChatSession? session = _c.newChat(workspaceId: workspaceId);
    if (session == null) return;
    _resetChatUi();
    _closeDrawer();
  }

  void _handleSelectChat(String workspaceId, String chatId) {
    if (_c.busy) {
      _showSnack('正在生成回复，请先停止');
      return;
    }
    if (_c.activeWorkspaceId == workspaceId && _c.activeChatId == chatId) {
      _closeDrawer();
      return;
    }
    if (!_c.selectChat(workspaceId, chatId)) return;
    _resetChatUi();
    _closeDrawer();
  }

  void _handleSelectWorkspace(String workspaceId) {
    if (_c.busy) {
      _showSnack('正在生成回复，请先停止');
      return;
    }
    if (!_c.selectWorkspace(workspaceId)) return;
    _resetChatUi();
    _closeDrawer();
  }

  String _folderName(String path) {
    final List<String> parts = path
        .replaceAll('\\', '/')
        .split('/')
        .where((String part) => part.trim().isNotEmpty)
        .toList();
    return parts.isEmpty ? '新工作区' : parts.last;
  }

  Future<void> _handleAddWorkspace() async {
    if (_c.busy) {
      _showSnack('正在生成回复，请先停止');
      return;
    }
    String? path;
    try {
      path = await _fileService.pickDirectory();
    } on FileOperationException catch (e) {
      if (mounted) _showSnack(e.message);
      return;
    } catch (e) {
      if (mounted) _showSnack('选择文件夹失败：$e');
      return;
    }
    if (!mounted || path == null || path.trim().isEmpty) return;
    final String? name = await _showNameDialog(
      title: '添加工作区',
      initialName: _folderName(path),
      confirmLabel: '添加',
    );
    if (!mounted || name == null) return;
    final Workspace? workspace = _c.addWorkspace(name: name, rootPath: path);
    if (workspace == null) {
      _showSnack('该文件夹已经添加到工作区');
      return;
    }
    _resetChatUi();
    _closeDrawer();
  }

  Future<void> _handleRenameWorkspace(Workspace workspace) async {
    final String? name = await _showNameDialog(
      title: '重命名工作区',
      initialName: workspace.name,
      confirmLabel: '保存',
    );
    if (!mounted || name == null) return;
    _c.renameWorkspace(workspace.id, name);
  }

  Future<void> _handleDeleteWorkspace(Workspace workspace) async {
    if (_c.busy) {
      _showSnack('正在生成回复，请先停止');
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('删除工作区？'),
          content: Text(
            '将删除“${workspace.name}”及其 ${workspace.chats.length} 个聊天记录，磁盘上的文件不会被删除。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (!mounted || confirmed != true) return;
    final bool activeRemoved = workspace.id == _c.activeWorkspaceId;
    if (!_c.removeWorkspace(workspace.id)) return;
    if (activeRemoved) _resetChatUi();
  }

  Future<void> _handleRenameChat(Workspace workspace, ChatSession chat) async {
    final String? name = await _showNameDialog(
      title: '重命名聊天',
      initialName: chat.title,
      confirmLabel: '保存',
    );
    if (!mounted || name == null) return;
    _c.renameChat(workspace.id, chat.id, name);
  }

  Future<void> _handleDeleteChat(Workspace workspace, ChatSession chat) async {
    if (_c.busy) {
      _showSnack('正在生成回复，请先停止');
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('删除聊天？'),
          content: Text('将删除“${chat.title}”及其消息记录。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (!mounted || confirmed != true) return;
    final bool wasActive =
        _c.activeWorkspaceId == workspace.id && _c.activeChatId == chat.id;
    if (!_c.deleteChat(workspace.id, chat.id)) return;
    if (wasActive) {
      _resetChatUi();
      _closeDrawer();
    }
  }

  void _handleClear() {
    if (_c.busy) return;
    _c.clear();
    _autoScroll = true;
  }

  Future<void> _openSettings() async {
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => SettingsScreen(controller: _c),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool compact = constraints.maxWidth < _compactBreakpoint;
        final bool compactActions = constraints.maxWidth < 900;
        final bool showSidebar = constraints.maxWidth >= _sidebarBreakpoint;
        final double horizontalPadding = compact
            ? AppSpacing.lg
            : AppSpacing.xl;
        final ColorScheme scheme = Theme.of(context).colorScheme;
        final Widget sidebar = WorkspaceSidebar(
          controller: _c,
          onAddWorkspace: () => unawaited(_handleAddWorkspace()),
          onNewChat: _handleNewChat,
          onSelectWorkspace: _handleSelectWorkspace,
          onSelectChat: _handleSelectChat,
          onRenameWorkspace: (Workspace w) =>
              unawaited(_handleRenameWorkspace(w)),
          onDeleteWorkspace: (Workspace w) =>
              unawaited(_handleDeleteWorkspace(w)),
          onRenameChat: (Workspace w, ChatSession c) =>
              unawaited(_handleRenameChat(w, c)),
          onDeleteChat: (Workspace w, ChatSession c) =>
              unawaited(_handleDeleteChat(w, c)),
        );
        return Scaffold(
          key: _scaffoldKey,
          drawer: showSidebar
              ? null
              : Drawer(width: 300, child: SafeArea(child: sidebar)),
          appBar: _buildAppBar(
            context,
            compact: compact,
            compactActions: compactActions,
            showSidebar: showSidebar,
          ),
          body: SafeArea(
            top: false,
            child: Row(
              children: [
                if (showSidebar) ...[
                  SizedBox(width: 288, child: sidebar),
                  VerticalDivider(width: 1, color: scheme.outlineVariant),
                ],
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 980),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          compact ? AppSpacing.xs : AppSpacing.sm,
                          horizontalPadding,
                          compact ? AppSpacing.lg : AppSpacing.xl,
                        ),
                        child: _buildChatPane(compact: compact),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context, {
    required bool compact,
    required bool compactActions,
    required bool showSidebar,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final ChatSession chat = _c.activeChat;
    final Workspace workspace = _c.activeWorkspace;
    return AppBar(
      toolbarHeight: 64,
      automaticallyImplyLeading: false,
      leading: showSidebar
          ? null
          : IconButton(
              tooltip: '工作区与聊天',
              onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              icon: const Icon(Icons.menu_rounded),
            ),
      titleSpacing: showSidebar ? AppSpacing.xl : 0,
      title: Row(
        children: [
          Container(
            width: compact ? 36 : 40,
            height: compact ? 36 : 40,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: AppRadii.mediumAll,
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              size: compact ? 19 : 21,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  chat.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (texts.titleMediumEmphasized ?? texts.titleMedium)
                      ?.copyWith(color: scheme.onSurface),
                ),
                Text(
                  workspace.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: texts.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        if (!showSidebar)
          IconButton(
            key: appBarNewChatButtonKey,
            tooltip: '新建聊天',
            onPressed: _c.busy ? null : () => _handleNewChat(),
            icon: const Icon(Icons.add_comment_outlined),
          ),
        if (!compact)
          IconButton(
            tooltip: '文件',
            onPressed: () => unawaited(_openFiles()),
            icon: const Icon(Icons.folder_open_rounded),
          ),
        IconButton(
          tooltip: '设置',
          onPressed: _openSettings,
          icon: const Icon(Icons.tune_rounded),
        ),
        if (compactActions)
          PopupMenuButton<_ChatMenuAction>(
            tooltip: '更多',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: _handleMenuAction,
            itemBuilder: (BuildContext context) {
              final ColorScheme scheme = Theme.of(context).colorScheme;
              return <PopupMenuEntry<_ChatMenuAction>>[
                if (compact)
                  PopupMenuItem<_ChatMenuAction>(
                    value: _ChatMenuAction.files,
                    child: Row(
                      children: [
                        Icon(
                          Icons.folder_open_rounded,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        const Text('文件'),
                      ],
                    ),
                  ),
                PopupMenuItem<_ChatMenuAction>(
                  value: _ChatMenuAction.export,
                  child: Row(
                    children: [
                      Icon(
                        Icons.download_rounded,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 12),
                      const Text('导出对话'),
                    ],
                  ),
                ),
                PopupMenuItem<_ChatMenuAction>(
                  value: _ChatMenuAction.clear,
                  enabled: !_c.busy,
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete_sweep_outlined,
                        size: 20,
                        color: _c.busy
                            ? scheme.onSurface.withValues(alpha: 0.38)
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 12),
                      const Text('清空对话'),
                    ],
                  ),
                ),
              ];
            },
          )
        else ...[
          TextButton.icon(
            onPressed: () => unawaited(_handleExport()),
            icon: const Icon(Icons.download_rounded, size: 20),
            label: const Text('导出对话'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: TextButton.icon(
              onPressed: _c.busy ? null : _handleClear,
              icon: const Icon(Icons.delete_sweep_outlined, size: 20),
              label: const Text('清空对话'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildChatPane({required bool compact}) {
    return Column(
      children: [
        Expanded(child: _buildChatArea(compact)),
        SizedBox(height: compact ? AppSpacing.md : AppSpacing.lg),
        InputCard(
          controller: _inputCtrl,
          focusNode: _inputFocus,
          onKeyEvent: _onInputKey,
          busy: _c.busy,
          compact: compact,
          onSendToggle: () => unawaited(_handleSendToggle()),
          attachments: _attachments,
          onAttach: () => unawaited(_handleAttachFiles()),
          onRemoveAttachment: _removeAttachment,
          attaching: _attaching,
          reasoningEffort: _c.settings.reasoningEffort,
          onReasoningEffortChanged: (ReasoningEffort effort) {
            _c.updateSettings(reasoningEffort: effort);
            setState(() {});
            unawaited(_c.saveNow());
          },
        ),
      ],
    );
  }

  Widget _buildChatArea(bool compact) {
    final List<ChatMessage> msgs = _c.messages;
    if (msgs.isEmpty) {
      return _EmptyState(
        compact: compact,
        hasWorkspaceRoot: _c.canUseWorkspaceTools,
      );
    }
    return SelectionArea(
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: ListView.builder(
          controller: _scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            compact ? 2 : 4,
            AppSpacing.sm,
            compact ? 2 : 4,
            AppSpacing.md,
          ),
          itemCount: msgs.length,
          itemBuilder: (BuildContext context, int index) {
            final ChatMessage m = msgs[index];
            return ChatItemView(
              key: ValueKey<int>(m.id),
              message: m,
              compact: compact,
            );
          },
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.compact, required this.hasWorkspaceRoot});

  final bool compact;
  final bool hasWorkspaceRoot;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xl,
                  vertical: AppSpacing.xl,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: compact ? 96 : 112,
                          height: compact ? 96 : 112,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.chat_bubble_rounded,
                            color: scheme.onPrimaryContainer,
                            size: compact ? 38 : 44,
                          ),
                        ),
                        Positioned(
                          right: -6,
                          top: 4,
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: scheme.tertiaryContainer,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        Positioned(
                          left: -8,
                          bottom: 10,
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: compact ? 20 : AppSpacing.xl),
                    Text(
                      '开始新的对话吧',
                      textAlign: TextAlign.center,
                      style:
                          (texts.headlineSmallEmphasized ?? texts.headlineSmall)
                              ?.copyWith(color: scheme.onSurface),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: Text(
                        hasWorkspaceRoot
                            ? compact
                                  ? '描述任务，点按发送按钮让助手操作工作区文件'
                                  : '描述任务，按 Enter 发送，助手会读取并修改当前工作区文件'
                            : compact
                            ? '在下方输入问题，点按发送按钮开始对话'
                            : '在下方输入问题，按 Enter 发送，Shift+Enter 换行',
                        textAlign: TextAlign.center,
                        style: texts.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.55,
                        ),
                      ),
                    ),
                    SizedBox(height: compact ? 20 : AppSpacing.xl),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: <Widget>[
                        if (hasWorkspaceRoot)
                          const _FeatureTag(
                            icon: Icons.folder_open_rounded,
                            label: '文件工具',
                          )
                        else
                          const _FeatureTag(
                            icon: Icons.bolt_rounded,
                            label: '流式响应',
                          ),
                        const _FeatureTag(
                          icon: Icons.forum_outlined,
                          label: '多轮上下文',
                        ),
                        const _FeatureTag(
                          icon: Icons.code_rounded,
                          label: 'Markdown',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FeatureTag extends StatelessWidget {
  const _FeatureTag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initialName,
    required this.confirmLabel,
  });

  final String title;
  final String initialName;
  final String confirmLabel;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: '名称'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

class _WorkspaceFilePickerSheet extends StatefulWidget {
  const _WorkspaceFilePickerSheet({
    required this.rootPath,
    required this.workspaceName,
    required this.service,
  });

  final String rootPath;
  final String workspaceName;
  final WorkspaceFileService service;

  @override
  State<_WorkspaceFilePickerSheet> createState() =>
      _WorkspaceFilePickerSheetState();
}

class _WorkspaceFilePickerSheetState extends State<_WorkspaceFilePickerSheet> {
  late final Future<WorkspaceListResult> _future = widget.service.listTree(
    widget.rootPath,
    maxDepth: 4,
    maxEntries: 500,
  );

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final double height = MediaQuery.sizeOf(context).height * 0.62;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 16, 12),
              child: Row(
                children: [
                  Icon(
                    Icons.folder_open_rounded,
                    size: 22,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '工作区文件',
                          style:
                              (texts.titleMediumEmphasized ?? texts.titleMedium)
                                  ?.copyWith(color: scheme.onSurface),
                        ),
                        Text(
                          widget.workspaceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: texts.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Expanded(
              child: FutureBuilder<WorkspaceListResult>(
                future: _future,
                builder:
                    (
                      BuildContext context,
                      AsyncSnapshot<WorkspaceListResult> snapshot,
                    ) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.xl),
                            child: Text(
                              '无法读取工作区文件：${snapshot.error}',
                              textAlign: TextAlign.center,
                              style: texts.bodyMedium?.copyWith(
                                color: scheme.error,
                              ),
                            ),
                          ),
                        );
                      }
                      final List<WorkspaceEntry> files =
                          (snapshot.data?.entries ?? const <WorkspaceEntry>[])
                              .where((WorkspaceEntry e) => !e.isDirectory)
                              .toList()
                            ..sort(
                              (WorkspaceEntry a, WorkspaceEntry b) => a.path
                                  .toLowerCase()
                                  .compareTo(b.path.toLowerCase()),
                            );
                      if (files.isEmpty) {
                        return Center(
                          child: Text(
                            '工作区内没有可编辑的文本文件',
                            style: texts.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: files.length,
                        separatorBuilder: (BuildContext context, int index) =>
                            Divider(
                              height: 1,
                              indent: 56,
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.5,
                              ),
                            ),
                        itemBuilder: (BuildContext context, int index) {
                          final WorkspaceEntry entry = files[index];
                          return ListTile(
                            key: ValueKey<String>(
                              'workspace-file-${entry.path}',
                            ),
                            dense: true,
                            leading: Icon(
                              Icons.description_outlined,
                              size: 20,
                              color: scheme.onSurfaceVariant,
                            ),
                            title: Text(
                              entry.path,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: texts.bodyMedium?.copyWith(
                                color: scheme.onSurface,
                              ),
                            ),
                            subtitle: Text(
                              _formatSize(entry.size),
                              style: texts.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              color: scheme.onSurfaceVariant,
                            ),
                            onTap: () => Navigator.of(context).pop(entry.path),
                          );
                        },
                      );
                    },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
