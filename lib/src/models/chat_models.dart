/// 聊天区中一条消息或提示的类型。
enum ChatKind { user, assistant, error, notice }

/// 随用户消息一起发送的文本文件附件。
class ChatAttachment {
  const ChatAttachment({
    required this.name,
    required this.content,
    required this.byteLength,
  });

  final String name;
  final String content;
  final int byteLength;
}

/// 界面展示用的聊天条目。
class ChatMessage {
  ChatMessage({
    required this.id,
    required this.kind,
    this.content = '',
    this.reasoning = '',
    this.streaming = false,
    this.attachments = const <ChatAttachment>[],
  });

  final int id;
  final ChatKind kind;
  String content;
  String reasoning;
  bool streaming;
  final List<ChatAttachment> attachments;
}

/// 发送给服务端的一条历史消息。
class ChatTurn {
  const ChatTurn({required this.role, required this.content});

  final String role;
  final String content;
}

/// 把用户输入与附件内容合成为发送给模型的单条 user 消息。
String buildUserContentWithAttachments(
  String text,
  List<ChatAttachment> attachments,
) {
  final List<String> parts = <String>[];
  final String trimmed = text.trim();
  if (trimmed.isNotEmpty) parts.add(trimmed);
  if (attachments.isNotEmpty) {
    final StringBuffer files = StringBuffer('以下是用户提供的文件：');
    for (final ChatAttachment attachment in attachments) {
      files
        ..writeln()
        ..writeln()
        ..writeln('--- 文件: ${attachment.name} ---')
        ..write(attachment.content);
      if (!attachment.content.endsWith('\n')) files.writeln();
      files.write('--- 文件结束: ${attachment.name} ---');
    }
    parts.add(files.toString());
  }
  return parts.join('\n\n');
}
