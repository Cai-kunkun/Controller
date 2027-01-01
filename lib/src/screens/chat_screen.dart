import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_config.dart';
import '../models/chat_models.dart';
import '../state/chat_controller.dart';
import '../theme.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/input_card.dart';
import 'settings_screen.dart';

/// 响应式聊天主界面。
///
/// 只承载聊天；连接与模型设置通过独立的设置页面打开。
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.controller});

  final ChatController controller;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  static const double _compactBreakpoint = 600;

  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  bool _autoScroll = true;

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
    if (text.isEmpty) {
      _inputFocus.requestFocus();
      return;
    }
    final Future<SendOutcome> future = _c.send(text);
    if (_c.busy) {
      _inputCtrl.clear();
      _autoScroll = true;
      _scheduleScroll();
    }
    final SendOutcome outcome = await future;
    if (!mounted) return;
    if (outcome == SendOutcome.failedNoOutput &&
        _inputCtrl.text.trim().isEmpty) {
      _inputCtrl.text = text;
      _inputCtrl.selection = TextSelection.collapsed(offset: text.length);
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
        final double horizontalPadding = compact
            ? AppSpacing.lg
            : AppSpacing.xl;
        return Scaffold(
          appBar: _buildAppBar(context, compact: compact),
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
          tooltip: '设置',
          onPressed: _openSettings,
          icon: const Icon(Icons.tune_rounded),
        ),
        if (compact)
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: IconButton(
              tooltip: '清空对话',
              onPressed: _c.busy ? null : _handleClear,
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: TextButton.icon(
              onPressed: _c.busy ? null : _handleClear,
              icon: const Icon(Icons.delete_sweep_outlined, size: 20),
              label: const Text('清空对话'),
            ),
          ),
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
