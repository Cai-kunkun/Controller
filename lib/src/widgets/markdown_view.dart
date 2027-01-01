import 'dart:async';
import 'dart:convert' show base64Decode;
import 'dart:typed_data' show Uint8List;

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:highlight/highlight.dart' as hl;
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';

const String _codeFontFamily = 'Consolas';
const List<String> _codeFontFallback = <String>[
  'Cascadia Mono',
  'Menlo',
  'Monaco',
  'Roboto Mono',
  'Courier New',
  ...appFontFallback,
  'monospace',
];

/// 将助手回复渲染为 Markdown。
///
/// 基于 `markdown` 的 GitHub Web 扩展集，支持标题、段落、强调、删除线、
/// 行内代码、围栏代码块与语法高亮、引用、有序/无序/任务列表、表格、链接、
/// 图片、分隔线、脚注、GitHub Alerts、自动链接与 Emoji。原始 HTML 以纯文本
/// 显示，不执行脚本。
class MarkdownView extends StatefulWidget {
  const MarkdownView({super.key, required this.data, this.onOpenLink});

  final String data;

  /// 测试或宿主可注入链接打开逻辑；默认使用系统浏览器打开。
  final Future<void> Function(Uri uri)? onOpenLink;

  @override
  State<MarkdownView> createState() => _MarkdownViewState();
}

class _MarkdownViewState extends State<MarkdownView> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _disposeRecognizers() {
    for (final TapGestureRecognizer recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _recognizerFor(String href) {
    final TapGestureRecognizer recognizer = TapGestureRecognizer()
      ..onTap = () {
        unawaited(_openLink(href));
      };
    _recognizers.add(recognizer);
    return recognizer;
  }

  Future<void> _openLink(String href) async {
    final String target = href.trim();
    if (target.isEmpty || target.startsWith('#')) return;
    final Uri? uri = Uri.tryParse(target);
    if (uri == null ||
        !(uri.scheme == 'http' ||
            uri.scheme == 'https' ||
            uri.scheme == 'mailto')) {
      _showMessage('不支持的链接地址');
      return;
    }
    final Future<void> Function(Uri uri)? callback = widget.onOpenLink;
    if (callback != null) {
      try {
        await callback(uri);
      } catch (_) {
        if (mounted) _showMessage('无法打开链接');
      }
      return;
    }
    try {
      final bool opened = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) _showMessage('无法打开链接');
    } catch (_) {
      if (mounted) _showMessage('无法打开链接');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final List<md.Node> nodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubWeb,
      encodeHtml: false,
    ).parse(widget.data);
    return _MarkdownBlocks(
      nodes: nodes,
      onOpenLink: _openLink,
      recognizerFor: _recognizerFor,
    );
  }
}

class _MarkdownBlocks extends StatelessWidget {
  const _MarkdownBlocks({
    required this.nodes,
    required this.onOpenLink,
    required this.recognizerFor,
    this.baseColor,
    this.tight = false,
    this.depth = 0,
  });

  final List<md.Node> nodes;
  final void Function(String href) onOpenLink;
  final TapGestureRecognizer Function(String href) recognizerFor;
  final Color? baseColor;
  final bool tight;
  final int depth;

