import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/models/settings.dart';
import 'src/services/device_settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = DeviceSettingsStore();
  Settings initial;
  try {
    initial = await store.load();
  } catch (_) {
    initial = Settings.defaults;
  }
  runApp(ControllerApp(store: store, initialSettings: initial));
}
