import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/chat_models.dart';
import 'package:llm_chat_flutter/src/services/chat_exporter.dart';
import 'package:llm_chat_flutter/src/services/file_service.dart';

void main() {
  group('decodeTextBytes', () {
    test('decodes UTF-8 and removes BOM', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('你好\nworld'),
      ]);
      expect(decodeTextBytes(bytes, 'notes.md'), '你好\nworld');
    });

    test(
      'rejects invalid UTF-8, binary data, control-heavy and oversized files',
      () {
        expect(
          () =>
              decodeTextBytes(Uint8List.fromList(<int>[0xC3, 0x28]), 'bad.txt'),
          throwsA(
            isA<FileOperationException>().having(
              (e) => e.message,
              'message',
              contains('UTF-8'),
            ),
          ),
        );
        expect(
          () => decodeTextBytes(
            Uint8List.fromList(<int>[0x41, 0x00, 0x42]),
            'bin.dat',
          ),
          throwsA(
            isA<FileOperationException>().having(
              (e) => e.message,
              'message',
              contains('二进制'),
            ),
          ),
        );
        expect(
          () => decodeTextBytes(
            Uint8List.fromList(List<int>.filled(10, 1)),
            'control.bin',
          ),
          throwsA(isA<FileOperationException>()),
        );
        expect(
          () => decodeTextBytes(
            Uint8List.fromList(List<int>.filled(maxTextFileBytes + 1, 0x61)),
            'huge.txt',
          ),
          throwsA(
            isA<FileOperationException>().having(
              (e) => e.message,
              'message',
              contains('1 MB'),
            ),
          ),
        );
      },
    );
  });

  group('attachment prompt formatting', () {
    test('injects attached file contents into the user message', () {
      const List<ChatAttachment> attachments = <ChatAttachment>[
        ChatAttachment(name: 'notes.md', content: '# 笔记\n内容', byteLength: 12),
      ];
      final String content = buildUserContentWithAttachments(
        '请总结附件',
        attachments,
      );
      expect(content, startsWith('请总结附件\n\n以下是用户提供的文件：'));
      expect(content, contains('--- 文件: notes.md ---'));
      expect(content, contains('# 笔记\n内容'));
      expect(content, contains('--- 文件结束: notes.md ---'));
      expect(buildUserContentWithAttachments('你好', const []), '你好');
      expect(
        buildUserContentWithAttachments('', attachments),
        startsWith('以下是用户提供的文件：'),
      );
    });
  });

  group('conversation export', () {
    test(
      'exports messages, reasoning, errors, notices, and attachment contents',
      () {
        final List<ChatMessage> messages = <ChatMessage>[
          ChatMessage(
            id: 1,
            kind: ChatKind.user,
            content: '请阅读文件',
            attachments: const <ChatAttachment>[
              ChatAttachment(
                name: 'demo.md',
                content: '包含 ``` 代码围栏',
                byteLength: 25,
              ),
            ],
          ),
          ChatMessage(
            id: 2,
            kind: ChatKind.assistant,
            content: '## 回答',
            reasoning: '先分析',
          ),
          ChatMessage(id: 3, kind: ChatKind.notice, content: '已停止生成'),
          ChatMessage(id: 4, kind: ChatKind.error, content: 'HTTP 500'),
        ];

        final String markdown = buildConversationMarkdown(
          messages,
          exportedAt: DateTime(2027, 1, 2, 3, 4),
        );

        expect(markdown, startsWith('# Controller 对话导出\n'));
        expect(markdown, contains('导出时间：2027-01-02 03:04'));
        expect(markdown, contains('## 用户'));
        expect(markdown, contains('请阅读文件'));
        expect(markdown, contains('### 附件：demo.md'));
        expect(markdown, contains('````text\n包含 ``` 代码围栏\n````'));
        expect(markdown, contains('## 助手'));
        expect(markdown, contains('### 思考过程'));
        expect(markdown, contains('先分析'));
        expect(markdown, contains('> 已停止生成'));
        expect(markdown, contains('## 错误'));
        expect(markdown, contains('HTTP 500'));
      },
    );
  });
}
