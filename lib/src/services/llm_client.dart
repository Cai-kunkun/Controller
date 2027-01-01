import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/chat_models.dart';
import '../models/settings.dart';
import 'context_window.dart';
import 'endpoint.dart';
import 'sse_parser.dart';

/// 面向界面的可读错误。
class LlmException implements Exception {
  const LlmException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 流式聊天的事件。
enum LlmEventKind { content, reasoning, toolCalls, error, done }

class LlmEvent {
  const LlmEvent(
    this.kind, [
    this.text = '',
    this.toolCalls = const <LlmToolCall>[],
  ]);

  final LlmEventKind kind;
  final String text;
  final List<LlmToolCall> toolCalls;
}

/// 聊天补全客户端的抽象，便于在测试中注入假实现。
abstract class LlmClient {
  Stream<LlmEvent> streamChat({
    required Settings settings,
    required List<ChatTurn> messages,
    List<LlmToolDefinition> tools = const <LlmToolDefinition>[],
    String? systemPrompt,
  });

  void close() {}
}

/// 基于 OpenAI 兼容 `/chat/completions` 接口的 HTTP 流式客户端。
///
/// - `stream=true`，逐块解析 SSE；
/// - 支持 `reasoning_content` / `reasoning`、流内错误对象与 `[DONE]`；
/// - 非自动思考等级会作为 `reasoning_effort` 发送，且发送前按上下文长度裁剪历史；
/// - 服务端忽略 `stream=true` 时回退解析完整 JSON；
/// - HTTP 状态码大于等于 400 时把状态码与原始响应体作为错误消息抛出；
/// - 使用 `package:http`，在移动端与桌面端走 IO 流式读取，在 Web 端降级为完整响应解析。
class HttpLlmClient implements LlmClient {
  HttpLlmClient({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const int _rawCap = 4 * 1024 * 1024;

  final http.Client _client;
  final bool _ownsClient;

  @override
  Stream<LlmEvent> streamChat({
    required Settings settings,
    required List<ChatTurn> messages,
    List<LlmToolDefinition> tools = const <LlmToolDefinition>[],
    String? systemPrompt,
  }) async* {
    final String endpoint = buildEndpoint(settings.baseUrl);
    final Uri? uri = Uri.tryParse(endpoint);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      throw const LlmException('Base URL 格式无效');
    }

    final int contextTokens = settings.contextLength > 0
        ? settings.contextLength
        : Settings.defaultContextLength;
    final List<ChatTurn> context = trimMessagesToContext(
      messages,
      contextTokens,
    );
    final List<Map<String, dynamic>> encodedMessages = <Map<String, dynamic>>[
      if (systemPrompt != null && systemPrompt.trim().isNotEmpty)
        <String, dynamic>{'role': 'system', 'content': systemPrompt.trim()},
      for (final ChatTurn turn in context) _encodeTurn(turn),
    ];
    final String body = jsonEncode({
      'model': settings.model.trim(),
      'stream': true,
      if (settings.reasoningEffort.apiValue != null)
        'reasoning_effort': settings.reasoningEffort.apiValue,
      if (tools.isNotEmpty)
        'tools': [
          for (final LlmToolDefinition tool in tools) tool.toOpenAiJson(),
        ],
      if (tools.isNotEmpty) 'tool_choice': 'auto',
      'messages': encodedMessages,
    });
    final http.Request request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..headers['Accept'] = 'text/event-stream'
      ..body = body;
    final String apiKey = settings.apiKey.trim();
    if (apiKey.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $apiKey';
    }

    http.StreamedResponse response;
    try {
      response = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const LlmException('连接服务器超时');
    } catch (e) {
      throw LlmException('发送请求失败：$e');
    }

    if (response.statusCode >= 400) {
      String raw = '';
      try {
        raw = await response.stream.bytesToString();
      } catch (_) {
        raw = '';
      }
      final String trimmed = raw.trim();
      throw LlmException(
        'HTTP ${response.statusCode}${trimmed.isEmpty ? '' : '\n$trimmed'}',
      );
    }

    final SseParser parser = SseParser();
    final StringBuffer rawBuffer = StringBuffer();
    final Map<int, _ToolCallBuilder> toolBuilders = <int, _ToolCallBuilder>{};
    bool sawError = false;

    void collectToolCall(SseEvent ev) {
      final int index = ev.toolCallIndex ?? toolBuilders.length;
      final _ToolCallBuilder builder = toolBuilders.putIfAbsent(
        index,
        _ToolCallBuilder.new,
      );
      final String? id = ev.toolCallId;
      if (id != null && id.isNotEmpty) builder.id = id;
      final String? name = ev.toolCallName;
      if (name != null && name.isNotEmpty) builder.name = name;
      builder.arguments.write(ev.toolArgumentsDelta);
    }

    List<LlmToolCall> buildToolCalls() {
      final List<int> indexes = toolBuilders.keys.toList()..sort();
      final List<LlmToolCall> calls = <LlmToolCall>[];
      for (final int index in indexes) {
        final _ToolCallBuilder builder = toolBuilders[index]!;
        if (builder.name.isEmpty) continue;
        calls.add(
          LlmToolCall(
            id: builder.id.isEmpty ? 'call_$index' : builder.id,
            name: builder.name,
            arguments: builder.arguments.toString(),
          ),
        );
      }
      return calls;
    }

    try {
      await for (final String chunk in response.stream.transform(
        utf8.decoder,
      )) {
        if (rawBuffer.length < _rawCap) rawBuffer.write(chunk);
        final List<SseEvent> events = <SseEvent>[];
        parser.feed(chunk, events.add);
        for (final SseEvent ev in events) {
          switch (ev.kind) {
            case SseEventKind.content:
              yield LlmEvent(LlmEventKind.content, ev.text);
            case SseEventKind.reasoning:
              yield LlmEvent(LlmEventKind.reasoning, ev.text);
            case SseEventKind.toolCall:
              collectToolCall(ev);
            case SseEventKind.error:
              sawError = true;
              yield LlmEvent(LlmEventKind.error, ev.text);
            case SseEventKind.done:
              break;
          }
        }
        if (parser.done) break;
      }
    } catch (e) {
      throw LlmException('读取响应失败：$e');
    }

    if (sawError) return;

    if (!parser.done) {
      final List<SseEvent> events = <SseEvent>[];
      parser.finish(events.add);
      for (final SseEvent ev in events) {
        switch (ev.kind) {
          case SseEventKind.content:
            yield LlmEvent(LlmEventKind.content, ev.text);
          case SseEventKind.reasoning:
            yield LlmEvent(LlmEventKind.reasoning, ev.text);
          case SseEventKind.toolCall:
            collectToolCall(ev);
          case SseEventKind.error:
            sawError = true;
            yield LlmEvent(LlmEventKind.error, ev.text);
          case SseEventKind.done:
            break;
        }
      }
    }
    if (sawError) return;

    final List<LlmToolCall> sseToolCalls = buildToolCalls();

    // 非流式回退：有些服务端忽略 stream=true，直接返回完整 JSON。
    if (!parser.sawText && rawBuffer.isNotEmpty) {
      final NonStreamReply reply = parseNonStreamReply(rawBuffer.toString());
      if (reply.error.isNotEmpty) throw LlmException(reply.error);
      if (!reply.recognized && !parser.sawData) {
        throw LlmException(
          '无法解析服务端响应：${_ellipsis(rawBuffer.toString(), 2000)}',
        );
      }
      if (reply.reasoning.isNotEmpty) {
        yield LlmEvent(LlmEventKind.reasoning, reply.reasoning);
      }
      if (reply.content.isNotEmpty) {
        yield LlmEvent(LlmEventKind.content, reply.content);
      }
      if (reply.toolCalls.isNotEmpty) {
        yield LlmEvent(LlmEventKind.toolCalls, '', reply.toolCalls);
      }
      if (reply.content.isEmpty &&
          reply.reasoning.isEmpty &&
          reply.toolCalls.isEmpty &&
          !parser.sawData) {
        throw const LlmException('服务端响应缺少内容');
      }
    }

    if (sseToolCalls.isNotEmpty) {
      yield LlmEvent(LlmEventKind.toolCalls, '', sseToolCalls);
    }

    yield const LlmEvent(LlmEventKind.done);
  }

  static Map<String, dynamic> _encodeTurn(ChatTurn turn) {
    final Map<String, dynamic> map = <String, dynamic>{
      'role': turn.role,
      'content': turn.content,
    };
    if (turn.role == 'assistant' && turn.toolCalls.isNotEmpty) {
      map['tool_calls'] = <Map<String, dynamic>>[
        for (final LlmToolCall call in turn.toolCalls) call.toOpenAiJson(),
      ];
    } else if (turn.role == 'tool') {
      final String? id = turn.toolCallId;
      if (id != null && id.isNotEmpty) map['tool_call_id'] = id;
      final String? name = turn.name;
      if (name != null && name.isNotEmpty) map['name'] = name;
    }
    return map;
  }

  @override
  void close() {
    if (_ownsClient) _client.close();
  }

  static String _ellipsis(String s, int max) {
    return s.length <= max ? s : '${s.substring(0, max)}…';
  }
}

class _ToolCallBuilder {
  String id = '';
  String name = '';
  final StringBuffer arguments = StringBuffer();
}
