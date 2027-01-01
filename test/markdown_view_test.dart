import 'package:flutter/services.dart' show MethodCall, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/theme.dart';
import 'package:llm_chat_flutter/src/widgets/markdown_view.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MethodCall> clipboardCalls;

  const String sample = r'''
# 一级标题

## 二级标题

普通段落包含 **粗体**、*斜体*、~~删除线~~、`inlineCode` 和 [Example](https://example.com/docs)。

> 引用第一层
> > 嵌套引用

- 无序项目
- 普通列表项包含 **粗体** 和 `code`。
- [x] 已完成任务
- [ ] 未完成任务
  - 嵌套项目

1. 第一项
2. 第二项

| 名称 | 数值 |
| :--- | ---: |
| alpha | 42 |

---

```dart
void main() {
  print('hello');
}
```

![替代文本](data:image/png;base64,not-valid)

> [!NOTE]
> 提示内容

脚注内容[^1]。

[^1]: 脚注正文。
''';

  setUp(() {
    clipboardCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall call,
        ) async {
          clipboardCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Widget wrap(Widget child, {bool selectable = true}) {
    return MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: selectable ? SelectionArea(child: child) : child,
        ),
      ),
    );
  }

  testWidgets('renders headings, inline styles, lists, task lists and quotes', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(const MarkdownView(data: sample)));
    await tester.pump();

    expect(find.text('一级标题'), findsOneWidget);
    expect(find.text('二级标题'), findsOneWidget);
    expect(find.textContaining('普通段落包含 粗体'), findsOneWidget);
    expect(find.textContaining('斜体'), findsOneWidget);
    expect(find.textContaining('删除线'), findsOneWidget);
    expect(find.textContaining('inlineCode'), findsOneWidget);
    expect(find.textContaining('引用第一层'), findsOneWidget);
    expect(find.textContaining('嵌套引用'), findsOneWidget);
    expect(find.textContaining('无序项目'), findsOneWidget);
    expect(find.textContaining('普通列表项包含 粗体'), findsOneWidget);
    expect(find.textContaining('已完成任务'), findsOneWidget);
    expect(find.textContaining('未完成任务'), findsOneWidget);
    expect(find.textContaining('嵌套项目'), findsOneWidget);
    expect(find.textContaining('第一项'), findsOneWidget);
    expect(find.textContaining('第二项'), findsOneWidget);
    expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank_rounded), findsOneWidget);
  });

  testWidgets(
    'renders tables, alerts, footnotes, horizontal rules and code blocks',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrap(const MarkdownView(data: sample)));
      await tester.pump();

      expect(find.byType(Table), findsOneWidget);
      expect(find.text('alpha'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('提示'), findsOneWidget);
      expect(find.textContaining('提示内容'), findsOneWidget);
      expect(find.text('脚注'), findsOneWidget);
      expect(find.textContaining('脚注正文'), findsOneWidget);
      expect(find.byType(Divider), findsWidgets);

      expect(find.text('dart'), findsOneWidget);
      expect(find.textContaining("print('hello')"), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      await tester.ensureVisible(find.text('复制'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();
      expect(find.text('已复制'), findsOneWidget);
      expect(find.text('代码已复制'), findsOneWidget);
      final MethodCall copyCall = clipboardCalls.firstWhere(
        (MethodCall call) => call.method == 'Clipboard.setData',
      );
      expect(
        (copyCall.arguments as Map<Object?, Object?>)['text'],
        contains("print('hello')"),
      );
    },
  );

  testWidgets(
    'falls back for invalid images and opens safe links through callback',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final List<Uri> opened = <Uri>[];
      await tester.pumpWidget(
        wrap(
          MarkdownView(
            data: sample,
            onOpenLink: (Uri uri) async => opened.add(uri),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('图片无法显示'), findsOneWidget);
      await tester.tapOnText(find.textRange.ofSubstring('Example'));
      await tester.pump();
      expect(opened, <Uri>[Uri.parse('https://example.com/docs')]);
      expect(tester.takeException(), isNull);
    },
  );
}
