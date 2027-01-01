import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/services/workspace_file_api.dart';
import 'package:llm_chat_flutter/src/services/workspace_file_service_io.dart';

void main() {
  late Directory temp;
  const IoWorkspaceFileService service = IoWorkspaceFileService();

  setUp(() {
    temp = Directory.systemTemp.createTempSync('controller_ws_test_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('normalizeWorkspaceRelativePath normalizes and rejects escapes', () {
    expect(normalizeWorkspaceRelativePath('.', allowRoot: true), '.');
    expect(
      normalizeWorkspaceRelativePath('./lib\\src//a.dart'),
      'lib/src/a.dart',
    );
    expect(
      () => normalizeWorkspaceRelativePath('lib/../../secret.txt'),
      throwsA(isA<WorkspaceFileException>()),
    );
    expect(
      () => normalizeWorkspaceRelativePath(r'C:\Windows\win.ini'),
      throwsA(isA<WorkspaceFileException>()),
    );
    expect(
      () => normalizeWorkspaceRelativePath('/etc/passwd'),
      throwsA(isA<WorkspaceFileException>()),
    );
  });

  test('writes, reads line ranges, edits and rejects traversal', () async {
    await service.writeText(
      temp.path,
      'lib/demo.dart',
      'void main() {\n  print("hi");\n}\n',
    );
    expect(File('${temp.path}/lib/demo.dart').existsSync(), isTrue);

    final WorkspaceReadResult all = await service.readText(
      temp.path,
      'lib/demo.dart',
    );
    expect(all.totalLines, 3);
    expect(all.content, contains('print("hi")'));
    expect(all.startLine, 1);
    expect(all.endLine, 3);
    expect(all.truncated, isFalse);

    final WorkspaceReadResult line2 = await service.readText(
      temp.path,
      'lib/demo.dart',
      startLine: 2,
      endLine: 2,
    );
    expect(line2.content, '  print("hi");');
    expect(line2.startLine, 2);
    expect(line2.endLine, 2);
    expect(
      await service.readWholeText(temp.path, 'lib/demo.dart'),
      'void main() {\n  print("hi");\n}\n',
    );

    expect(
      await service.editText(
        temp.path,
        'lib/demo.dart',
        oldString: 'print("hi")',
        newString: 'print("hello")',
      ),
      1,
    );
    expect(
      File('${temp.path}/lib/demo.dart').readAsStringSync(),
      contains('print("hello")'),
    );

    await service.writeText(temp.path, 'repeat.txt', 'foo\nfoo\nbar\n');
    await expectLater(
      service.editText(
        temp.path,
        'repeat.txt',
        oldString: 'foo',
        newString: 'baz',
      ),
      throwsA(
        isA<WorkspaceFileException>().having(
          (WorkspaceFileException e) => e.message,
          'message',
          contains('出现 2 次'),
        ),
      ),
    );
    expect(
      await service.editText(
        temp.path,
        'repeat.txt',
        oldString: 'foo',
        newString: 'baz',
        replaceAll: true,
      ),
      2,
    );
    expect(
      File('${temp.path}/repeat.txt').readAsStringSync(),
      'baz\nbaz\nbar\n',
    );
    await expectLater(
      service.editText(
        temp.path,
        'repeat.txt',
        oldString: 'not-there',
        newString: 'x',
      ),
      throwsA(isA<WorkspaceFileException>()),
    );

    await expectLater(
      service.writeText(temp.path, '../outside.txt', 'bad'),
      throwsA(isA<WorkspaceFileException>()),
    );
    await expectLater(
      service.readText(temp.path, '../outside.txt'),
      throwsA(isA<WorkspaceFileException>()),
    );
    await expectLater(
      service.readText(temp.path, 'missing.txt'),
      throwsA(isA<WorkspaceFileException>()),
    );
    expect(File('${temp.parent.path}/outside.txt').existsSync(), isFalse);
  });

  test(
    'lists directory tree with depth limit, skipping heavy directories',
    () async {
      await service.writeText(temp.path, 'lib/src/a.dart', 'a');
      await service.writeText(temp.path, 'lib/src/b.dart', 'b');
      await service.writeText(temp.path, 'README.md', '# hi');
      await service.writeText(temp.path, 'build/generated.txt', 'skip me');

      final WorkspaceListResult result = await service.listTree(
        temp.path,
        maxDepth: 2,
      );
      final List<String> paths = result.entries
          .map((WorkspaceEntry e) => e.path)
          .toList();
      expect(paths, contains('lib'));
      expect(paths, contains('lib/src'));
      expect(paths, contains('README.md'));
      expect(paths.any((String p) => p.startsWith('build')), isFalse);
      expect(paths.any((String p) => p.startsWith('lib/src/')), isFalse);
      expect(result.truncated, isFalse);

      final WorkspaceListResult sub = await service.listTree(
        temp.path,
        relativePath: 'lib',
        maxDepth: 2,
      );
      expect(
        sub.entries.map((WorkspaceEntry e) => e.path).toList(),
        containsAll(<String>['lib/src', 'lib/src/a.dart', 'lib/src/b.dart']),
      );

      final WorkspaceListResult limited = await service.listTree(
        temp.path,
        maxEntries: 1,
      );
      expect(limited.entries, hasLength(1));
      expect(limited.truncated, isTrue);
    },
  );

  test('searches text with path and glob filters and skips builds', () async {
    await service.writeText(
      temp.path,
      'lib/a.dart',
      'Hello World\nhello again\n',
    );
    await service.writeText(temp.path, 'lib/b.txt', 'nothing here\n');
    await service.writeText(temp.path, 'notes.md', 'hello markdown\n');
    await service.writeText(temp.path, 'build/c.dart', 'hello generated\n');
    File('${temp.path}/binary.bin').writeAsBytesSync(<int>[0, 1, 2, 3]);

    final List<WorkspaceSearchMatch> all = await service.searchText(
      temp.path,
      'hello',
    );
    expect(all, hasLength(3));
    expect(
      all.map((WorkspaceSearchMatch m) => '${m.path}:${m.line}').toList(),
      containsAll(<String>['lib/a.dart:1', 'lib/a.dart:2', 'notes.md:1']),
    );

    final List<WorkspaceSearchMatch> dartOnly = await service.searchText(
      temp.path,
      'hello',
      glob: '*.dart',
    );
    expect(dartOnly.map((WorkspaceSearchMatch m) => m.path).toSet(), <String>{
      'lib/a.dart',
    });

    final List<WorkspaceSearchMatch> scoped = await service.searchText(
      temp.path,
      'hello',
      relativePath: 'lib',
    );
    expect(
      scoped.every((WorkspaceSearchMatch m) => m.path.startsWith('lib/')),
      isTrue,
    );
    expect(await service.searchText(temp.path, 'zzz-not-found'), isEmpty);
  });

  test('write and read handle binary and oversized files safely', () async {
    await service.writeText(temp.path, 'empty.txt', '');
    final WorkspaceReadResult empty = await service.readText(
      temp.path,
      'empty.txt',
    );
    expect(empty.totalLines, 0);
    expect(empty.content, isEmpty);

    File('${temp.path}/binary.bin').writeAsBytesSync(<int>[0, 1, 2, 3]);
    await expectLater(
      service.readText(temp.path, 'binary.bin'),
      throwsA(isA<WorkspaceFileException>()),
    );

    File('${temp.path}/big.txt')
        .writeAsBytesSync(utf8.encode('a' * (1024 * 1024 + 1)));
    await expectLater(
      service.readText(temp.path, 'big.txt'),
      throwsA(isA<WorkspaceFileException>()),
    );
  });
}
