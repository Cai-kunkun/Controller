import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/models/settings.dart';
import 'package:llm_chat_flutter/src/services/device_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
    'persists reasoning effort and custom context length with settings',
    () async {
      final DeviceSettingsStore store = DeviceSettingsStore();
      const Settings input = Settings(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test-key',
        model: 'mock-model',
        reasoningEffort: ReasoningEffort.high,
        contextLength: 20000,
      );

      await store.save(input);
      final Settings loaded = await store.load();

      expect(loaded.baseUrl, input.baseUrl);
      expect(loaded.model, input.model);
      expect(loaded.apiKey, input.apiKey);
      expect(loaded.reasoningEffort, ReasoningEffort.high);
      expect(loaded.contextLength, 20000);
    },
  );

  test('migrates legacy enum context length names', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'llm_chat.context_length': 'k64',
    });
    final DeviceSettingsStore store = DeviceSettingsStore();

    final Settings loaded = await store.load();
    expect(loaded.contextLength, 65536);
  });

  test(
    'falls back to defaults for missing or invalid stored options',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'llm_chat.reasoning_effort': 'unknown',
        'llm_chat.context_length': -5,
      });
      final DeviceSettingsStore store = DeviceSettingsStore();

      final Settings loaded = await store.load();
      expect(loaded.reasoningEffort, ReasoningEffort.auto);
      expect(loaded.contextLength, Settings.defaultContextLength);
    },
  );
}
