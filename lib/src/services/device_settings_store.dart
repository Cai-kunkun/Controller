import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/settings.dart';
import 'settings_store.dart';

/// 设备端配置存储。
///
/// Base URL、模型名、思考等级与上下文长度存入平台偏好设置；API Key 优先写入系统安全存储：
/// Android 走 Keystore，iOS/macOS 走 Keychain，Windows 走 Windows 凭据保护，
/// Linux 走 libsecret。若系统安全存储不可用，则退回偏好设置保存并在文档中说明风险。
class DeviceSettingsStore implements SettingsStore {
  DeviceSettingsStore({FlutterSecureStorage? secure})
    : _secure = secure ?? const FlutterSecureStorage();

  static const String _kBaseUrl = 'llm_chat.base_url';
  static const String _kModel = 'llm_chat.model';
  static const String _kReasoningEffort = 'llm_chat.reasoning_effort';
  static const String _kContextLength = 'llm_chat.context_length';
  static const String _kApiKey = 'llm_chat.api_key';
  static const String _kApiKeyFallback = 'llm_chat.api_key_fallback';

  final FlutterSecureStorage _secure;

  @override
  Future<Settings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final base = prefs.getString(_kBaseUrl);
    final model = prefs.getString(_kModel);
    String? apiKey;
    try {
      apiKey = await _secure.read(key: _kApiKey);
    } catch (_) {
      apiKey = null;
    }
    apiKey ??= prefs.getString(_kApiKeyFallback);
    return Settings(
      baseUrl: (base == null || base.isEmpty)
          ? Settings.defaults.baseUrl
          : base,
      model: (model == null || model.isEmpty) ? Settings.defaults.model : model,
      apiKey: apiKey ?? '',
      reasoningEffort: ReasoningEffort.fromStorage(
        prefs.getString(_kReasoningEffort),
      ),
      contextLength: _readContextLength(prefs.get(_kContextLength)),
    );
  }

  @override
  Future<void> save(Settings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBaseUrl, settings.baseUrl);
    await prefs.setString(_kModel, settings.model);
    await prefs.setString(_kReasoningEffort, settings.reasoningEffort.name);
    await prefs.setInt(_kContextLength, settings.contextLength);

    if (settings.apiKey.isEmpty) {
      try {
        await _secure.delete(key: _kApiKey);
      } catch (_) {
        // 安全存储不可用时忽略删除错误
      }
      await prefs.remove(_kApiKeyFallback);
      return;
    }

    var storedSecurely = false;
    try {
      await _secure.write(key: _kApiKey, value: settings.apiKey);
      storedSecurely = true;
    } catch (_) {
      storedSecurely = false;
    }
    if (storedSecurely) {
      await prefs.remove(_kApiKeyFallback);
    } else {
      await prefs.setString(_kApiKeyFallback, settings.apiKey);
    }
  }

  /// 读取自定义上下文长度；兼容早期版本保存的枚举名称。
  static int _readContextLength(Object? raw) {
    if (raw is int) {
      return raw > 0 ? raw : Settings.defaultContextLength;
    }
    if (raw is String) {
      const Map<String, int> legacy = <String, int>{
        'k4': 4096,
        'k8': 8192,
        'k16': 16384,
        'k32': 32768,
        'k64': 65536,
        'k128': 131072,
      };
      final int? migrated = legacy[raw];
      if (migrated != null) return migrated;
      final int? parsed = int.tryParse(raw);
      if (parsed != null && parsed > 0) return parsed;
    }
    return Settings.defaultContextLength;
  }
}
