import '../models/settings.dart';

/// 配置持久化抽象，生产环境使用设备存储，测试中可注入内存实现。
abstract class SettingsStore {
  Future<Settings> load();
  Future<void> save(Settings settings);
}
