import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/services/endpoint.dart';
import 'package:llm_chat_flutter/src/services/sse_parser.dart';

void main() {
  group('buildEndpoint', () {
    test('appends chat/completions to a v1 base url', () {
      expect(
        buildEndpoint('https://api.openai.com/v1'),
        'https://api.openai.com/v1/chat/completions',
      );
    });

    test('trims trailing slashes', () {
      expect(
        buildEndpoint('  https://api.openai.com/v1///  '),
        'https://api.openai.com/v1/chat/completions',
      );
    });

    test('keeps an already complete endpoint, case-insensitively', () {
      expect(
        buildEndpoint('https://api.openai.com/v1/chat/completions/'),
        'https://api.openai.com/v1/chat/completions',
      );
      expect(
        buildEndpoint('https://example.com/v1/CHAT/COMPLETIONS'),
        'https://example.com/v1/CHAT/COMPLETIONS',
      );
    });

    test('supports local http base urls', () {
      expect(
        buildEndpoint('http://localhost:11434/v1'),
        'http://localhost:11434/v1/chat/completions',
      );
    });

    test('validates scheme and host', () {
      expect(isValidBaseUrl('https://api.openai.com/v1'), isTrue);
      expect(isValidBaseUrl('http://127.0.0.1:18765/v1'), isTrue);
      expect(isValidBaseUrl('ftp://example.com'), isFalse);
      expect(isValidBaseUrl('api.openai.com'), isFalse);
      expect(isValidBaseUrl(''), isFalse);
    });
  });

  group('SseParser', () {
    test('parses content, reasoning aliases and done across tiny chunks', () {
      const String stream =
          ': keep-alive\n\n'
          'data: {"choices":[{"index":0,"delta":{"role":"assistant","content":""}}]}\n\n'
          'data: {"choices":[{"delta":{"reasoning_content":"先想"}}]}\n\n'
          'data: {"choices":[{"delta":{"reasoning":"一想"}}]}\n\n'
          'data: {"choices":[{"delta":{"content":"你好，"}}]}\n\n'
          'data: {"choices":[{"delta":{"content":"世界 😺"}}]}\r\n\r\n'
          'data: [DONE]\n\n';

      final SseParser parser = SseParser();
      final List<SseEvent> events = <SseEvent>[];
      for (final int rune in stream.runes) {
        parser.feed(String.fromCharCode(rune), events.add);
      }

      expect(parser.done, isTrue);
      expect(parser.sawData, isTrue);
      expect(parser.sawText, isTrue);
      final List<SseEvent> content = events
          .where((e) => e.kind == SseEventKind.content)
          .toList();
      final List<SseEvent> reasoning = events
          .where((e) => e.kind == SseEventKind.reasoning)
          .toList();
      expect(content.map((e) => e.text).join(), '你好，世界 😺');
      expect(reasoning.map((e) => e.text).join(), '先想一想');
      expect(events.where((e) => e.kind == SseEventKind.done), hasLength(1));
    });

    test('handles CRLF line endings and message-shaped chunks', () {
      const String stream =
          'data: {"choices":[{"message":{"content":"完整内容","reasoning":"思考"}}]}\r\n\r\n'
          'data: [DONE]\r\n\r\n';
      final SseParser parser = SseParser();
      final List<SseEvent> events = <SseEvent>[];
      parser.feed(stream, events.add);
      expect(parser.done, isTrue);
      expect(events.map((e) => e.text).join(), '思考完整内容');
    });

    test('reports stream error objects and stops processing', () {
      final SseParser parser = SseParser();
      final List<SseEvent> events = <SseEvent>[];
      parser.feed(
        'data: {"error":{"message":"rate limited","type":"rate_limit"}}\n\n',
        events.add,
      );
      expect(parser.done, isTrue);
      expect(events.single.kind, SseEventKind.error);
      expect(events.single.text, 'rate limited');
      parser.feed(
        'data: {"choices":[{"delta":{"content":"不应出现"}}]}\n\n',
        events.add,
      );
      expect(events, hasLength(1));
      expect(parser.sawText, isFalse);
    });

    test('finish flushes a trailing line without newline', () {
      final SseParser parser = SseParser();
      final List<SseEvent> events = <SseEvent>[];
      parser.feed('data: {"choices":[{"delta":{"content":"尾部"}}]}', events.add);
      expect(events, isEmpty);
      parser.finish(events.add);
      expect(events.single.kind, SseEventKind.content);
      expect(events.single.text, '尾部');
      expect(parser.sawText, isTrue);
    });

    test('ignores malformed json and non data lines', () {
      final SseParser parser = SseParser();
      final List<SseEvent> events = <SseEvent>[];
      parser.feed('event: ping\n\n', events.add);
      parser.feed('data: {not json}\n\n', events.add);
      parser.feed('data: {"choices":[]}\n\n', events.add);
      parser.feed(
        'data: {"choices":[{"delta":{"content":"好"}}]}\n\n',
        events.add,
      );
      expect(events.single.kind, SseEventKind.content);
      expect(events.single.text, '好');
    });
  });

  group('parseNonStreamReply', () {
    test('parses message content and reasoning', () {
      final NonStreamReply r = parseNonStreamReply(
        '{"choices":[{"message":{"role":"assistant","content":"完整回答","reasoning_content":"思考"}}]}',
      );
      expect(r.recognized, isTrue);
      expect(r.error, isEmpty);
      expect(r.content, '完整回答');
      expect(r.reasoning, '思考');
    });

    test('parses error object', () {
      final NonStreamReply r = parseNonStreamReply(
        '{"error":{"message":"bad key","type":"auth"}}',
      );
      expect(r.recognized, isTrue);
      expect(r.error, 'bad key');
      expect(r.content, isEmpty);
    });

    test('supports reasoning alias and null content', () {
      final NonStreamReply r = parseNonStreamReply(
        '{"choices":[{"message":{"reasoning":"别名","content":null}}]}',
      );
      expect(r.reasoning, '别名');
      expect(r.content, isEmpty);
    });

    test('plain text is not recognized', () {
      final NonStreamReply r = parseNonStreamReply('plain text body');
      expect(r.recognized, isFalse);
      expect(r.content, isEmpty);
      expect(r.error, isEmpty);
    });
  });
}