  TextStyle _bodyStyle(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle base =
        theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16);
    return base.copyWith(
      color: baseColor ?? theme.colorScheme.onSurface,
      height: 1.65,
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> blocks = <Widget>[];
    final List<md.Node> inlineBuffer = <md.Node>[];

    void flushInline() {
      if (inlineBuffer.isEmpty) return;
      blocks.add(
        _text(context, List<md.Node>.of(inlineBuffer), _bodyStyle(context)),
      );
      inlineBuffer.clear();
    }

    for (final md.Node node in nodes) {
      if (!_isBlockNode(node)) {
        inlineBuffer.add(node);
        continue;
      }
      flushInline();
      final Widget? block = _buildBlock(context, node);
      if (block != null) blocks.add(block);
    }
    flushInline();
    if (blocks.isEmpty) return const SizedBox.shrink();
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < blocks.length; i++) {
      if (i > 0) children.add(SizedBox(height: tight ? 6 : 10));
      children.add(blocks[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  bool _isBlockNode(md.Node node) {
    if (node is! md.Element) return false;
    return const <String>{
      'p',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'blockquote',
      'ul',
      'ol',
      'pre',
      'table',
      'hr',
      'section',
      'div',
    }.contains(node.tag);
  }

  Widget? _buildBlock(BuildContext context, md.Node node) {
    if (node is md.Text) {
      return _text(context, <md.Node>[node], _bodyStyle(context));
    }
    if (node is! md.Element) return null;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String tag = node.tag;
    switch (tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        return _heading(context, tag, node);
      case 'p':
        final List<md.Node> children = node.children ?? const <md.Node>[];
        final List<md.Node> meaningful = children
            .where((md.Node c) => c is! md.Text || c.text.trim().isNotEmpty)
            .toList();
        if (meaningful.length == 1 &&
            meaningful.first is md.Element &&
            (meaningful.first as md.Element).tag == 'img') {
          return _buildImage(
            context,
            meaningful.first as md.Element,
            block: true,
          );
        }
        return _text(context, children, _bodyStyle(context));
      case 'blockquote':
        return _buildBlockquote(context, node);
      case 'ul':
      case 'ol':
        return _buildList(context, node, depth: depth);
      case 'pre':
        return _buildCode(context, node);
      case 'table':
        return _buildTable(context, node);
      case 'hr':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Divider(color: scheme.outlineVariant, height: 1),
        );
      case 'section':
        final String classes = node.attributes['class'] ?? '';
        if (classes.contains('footnotes')) {
          return _buildFootnotes(context, node);
        }
        return _buildGenericContainer(context, node);
      case 'div':
        final String classes = node.attributes['class'] ?? '';
        if (classes.contains('markdown-alert')) {
          return _buildAlert(context, node);
        }
        return _buildGenericContainer(context, node);
      case 'input':
        final bool checked = node.attributes.containsKey('checked');
        return Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            label: checked ? '已完成' : '未完成',
            child: Icon(
              checked
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 20,
              color: checked ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        );
      default:
        final List<md.Node>? children = node.children;
        if (children == null || children.isEmpty) return null;
        return _MarkdownBlocks(
          nodes: children,
          onOpenLink: onOpenLink,
          recognizerFor: recognizerFor,
          baseColor: baseColor,
          tight: true,
          depth: depth,
        );
    }
  }

  Widget _buildGenericContainer(BuildContext context, md.Element element) {
    return _MarkdownBlocks(
      nodes: element.children ?? const <md.Node>[],
      onOpenLink: onOpenLink,
      recognizerFor: recognizerFor,
      baseColor: baseColor,
      tight: true,
      depth: depth,
    );
  }

  Widget _heading(BuildContext context, String tag, md.Element element) {
    final ThemeData theme = Theme.of(context);
    final TextTheme texts = theme.textTheme;
    final TextStyle? style = switch (tag) {
      'h1' => texts.headlineSmallEmphasized ?? texts.headlineSmall,
      'h2' => texts.titleLargeEmphasized ?? texts.titleLarge,
      'h3' => texts.titleMediumEmphasized ?? texts.titleMedium,
      'h4' => texts.titleSmallEmphasized ?? texts.titleSmall,
      'h5' => texts.labelLargeEmphasized ?? texts.labelLarge,
      _ => texts.labelLargeEmphasized ?? texts.labelLarge,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: _text(
        context,
        element.children ?? const <md.Node>[],
        (style ?? _bodyStyle(context)).copyWith(
          color: theme.colorScheme.onSurface,
          height: 1.35,
        ),
      ),
    );
  }

  Widget _text(BuildContext context, List<md.Node> nodes, TextStyle style) {
    return Text.rich(
      TextSpan(style: style, children: _inlineSpans(context, nodes, style)),
    );
  }

  List<InlineSpan> _inlineSpans(
    BuildContext context,
    List<md.Node> nodes,
    TextStyle style,
  ) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<InlineSpan> spans = <InlineSpan>[];
    for (final md.Node node in nodes) {
      if (node is md.Text) {
        spans.add(TextSpan(text: node.text));
        continue;
      }
      if (node is! md.Element) continue;
      switch (node.tag) {
        case 'strong':
          spans.add(
            TextSpan(
              style: const TextStyle(fontWeight: FontWeight.w700),
              children: _inlineSpans(
                context,
                node.children ?? const <md.Node>[],
                style,
              ),
            ),
          );
        case 'em':
          spans.add(
            TextSpan(
              style: const TextStyle(fontStyle: FontStyle.italic),
              children: _inlineSpans(
                context,
                node.children ?? const <md.Node>[],
                style,
              ),
            ),
          );
        case 'del':
          spans.add(
            TextSpan(
              style: TextStyle(
                decoration: TextDecoration.lineThrough,
                decorationColor: style.color,
              ),
              children: _inlineSpans(
                context,
                node.children ?? const <md.Node>[],
                style,
              ),
            ),
          );
        case 'code':
          spans.add(
            TextSpan(
              text: node.textContent,
              style: style.copyWith(
                fontFamily: _codeFontFamily,
                fontFamilyFallback: _codeFontFallback,
                fontSize: (style.fontSize ?? 16) * 0.92,
                backgroundColor: scheme.surfaceContainerHighest,
                color: scheme.onSurface,
              ),
            ),
          );
        case 'a':
          final String href = node.attributes['href'] ?? '';
          final List<InlineSpan> children = _inlineSpans(
            context,
            node.children ?? const <md.Node>[],
            style,
          );
          if (href.startsWith('#')) {
            spans.add(
              TextSpan(
                style: style.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
                children: children,
              ),
            );
          } else {
            final TextStyle linkStyle = style.copyWith(
              color: scheme.primary,
              decoration: TextDecoration.underline,
              decorationColor: scheme.primary.withValues(alpha: 0.6),
            );
            spans.addAll(
              _decorateLink(children, linkStyle, recognizerFor(href)),
            );
          }
        case 'img':
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: _MarkdownImage(
                src: node.attributes['src'] ?? '',
                alt: node.attributes['alt'] ?? '',
                inline: true,
              ),
            ),
          );
        case 'br':
          spans.add(const TextSpan(text: '\n'));
        case 'sup':
          spans.add(
            TextSpan(
              style: style.copyWith(
                fontSize: (style.fontSize ?? 16) * 0.72,
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
              children: _inlineSpans(
                context,
                node.children ?? const <md.Node>[],
                style,
              ),
            ),
          );
        case 'input':
          final bool checked = node.attributes.containsKey('checked');
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Semantics(
                label: checked ? '已完成' : '未完成',
                child: Icon(
                  checked
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 18,
                  color: checked ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        default:
          spans.add(
            TextSpan(
              children: _inlineSpans(
                context,
                node.children ?? const <md.Node>[],
                style,
              ),
            ),
          );
      }
    }
    return spans;
  }

  /// 点击命中由文本叶子节点负责，因此把链接样式与相同的识别器附加到每个文本叶子。
  List<InlineSpan> _decorateLink(
    List<InlineSpan> children,
    TextStyle linkStyle,
    TapGestureRecognizer recognizer,
  ) {
    final List<InlineSpan> result = <InlineSpan>[];
    for (final InlineSpan child in children) {
      if (child is! TextSpan) {
        result.add(child);
        continue;
      }
      final TextStyle merged = child.style == null
          ? linkStyle
          : linkStyle.merge(child.style);
      final List<InlineSpan>? grandchildren = child.children;
      if (grandchildren != null && grandchildren.isNotEmpty) {
        result.add(
          TextSpan(
            style: merged,
            children: _decorateLink(grandchildren, linkStyle, recognizer),
          ),
        );
      } else if (child.text != null) {
        result.add(
          TextSpan(text: child.text, style: merged, recognizer: recognizer),
        );
      }
    }
    return result;
  }

  Widget _buildBlockquote(BuildContext context, md.Element element) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: AppRadii.mediumAll,
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: scheme.primary, width: 4)),
        ),
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        child: _MarkdownBlocks(
          nodes: element.children ?? const <md.Node>[],
          onOpenLink: onOpenLink,
          recognizerFor: recognizerFor,
          baseColor: scheme.onSurfaceVariant,
          tight: true,
          depth: depth + 1,
        ),
      ),
    );
  }

  Widget _buildAlert(BuildContext context, md.Element element) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final String classes = element.attributes['class'] ?? '';
    final bool isTip = classes.contains('markdown-alert-tip');
    final bool isImportant = classes.contains('markdown-alert-important');
    final bool isWarning = classes.contains('markdown-alert-warning');
    final bool isCaution = classes.contains('markdown-alert-caution');
    final IconData icon;
    final Color accent;
    final String fallbackTitle;
    if (isTip) {
      icon = Icons.lightbulb_outline_rounded;
      accent = scheme.tertiary;
      fallbackTitle = '技巧';
    } else if (isImportant) {
      icon = Icons.priority_high_rounded;
      accent = scheme.primary;
      fallbackTitle = '重要';
    } else if (isWarning) {
      icon = Icons.warning_amber_rounded;
      accent = scheme.secondary;
      fallbackTitle = '注意';
    } else if (isCaution) {
      icon = Icons.error_outline_rounded;
      accent = scheme.error;
      fallbackTitle = '警告';
    } else {
      icon = Icons.info_outline_rounded;
      accent = scheme.primary;
      fallbackTitle = '提示';
    }

    final List<md.Node> children = element.children ?? const <md.Node>[];
    String title = fallbackTitle;
    List<md.Node> body = children;
    if (children.isNotEmpty &&
        children.first is md.Element &&
        (children.first as md.Element).tag == 'p' &&
        ((children.first as md.Element).attributes['class'] ?? '').contains(
          'markdown-alert-title',
        )) {
      final String rawTitle = (children.first as md.Element).textContent.trim();
      title = _localizeAlertTitle(rawTitle);
      body = children.sublist(1);
    }

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: AppRadii.mediumAll,
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: accent, width: 4)),
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: (texts.labelLargeEmphasized ?? texts.labelLarge)
                        ?.copyWith(color: accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _MarkdownBlocks(
              nodes: body,
              onOpenLink: onOpenLink,
              recognizerFor: recognizerFor,
              tight: true,
              depth: depth + 1,
            ),
          ],
        ),
      ),
    );
  }

  String _localizeAlertTitle(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'note':
        return '提示';
      case 'tip':
        return '技巧';
      case 'important':
        return '重要';
      case 'warning':
        return '注意';
      case 'caution':
        return '警告';
      default:
        return raw;
    }
  }

  Widget _buildFootnotes(BuildContext context, md.Element element) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(color: scheme.outlineVariant, height: 1),
        const SizedBox(height: 10),
        Text(
          '脚注',
          style:
              (theme.textTheme.labelLargeEmphasized ??
                      theme.textTheme.labelLarge)
                  ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        _MarkdownBlocks(
          nodes: element.children ?? const <md.Node>[],
          onOpenLink: onOpenLink,
          recognizerFor: recognizerFor,
          baseColor: scheme.onSurfaceVariant,
          tight: true,
          depth: depth,
        ),
      ],
    );
  }

  Widget _buildList(
    BuildContext context,
    md.Element element, {
    required int depth,
  }) {
    final ThemeData theme = Theme.of(context);
    final TextTheme texts = theme.textTheme;
    final ColorScheme scheme = theme.colorScheme;
    final bool ordered = element.tag == 'ol';
    final int start = int.tryParse(element.attributes['start'] ?? '1') ?? 1;
    final List<md.Element> items = <md.Element>[];
    for (final md.Node child in element.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'li') items.add(child);
    }
    final TextStyle markerStyle =
        (texts.bodyLarge ?? const TextStyle(fontSize: 16)).copyWith(
          color: scheme.onSurfaceVariant,
          height: 1.65,
        );
    final List<Widget> rows = <Widget>[];
    for (int i = 0; i < items.length; i++) {
      final md.Element item = items[i];
      if (i > 0) rows.add(const SizedBox(height: 6));
      final List<md.Node> content = <md.Node>[];
      md.Element? checkbox;
      for (final md.Node child in item.children ?? const <md.Node>[]) {
        if (child is md.Element && child.tag == 'input') {
          checkbox ??= child;
        } else {
          content.add(child);
        }
      }
      Widget marker;
      if (checkbox != null) {
        final bool checked = checkbox.attributes.containsKey('checked');
        marker = Semantics(
          label: checked ? '已完成' : '未完成',
          child: Icon(
            checked
                ? Icons.check_box_rounded
                : Icons.check_box_outline_blank_rounded,
            size: 20,
            color: checked ? scheme.primary : scheme.onSurfaceVariant,
          ),
        );
      } else if (ordered) {
        marker = Text('${start + i}.', style: markerStyle);
      } else {
        const List<String> bullets = <String>['•', '◦', '▪'];
        marker = Text(bullets[depth % bullets.length], style: markerStyle);
      }
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: ordered ? 34 : 26,
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Align(alignment: Alignment.topLeft, child: marker),
              ),
            ),
            Expanded(
              child: _MarkdownBlocks(
                nodes: content,
                onOpenLink: onOpenLink,
                recognizerFor: recognizerFor,
                tight: true,
                depth: depth + 1,
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }

  Widget _buildCode(BuildContext context, md.Element element) {
    md.Element? codeElement;
    for (final md.Node child in element.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'code') {
        codeElement = child;
        break;
      }
    }
    String raw = codeElement?.textContent ?? element.textContent;
    if (raw.endsWith('\n')) raw = raw.substring(0, raw.length - 1);
    final String classes = codeElement?.attributes['class'] ?? '';
    final String language = classes.startsWith('language-')
        ? classes.substring('language-'.length)
        : '';
    return _CodeBlock(code: raw, language: language);
  }

  Widget _buildTable(BuildContext context, md.Element element) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<TableRow> rows = <TableRow>[];
    for (final md.Node section in element.children ?? const <md.Node>[]) {
      if (section is! md.Element) continue;
      for (final md.Node rowNode in section.children ?? const <md.Node>[]) {
        if (rowNode is! md.Element || rowNode.tag != 'tr') continue;
        final List<Widget> cells = <Widget>[];
        bool isHeader = false;
        for (final md.Node cellNode in rowNode.children ?? const <md.Node>[]) {
          if (cellNode is! md.Element) continue;
          if (cellNode.tag != 'th' && cellNode.tag != 'td') continue;
          final bool header = cellNode.tag == 'th';
          isHeader = isHeader || header;
          cells.add(_buildTableCell(context, cellNode, isHeader: header));
        }
        if (cells.isNotEmpty) {
          rows.add(
            TableRow(
              decoration: isHeader
                  ? BoxDecoration(color: scheme.surfaceContainerHighest)
                  : null,
              children: cells,
            ),
          );
        }
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: ClipRRect(
              borderRadius: AppRadii.mediumAll,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder.all(color: scheme.outlineVariant, width: 1),
                children: rows,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTableCell(
    BuildContext context,
    md.Element cell, {
    required bool isHeader,
  }) {
    final ThemeData theme = Theme.of(context);
    final TextTheme texts = theme.textTheme;
    final ColorScheme scheme = theme.colorScheme;
    final String align = cell.attributes['align'] ?? 'left';
    final Alignment alignment = align == 'center'
        ? Alignment.center
        : align == 'right'
        ? Alignment.centerRight
        : Alignment.centerLeft;
    final TextAlign textAlign = align == 'center'
        ? TextAlign.center
        : align == 'right'
        ? TextAlign.right
        : TextAlign.left;
    final TextStyle base = isHeader
        ? (texts.labelLargeEmphasized ?? texts.labelLarge ?? const TextStyle())
        : (texts.bodyMedium ?? const TextStyle(fontSize: 14));
    final TextStyle style = base.copyWith(
      color: scheme.onSurface,
      height: 1.45,
      fontWeight: isHeader ? FontWeight.w700 : null,
    );
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Text.rich(
          TextSpan(
            style: style,
            children: _inlineSpans(
              context,
              cell.children ?? const <md.Node>[],
              style,
            ),
          ),
          textAlign: textAlign,
        ),
      ),
    );
  }

  Widget _buildImage(
    BuildContext context,
    md.Element element, {
    required bool block,
  }) {
    final Widget image = _MarkdownImage(
      src: element.attributes['src'] ?? '',
      alt: element.attributes['alt'] ?? '',
      inline: !block,
    );
    return block ? Align(alignment: Alignment.centerLeft, child: image) : image;
  }
}

