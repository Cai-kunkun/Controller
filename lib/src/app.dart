import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'app_config.dart';
import 'models/settings.dart';
import 'models/workspace_models.dart';
import 'screens/chat_screen.dart';
import 'services/llm_client.dart';
import 'services/settings_store.dart';
import 'services/workspace_store.dart';
import 'state/chat_controller.dart';
import 'theme.dart';

class ControllerApp extends StatefulWidget {
  const ControllerApp({
    super.key,
    required this.store,
    required this.initialSettings,
    this.client,
    this.workspaceStore,
    this.initialWorkspaceState,
  });

  final SettingsStore store;
  final Settings initialSettings;
  final LlmClient? client;
  final WorkspaceStore? workspaceStore;
  final WorkspaceState? initialWorkspaceState;

  @override
  State<ControllerApp> createState() => _ControllerAppState();
}

class _ControllerAppState extends State<ControllerApp> {
  late final ChatController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ChatController(
      client: widget.client ?? HttpLlmClient(),
      store: widget.store,
      settings: widget.initialSettings,
      workspaceStore: widget.workspaceStore,
      initialWorkspaceState: widget.initialWorkspaceState,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final ColorScheme light =
            lightDynamic ?? buildSeedScheme(Brightness.light);
        final ColorScheme dark =
            darkDynamic ?? buildSeedScheme(Brightness.dark);
        return MaterialApp(
          title: appDisplayName,
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(colorScheme: light),
          darkTheme: buildAppTheme(colorScheme: dark),
          themeMode: ThemeMode.system,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: ChatScreen(controller: _controller),
        );
      },
    );
  }
}
