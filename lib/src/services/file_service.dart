import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import '../models/chat_models.dart';

/// 打开文本文件的结果：成功读取的文件与逐个文件的错误说明。
class OpenTextFilesResult {
  const OpenTextFilesResult({required this.files, required this.errors});

  final List<TextFileData> files;
  final List<String> errors;
}

/// 从本地读取的文本文件。
class TextFileData {
  const TextFileData({
    required this.name,
    required this.path,
    required this.content,
    required this.byteLength,
  });

  final String name;
  final String? path;
  final String content;
  final int byteLength;

  ChatAttachment toChatAttachment() {
    return ChatAttachment(name: name, content: content, byteLength: byteLength);
  }
}

/// 成功写入的文本文件信息。
class SavedTextFile {
  const SavedTextFile({required this.name, required this.path});

  final String name;
  final String? path;
}

class FileOperationException implements Exception {
  const FileOperationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 文件读写抽象，便于界面测试与在不同平台替换实现。
abstract class FileService {
  /// 打开系统文件选择器并读取所选文本文件。
  Future<OpenTextFilesResult> pickTextFiles();

  /// 打开系统目录选择器并返回所选文件夹路径；用户取消时返回 `null`。
  Future<String?> pickDirectory();

  /// 保存文本内容；`existingPath` 为空或 `saveAs` 为真时弹出保存位置对话框。
  ///
  /// 用户取消对话框时返回 `null`。
  Future<SavedTextFile?> saveText({
    String? existingPath,
    required String suggestedName,
    required String content,
    bool saveAs = false,
  });
}

/// 单文件最大字节数，避免误选超大文件拖慢界面与请求。
const int maxTextFileBytes = 1024 * 1024;

/// 校验并解码文本文件内容。
String decodeTextBytes(Uint8List bytes, String name) {
  if (bytes.length > maxTextFileBytes) {
    throw FileOperationException('$name：文件超过 1 MB 限制');
  }
  if (bytes.contains(0)) {
    throw FileOperationException('$name：看起来是二进制文件，无法作为文本打开');
  }
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    throw FileOperationException('$name：不是有效的 UTF-8 文本');
  }
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  int control = 0;
  for (final int rune in text.runes) {
    if (rune < 0x20 && rune != 0x09 && rune != 0x0A && rune != 0x0D) {
      control++;
    }
  }
  if (text.isNotEmpty && control / text.runes.length > 0.02) {
    throw FileOperationException('$name：看起来是二进制文件，无法作为文本打开');
  }
  return text;
}

/// 基于官方 `file_selector` 的跨平台文件服务。
class DeviceFileService implements FileService {
  const DeviceFileService();

  @override
  Future<String?> pickDirectory() async {
    try {
      final String? path = await getDirectoryPath();
      if (path == null || path.trim().isEmpty) return null;
      return path.trim();
    } catch (e) {
      throw FileOperationException('无法打开文件夹选择器：$e');
    }
  }

  @override
  Future<OpenTextFilesResult> pickTextFiles() async {
    final List<XFile> picked;
    try {
      picked = await openFiles();
    } catch (e) {
      throw FileOperationException('无法打开文件选择器：$e');
    }
    final List<TextFileData> files = <TextFileData>[];
    final List<String> errors = <String>[];
    for (final XFile file in picked) {
      final String name = file.name.trim().isEmpty ? '未命名.txt' : file.name;
      try {
        final int length = await file.length();
        if (length > maxTextFileBytes) {
          throw FileOperationException('$name：文件超过 1 MB 限制');
        }
        final Uint8List bytes = await file.readAsBytes();
        final String content = decodeTextBytes(bytes, name);
        files.add(
          TextFileData(
            name: name,
            path: file.path.trim().isEmpty ? null : file.path,
            content: content,
            byteLength: bytes.length,
          ),
        );
      } on FileOperationException catch (e) {
        errors.add(e.message);
      } catch (_) {
        errors.add('$name：读取失败');
      }
    }
    return OpenTextFilesResult(files: files, errors: errors);
  }

  @override
  Future<SavedTextFile?> saveText({
    String? existingPath,
    required String suggestedName,
    required String content,
    bool saveAs = false,
  }) async {
    final String fileName = _normalizeFileName(suggestedName);
    String? targetPath;
    if (!saveAs && existingPath != null && existingPath.isNotEmpty) {
      targetPath = existingPath;
    } else {
      try {
        final FileSaveLocation? location = await getSaveLocation(
          suggestedName: fileName,
        );
        if (location == null) return null;
        targetPath = location.path;
      } catch (e) {
        throw FileOperationException('无法打开保存对话框：$e');
      }
    }
    try {
      final XFile output = XFile.fromData(
        Uint8List.fromList(utf8.encode(content)),
        name: fileName,
        mimeType: 'text/plain',
      );
      await output.saveTo(targetPath);
    } catch (e) {
      throw FileOperationException('保存失败：$e');
    }
    return SavedTextFile(
      name: fileName,
      path: targetPath.isEmpty ? null : targetPath,
    );
  }

  static String _normalizeFileName(String name) {
    String trimmed = name.trim();
    if (trimmed.isEmpty) return '未命名.txt';
    final int slash = trimmed.lastIndexOf(RegExp(r'[/\\]'));
    if (slash >= 0) trimmed = trimmed.substring(slash + 1);
    if (trimmed.isEmpty) return '未命名.txt';
    if (!trimmed.contains('.')) trimmed = '$trimmed.txt';
    return trimmed;
  }
}