class _CodeBlock extends StatefulWidget {
  const _CodeBlock({required this.code, required this.language});

  final String code;
  final String language;

  @override
  State<_CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<_CodeBlock> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('代码已复制'), duration: Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final String label = widget.language.isEmpty ? '纯文本' : widget.language;
    final TextStyle codeStyle = TextStyle(
      fontFamily: _codeFontFamily,
      fontFamilyFallback: _codeFontFallback,
      fontSize: 13.5,
      height: 1.55,
      color: scheme.onSurface,
    );
    List<InlineSpan> spans;
    try {
      final hl.Result result = hl.highlight.parse(
        widget.code,
        language: widget.language.isEmpty ? 'plaintext' : widget.language,
      );
      spans = _syntaxSpans(
        result.nodes ?? const <hl.Node>[],
        codeStyle,
        scheme,
      );
    } catch (_) {
      spans = <InlineSpan>[TextSpan(text: widget.code)];
    }
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: AppRadii.mediumAll,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
            child: Row(
              children: [
                Icon(
                  Icons.code_rounded,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (texts.labelMediumEmphasized ?? texts.labelMedium)
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                TextButton.icon(
                  onPressed: _copy,
                  icon: Icon(
                    _copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 16,
                  ),
                  label: Text(_copied ? '已复制' : '复制'),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
            child: Text.rich(TextSpan(style: codeStyle, children: spans)),
          ),
        ],
      ),
    );
  }

  List<InlineSpan> _syntaxSpans(
    List<hl.Node> nodes,
    TextStyle base,
    ColorScheme scheme,
  ) {
    final List<InlineSpan> spans = <InlineSpan>[];
    for (final hl.Node node in nodes) {
      final List<hl.Node>? children = node.children;
      if (children != null && children.isNotEmpty) {
        spans.add(
          TextSpan(
            style: _syntaxStyle(node.className, base, scheme),
            children: _syntaxSpans(children, base, scheme),
          ),
        );
      } else if (node.value != null) {
        spans.add(
          TextSpan(
            style: _syntaxStyle(node.className, base, scheme),
            text: node.value,
          ),
        );
      }
    }
    return spans;
  }

  TextStyle _syntaxStyle(
    String? className,
    TextStyle base,
    ColorScheme scheme,
  ) {
    if (className == null) return base;
    final String cls = className.split('.').first;
    Color color = base.color ?? scheme.onSurface;
    FontWeight? weight;
    FontStyle? fontStyle;
    TextDecoration? decoration;
    if (cls == 'comment' || cls == 'quote' || cls == 'meta') {
      color = scheme.onSurfaceVariant;
      fontStyle = FontStyle.italic;
    } else if (cls == 'keyword' || cls == 'selector-tag' || cls == 'literal') {
      color = scheme.primary;
      weight = FontWeight.w700;
    } else if (cls == 'built_in' ||
        cls == 'type' ||
        cls == 'title' ||
        cls == 'section') {
      color = scheme.primary;
      weight = FontWeight.w600;
    } else if (cls == 'string' ||
        cls == 'regexp' ||
        cls == 'template-tag' ||
        cls == 'template-variable' ||
        cls == 'addition') {
      color = scheme.tertiary;
    } else if (cls == 'number' ||
        cls == 'symbol' ||
        cls == 'bullet' ||
        cls == 'link' ||
        cls == 'attr' ||
        cls == 'attribute' ||
        cls == 'variable' ||
        cls == 'selector-attr' ||
        cls == 'selector-class' ||
        cls == 'selector-id' ||
        cls == 'selector-pseudo') {
      color = scheme.secondary;
    } else if (cls == 'emphasis') {
      fontStyle = FontStyle.italic;
    } else if (cls == 'strong') {
      weight = FontWeight.w700;
    } else if (cls == 'deletion') {
      color = scheme.error;
      decoration = TextDecoration.lineThrough;
    }
    return base.copyWith(
      color: color,
      fontWeight: weight,
      fontStyle: fontStyle,
      decoration: decoration,
    );
  }
}

