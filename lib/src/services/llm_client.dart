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
enum LlmEventKind { content, reasoning, error, done }

class LlmEvent {
  const LlmEvent(this.kind, [this.text = '']);

  final LlmEventKind kind;
  final String text;
}

/// 聊天补全客户端的抽象，便于在测试中注入假实现。
abstract class LlmClient {
  Stream<LlmEvent> streamChat({
    required Settings settings,
    required List<ChatTurn> messages,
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
    final String body = jsonEncode({
      'model': settings.model.trim(),
      'stream': true,
      if (settings.reasoningEffort.apiValue != null)
        'reasoning_effort': settings.reasoningEffort.apiValue,
      'messages': [
        for (final m in context) {'role': m.role, 'content': m.content},
      ],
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
    bool sawError = false;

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
          case SseEventKind.error:
            sawError = true;
            yield LlmEvent(LlmEventKind.error, ev.text);
          case SseEventKind.done:
            break;
        }
      }
    }
    if (sawError) return;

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
      if (reply.content.isEmpty && reply.reasoning.isEmpty && !parser.sawData) {
        throw const LlmException('服务端响应缺少内容');
      }
    }

    yield const LlmEvent(LlmEventKind.done);
  }

  @override
  void close() {
    if (_ownsClient) _client.close();
  }

  static String _ellipsis(String s, int max) {
    return s.length <= max ? s : '${s.substring(0, max)}…';
  }
}
