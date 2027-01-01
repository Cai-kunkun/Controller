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

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'content': content,
    'byteLength': byteLength,
  };

  factory ChatAttachment.fromJson(Map<String, dynamic> json) {
    return ChatAttachment(
      name: (json['name'] as String?) ?? '',
      content: (json['content'] as String?) ?? '',
      byteLength: (json['byteLength'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 模型请求调用的一次函数工具。
class LlmToolCall {
  const LlmToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });

  final String id;
  final String name;

  /// 模型返回的原始 JSON 参数文本。
  final String arguments;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'arguments': arguments,
  };

  factory LlmToolCall.fromJson(Map<String, dynamic> json) {
    return LlmToolCall(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      arguments: (json['arguments'] as String?) ?? '',
    );
  }

  /// 转换为 OpenAI Chat Completions 请求中的 `tool_calls` 条目。
  Map<String, dynamic> toOpenAiJson() => <String, dynamic>{
    'id': id,
    'type': 'function',
    'function': <String, dynamic>{'name': name, 'arguments': arguments},
  };
}

/// 提供给模型调用的函数工具定义。
class LlmToolDefinition {
  const LlmToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  /// 转换为 OpenAI Chat Completions 请求中的 `tools` 条目。
  Map<String, dynamic> toOpenAiJson() => <String, dynamic>{
    'type': 'function',
    'function': <String, dynamic>{
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };
}

/// 聊天区中一次工具调用的展示与持久化记录。
class ChatToolCallRecord {
  ChatToolCallRecord({
    required this.id,
    required this.name,
    required this.arguments,
    this.output = '',
    this.isError = false,
    this.running = true,
  });

  final String id;
  final String name;
  final String arguments;
  String output;
  bool isError;
  bool running;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'arguments': arguments,
    'output': output,
    'isError': isError,
    'running': running,
  };

  factory ChatToolCallRecord.fromJson(Map<String, dynamic> json) {
    return ChatToolCallRecord(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      arguments: (json['arguments'] as String?) ?? '',
      output: (json['output'] as String?) ?? '',
      isError: json['isError'] == true,
      running: json['running'] == true,
    );
  }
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
    List<ChatToolCallRecord>? toolCalls,
  }) : toolCalls = toolCalls ?? <ChatToolCallRecord>[];

  final int id;
  final ChatKind kind;
  String content;
  String reasoning;
  bool streaming;
  final List<ChatAttachment> attachments;

  /// 本轮助手消息触发或执行过的文件工具调用。
  final List<ChatToolCallRecord> toolCalls;

  bool get hasToolActivity => toolCalls.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'kind': kind.name,
    'content': content,
    'reasoning': reasoning,
    'streaming': false,
    'attachments': [for (final ChatAttachment a in attachments) a.toJson()],
    'toolCalls': [for (final ChatToolCallRecord t in toolCalls) t.toJson()],
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final List<ChatToolCallRecord> tools = <ChatToolCallRecord>[];
    final Object? rawTools = json['toolCalls'];
    if (rawTools is List) {
      for (final Object? item in rawTools) {
        if (item is Map) {
          final ChatToolCallRecord record = ChatToolCallRecord.fromJson(
            Map<String, dynamic>.from(item),
          );
          // 上次会话中断时仍在运行的工具调用本次启动不再处于运行状态。
          record.running = false;
          tools.add(record);
        }
      }
    }
    final List<ChatAttachment> attachments = <ChatAttachment>[];
    final Object? rawAttachments = json['attachments'];
    if (rawAttachments is List) {
      for (final Object? item in rawAttachments) {
        if (item is Map) {
          attachments.add(
            ChatAttachment.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final String kindName = (json['kind'] as String?) ?? 'notice';
    ChatKind kind = ChatKind.notice;
    for (final ChatKind value in ChatKind.values) {
      if (value.name == kindName) {
        kind = value;
        break;
      }
    }
    return ChatMessage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      kind: kind,
      content: (json['content'] as String?) ?? '',
      reasoning: (json['reasoning'] as String?) ?? '',
      streaming: false,
      attachments: List<ChatAttachment>.unmodifiable(attachments),
      toolCalls: tools,
    );
  }
}

/// 发送给服务端的一条历史消息。
class ChatTurn {
  const ChatTurn({
    required this.role,
    this.content = '',
    this.toolCalls = const <LlmToolCall>[],
    this.toolCallId,
    this.name,
  });

  final String role;
  final String content;

  /// assistant 消息触发的工具调用列表。
  final List<LlmToolCall> toolCalls;

  /// role 为 tool 时对应的工具调用 ID。
  final String? toolCallId;

  /// role 为 tool 时可选的函数名。
  final String? name;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'role': role,
    'content': content,
    if (toolCalls.isNotEmpty)
      'toolCalls': [for (final LlmToolCall call in toolCalls) call.toJson()],
    if (toolCallId != null) 'toolCallId': toolCallId,
    if (name != null) 'name': name,
  };

  factory ChatTurn.fromJson(Map<String, dynamic> json) {
    final List<LlmToolCall> calls = <LlmToolCall>[];
    final Object? rawCalls = json['toolCalls'];
    if (rawCalls is List) {
      for (final Object? item in rawCalls) {
        if (item is Map) {
          calls.add(LlmToolCall.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return ChatTurn(
      role: (json['role'] as String?) ?? 'user',
      content: (json['content'] as String?) ?? '',
      toolCalls: List<LlmToolCall>.unmodifiable(calls),
      toolCallId: json['toolCallId'] as String?,
      name: json['name'] as String?,
    );
  }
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
