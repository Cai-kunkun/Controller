/// 聊天区中一条消息或提示的类型。
enum ChatKind { user, assistant, error, notice }

/// 界面展示用的聊天条目。
class ChatMessage {
  ChatMessage({
    required this.id,
    required this.kind,
    this.content = '',
    this.reasoning = '',
    this.streaming = false,
  });

  final int id;
  final ChatKind kind;
  String content;
  String reasoning;
  bool streaming;
}

/// 发送给服务端的一条历史消息。
class ChatTurn {
  const ChatTurn({required this.role, required this.content});

  final String role;
  final String content;
}
