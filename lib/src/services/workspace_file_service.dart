import 'workspace_file_api.dart';
import 'workspace_file_service_stub.dart'
    if (dart.library.io) 'workspace_file_service_io.dart'
    as impl;

export 'workspace_file_api.dart';

/// 按平台创建本地工作区文件服务：IO 平台使用 dart:io，Web 使用不支持提示实现。
WorkspaceFileService createWorkspaceFileService() {
  return impl.createWorkspaceFileService();
}
