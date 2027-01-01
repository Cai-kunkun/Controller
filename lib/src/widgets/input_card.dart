import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/settings.dart';
import '../theme.dart';

const Key messageInputKey = ValueKey<String>('message-input');
const Key reasoningSelectorKey = ValueKey<String>('reasoning-selector');

/// 底部输入区：tonal composer、附件 chips、主页面思考等级选择与发送按钮。
class InputCard extends StatelessWidget {
  const InputCard({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onKeyEvent,
    required this.busy,
    required this.compact,
    required this.onSendToggle,
    required this.attachments,
    required this.onAttach,
    required this.onRemoveAttachment,
    required this.attaching,
    required this.reasoningEffort,
    required this.onReasoningEffortChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKeyEvent;
  final bool busy;
  final bool compact;
  final VoidCallback onSendToggle;
  final List<ChatAttachment> attachments;
  final VoidCallback onAttach;
  final ValueChanged<int> onRemoveAttachment;
  final bool attaching;
  final ReasoningEffort reasoningEffort;
  final ValueChanged<ReasoningEffort> onReasoningEffortChanged;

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
          8,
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
            const SizedBox(height: 6),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 8),
              child: Row(
                children: [
                  _ReasoningSelector(
                    value: reasoningEffort,
                    enabled: !busy,
                    onChanged: onReasoningEffortChanged,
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

class _ReasoningSelector extends StatelessWidget {
  const _ReasoningSelector({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final ReasoningEffort value;
  final bool enabled;
  final ValueChanged<ReasoningEffort> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return PopupMenuButton<ReasoningEffort>(
      key: reasoningSelectorKey,
      enabled: enabled,
      tooltip: '调整思考等级',
      position: PopupMenuPosition.over,
      color: scheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.mediumAll),
      borderRadius: AppRadii.fullAll,
      onSelected: onChanged,
      itemBuilder: (BuildContext context) {
        return [
          for (final ReasoningEffort effort in ReasoningEffort.values)
            PopupMenuItem<ReasoningEffort>(
              value: effort,
              child: Row(
                children: [
                  Icon(
                    effort == value
                        ? Icons.check_rounded
                        : Icons.psychology_alt_outlined,
                    size: 18,
                    color: effort == value
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    effort.label,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: effort == value
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
        ];
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: AppRadii.fullAll,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.psychology_alt_outlined,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              '思考 · ${value.label}',
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.expand_more_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
