import 'package:flutter_test/flutter_test.dart';
import 'package:llm_chat_flutter/src/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Material You theme', () {
    test('light theme uses MD3 color roles, Google Sans Flex and Expressive buttons', () {
      final ThemeData theme = buildAppTheme();

      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.brightness, Brightness.light);
      expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
      expect(theme.colorScheme.primary, isNot(theme.colorScheme.surface));
      expect(
        theme.colorScheme.primaryContainer,
        isNot(theme.colorScheme.surface),
      );

      expect(theme.textTheme.bodyLarge?.fontFamily, appFontFamily);
      expect(theme.textTheme.titleLargeEmphasized, isNotNull);
      expect(theme.textTheme.titleLargeEmphasized?.fontFamily, appFontFamily);
      expect(
        theme.textTheme.bodyLarge?.fontFamilyFallback,
        contains('Microsoft YaHei UI'),
      );

      expect(theme.filledButtonTheme.variant, StyleVariant.material3Expressive);
      expect(theme.iconButtonTheme.variant, StyleVariant.material3Expressive);
      expect(theme.textButtonTheme.variant, StyleVariant.material3Expressive);
      expect(
        theme.outlinedButtonTheme.variant,
        StyleVariant.material3Expressive,
      );

      expect(theme.cardTheme.elevation, 0);
      expect(theme.inputDecorationTheme.filled, isTrue);
      expect(theme.bottomSheetTheme.showDragHandle, isTrue);
    });

    test('dark theme uses a dark scheme with tonal surface containers', () {
      final ThemeData theme = buildAppTheme(brightness: Brightness.dark);

      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
      expect(
        theme.colorScheme.surfaceContainerLow,
        isNot(theme.colorScheme.surface),
      );
      expect(theme.textTheme.titleLargeEmphasized, isNotNull);
      expect(theme.textTheme.titleLargeEmphasized?.fontFamily, appFontFamily);
    });

    test('seed schemes generate distinct light and dark palettes', () {
      final ColorScheme light = buildSeedScheme(Brightness.light);
      final ColorScheme dark = buildSeedScheme(Brightness.dark);

      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.primary, isNot(dark.primary));
      expect(light.onPrimary, isNot(dark.onPrimary));
      expect(light.surface, isNot(dark.surface));
    });
  });
}
