import 'chat_models.dart';

/// 一次聊天会话：标题、界面消息与发送给模型的多轮历史。
class ChatSession {
  ChatSession({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    List<ChatMessage>? messages,
    List<ChatTurn>? turns,
  }) : messages = messages ?? <ChatMessage>[],
       turns = turns ?? <ChatTurn>[];

  final String id;
  String title;
  final DateTime createdAt;
  DateTime updatedAt;
  final List<ChatMessage> messages;
  final List<ChatTurn> turns;

  bool get isUntitled => title == defaultTitle;

  static const String defaultTitle = '新聊天';

  String previewText() {
    for (final ChatMessage message in messages) {
      if (message.kind == ChatKind.user) {
        final String text = message.content.trim();
        if (text.isNotEmpty) return text;
        if (message.attachments.isNotEmpty) {
          return message.attachments.first.name;
        }
      }
    }
    return '';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'messages': [for (final ChatMessage m in messages) m.toJson()],
    'turns': [for (final ChatTurn t in turns) t.toJson()],
  };

  factory ChatSession.fromJson(Map<String, dynamic> json) {
    final List<ChatMessage> messages = <ChatMessage>[];
    final Object? rawMessages = json['messages'];
    if (rawMessages is List) {
      for (final Object? item in rawMessages) {
        if (item is Map) {
          messages.add(ChatMessage.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final List<ChatTurn> turns = <ChatTurn>[];
    final Object? rawTurns = json['turns'];
    if (rawTurns is List) {
      for (final Object? item in rawTurns) {
        if (item is Map) {
          turns.add(ChatTurn.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final DateTime now = DateTime.now();
    return ChatSession(
      id: (json['id'] as String?) ?? _fallbackId('c', now),
      title: (json['title'] as String?) ?? defaultTitle,
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ?? now,
      updatedAt: DateTime.tryParse((json['updatedAt'] as String?) ?? '') ?? now,
      messages: messages,
      turns: turns,
    );
  }
}

/// 工作区：绑定一个本地文件夹，并按分类组织多个聊天会话。
class Workspace {
  Workspace({
    required this.id,
    required this.name,
    required this.createdAt,
    this.rootPath,
    List<ChatSession>? chats,
  }) : chats = chats ?? <ChatSession>[];

  final String id;
  String name;

  /// 绑定的本地工作区根目录；为空时只能普通聊天，不向模型提供文件工具。
  String? rootPath;
  final DateTime createdAt;
  final List<ChatSession> chats;

  bool get hasRoot => rootPath != null && rootPath!.trim().isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'rootPath': rootPath,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'chats': [for (final ChatSession c in chats) c.toJson()],
  };

  factory Workspace.fromJson(Map<String, dynamic> json) {
    final List<ChatSession> chats = <ChatSession>[];
    final Object? rawChats = json['chats'];
    if (rawChats is List) {
      for (final Object? item in rawChats) {
        if (item is Map) {
          chats.add(ChatSession.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final DateTime now = DateTime.now();
    return Workspace(
      id: (json['id'] as String?) ?? _fallbackId('w', now),
      name: (json['name'] as String?) ?? '未命名工作区',
      rootPath: json['rootPath'] as String?,
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ?? now,
      chats: chats,
    );
  }
}

/// 工作区列表、活动工作区与活动聊天的持久化快照。
class WorkspaceState {
  WorkspaceState({
    required this.workspaces,
    this.activeWorkspaceId,
    this.activeChatId,
  });

  final List<Workspace> workspaces;
  String? activeWorkspaceId;
  String? activeChatId;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'workspaces': [for (final Workspace w in workspaces) w.toJson()],
    'activeWorkspaceId': activeWorkspaceId,
    'activeChatId': activeChatId,
  };

  factory WorkspaceState.fromJson(Map<String, dynamic> json) {
    final List<Workspace> workspaces = <Workspace>[];
    final Object? rawWorkspaces = json['workspaces'];
    if (rawWorkspaces is List) {
      for (final Object? item in rawWorkspaces) {
        if (item is Map) {
          workspaces.add(Workspace.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return WorkspaceState(
      workspaces: workspaces,
      activeWorkspaceId: json['activeWorkspaceId'] as String?,
      activeChatId: json['activeChatId'] as String?,
    );
  }
}

String _fallbackId(String prefix, DateTime now) =>
    '${prefix}_${now.microsecondsSinceEpoch}';
