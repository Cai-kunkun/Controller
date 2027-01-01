import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/workspace_models.dart';

/// 工作区、会话与活动选择状态的持久化抽象。
abstract class WorkspaceStore {
  /// 读取持久化状态；没有保存过或数据损坏时返回 null。
  Future<WorkspaceState?> load();

  Future<void> save(WorkspaceState state);
}

/// 设备端实现：把工作区与会话快照以 JSON 字符串保存到 shared_preferences。
class DeviceWorkspaceStore implements WorkspaceStore {
  DeviceWorkspaceStore({this.key = 'llm_chat.workspace_state_v1'});

  static const String defaultKey = 'llm_chat.workspace_state_v1';

  final String key;

  @override
  Future<WorkspaceState?> load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(key);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return WorkspaceState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(WorkspaceState state) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(state.toJson()));
  }
}
