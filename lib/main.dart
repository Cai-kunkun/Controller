import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/models/settings.dart';
import 'src/models/workspace_models.dart';
import 'src/services/device_settings_store.dart';
import 'src/services/workspace_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = DeviceSettingsStore();
  Settings initial;
  try {
    initial = await store.load();
  } catch (_) {
    initial = Settings.defaults;
  }
  final WorkspaceStore workspaceStore = DeviceWorkspaceStore();
  WorkspaceState? initialWorkspaces;
  try {
    initialWorkspaces = await workspaceStore.load();
  } catch (_) {
    initialWorkspaces = null;
  }
  runApp(
    ControllerApp(
      store: store,
      initialSettings: initial,
      workspaceStore: workspaceStore,
      initialWorkspaceState: initialWorkspaces,
    ),
  );
}
