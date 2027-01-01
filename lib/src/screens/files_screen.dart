import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../services/file_service.dart';
import '../theme.dart';

const Key filesOpenActionKey = ValueKey<String>('files-open-action');
const Key filesNewActionKey = ValueKey<String>('files-new-action');
const Key filesEditorFieldKey = ValueKey<String>('files-editor-field');
const Key filesSaveButtonKey = ValueKey<String>('files-save-button');
const Key filesSaveAsButtonKey = ValueKey<String>('files-save-as-button');
const Key filesAttachToChatKey = ValueKey<String>('files-attach-to-chat');

class _WorkspaceDocument {
  _WorkspaceDocument({
    required this.id,
    required this.name,
    this.path,
    required String content,
  }) : controller = TextEditingController(text: content),
       savedContent = content;

  final int id;
  String name;
  String? path;
  final TextEditingController controller;
  String savedContent;

  bool get isDirty => controller.text != savedContent;
  bool get isUntitled => path == null;
}

/// 独立文件页：打开本地文本文件、在线编辑、保存、另存为并添加到对话。
class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key, this.fileService, this.initialDocument});

  final FileService? fileService;

  /// 从工作区或其他入口直接打开的文件，打开后仍可编辑、保存或添加到对话。
  final TextFileData? initialDocument;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  late final FileService _service =
      widget.fileService ?? const DeviceFileService();
  final List<_WorkspaceDocument> _documents = <_WorkspaceDocument>[];
  int _nextId = 1;
  int? _selectedId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final TextFileData? initial = widget.initialDocument;
    if (initial != null) {
      final _WorkspaceDocument doc = _WorkspaceDocument(
        id: _nextId++,
        name: initial.name,
        path: initial.path,
        content: initial.content,
      );
      _documents.add(doc);
      _selectedId = doc.id;
    }
  }

  _WorkspaceDocument? get _current {
    if (_documents.isEmpty) return null;
    for (final _WorkspaceDocument doc in _documents) {
      if (doc.id == _selectedId) return doc;
    }
    return _documents.first;
  }

  @override
  void dispose() {
    for (final _WorkspaceDocument doc in _documents) {
      doc.controller.dispose();
    }
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> _openFiles() async {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final OpenTextFilesResult result = await _service.pickTextFiles();
      if (!mounted) return;
      for (final TextFileData file in result.files) {
        _WorkspaceDocument? existing;
        for (final _WorkspaceDocument doc in _documents) {
          if (doc.path != null && file.path != null && doc.path == file.path) {
            existing = doc;
            break;
          }
        }
        if (existing != null) {
          _selectedId = existing.id;
          continue;
        }
        final _WorkspaceDocument doc = _WorkspaceDocument(
          id: _nextId++,
          name: file.name,
          path: file.path,
          content: file.content,
        );
        _documents.add(doc);
        _selectedId = doc.id;
      }
      setState(() {});
      if (result.errors.isNotEmpty) {
        _showMessage(result.errors.take(3).join('\n'));
      }
    } on FileOperationException catch (e) {
      if (mounted) _showMessage(e.message);
    } catch (e) {
      if (mounted) _showMessage('打开文件失败：$e');
    }
  }

  void _newFile() {
    int index = 1;
    while (_documents.any(
      (_WorkspaceDocument d) => d.name == '未命名-$index.txt',
    )) {
      index++;
    }
    final _WorkspaceDocument doc = _WorkspaceDocument(
      id: _nextId++,
      name: '未命名-$index.txt',
      content: '',
    );
    setState(() {
      _documents.add(doc);
      _selectedId = doc.id;
    });
  }

  void _select(int id) {
    if (_selectedId == id) return;
    setState(() => _selectedId = id);
  }

  Future<void> _closeDocument(_WorkspaceDocument doc) async {
    if (doc.isDirty) {
      final bool? discard = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: const Text('放弃未保存的更改？'),
            content: Text('“${doc.name}”还有未保存的更改，关闭后这些更改将丢失。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('放弃更改'),
              ),
            ],
          );
        },
      );
      if (discard != true || !mounted) return;
    }
    setState(() {
      _documents.removeWhere((_WorkspaceDocument d) => d.id == doc.id);
      if (_selectedId == doc.id) {
        _selectedId = _documents.isEmpty ? null : _documents.first.id;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      doc.controller.dispose();
    });
  }

  Future<void> _saveCurrent({bool saveAs = false}) async {
    final _WorkspaceDocument? doc = _current;
    if (doc == null || _saving) return;
    setState(() => _saving = true);
    try {
      final SavedTextFile? saved = await _service.saveText(
        existingPath: saveAs ? null : doc.path,
        suggestedName: doc.name,
        content: doc.controller.text,
        saveAs: saveAs,
      );
      if (!mounted) return;
      if (saved == null) return;
      setState(() {
        doc.name = saved.name;
        doc.path = saved.path;
        doc.savedContent = doc.controller.text;
      });
      _showMessage(saveAs ? '已另存为：${saved.name}' : '已保存：${saved.name}');
    } on FileOperationException catch (e) {
      if (mounted) _showMessage(e.message);
    } catch (e) {
      if (mounted) _showMessage('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _attachToChat() {
    final _WorkspaceDocument? doc = _current;
    if (doc == null) return;
    final String content = doc.controller.text;
    if (content.trim().isEmpty) {
      _showMessage('文件内容为空，无法添加到对话');
      return;
    }
    Navigator.of(context).pop(
      ChatAttachment(
        name: doc.name,
        content: content,
        byteLength: utf8.encode(content).length,
      ),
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
          '文件',
          style: (texts.titleLargeEmphasized ?? texts.titleLarge)?.copyWith(
            color: scheme.onSurface,
          ),
        ),
        actions: [
          IconButton(
            key: filesOpenActionKey,
            tooltip: '打开文件',
            onPressed: () => unawaited(_openFiles()),
            icon: const Icon(Icons.file_open_outlined),
          ),
          IconButton(
            key: filesNewActionKey,
            tooltip: '新建文件',
            onPressed: _newFile,
            icon: const Icon(Icons.note_add_outlined),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: SafeArea(
        top: false,
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
                unawaited(_saveCurrent()),
            const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () =>
                unawaited(_saveCurrent()),
          },
          child: _documents.isEmpty
              ? _buildEmptyState(context)
              : LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final bool compact = constraints.maxWidth < 840;
                    final _WorkspaceDocument doc = _current!;
                    if (compact) {
                      return Column(
                        children: [
                          _buildDocumentTabs(context, doc),
                          Divider(height: 1, color: scheme.outlineVariant),
                          Expanded(
                            child: _buildEditor(context, doc, compact: true),
                          ),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 276,
                          child: _buildSidebar(context, doc),
                        ),
                        VerticalDivider(width: 1, color: scheme.outlineVariant),
                        Expanded(
                          child: _buildEditor(context, doc, compact: false),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 104,
              height: 104,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.folder_open_rounded,
                size: 44,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Text(
              '还没有打开文件',
              style: (texts.headlineSmallEmphasized ?? texts.headlineSmall)
                  ?.copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Text(
                '打开本地文本文件进行编辑并保存，或新建文件后直接把内容添加到对话。',
                textAlign: TextAlign.center,
                style: texts.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.55,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.md,
              children: [
                FilledButton.icon(
                  onPressed: () => unawaited(_openFiles()),
                  icon: const Icon(Icons.file_open_outlined, size: 20),
                  label: const Text('打开文件'),
                ),
                OutlinedButton.icon(
                  onPressed: _newFile,
                  icon: const Icon(Icons.note_add_outlined, size: 20),
                  label: const Text('新建文件'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              '支持 UTF-8 文本与代码文件，单文件不超过 1 MB',
              style: texts.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebar(BuildContext context, _WorkspaceDocument selected) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Text(
                  '已打开文件',
                  style: theme.textTheme.labelLargeEmphasized?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  '${_documents.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
              itemCount: _documents.length,
              separatorBuilder: (BuildContext context, int index) =>
                  const SizedBox(height: 4),
              itemBuilder: (BuildContext context, int index) {
                final _WorkspaceDocument doc = _documents[index];
                final bool isSelected = doc.id == selected.id;
                return Material(
                  color: isSelected
                      ? scheme.secondaryContainer
                      : Colors.transparent,
                  borderRadius: AppRadii.mediumAll,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _select(doc.id),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      child: Row(
                        children: [
                          Icon(
                            doc.isUntitled
                                ? Icons.insert_drive_file_outlined
                                : Icons.description_outlined,
                            size: 20,
                            color: isSelected
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  doc.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: isSelected
                                        ? scheme.onSecondaryContainer
                                        : scheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  doc.isDirty
                                      ? '有未保存更改'
                                      : doc.isUntitled
                                      ? '新文件'
                                      : '${doc.controller.text.length} 字符',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: isSelected
                                        ? scheme.onSecondaryContainer
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭文件',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => unawaited(_closeDocument(doc)),
                            icon: const Icon(Icons.close_rounded, size: 18),
                            color: isSelected
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentTabs(BuildContext context, _WorkspaceDocument selected) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          for (final _WorkspaceDocument doc in _documents) ...[
            InputChip(
              selected: doc.id == selected.id,
              showCheckmark: false,
              avatar: Icon(
                doc.isUntitled
                    ? Icons.insert_drive_file_outlined
                    : Icons.description_outlined,
                size: 16,
              ),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(
                  doc.isDirty ? '${doc.name} •' : doc.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              onSelected: (_) => _select(doc.id),
              onDeleted: () => unawaited(_closeDocument(doc)),
              deleteButtonTooltipMessage: '关闭文件',
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          IconButton(
            tooltip: '打开文件',
            visualDensity: VisualDensity.compact,
            onPressed: () => unawaited(_openFiles()),
            icon: Icon(Icons.add_rounded, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildEditor(
    BuildContext context,
    _WorkspaceDocument doc, {
    required bool compact,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final Widget header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                doc.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: texts.titleMediumEmphasized ?? texts.titleMedium,
              ),
            ),
            if (doc.isDirty)
              Padding(
                padding: const EdgeInsets.only(left: AppSpacing.sm),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: AppRadii.fullAll,
                  ),
                  child: Text(
                    '未保存',
                    style: texts.labelSmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            Icon(
              doc.isUntitled ? Icons.cloud_off_outlined : Icons.folder_outlined,
              size: 14,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                doc.path ?? '尚未保存到本地',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: texts.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );

    final Widget actions = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          key: filesSaveButtonKey,
          onPressed: _saving ? null : () => unawaited(_saveCurrent()),
          icon: _saving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.onPrimary,
                  ),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: const Text('保存'),
        ),
        OutlinedButton.icon(
          key: filesSaveAsButtonKey,
          onPressed: _saving
              ? null
              : () => unawaited(_saveCurrent(saveAs: true)),
          icon: const Icon(Icons.save_as_outlined, size: 18),
          label: const Text('另存为'),
        ),
        FilledButton.tonalIcon(
          key: filesAttachToChatKey,
          onPressed: _attachToChat,
          icon: const Icon(Icons.add_comment_outlined, size: 18),
          label: const Text('添加到对话'),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? AppSpacing.lg : 20,
            AppSpacing.md,
            compact ? AppSpacing.lg : 20,
            AppSpacing.md,
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: AppSpacing.md),
                    actions,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: header),
                    const SizedBox(width: AppSpacing.lg),
                    actions,
                  ],
                ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        Expanded(
          child: Padding(
            padding: EdgeInsets.all(compact ? AppSpacing.md : AppSpacing.lg),
            child: TextField(
              key: filesEditorFieldKey,
              controller: doc.controller,
              autofocus: true,
              expands: true,
              maxLines: null,
              minLines: null,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              autocorrect: false,
              enableSuggestions: false,
              style: TextStyle(
                fontFamily: appCodeFontFamily,
                fontFamilyFallback: appCodeFontFallback,
                fontSize: 14,
                height: 1.55,
                color: scheme.onSurface,
              ),
              decoration: InputDecoration(
                hintText: '在这里输入文件内容…',
                filled: true,
                fillColor: scheme.surfaceContainerLow,
                contentPadding: const EdgeInsets.all(AppSpacing.lg),
                disabledBorder: OutlineInputBorder(
                  borderRadius: AppRadii.largeAll,
                  borderSide: BorderSide(color: scheme.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: AppRadii.largeAll,
                  borderSide: BorderSide(color: scheme.outlineVariant),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: AppRadii.largeAll,
                  borderSide: BorderSide(color: scheme.primary, width: 2),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
      ],
    );
  }
}