class _MarkdownImage extends StatelessWidget {
  const _MarkdownImage({
    required this.src,
    required this.alt,
    required this.inline,
  });

  final String src;
  final String alt;
  final bool inline;

  Widget _frame(Widget child) {
    return ConstrainedBox(
      constraints: inline
          ? const BoxConstraints(maxWidth: 260, maxHeight: 120)
          : const BoxConstraints(maxHeight: 360),
      child: ClipRRect(borderRadius: AppRadii.mediumAll, child: child),
    );
  }

  Widget _fallback(BuildContext context, String message) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String text = alt.trim().isEmpty ? message : '$message：${alt.trim()}';
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: inline ? 200 : 360),
      child: Material(
        color: scheme.surfaceContainerHighest,
        borderRadius: AppRadii.mediumAll,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: inline ? 8 : 12,
            vertical: inline ? 6 : 10,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.broken_image_outlined,
                size: inline ? 16 : 20,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      (inline
                              ? theme.textTheme.labelSmall
                              : theme.textTheme.bodySmall)
                          ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loading(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: inline ? 120 : 240,
      height: inline ? 56 : 140,
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: const LoadingIndicator(
        constraints: BoxConstraints.tightFor(width: 24, height: 24),
        semanticsLabel: '正在加载图片',
      ),
    );
  }

  Widget _image(
    BuildContext context, {
    required ImageProvider<Object> provider,
  }) {
    final Widget image = Image(
      image: provider,
      fit: BoxFit.contain,
      semanticLabel: alt.trim().isEmpty ? null : alt.trim(),
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          _fallback(context, '图片加载失败'),
      loadingBuilder:
          (
            BuildContext context,
            Widget child,
            ImageChunkEvent? loadingProgress,
          ) {
            if (loadingProgress == null) return child;
            return _loading(context);
          },
    );
    return _frame(image);
  }

  @override
  Widget build(BuildContext context) {
    final String source = src.trim();
    if (source.isEmpty) return _fallback(context, '图片无法显示');
    if (source.startsWith('data:image/')) {
      final int comma = source.indexOf(',');
      if (comma > 0) {
        try {
          final Uint8List bytes = base64Decode(source.substring(comma + 1));
          return _image(context, provider: MemoryImage(bytes));
        } catch (_) {
          return _fallback(context, '图片无法显示');
        }
      }
      return _fallback(context, '图片无法显示');
    }
    final Uri? uri = Uri.tryParse(source);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return _fallback(context, '图片无法显示');
    }
    return _image(context, provider: NetworkImage(source));
  }
}
