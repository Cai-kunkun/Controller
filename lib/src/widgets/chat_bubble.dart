import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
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
    final bool showPlaceholder = message.streaming && !hasContent;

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
                        if (hasReason && (hasContent || showPlaceholder))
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
