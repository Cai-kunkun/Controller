import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_config.dart';
import '../models/chat_models.dart';
import '../services/chat_exporter.dart';
import '../services/file_service.dart';
import '../state/chat_controller.dart';
import '../theme.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/input_card.dart';
import 'files_screen.dart';
import 'settings_screen.dart';

enum _ChatMenuAction { export, clear }

/// 响应式聊天主界面。
///
/// 只承载聊天；连接与模型设置通过独立的设置页面打开。
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.controller, this.fileService});

  final ChatController controller;
  final FileService? fileService;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  static const double _compactBreakpoint = 600;

  late final FileService _fileService =
      widget.fileService ?? const DeviceFileService();
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  final List<ChatAttachment> _attachments = <ChatAttachment>[];
  bool _autoScroll = true;
  bool _attaching = false;

  ChatController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c.removeListener(_onControllerChanged);
    unawaited(_c.saveNow());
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
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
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
      case _ChatMenuAction.export:
        unawaited(_handleExport());
      case _ChatMenuAction.clear:
        _handleClear();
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
        final bool compactActions = constraints.maxWidth < 720;
        final double horizontalPadding = compact
            ? AppSpacing.lg
            : AppSpacing.xl;
        return Scaffold(
          appBar: _buildAppBar(
            context,
            compact: compact,
            compactActions: compactActions,
          ),
          body: SafeArea(
            top: false,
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
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context, {
    required bool compact,
    required bool compactActions,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    return AppBar(
      toolbarHeight: compact ? 64 : 72,
      titleSpacing: compact ? AppSpacing.lg : AppSpacing.xl,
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
                  appDisplayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (texts.titleLargeEmphasized ?? texts.titleLarge)
                      ?.copyWith(color: scheme.onSurface),
                ),
                const SizedBox(height: 1),
                Text(
                  'OpenAI 兼容接口 · 流式对话',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: texts.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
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
          statusText: _c.statusText,
          statusKind: _c.statusKind,
          onSendToggle: () => unawaited(_handleSendToggle()),
          attachments: _attachments,
          onAttach: () => unawaited(_handleAttachFiles()),
          onRemoveAttachment: _removeAttachment,
          attaching: _attaching,
        ),
      ],
    );
  }

  Widget _buildChatArea(bool compact) {
    final List<ChatMessage> msgs = _c.messages;
    if (msgs.isEmpty) return _EmptyState(compact: compact);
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
  const _EmptyState({required this.compact});

  final bool compact;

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
                        compact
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
                    const Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _FeatureTag(icon: Icons.bolt_rounded, label: '流式响应'),
                        _FeatureTag(icon: Icons.forum_outlined, label: '多轮上下文'),
                        _FeatureTag(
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
