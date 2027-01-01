import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/screens/files_screen.dart';
import 'package:llm_chat_flutter/src/services/file_service.dart';
import 'package:llm_chat_flutter/src/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  void setSurface(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget wrap(FakeFileService service) {
    return MaterialApp(
      theme: buildAppTheme(),
      home: FilesScreen(fileService: service),
    );
  }

  OpenTextFilesResult singleFile() {
    const String content = '# 原始内容';
    return OpenTextFilesResult(
      files: <TextFileData>[
        TextFileData(
          name: 'notes.md',
          path: 'C:/docs/notes.md',
          content: content,
          byteLength: utf8.encode(content).length,
        ),
      ],
      errors: const <String>[],
    );
  }

  testWidgets(
    'opens, edits, saves, saves as, and confirms discarding dirty files',
    (WidgetTester tester) async {
      setSurface(tester, const Size(1200, 800));
      final FakeFileService service = FakeFileService()
        ..nextOpen = singleFile();

      await tester.pumpWidget(wrap(service));
      expect(find.text('还没有打开文件'), findsOneWidget);

      await tester.tap(find.byKey(filesOpenActionKey));
      await tester.pumpAndSettle();

      final TextField editor = tester.widget<TextField>(
        find.byKey(filesEditorFieldKey),
      );
      expect(editor.controller!.text, '# 原始内容');
      expect(find.text('notes.md'), findsWidgets);
      expect(find.text('C:/docs/notes.md'), findsOneWidget);

      await tester.enterText(find.byKey(filesEditorFieldKey), '更新后的内容');
      await tester.pump();
      expect(find.text('未保存'), findsOneWidget);
      expect(find.text('有未保存更改'), findsOneWidget);

      await tester.tap(find.byKey(filesSaveButtonKey));
      await tester.pumpAndSettle();
      expect(service.saveCalls, hasLength(1));
      expect(service.saveCalls.last.existingPath, 'C:/docs/notes.md');
      expect(service.saveCalls.last.suggestedName, 'notes.md');
      expect(service.saveCalls.last.content, '更新后的内容');
      expect(service.saveCalls.last.saveAs, isFalse);
      expect(find.text('未保存'), findsNothing);
      expect(find.textContaining('已保存：notes.md'), findsOneWidget);

      await tester.enterText(find.byKey(filesEditorFieldKey), '再次修改');
      await tester.pump();
      await tester.tap(find.byKey(filesSaveAsButtonKey));
      await tester.pumpAndSettle();
      expect(service.saveCalls, hasLength(2));
      expect(service.saveCalls.last.saveAs, isTrue);
      expect(service.saveCalls.last.existingPath, isNull);
      expect(service.saveCalls.last.content, '再次修改');
      expect(find.text('C:/fake/notes.md'), findsOneWidget);
      expect(find.textContaining('已另存为：notes.md'), findsOneWidget);

      await tester.enterText(find.byKey(filesEditorFieldKey), '待放弃的修改');
      await tester.pump();
      await tester.tap(find.byTooltip('关闭文件'));
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的更改？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byKey(filesEditorFieldKey), findsOneWidget);

      await tester.tap(find.byTooltip('关闭文件'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('放弃更改'));
      await tester.pumpAndSettle();
      expect(find.text('还没有打开文件'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'creates a new file, reports empty attachments, and handles picker errors',
    (WidgetTester tester) async {
      setSurface(tester, const Size(1200, 800));
      final FakeFileService service = FakeFileService()..throwOnPick = true;

      await tester.pumpWidget(wrap(service));
      await tester.tap(find.byKey(filesOpenActionKey));
      await tester.pumpAndSettle();
      expect(find.text('无法打开文件选择器'), findsOneWidget);

      await tester.tap(find.byKey(filesNewActionKey));
      await tester.pumpAndSettle();
      expect(find.byKey(filesEditorFieldKey), findsOneWidget);
      expect(find.text('尚未保存到本地'), findsOneWidget);

      await tester.tap(find.byKey(filesAttachToChatKey));
      await tester.pumpAndSettle();
      expect(find.text('文件内容为空，无法添加到对话'), findsOneWidget);

      await tester.enterText(
        find.byKey(filesEditorFieldKey),
        'hello controller',
      );
      await tester.pump();
      await tester.tap(find.byKey(filesSaveButtonKey));
      await tester.pumpAndSettle();
      expect(service.saveCalls, hasLength(1));
      expect(service.saveCalls.single.existingPath, isNull);
      expect(service.saveCalls.single.suggestedName, '未命名-1.txt');
      expect(service.saveCalls.single.content, 'hello controller');
      expect(find.text('C:/fake/未命名-1.txt'), findsOneWidget);
      expect(find.text('未保存'), findsNothing);
    },
  );

  testWidgets('compact file screen keeps editor and actions usable', (
    WidgetTester tester,
  ) async {
    setSurface(tester, const Size(390, 844));
    final FakeFileService service = FakeFileService()..nextOpen = singleFile();

    await tester.pumpWidget(wrap(service));
    await tester.tap(find.byKey(filesOpenActionKey));
    await tester.pumpAndSettle();

    expect(find.byKey(filesEditorFieldKey), findsOneWidget);
    expect(find.byKey(filesSaveButtonKey), findsOneWidget);
    expect(find.byKey(filesSaveAsButtonKey), findsOneWidget);
    expect(find.byKey(filesAttachToChatKey), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byKey(filesEditorFieldKey), 'compact edit');
    await tester.pump();
    await tester.tap(find.byKey(filesSaveButtonKey));
    await tester.pumpAndSettle();
    expect(service.saveCalls.single.content, 'compact edit');
    expect(tester.takeException(), isNull);
  });
}
