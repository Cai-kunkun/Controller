import 'workspace_file_api.dart';

/// Web 等没有本地文件系统的平台使用的占位实现。
class UnsupportedWorkspaceFileService implements WorkspaceFileService {
  const UnsupportedWorkspaceFileService();

  Never _unsupported() {
    throw const WorkspaceFileException('当前平台不支持直接读写本地工作区文件');
  }

  @override
  Future<WorkspaceListResult> listTree(
    String rootPath, {
    String relativePath = '.',
    int maxDepth = 2,
    int maxEntries = 400,
  }) async {
    _unsupported();
  }

  @override
  Future<WorkspaceReadResult> readText(
    String rootPath,
    String relativePath, {
    int startLine = 1,
    int? endLine,
  }) async {
    _unsupported();
  }

  @override
  Future<String> readWholeText(String rootPath, String relativePath) async {
    _unsupported();
  }

  @override
  Future<int> writeText(
    String rootPath,
    String relativePath,
    String content,
  ) async {
    _unsupported();
  }

  @override
  Future<int> editText(
    String rootPath,
    String relativePath, {
    required String oldString,
    required String newString,
    bool replaceAll = false,
  }) async {
    _unsupported();
  }

  @override
  Future<List<WorkspaceSearchMatch>> searchText(
    String rootPath,
    String query, {
    String relativePath = '.',
    String? glob,
    int maxMatches = 100,
  }) async {
    _unsupported();
  }
}

WorkspaceFileService createWorkspaceFileService() =>
    const UnsupportedWorkspaceFileService();
