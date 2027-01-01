import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../state/chat_controller.dart';
import '../theme.dart';

const Key messageInputKey = ValueKey<String>('message-input');

/// 底部输入区：Material 3 tonal composer，内嵌无边框输入框与 Expressive 发送按钮。
class InputCard extends StatelessWidget {
  const InputCard({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onKeyEvent,
    required this.busy,
    required this.compact,
    required this.statusText,
    required this.statusKind,
    required this.onSendToggle,
    required this.attachments,
    required this.onAttach,
    required this.onRemoveAttachment,
    required this.attaching,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKeyEvent;
  final bool busy;
  final bool compact;
  final String statusText;
  final ChatStatusKind statusKind;
  final VoidCallback onSendToggle;
  final List<ChatAttachment> attachments;
  final VoidCallback onAttach;
  final ValueChanged<int> onRemoveAttachment;
  final bool attaching;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;

    final Widget field = Focus(
      onKeyEvent: onKeyEvent,
      child: TextField(
        key: messageInputKey,
        controller: controller,
        focusNode: focusNode,
        minLines: 1,
        maxLines: compact ? 4 : 5,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        style: texts.bodyLarge?.copyWith(height: 1.45),
        decoration: InputDecoration(
          hintText: attachments.isEmpty ? '输入消息…' : '添加说明，或直接发送附件…',
          filled: false,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: compact ? AppSpacing.sm : AppSpacing.md,
            vertical: 12,
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          hintStyle: texts.bodyLarge?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.45,
          ),
        ),
      ),
    );

    final Widget sendButton = busy
        ? FilledButton.tonalIcon(
            onPressed: onSendToggle,
            style: FilledButton.styleFrom(
              backgroundColor: scheme.errorContainer,
              foregroundColor: scheme.onErrorContainer,
            ),
            icon: const Icon(Icons.stop_rounded, size: 20),
            label: const Text('停止'),
          )
        : FilledButton.icon(
            onPressed: onSendToggle,
            icon: const Icon(Icons.arrow_upward_rounded, size: 20),
            label: const Text('发送'),
          );

    return Material(
      color: scheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.extraLargeAll),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? AppSpacing.sm : AppSpacing.md,
          AppSpacing.sm,
          compact ? AppSpacing.sm : AppSpacing.md,
          6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (attachments.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? AppSpacing.xs : AppSpacing.sm,
                  2,
                  compact ? AppSpacing.xs : AppSpacing.sm,
                  6,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (int i = 0; i < attachments.length; i++)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: compact ? 220 : 280,
                          ),
                          child: InputChip(
                            key: ValueKey<String>(
                              'attachment-chip-${attachments[i].name}-$i',
                            ),
                            avatar: const Icon(
                              Icons.description_outlined,
                              size: 16,
                            ),
                            label: Text(
                              attachments[i].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onDeleted: busy
                                ? null
                                : () => onRemoveAttachment(i),
                            deleteIcon: const Icon(
                              Icons.close_rounded,
                              size: 18,
                            ),
                            deleteButtonTooltipMessage: '移除附件',
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: field),
                SizedBox(width: compact ? 2 : AppSpacing.sm),
                IconButton(
                  tooltip: '添加文件',
                  onPressed: busy || attaching ? null : onAttach,
                  icon: attaching
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.attach_file_rounded),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: sendButton,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10),
              child: Row(
                children: [
                  StatusBadge(statusKind: statusKind, text: statusText),
                  const Spacer(),
                  if (!compact)
                    Text(
                      'Enter 发送 · Shift+Enter 换行',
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
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.statusKind, required this.text});

  final ChatStatusKind statusKind;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color color = switch (statusKind) {
      ChatStatusKind.idle => scheme.primary,
      ChatStatusKind.busy => scheme.tertiary,
      ChatStatusKind.stopped => scheme.secondary,
      ChatStatusKind.error => scheme.error,
    };

    return Semantics(
      liveRegion: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
