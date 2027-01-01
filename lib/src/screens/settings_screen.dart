import 'dart:async';

import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../models/settings.dart';
import '../state/chat_controller.dart';
import '../theme.dart';

const Key settingsBaseUrlFieldKey = ValueKey<String>('settings-base-url');
const Key settingsApiKeyFieldKey = ValueKey<String>('settings-api-key');
const Key settingsModelFieldKey = ValueKey<String>('settings-model');
const Key settingsReasoningEffortFieldKey = ValueKey<String>(
  'settings-reasoning-effort',
);
const Key settingsContextLengthFieldKey = ValueKey<String>(
  'settings-context-length',
);
const Key settingsSaveButtonKey = ValueKey<String>('settings-save-button');

/// 独立设置页面：连接信息、模型、思考等级、自定义上下文长度与显式保存配置。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final ChatController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _baseCtrl;
  late final TextEditingController _keyCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _contextCtrl;
  bool _obscureKey = true;
  bool _saving = false;
  bool _saved = false;
  String? _contextError;

  ChatController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    final Settings s = _c.settings;
    _baseCtrl = TextEditingController(text: s.baseUrl);
    _keyCtrl = TextEditingController(text: s.apiKey);
    _modelCtrl = TextEditingController(text: s.model);
    _contextCtrl = TextEditingController(text: s.contextLength.toString());
  }

  @override
  void dispose() {
    _baseCtrl.dispose();
    _keyCtrl.dispose();
    _modelCtrl.dispose();
    _contextCtrl.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (_saved) {
      setState(() => _saved = false);
    }
  }

  void _onContextChanged(String value) {
    final int? parsed = int.tryParse(value.trim());
    setState(() {
      _saved = false;
      _contextError = value.trim().isEmpty
          ? null
          : (parsed == null || parsed <= 0 ? '请输入大于 0 的整数' : null);
    });
    if (parsed != null && parsed > 0) {
      _c.updateSettings(contextLength: parsed);
    }
  }

  Future<void> _save() async {
    final int? tokens = int.tryParse(_contextCtrl.text.trim());
    if (tokens == null || tokens <= 0) {
      setState(() {
        _contextError = '请输入大于 0 的整数';
        _saved = false;
      });
      return;
    }
    setState(() {
      _saving = true;
      _contextError = null;
    });
    _c.updateSettings(
      baseUrl: _baseCtrl.text.trim(),
      apiKey: _keyCtrl.text.trim(),
      model: _modelCtrl.text.trim(),
      contextLength: tokens,
    );
    final bool ok = await _c.saveNow();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = ok;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '配置已保存' : '保存失败，请检查存储权限'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  TextField _input({
    required Key key,
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required ValueChanged<String> onChanged,
    bool obscure = false,
    bool url = false,
    Widget? suffix,
    TextInputAction action = TextInputAction.next,
  }) {
    final TextTheme texts = Theme.of(context).textTheme;
    return TextField(
      key: key,
      controller: controller,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: url ? TextInputType.url : TextInputType.text,
      textInputAction: action,
      onChanged: (String value) {
        _markDirty();
        onChanged(value);
      },
      style: texts.bodyLarge,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        suffixIcon: suffix,
      ),
    );
  }

  Widget _saveButton(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return FilledButton.icon(
      key: settingsSaveButtonKey,
      onPressed: _saving ? null : _save,
      icon: _saving
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.onPrimary,
              ),
            )
          : const Icon(Icons.save_outlined, size: 20),
      label: Text(_saving ? '正在保存…' : '保存配置'),
    );
  }

  Widget _savedIndicator(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.check_circle_outline_rounded,
          size: 18,
          color: theme.colorScheme.primary,
        ),
        const SizedBox(width: 6),
        Text(
          '配置已保存',
          style:
              (theme.textTheme.labelLargeEmphasized ??
                      theme.textTheme.labelLarge)
                  ?.copyWith(color: theme.colorScheme.primary),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '设置',
          style: (texts.titleLargeEmphasized ?? texts.titleLarge)?.copyWith(
            color: scheme.onSurface,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool compact = constraints.maxWidth < 600;
            final double horizontal = compact ? AppSpacing.lg : AppSpacing.xl;
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    horizontal,
                    AppSpacing.md,
                    horizontal,
                    AppSpacing.xxl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: AppRadii.largeAll,
                            ),
                            child: Icon(
                              Icons.settings_outlined,
                              size: 24,
                              color: scheme.onSecondaryContainer,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.lg),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '连接与模型',
                                  style:
                                      texts.titleLargeEmphasized ??
                                      texts.titleLarge,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '修改时自动保存，也可以点击下方「保存配置」立即写入并确认。',
                                  style: texts.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      Card.filled(
                        color: scheme.surfaceContainerLow,
                        child: Padding(
                          padding: EdgeInsets.all(compact ? AppSpacing.lg : 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _input(
                                key: settingsBaseUrlFieldKey,
                                controller: _baseCtrl,
                                label: 'Base URL',
                                hint: 'https://api.openai.com/v1',
                                icon: Icons.link_rounded,
                                url: true,
                                onChanged: (String v) =>
                                    _c.updateSettings(baseUrl: v),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _input(
                                key: settingsApiKeyFieldKey,
                                controller: _keyCtrl,
                                label: 'API Key',
                                hint: 'sk-...',
                                icon: Icons.key_rounded,
                                obscure: _obscureKey,
                                onChanged: (String v) =>
                                    _c.updateSettings(apiKey: v),
                                suffix: IconButton(
                                  tooltip: _obscureKey
                                      ? '显示 API Key'
                                      : '隐藏 API Key',
                                  onPressed: () => setState(
                                    () => _obscureKey = !_obscureKey,
                                  ),
                                  icon: Icon(
                                    _obscureKey
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    size: 20,
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _input(
                                key: settingsModelFieldKey,
                                controller: _modelCtrl,
                                label: '模型',
                                hint: 'gpt-4o-mini',
                                icon: Icons.smart_toy_outlined,
                                onChanged: (String v) =>
                                    _c.updateSettings(model: v),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              DropdownButtonFormField<ReasoningEffort>(
                                key: settingsReasoningEffortFieldKey,
                                initialValue: _c.settings.reasoningEffort,
                                isExpanded: true,
                                elevation: 2,
                                borderRadius: AppRadii.mediumAll,
                                dropdownColor: scheme.surfaceContainerHigh,
                                iconEnabledColor: scheme.onSurfaceVariant,
                                style: texts.bodyLarge?.copyWith(
                                  color: scheme.onSurface,
                                ),
                                decoration: const InputDecoration(
                                  labelText: '思考等级',
                                  prefixIcon: Icon(
                                    Icons.psychology_alt_outlined,
                                    size: 20,
                                  ),
                                  helperText:
                                      '自动时不发送 reasoning_effort，其他等级会发送对应值',
                                  helperMaxLines: 2,
                                ),
                                items: [
                                  for (final ReasoningEffort effort
                                      in ReasoningEffort.values)
                                    DropdownMenuItem<ReasoningEffort>(
                                      value: effort,
                                      child: Text(effort.label),
                                    ),
                                ],
                                onChanged: (ReasoningEffort? value) {
                                  if (value == null) return;
                                  _markDirty();
                                  _c.updateSettings(reasoningEffort: value);
                                },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextField(
                                key: settingsContextLengthFieldKey,
                                controller: _contextCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                textInputAction: TextInputAction.done,
                                style: texts.bodyLarge,
                                onChanged: _onContextChanged,
                                onSubmitted: (_) => unawaited(_save()),
                                decoration: InputDecoration(
                                  labelText: '上下文长度',
                                  hintText: '例如 32768',
                                  prefixIcon: const Icon(
                                    Icons.data_usage_rounded,
                                    size: 20,
                                  ),
                                  suffixText: 'tokens',
                                  helperText:
                                      '自由填写正整数；发送前按该 token 预算裁剪较早历史并保留当前消息',
                                  helperMaxLines: 2,
                                  errorText: _contextError,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      if (compact) ...[
                        if (_saved) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _savedIndicator(context),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                        SizedBox(
                          width: double.infinity,
                          child: _saveButton(context),
                        ),
                      ] else
                        Row(
                          children: [
                            Expanded(
                              child: _saved
                                  ? _savedIndicator(context)
                                  : Text(
                                      '配置会自动保存，也可以手动立即保存。',
                                      style: texts.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                            ),
                            const SizedBox(width: AppSpacing.lg),
                            _saveButton(context),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
