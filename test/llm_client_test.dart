import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/models/settings.dart';
import 'package:llm_chat_flutter/src/services/llm_client.dart';
import 'package:llm_chat_flutter/src/services/workspace_tools.dart';

typedef Handler = Future<void> Function(HttpRequest request, String body);

void main() {
  late HttpServer server;
  late Handler? handler;
  late List<Map<String, dynamic>> recorded;

  setUp(() async {
    recorded = <Map<String, dynamic>>[];
    handler = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      final String body = await utf8.decoder.bind(request).join();
      recorded.add(<String, dynamic>{
        'method': request.method,
        'path': request.uri.path,
        'authorization': request.headers.value('authorization'),
        'accept': request.headers.value('accept'),
        'contentType': request.headers.contentType?.mimeType,
        'body': body,
      });
      final Handler? h = handler;
      if (h != null) await h(request, body);
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  Settings settingsFor(String baseUrl) =>
      Settings(baseUrl: baseUrl, apiKey: 'test-key-123', model: 'mock-model');

  Future<void> writeSse(HttpRequest request, List<String> dataPayloads) async {
    request.response.statusCode = 200;
    request.response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    request.response.headers.set('Cache-Control', 'no-cache');
    request.response.persistentConnection = false;
    for (final String payload in dataPayloads) {
      request.response.write(payload);
      await request.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await request.response.close();
  }

  test(
    'streams SSE incrementally, splitting utf8 and lines across chunks',
    () async {
      final List<Map<String, dynamic>> events = <Map<String, dynamic>>[
        {
          'choices': [
            {
              'index': 0,
              'delta': {'role': 'assistant', 'content': ''},
            },
          ],
        },
        {
          'choices': [
            {
              'delta': {'reasoning_content': '先想一想'},
            },
          ],
        },
        {
          'choices': [
            {
              'delta': {'content': '你好，'},
            },
          ],
        },
        {
          'choices': [
            {
              'delta': {'content': '世界 😺'},
            },
          ],
        },
      ];
      String raw = '';
      for (final Map<String, dynamic> e in events) {
        raw += 'data: ${jsonEncode(e)}\n\n';
      }
      raw += 'data: {"choices":[{"delta":{"content":"\\u6d4b\\u8bd5"}}]}\n\n';
      raw += 'data: [DONE]\n\n';

      handler = (HttpRequest request, String body) async {
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.headers.set('Cache-Control', 'no-cache');
        request.response.persistentConnection = false;
        final List<int> bytes = utf8.encode(raw);
        // 故意用 5 字节小块发送：既拆开 UTF-8 多字节字符，也拆开 SSE 行
        for (int i = 0; i < bytes.length; i += 5) {
          final int end = (i + 5 < bytes.length) ? i + 5 : bytes.length;
          request.response.add(bytes.sublist(i, end));
          await request.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        await request.response.close();
      };

      final HttpLlmClient client = HttpLlmClient();
      addTearDown(client.close);
      final List<LlmEvent> eventsOut = await client
          .streamChat(
            settings: settingsFor('http://127.0.0.1:${server.port}/v1/'),
            messages: const <ChatTurn>[
              ChatTurn(role: 'user', content: '你好'),
              ChatTurn(role: 'assistant', content: '上一条回答'),
              ChatTurn(role: 'user', content: '继续'),
            ],
          )
          .toList();

      final String content = eventsOut
          .where((e) => e.kind == LlmEventKind.content)
          .map((e) => e.text)
          .join();
      final String reasoning = eventsOut
          .where((e) => e.kind == LlmEventKind.reasoning)
          .map((e) => e.text)
          .join();
      expect(reasoning, '先想一想');
      expect(content, '你好，世界 😺测试');
      expect(eventsOut.last.kind, LlmEventKind.done);
      expect(eventsOut.where((e) => e.kind == LlmEventKind.error), isEmpty);

      expect(recorded, hasLength(1));
      final Map<String, dynamic> req = recorded.single;
      expect(req['method'], 'POST');
      expect(req['path'], '/v1/chat/completions');
      expect(req['authorization'], 'Bearer test-key-123');
      expect(req['accept'], 'text/event-stream');
      expect(req['contentType'], 'application/json');
      final Map<String, dynamic> body =
          jsonDecode(req['body'] as String) as Map<String, dynamic>;
      expect(body['model'], 'mock-model');
      expect(body['stream'], true);
      expect(body.containsKey('reasoning_effort'), isFalse);
      final List<dynamic> messages = body['messages'] as List<dynamic>;
      expect(messages, hasLength(3));
      expect((messages[0] as Map<String, dynamic>)['role'], 'user');
      expect((messages[1] as Map<String, dynamic>)['content'], '上一条回答');
      expect((messages[2] as Map<String, dynamic>)['content'], '继续');
    },
  );

  test(
    'sends reasoning_effort and trims history to selected context length',
    () async {
      handler = (HttpRequest request, String body) async {
        await writeSse(request, <String>[
          'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n',
          'data: [DONE]\n\n',
        ]);
      };
      final HttpLlmClient client = HttpLlmClient();
      addTearDown(client.close);
      final Settings s = Settings(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'k',
        model: 'm',
        reasoningEffort: ReasoningEffort.high,
        contextLength: 4096,
      );
      await client
          .streamChat(
            settings: s,
            messages: <ChatTurn>[
              ChatTurn(role: 'user', content: 'a' * 9000),
              ChatTurn(role: 'assistant', content: 'b' * 9000),
              const ChatTurn(role: 'user', content: 'latest'),
            ],
          )
          .toList();

      final Map<String, dynamic> body =
          jsonDecode(recorded.single['body'] as String) as Map<String, dynamic>;
      expect(body['reasoning_effort'], 'high');
      final List<dynamic> messages = body['messages'] as List<dynamic>;
      expect(messages, hasLength(1));
      expect((messages.single as Map<String, dynamic>)['role'], 'user');
      expect((messages.single as Map<String, dynamic>)['content'], 'latest');
    },
  );

  test('keeps an already complete endpoint and omits empty api key', () async {
    handler = (HttpRequest request, String body) async {
      await writeSse(request, <String>[
        'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n',
        'data: [DONE]\n\n',
      ]);
    };
    final HttpLlmClient client = HttpLlmClient();
    addTearDown(client.close);
    final Settings s = Settings(
      baseUrl: 'http://127.0.0.1:${server.port}/custom/chat/completions',
      apiKey: '   ',
      model: 'm',
    );
    final List<LlmEvent> events = await client
        .streamChat(
          settings: s,
          messages: const <ChatTurn>[ChatTurn(role: 'user', content: 'hi')],
        )
        .toList();
    expect(events.last.kind, LlmEventKind.done);
    expect(recorded.single['path'], '/custom/chat/completions');
    expect(recorded.single['authorization'], isNull);
    final Map<String, dynamic> body =
        jsonDecode(recorded.single['body'] as String) as Map<String, dynamic>;
    expect(body['stream'], true);
  });

  test('throws a readable error with raw body on HTTP 401', () async {
    handler = (HttpRequest request, String body) async {
      request.response.statusCode = 401;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"error":{"message":"invalid api key (mock)"}}');
      await request.response.close();
    };
    final HttpLlmClient client = HttpLlmClient();
    addTearDown(client.close);
    try {
      await client
          .streamChat(
            settings: settingsFor('http://127.0.0.1:${server.port}/v1'),
            messages: const <ChatTurn>[ChatTurn(role: 'user', content: 'hi')],
          )
          .toList();
      fail('expected LlmException');
    } on LlmException catch (e) {
      expect(e.message, contains('HTTP 401'));
      expect(e.message, contains('invalid api key (mock)'));
      expect(e.message, startsWith('HTTP 401\n'));
    }
  });

  test(
    'emits a stream error event for in-stream error objects and no done',
    () async {
      handler = (HttpRequest request, String body) async {
        await writeSse(request, <String>[
          'data: {"error":{"message":"rate limited"}}\n\n',
          'data: {"choices":[{"delta":{"content":"不应出现"}}]}\n\n',
        ]);
      };
      final HttpLlmClient client = HttpLlmClient();
      addTearDown(client.close);
      final List<LlmEvent> events = await client
          .streamChat(
            settings: settingsFor('http://127.0.0.1:${server.port}/v1'),
            messages: const <ChatTurn>[ChatTurn(role: 'user', content: 'hi')],
          )
          .toList();
      expect(events, hasLength(1));
      expect(events.single.kind, LlmEventKind.error);
      expect(events.single.text, 'rate limited');
    },
  );

  test('falls back to a complete JSON response when the server ignores stream=true', () async {
    handler = (HttpRequest request, String body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        '{"choices":[{"message":{"role":"assistant","content":"完整回答","reasoning_content":"思考过程"}}]}',
      );
      await request.response.close();
    };
    final HttpLlmClient client = HttpLlmClient();
    addTearDown(client.close);
    final List<LlmEvent> events = await client
        .streamChat(
          settings: settingsFor('http://127.0.0.1:${server.port}/v1'),
          messages: const <ChatTurn>[ChatTurn(role: 'user', content: 'hi')],
        )
        .toList();
    expect(events.map((e) => e.kind).toList(), <LlmEventKind>[
      LlmEventKind.reasoning,
      LlmEventKind.content,
      LlmEventKind.done,
    ]);
    expect(events[0].text, '思考过程');
    expect(events[1].text, '完整回答');
  });

  test('throws a readable error on non JSON non SSE response', () async {
    handler = (HttpRequest request, String body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.text;
      request.response.write('plain text body');
      await request.response.close();
    };
    final HttpLlmClient client = HttpLlmClient();
    addTearDown(client.close);
    await expectLater(
      client
          .streamChat(
            settings: settingsFor('http://127.0.0.1:${server.port}/v1'),
            messages: const <ChatTurn>[ChatTurn(role: 'user', content: 'hi')],
          )
          .toList(),
      throwsA(
        isA<LlmException>().having(
          (e) => e.message,
          'message',
          contains('无法解析服务端响应'),
        ),
      ),
    );
  });

  test(
    'sends tools and streams fragmented tool_calls with arguments',
    () async {
      handler = (HttpRequest request, String body) async {
        await writeSse(request, <String>[
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"read_file","arguments":"{\\"path\\":"}}]}}]}\n\n',
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\"README.md\\"}"}}]}}]}\n\n',
          'data: [DONE]\n\n',
        ]);
      };
      final HttpLlmClient client = HttpLlmClient();
      addTearDown(client.close);
      final List<LlmEvent> events = await client
          .streamChat(
            settings: settingsFor('http://127.0.0.1:${server.port}/v1'),
            messages: const <ChatTurn>[
              ChatTurn(role: 'user', content: '读取 README'),
              ChatTurn(
                role: 'assistant',
                content: '',
                toolCalls: <LlmToolCall>[
                  LlmToolCall(
                    id: 'call_0',
                    name: 'list_directory',
                    arguments: '{}',
                  ),
                ],
              ),
              ChatTurn(
                role: 'tool',
                content: 'README.md',
                toolCallId: 'call_0',
                name: 'list_directory',
              ),
            ],
            tools: workspaceToolDefinitions,
            systemPrompt: 'system guidance',
          )
          .toList();

      final List<LlmEvent> toolEvents = events
          .where((LlmEvent e) => e.kind == LlmEventKind.toolCalls)
          .toList();
      expect(toolEvents, hasLength(1));
      final LlmToolCall call = toolEvents.single.toolCalls.single;
      expect(call.id, 'call_1');
      expect(call.name, 'read_file');
      expect(call.arguments, '{"path":"README.md"}');
      expect(events.last.kind, LlmEventKind.done);

      final Map<String, dynamic> body =
          jsonDecode(recorded.single['body'] as String) as Map<String, dynamic>;
      expect(body['tool_choice'], 'auto');
      final List<dynamic> tools = body['tools'] as List<dynamic>;
      expect(tools, hasLength(5));
      expect(
        (tools.first as Map<String, dynamic>)['function']['name'],
        'list_directory',
      );
      final List<dynamic> messages = body['messages'] as List<dynamic>;
      expect((messages[0] as Map<String, dynamic>)['role'], 'system');
      expect(
        (messages[0] as Map<String, dynamic>)['content'],
        'system guidance',
      );
      final Map<String, dynamic> assistant =
          messages[2] as Map<String, dynamic>;
      expect(assistant['role'], 'assistant');
      expect(assistant['tool_calls'], hasLength(1));
      expect(assistant['tool_calls'][0]['function']['name'], 'list_directory');
      final Map<String, dynamic> toolMessage =
          messages[3] as Map<String, dynamic>;
      expect(toolMessage['role'], 'tool');
      expect(toolMessage['tool_call_id'], 'call_0');
      expect(toolMessage['content'], 'README.md');
    },
  );

  test('parses tool_calls from a non-streaming fallback response', () async {
    handler = (HttpRequest request, String body) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        '{"choices":[{"message":{"role":"assistant","content":null,"tool_calls":[{"id":"call_x","type":"function","function":{"name":"list_directory","arguments":"{}"}}]}}]}',
      );
      await request.response.close();
    };
    final HttpLlmClient client = HttpLlmClient();
    addTearDown(client.close);
    final List<LlmEvent> events = await client
        .streamChat(
          settings: settingsFor('http://127.0.0.1:${server.port}/v1'),
          messages: const <ChatTurn>[ChatTurn(role: 'user', content: '列出目录')],
          tools: workspaceToolDefinitions,
        )
        .toList();
    expect(events.map((LlmEvent e) => e.kind).toList(), <LlmEventKind>[
      LlmEventKind.toolCalls,
      LlmEventKind.done,
    ]);
    expect(events.first.toolCalls.single.id, 'call_x');
    expect(events.first.toolCalls.single.name, 'list_directory');
    expect(events.first.toolCalls.single.arguments, '{}');
  });
}
