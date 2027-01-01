import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../services/workspace_tools.dart';
import '../theme.dart';
import 'markdown_view.dart';

/// 聊天区单条消息：用户、助手、错误三种气泡与系统提示。
class ChatItemView extends StatelessWidget {
  const ChatItemView({super.key, required this.message, required this.compact});

  final ChatMessage message;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    switch (message.kind) {
      case ChatKind.user:
        return _UserBubble(message: message, compact: compact);
      case ChatKind.assistant:
        return _AssistantBubble(message: message, compact: compact);
      case ChatKind.error:
        return _ErrorBubble(message: message, compact: compact);
      case ChatKind.notice:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Center(
            child: Material(
              color: scheme.surfaceContainerHigh,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Text(
                  message.content,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        );
    }
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.message, required this.compact});

  final ChatMessage message;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxWidth = (constraints.maxWidth * (compact ? 0.88 : 0.74))
            .clamp(120.0, 560.0);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Material(
                color: scheme.primaryContainer,
                shape: const RoundedRectangleBorder(
                  borderRadius: AppRadii.outgoingBubble,
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 16 : 18,
                    vertical: compact ? 12 : 13,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (message.content.trim().isNotEmpty)
                        Text(
                          message.content,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onPrimaryContainer,
                            height: 1.55,
                          ),
                        ),
                      if (message.content.trim().isNotEmpty &&
                          message.attachments.isNotEmpty)
                        const SizedBox(height: AppSpacing.sm),
                      for (int i = 0; i < message.attachments.length; i++)
                        Padding(
                          padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
                          child: Material(
                            color: scheme.onPrimaryContainer.withValues(
                              alpha: 0.08,
                            ),
                            borderRadius: AppRadii.mediumAll,
                            clipBehavior: Clip.antiAlias,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.description_outlined,
                                    size: 16,
                                    color: scheme.onPrimaryContainer,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      message.attachments[i].name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: scheme.onPrimaryContainer,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _formatAttachmentSize(
                                      message.attachments[i].byteLength,
                                    ),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onPrimaryContainer
                                          .withValues(alpha: 0.75),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

String _formatAttachmentSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _AssistantBubble extends StatelessWidget {
  const _AssistantBubble({required this.message, required this.compact});

  final ChatMessage message;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final bool hasReason = message.reasoning.isNotEmpty;
    final bool hasContent = message.content.isNotEmpty;
    final bool hasTools = message.toolCalls.isNotEmpty;
    final bool showPlaceholder = message.streaming && !hasContent && !hasTools;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxWidth = (constraints.maxWidth * (compact ? 0.96 : 0.84))
            .clamp(180.0, 680.0);
        return Padding(
          padding: EdgeInsets.only(top: 4, bottom: compact ? 6 : 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: AppSpacing.sm),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        size: 15,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      '助手',
                      style: (texts.labelLargeEmphasized ?? texts.labelLarge)
                          ?.copyWith(color: scheme.primary),
                    ),
                    if (message.streaming)
                      const Padding(
                        padding: EdgeInsets.only(left: AppSpacing.sm),
                        child: LoadingIndicator(
                          constraints: BoxConstraints.tightFor(
                            width: 20,
                            height: 20,
                          ),
                          semanticsLabel: '正在生成回复',
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: maxWidth,
                child: Material(
                  color: scheme.surfaceContainerLow,
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppRadii.incomingBubble,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      compact ? 16 : 18,
                      compact ? 14 : 16,
                      compact ? 16 : 18,
                      compact ? 16 : 18,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasReason)
                          Material(
                            color: scheme.surfaceContainerHighest,
                            shape: const RoundedRectangleBorder(
                              borderRadius: AppRadii.mediumAll,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                12,
                                14,
                                13,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.psychology_alt_outlined,
                                        size: 16,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '思考过程',
                                        style:
                                            (texts.labelMediumEmphasized ??
                                                    texts.labelMedium)
                                                ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    message.reasoning,
                                    style: texts.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      height: 1.55,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (hasReason &&
                            (hasContent || hasTools || showPlaceholder))
                          const SizedBox(height: AppSpacing.md),
                        if (hasContent)
                          MarkdownView(data: message.content)
                        else if (showPlaceholder)
                          Text(
                            '正在思考…',
                            style: texts.bodyLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                        if (hasContent && hasTools)
                          const SizedBox(height: AppSpacing.md),
                        if (hasTools)
                          for (int i = 0; i < message.toolCalls.length; i++)
                            Padding(
                              padding: EdgeInsets.only(
                                top: i == 0 ? 0 : AppSpacing.sm,
                              ),
                              child: _ToolCallCard(
                                record: message.toolCalls[i],
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ToolCallCard extends StatelessWidget {
  const _ToolCallCard({required this.record});

  final ChatToolCallRecord record;

  IconData _iconFor(String name) {
    switch (name) {
      case 'list_directory':
        return Icons.folder_open_rounded;
      case 'read_file':
        return Icons.description_outlined;
      case 'write_file':
        return Icons.note_add_outlined;
      case 'edit_file':
        return Icons.edit_outlined;
      case 'search_files':
        return Icons.search_rounded;
      default:
        return Icons.build_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final String target = toolTargetSummary(record.name, record.arguments);
    final Color statusColor = record.isError ? scheme.error : scheme.primary;
    return Material(
      color: scheme.surfaceContainerHighest,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.mediumAll),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _iconFor(record.name),
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        toolDisplayName(record.name),
                        style: (texts.labelLargeEmphasized ?? texts.labelLarge)
                            ?.copyWith(color: scheme.onSurface),
                      ),
                      if (target.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            target,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: texts.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (record.running)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  )
                else
                  Icon(
                    record.isError
                        ? Icons.error_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 18,
                    color: statusColor,
                  ),
              ],
            ),
            if (record.output.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.55),
                  borderRadius: AppRadii.smallAll,
                ),
                child: Text(
                  record.output,
                  maxLines: record.isError ? 6 : 8,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: appCodeFontFamily,
                    fontFamilyFallback: appCodeFontFallback,
                    fontSize: 12,
                    height: 1.45,
                    color: record.isError
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorBubble extends StatelessWidget {
  const _ErrorBubble({required this.message, required this.compact});

  final ChatMessage message;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxWidth = (constraints.maxWidth * (compact ? 0.96 : 0.84))
            .clamp(180.0, 680.0);
        return Padding(
          padding: EdgeInsets.only(top: 4, bottom: compact ? 6 : 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Material(
              color: scheme.errorContainer,
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadii.incomingBubble,
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 16 : 18,
                  compact ? 14 : 16,
                  compact ? 16 : 18,
                  compact ? 16 : 18,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          '错误',
                          style:
                              (texts.labelLargeEmphasized ?? texts.labelLarge)
                                  ?.copyWith(color: scheme.onErrorContainer),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      message.content,
                      style: texts.bodyMedium?.copyWith(
                        color: scheme.onErrorContainer,
                        height: 1.55,
                      ),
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
