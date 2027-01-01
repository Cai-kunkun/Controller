import '../models/chat_models.dart';

/// 把当前对话导出为 Markdown 文本，保留附件名与完整附件内容。
String buildConversationMarkdown(
  List<ChatMessage> messages, {
  DateTime? exportedAt,
}) {
  final DateTime when = exportedAt ?? DateTime.now();
  final StringBuffer buffer = StringBuffer('# Controller 对话导出\n\n');
  buffer.writeln('导出时间：${_formatDate(when)}');
  buffer.writeln();

  for (final ChatMessage message in messages) {
    switch (message.kind) {
      case ChatKind.notice:
        if (message.content.trim().isNotEmpty) {
          buffer
            ..writeln('> ${message.content.trim()}')
            ..writeln();
        }
      case ChatKind.error:
        if (message.content.trim().isNotEmpty) {
          buffer
            ..writeln('## 错误')
            ..writeln()
            ..writeln(message.content.trim())
            ..writeln();
        }
      case ChatKind.user:
        if (message.content.trim().isEmpty && message.attachments.isEmpty) {
          continue;
        }
        buffer
          ..writeln('## 用户')
          ..writeln();
        if (message.content.trim().isNotEmpty) {
          buffer
            ..writeln(message.content.trim())
            ..writeln();
        }
        for (final ChatAttachment attachment in message.attachments) {
          buffer
            ..writeln('### 附件：${attachment.name}')
            ..writeln()
            ..writeln('大小：${_formatBytes(attachment.byteLength)}')
            ..writeln()
            ..writeln(_fencedBlock(attachment.content, 'text'))
            ..writeln();
        }
      case ChatKind.assistant:
        if (message.content.trim().isEmpty &&
            message.reasoning.trim().isEmpty) {
          continue;
        }
        buffer
          ..writeln('## 助手')
          ..writeln();
        if (message.reasoning.trim().isNotEmpty) {
          buffer
            ..writeln('### 思考过程')
            ..writeln()
            ..writeln(message.reasoning.trim())
            ..writeln();
        }
        if (message.content.trim().isNotEmpty) {
          buffer
            ..writeln(message.content.trim())
            ..writeln();
        }
    }
  }
  return '${buffer.toString().trimRight()}\n';
}

String _formatDate(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _fencedBlock(String content, String language) {
  int longestRun = 0;
  int run = 0;
  for (final int rune in content.runes) {
    if (rune == 0x60) {
      run++;
      if (run > longestRun) longestRun = run;
    } else {
      run = 0;
    }
  }
  final String fence = '`' * (longestRun >= 3 ? longestRun + 1 : 3);
  final String body = content.endsWith('\n') ? content : '$content\n';
  return '$fence$language\n$body$fence';
}
