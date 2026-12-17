import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:markdown/markdown.dart' as md;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'image_resolver.dart';

/// Holds fonts used for PDF generation.
class PdfFontConfig {
  const PdfFontConfig({
    required this.regular,
    required this.bold,
    this.italic,
    this.boldItalic,
    required this.mono,
  });

  final pw.Font regular;
  final pw.Font bold;
  final pw.Font? italic;
  final pw.Font? boldItalic;
  final pw.Font mono;
}

/// Converts Markdown documents to beautifully styled PDF files.
class PdfExportService {
  PdfExportService._();

  /// Loads bundled fonts or falls back to standard PDF fonts.
  static Future<PdfFontConfig> loadFonts() async {
    try {
      final regularData =
          await rootBundle.load('assets/fonts/Inter-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Inter-Bold.ttf');
      final monoData =
          await rootBundle.load('assets/fonts/FiraCode-Regular.ttf');
      return PdfFontConfig(
        regular: pw.Font.ttf(regularData),
        bold: pw.Font.ttf(boldData),
        mono: pw.Font.ttf(monoData),
      );
    } catch (_) {
      return PdfFontConfig(
        regular: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
        italic: pw.Font.helveticaOblique(),
        boldItalic: pw.Font.helveticaBoldOblique(),
        mono: pw.Font.courier(),
      );
    }
  }

  /// Generates a PDF from [markdown] content and returns raw PDF bytes.
  static Future<Uint8List> generatePdf({
    required String markdown,
    String? title,
    String? basePath,
    PdfFontConfig? fontConfig,
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    final fonts = fontConfig ?? await loadFonts();
    final pdf = pw.Document(
      title: title ?? 'VeloxMD Document',
      author: 'VeloxMD',
      creator: 'VeloxMD Markdown Viewer',
    );

    final document = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    final lines = markdown.split(RegExp(r'\r?\n'));
    final astNodes = document.parseLines(lines);

    const horizontalMargin = 40.0;
    const verticalMargin = 40.0;
    final converter = _MarkdownToPdfConverter(
      fonts: fonts,
      basePath: basePath,
      contentWidth: pageFormat.width - horizontalMargin * 2,
      contentHeight: pageFormat.height - verticalMargin * 2,
    );
    final contentWidgets = await converter.convertNodes(astNodes);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        maxPages: 1000,
        margin: const pw.EdgeInsets.symmetric(
          horizontal: horizontalMargin,
          vertical: verticalMargin,
        ),
        header: (context) {
          if (title == null || title.isEmpty || context.pageNumber == 1) {
            return pw.SizedBox(height: 8);
          }
          return pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(bottom: 12),
            padding: const pw.EdgeInsets.only(bottom: 4),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
              ),
            ),
            child: pw.Text(
              title,
              style: pw.TextStyle(
                font: fonts.regular,
                fontSize: 8.5,
                color: PdfColors.grey600,
              ),
            ),
          );
        },
        footer: (context) {
          return pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(top: 16),
            padding: const pw.EdgeInsets.only(top: 6),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                top: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.UrlLink(
                  destination: 'https://github.com/lbonomo/VeloxMD',
                  child: pw.Text(
                    'Generated with VeloxMD',
                    style: pw.TextStyle(
                      font: fonts.regular,
                      fontSize: 8,
                      color: PdfColors.grey600,
                    ),
                  ),
                ),
                pw.Text(
                  'Page ${context.pageNumber} of ${context.pagesCount}',
                  style: pw.TextStyle(
                    font: fonts.regular,
                    fontSize: 8,
                    color: PdfColors.grey600,
                  ),
                ),
              ],
            ),
          );
        },
        build: (context) => contentWidgets.isEmpty
            ? [pw.Text(' ', style: pw.TextStyle(font: fonts.regular, fontSize: 10))]
            : contentWidgets,
      ),
    );

    return pdf.save();
  }

  /// Exports [markdown] to a PDF file at [outputPath].
  static Future<File> exportToFile({
    required String markdown,
    required String outputPath,
    String? title,
    String? basePath,
    PdfFontConfig? fontConfig,
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    final bytes = await generatePdf(
      markdown: markdown,
      title: title,
      basePath: basePath,
      fontConfig: fontConfig,
      pageFormat: pageFormat,
    );
    final file = File(outputPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}

class _MarkdownToPdfConverter {
  _MarkdownToPdfConverter({
    required this.fonts,
    this.basePath,
    required this.contentWidth,
    required this.contentHeight,
  });

  final PdfFontConfig fonts;
  final String? basePath;
  final double contentWidth;
  final double contentHeight;

  static const _textPrimary = PdfColor.fromInt(0xFF1F2328);
  static const _textMuted = PdfColor.fromInt(0xFF656D76);
  static const _codeBg = PdfColor.fromInt(0xFFF6F8FA);
  static const _codeBorder = PdfColor.fromInt(0xFFD0D7DE);
  static const _linkBlue = PdfColor.fromInt(0xFF0969DA);
  static const _blockquoteBorder = PdfColor.fromInt(0xFF0969DA);
  static const _codeInlineColor = PdfColor.fromInt(0xFFBF3989);
  static const int _maxCodeLinesPerChunk = 20;

  Future<List<pw.Widget>> convertNodes(List<md.Node> nodes) async {
    final widgets = <pw.Widget>[];
    for (final node in nodes) {
      final converted = await _convertBlockNode(node);
      widgets.addAll(converted);
    }
    return widgets;
  }

  Future<List<pw.Widget>> _convertBlockNode(md.Node node) async {
    if (node is! md.Element) {
      if (node is md.Text && node.text.trim().isNotEmpty) {
        return [
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Text(
              node.text,
              style: pw.TextStyle(
                font: fonts.regular,
                fontSize: 10.5,
                color: _textPrimary,
                lineSpacing: 1.4,
              ),
            ),
          ),
        ];
      }
      return const [];
    }

    switch (node.tag) {
      case 'h1':
        return _buildHeading(node, fontSize: 22, topMargin: 16, bottomMargin: 8, hasDivider: true);
      case 'h2':
        return _buildHeading(node, fontSize: 17, topMargin: 14, bottomMargin: 6, hasDivider: true);
      case 'h3':
        return _buildHeading(node, fontSize: 14, topMargin: 12, bottomMargin: 5);
      case 'h4':
        return _buildHeading(node, fontSize: 12, topMargin: 10, bottomMargin: 4);
      case 'h5':
        return _buildHeading(node, fontSize: 10.5, topMargin: 8, bottomMargin: 4);
      case 'h6':
        return _buildHeading(node, fontSize: 9.5, topMargin: 8, bottomMargin: 4, isMuted: true);

      case 'p':
        return await _buildParagraph(node);

      case 'blockquote':
        return await _buildBlockquote(node);

      case 'ul':
        return await _buildList(node, ordered: false);

      case 'ol':
        return await _buildList(node, ordered: true);

      case 'pre':
        return _buildCodeBlock(node);

      case 'table':
        return await _buildTable(node);

      case 'hr':
        return [
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 10),
            child: pw.Divider(color: _codeBorder, thickness: 0.8),
          ),
        ];

      case 'img':
        final img = await _buildImageElement(node);
        return img != null ? [img] : const [];

      default:
        // Handle custom or unrecognised container elements by processing their children
        final children = node.children;
        if (children != null && children.isNotEmpty) {
          return await convertNodes(children);
        }
        return const [];
    }
  }

  List<pw.Widget> _buildHeading(
    md.Element element, {
    required double fontSize,
    required double topMargin,
    required double bottomMargin,
    bool hasDivider = false,
    bool isMuted = false,
  }) {
    final spans = _convertInlineNodes(element.children ?? []);
    final headingWidget = pw.RichText(
      text: pw.TextSpan(
        children: spans.isEmpty
            ? [pw.TextSpan(text: element.textContent)]
            : spans,
        style: pw.TextStyle(
          font: fonts.bold,
          fontSize: fontSize,
          color: isMuted ? _textMuted : _textPrimary,
        ),
      ),
    );

    if (hasDivider) {
      return [
        pw.Padding(
          padding: pw.EdgeInsets.only(top: topMargin, bottom: 4),
          child: headingWidget,
        ),
        pw.Padding(
          padding: pw.EdgeInsets.only(bottom: bottomMargin),
          child: pw.Divider(color: _codeBorder, thickness: 0.5),
        ),
      ];
    }

    return [
      pw.Padding(
        padding: pw.EdgeInsets.only(top: topMargin, bottom: bottomMargin),
        child: headingWidget,
      ),
    ];
  }

  Future<List<pw.Widget>> _buildParagraph(md.Element element) async {
    final children = element.children ?? [];
    final baseStyle = pw.TextStyle(
      font: fonts.regular,
      fontSize: 10.5,
      color: _textPrimary,
      lineSpacing: 1.4,
    );

    if (_containsImage(element)) {
      return await _buildMixedInlineWidgets(
        children,
        baseStyle: baseStyle,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        maxImageWidth: contentWidth,
        maxImageHeight: (contentHeight * 0.45).clamp(120.0, 360.0),
        showImageCaption: true,
        imageVerticalPadding: 8,
        textBottomPadding: 8,
      );
    }

    final spans = _convertInlineNodes(children);
    return [
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 8),
        child: pw.RichText(
          text: pw.TextSpan(
            children: spans.isEmpty
                ? [pw.TextSpan(text: element.textContent)]
                : spans,
            style: baseStyle,
          ),
        ),
      ),
    ];
  }

  Future<List<pw.Widget>> _buildBlockquote(md.Element element) async {
    final innerWidgets = await convertNodes(element.children ?? []);
    if (innerWidgets.isEmpty) return const [];

    return innerWidgets.map((w) {
      return pw.Container(
        margin: const pw.EdgeInsets.symmetric(vertical: 2),
        padding: const pw.EdgeInsets.fromLTRB(12, 4, 8, 4),
        decoration: const pw.BoxDecoration(
          color: _codeBg,
          border: pw.Border(
            left: pw.BorderSide(color: _blockquoteBorder, width: 3.5),
          ),
        ),
        child: w,
      );
    }).toList();
  }

  Future<List<pw.Widget>> _buildList(
    md.Element element, {
    required bool ordered,
    int depth = 0,
  }) async {
    final items = element.children?.whereType<md.Element>().toList() ?? [];
    final widgets = <pw.Widget>[];

    int index = 1;
    for (final item in items) {
      if (item.tag == 'li') {
        widgets.addAll(await _buildListItem(
          item,
          ordered: ordered,
          index: index++,
          depth: depth,
        ));
      }
    }

    return widgets;
  }

  Future<List<pw.Widget>> _buildListItem(
    md.Element li, {
    required bool ordered,
    required int index,
    int depth = 0,
  }) async {
    // Check for Task List checkbox (e.g., "- [ ] " or "- [x] ")
    final rawText = li.textContent.trimLeft();
    final isTaskUnchecked = rawText.startsWith('[ ] ');
    final isTaskChecked = rawText.startsWith('[x] ') || rawText.startsWith('[X] ');
    final isTask = isTaskUnchecked || isTaskChecked;

    pw.Widget markerWidget;
    if (isTask) {
      markerWidget = pw.Container(
        margin: const pw.EdgeInsets.only(top: 2, right: 6),
        width: 9,
        height: 9,
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: isTaskChecked ? _linkBlue : _textMuted, width: 1),
          borderRadius: pw.BorderRadius.circular(2),
          color: isTaskChecked ? _linkBlue : null,
        ),
        child: isTaskChecked
            ? pw.Center(
                child: pw.Container(
                  width: 4,
                  height: 4,
                  decoration: const pw.BoxDecoration(
                    color: PdfColors.white,
                    shape: pw.BoxShape.rectangle,
                  ),
                ),
              )
            : null,
      );
    } else if (ordered) {
      markerWidget = pw.SizedBox(
        width: 18,
        child: pw.Text(
          '$index.',
          style: pw.TextStyle(
            font: fonts.regular,
            fontSize: 10,
            color: _textPrimary,
          ),
        ),
      );
    } else {
      markerWidget = pw.Container(
        width: 14,
        alignment: pw.Alignment.centerLeft,
        padding: const pw.EdgeInsets.only(top: 4, right: 6),
        child: pw.Container(
          width: 3.5,
          height: 3.5,
          decoration: const pw.BoxDecoration(
            color: _textPrimary,
            shape: pw.BoxShape.circle,
          ),
        ),
      );
    }

    // Process children of LI (which may contain text, paragraphs, or nested lists)
    final nestedWidgets = <pw.Widget>[];
    final inlineNodes = <md.Node>[];

    for (final child in li.children ?? []) {
      if (child is md.Element && (child.tag == 'ul' || child.tag == 'ol')) {
        nestedWidgets.addAll(await _buildList(
          child,
          ordered: child.tag == 'ol',
          depth: depth + 1,
        ));
      } else if (child is md.Element && child.tag == 'p') {
        inlineNodes.addAll(child.children ?? []);
      } else {
        inlineNodes.add(child);
      }
    }

    // Strip task list marker prefix from text if present
    final spans = _convertInlineNodes(inlineNodes);
    if (isTask && spans.isNotEmpty) {
      final firstSpan = spans.first;
      if (firstSpan.text != null &&
          (firstSpan.text!.startsWith('[ ] ') ||
              firstSpan.text!.startsWith('[x] ') ||
              firstSpan.text!.startsWith('[X] '))) {
        final stripped = firstSpan.text!.substring(4);
        spans[0] = pw.TextSpan(
          text: stripped,
          style: firstSpan.style,
          children: firstSpan.children,
        );
      }
    }

    final contentWidget = pw.RichText(
      text: pw.TextSpan(
        children: spans.isEmpty
            ? [pw.TextSpan(text: isTask ? rawText.substring(4) : li.textContent)]
            : spans,
        style: pw.TextStyle(
          font: fonts.regular,
          fontSize: 10.5,
          color: _textPrimary,
          lineSpacing: 1.3,
        ),
      ),
    );

    final leftIndent = depth * 16.0;

    final itemRow = pw.Padding(
      padding: pw.EdgeInsets.only(
        left: leftIndent,
        top: 2,
        bottom: 2,
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          markerWidget,
          pw.Expanded(child: contentWidget),
        ],
      ),
    );

    return [
      itemRow,
      ...nestedWidgets,
    ];
  }

  List<pw.Widget> _buildCodeBlock(md.Element element) {
    String code = '';
    String? language;

    final children = element.children;
    if (children != null && children.isNotEmpty) {
      final first = children.first;
      if (first is md.Element && first.tag == 'code') {
        code = first.textContent;
        final classAttr = first.attributes['class'] ?? '';
        if (classAttr.startsWith('language-')) {
          language = classAttr.substring(9);
        }
      } else {
        code = element.textContent;
      }
    } else {
      code = element.textContent;
    }

    final isMermaid = language?.toLowerCase() == 'mermaid';
    final lines = code.trimRight().split('\n');
    if (lines.isEmpty) return const [];

    final chunks = <List<String>>[];
    for (int i = 0; i < lines.length; i += _maxCodeLinesPerChunk) {
      final end = (i + _maxCodeLinesPerChunk < lines.length)
          ? i + _maxCodeLinesPerChunk
          : lines.length;
      chunks.add(lines.sublist(i, end));
    }

    final widgets = <pw.Widget>[];

    for (int c = 0; c < chunks.length; c++) {
      final chunkText = chunks[c].join('\n');
      final isFirst = (c == 0);

      widgets.add(
        pw.Container(
          margin: const pw.EdgeInsets.symmetric(vertical: 3),
          width: double.infinity,
          decoration: pw.BoxDecoration(
            color: _codeBg,
            borderRadius: pw.BorderRadius.circular(4),
            border: pw.Border.all(color: _codeBorder, width: 0.8),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (language != null && language.isNotEmpty)
                pw.Container(
                  padding:
                      const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(
                      bottom: pw.BorderSide(color: _codeBorder, width: 0.5),
                    ),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        isFirst
                            ? (isMermaid ? 'Mermaid Diagram' : language.toUpperCase())
                            : (isMermaid ? 'Mermaid Diagram (cont.)' : '${language.toUpperCase()} (cont.)'),
                        style: pw.TextStyle(
                          font: fonts.bold,
                          fontSize: 7.5,
                          color: _textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              pw.Padding(
                padding: const pw.EdgeInsets.all(10),
                child: pw.Text(
                  chunkText,
                  style: pw.TextStyle(
                    font: fonts.mono,
                    fontSize: 8.5,
                    color: _textPrimary,
                    lineSpacing: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return widgets;
  }

  Future<List<pw.Widget>> _buildTable(md.Element tableElement) async {
    final rows = <pw.TableRow>[];
    final tableChildren = tableElement.children;
    if (tableChildren == null) return const [];

    final hasImages = _containsImage(tableElement);
    final maxColumns = _countTableColumns(tableElement);
    final double? cellMaxWidth = hasImages && maxColumns > 0
        ? ((contentWidth / maxColumns) - 14).clamp(40.0, contentWidth)
        : null;
    final double cellMaxHeight = (contentHeight * 0.42).clamp(120.0, 290.0);

    for (final section in tableChildren) {
      if (section is! md.Element) continue;
      final sectionChildren = section.children;
      if (sectionChildren == null) continue;

      if (section.tag == 'thead') {
        for (final tr in sectionChildren) {
          if (tr is md.Element && tr.tag == 'tr') {
            final trChildren = tr.children;
            if (trChildren == null) continue;
            final cells = <pw.Widget>[];
            for (final th in trChildren) {
              if (th is md.Element && th.tag == 'th') {
                cells.add(await _buildTableCell(
                  th,
                  isHeader: true,
                  maxImageWidth: cellMaxWidth,
                  maxImageHeight: cellMaxHeight,
                ));
              }
            }
            if (cells.isNotEmpty) {
              rows.add(
                pw.TableRow(
                  repeat: true,
                  decoration: const pw.BoxDecoration(color: _codeBg),
                  children: cells,
                ),
              );
            }
          }
        }
      } else if (section.tag == 'tbody') {
        int rowIndex = 0;
        for (final tr in sectionChildren) {
          if (tr is md.Element && tr.tag == 'tr') {
            final trChildren = tr.children;
            if (trChildren == null) continue;
            final cells = <pw.Widget>[];
            for (final td in trChildren) {
              if (td is md.Element && td.tag == 'td') {
                cells.add(await _buildTableCell(
                  td,
                  isHeader: false,
                  maxImageWidth: cellMaxWidth,
                  maxImageHeight: cellMaxHeight,
                ));
              }
            }
            if (cells.isNotEmpty) {
              rows.add(
                pw.TableRow(
                  decoration: rowIndex % 2 == 1
                      ? const pw.BoxDecoration(color: PdfColor.fromInt(0xFFFAFBFC))
                      : null,
                  children: cells,
                ),
              );
              rowIndex++;
            }
          }
        }
      } else if (section.tag == 'tr') {
        // Fallback for tables without thead/tbody wrappers
        final cells = <pw.Widget>[];
        for (final cell in sectionChildren) {
          if (cell is md.Element) {
            cells.add(await _buildTableCell(
              cell,
              isHeader: cell.tag == 'th',
              maxImageWidth: cellMaxWidth,
              maxImageHeight: cellMaxHeight,
            ));
          }
        }
        if (cells.isNotEmpty) {
          rows.add(pw.TableRow(children: cells));
        }
      }
    }

    if (rows.isEmpty) return const [];

    final table = pw.Table(
      border: pw.TableBorder.all(color: _codeBorder, width: 0.6),
      defaultColumnWidth: hasImages
          ? const pw.FlexColumnWidth()
          : const pw.IntrinsicColumnWidth(),
      defaultVerticalAlignment: hasImages
          ? pw.TableCellVerticalAlignment.middle
          : pw.TableCellVerticalAlignment.top,
      children: rows,
    );

    // Keep compact image tables (e.g. header + single image row) together so
    // MultiPage does not leave an orphan header row at the bottom of a page.
    if (hasImages && rows.length <= 2) {
      return [
        pw.Inseparable(
          child: pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 6),
            child: table,
          ),
        ),
      ];
    }

    return [
      pw.SizedBox(height: 6),
      table,
      pw.SizedBox(height: 6),
    ];
  }

  Future<pw.Widget> _buildTableCell(
    md.Element cell, {
    required bool isHeader,
    required double? maxImageWidth,
    required double maxImageHeight,
  }) async {
    final alignment = _parseAlignment(cell.attributes['align']);
    final baseStyle = pw.TextStyle(
      font: isHeader ? fonts.bold : fonts.regular,
      fontSize: isHeader ? 9.5 : 9,
      color: _textPrimary,
    );

    if (_containsImage(cell)) {
      final crossAxis = _crossAxisForAlignment(alignment);
      final widgets = await _buildMixedInlineWidgets(
        cell.children ?? [],
        baseStyle: baseStyle,
        crossAxisAlignment: crossAxis,
        maxImageWidth: maxImageWidth,
        maxImageHeight: maxImageHeight,
        showImageCaption: false,
        imageVerticalPadding: 2,
        textBottomPadding: 2,
      );
      final child = widgets.isEmpty
          ? pw.SizedBox.shrink()
          : widgets.length == 1
              ? widgets.first
              : pw.Column(
                  crossAxisAlignment: crossAxis,
                  mainAxisSize: pw.MainAxisSize.min,
                  children: widgets,
                );
      return pw.Container(
        padding: const pw.EdgeInsets.all(6),
        alignment: alignment,
        child: child,
      );
    }

    final spans = _convertInlineNodes(cell.children ?? []);
    return pw.Container(
      padding: const pw.EdgeInsets.all(6),
      alignment: alignment,
      child: pw.RichText(
        text: pw.TextSpan(
          children: spans.isEmpty
              ? [pw.TextSpan(text: cell.textContent.trim())]
              : spans,
          style: baseStyle,
        ),
      ),
    );
  }

  int _countTableColumns(md.Element tableElement) {
    var maxCols = 0;
    for (final section in tableElement.children ?? <md.Node>[]) {
      if (section is! md.Element) continue;
      if (section.tag == 'tr') {
        final count = section.children?.whereType<md.Element>().length ?? 0;
        if (count > maxCols) maxCols = count;
      } else if (section.tag == 'thead' || section.tag == 'tbody') {
        for (final tr in section.children ?? <md.Node>[]) {
          if (tr is md.Element && tr.tag == 'tr') {
            final count = tr.children?.whereType<md.Element>().length ?? 0;
            if (count > maxCols) maxCols = count;
          }
        }
      }
    }
    return maxCols;
  }

  bool _containsImage(md.Node node) {
    if (node is! md.Element) return false;
    if (node.tag == 'img') return true;
    final children = node.children;
    if (children == null) return false;
    return children.any(_containsImage);
  }

  (md.Element, String?)? _extractImageNode(md.Node node) {
    if (node is! md.Element) return null;
    if (node.tag == 'img') return (node, null);
    if (node.tag == 'a') {
      final nonEmpty = (node.children ?? <md.Node>[]).where((child) {
        if (child is md.Text) return child.text.trim().isNotEmpty;
        return true;
      }).toList();
      if (nonEmpty.length == 1 &&
          nonEmpty.first is md.Element &&
          (nonEmpty.first as md.Element).tag == 'img') {
        return (nonEmpty.first as md.Element, node.attributes['href']);
      }
    }
    return null;
  }

  Future<List<pw.Widget>> _buildMixedInlineWidgets(
    List<md.Node> nodes, {
    required pw.TextStyle baseStyle,
    required pw.CrossAxisAlignment crossAxisAlignment,
    required double? maxImageWidth,
    required double maxImageHeight,
    required bool showImageCaption,
    required double imageVerticalPadding,
    required double textBottomPadding,
  }) async {
    final widgets = <pw.Widget>[];
    final pendingInline = <md.Node>[];

    void flushInline() {
      if (pendingInline.isEmpty) return;
      final hasVisibleText = pendingInline.any(
        (n) => n.textContent.trim().isNotEmpty,
      );
      if (hasVisibleText) {
        final spans = _convertInlineNodes(pendingInline);
        if (spans.isNotEmpty) {
          widgets.add(
            pw.Padding(
              padding: pw.EdgeInsets.only(bottom: textBottomPadding),
              child: pw.RichText(
                text: pw.TextSpan(children: spans, style: baseStyle),
              ),
            ),
          );
        }
      }
      pendingInline.clear();
    }

    for (final node in nodes) {
      final extracted = _extractImageNode(node);
      if (extracted != null) {
        flushInline();
        final (imgElement, href) = extracted;
        final imgWidget = await _buildImageElement(
          imgElement,
          maxWidth: maxImageWidth,
          maxHeight: maxImageHeight,
          showCaption: showImageCaption,
          verticalPadding: imageVerticalPadding,
          crossAxisAlignment: crossAxisAlignment,
        );
        if (imgWidget != null) {
          if (href != null && href.isNotEmpty) {
            widgets.add(pw.UrlLink(destination: href, child: imgWidget));
          } else {
            widgets.add(imgWidget);
          }
        }
      } else {
        pendingInline.add(node);
      }
    }
    flushInline();
    return widgets;
  }

  pw.CrossAxisAlignment _crossAxisForAlignment(pw.Alignment alignment) {
    if (alignment == pw.Alignment.center) return pw.CrossAxisAlignment.center;
    if (alignment == pw.Alignment.centerRight) return pw.CrossAxisAlignment.end;
    return pw.CrossAxisAlignment.start;
  }

  pw.Alignment _parseAlignment(String? align) {
    switch (align?.toLowerCase()) {
      case 'center':
        return pw.Alignment.center;
      case 'right':
        return pw.Alignment.centerRight;
      default:
        return pw.Alignment.centerLeft;
    }
  }

  Future<pw.Widget?> _buildImageElement(
    md.Element element, {
    double? maxWidth,
    double maxHeight = 300,
    bool showCaption = true,
    double verticalPadding = 8,
    pw.CrossAxisAlignment crossAxisAlignment = pw.CrossAxisAlignment.start,
  }) async {
    final src = element.attributes['src'];
    final alt = element.attributes['alt'] ?? '';

    if (src == null || src.isEmpty) return null;

    final resolved = ImageResolver.resolve(src, basePath: basePath);
    if (resolved != null) {
      try {
        Uint8List? imageBytes;
        switch (resolved) {
          case LocalFileImage(:final path):
            final file = File(path);
            if (await file.exists()) {
              imageBytes = await file.readAsBytes();
            }
          case DataUriImage(:final uriData):
            if (uriData.mimeType.startsWith('image/')) {
              imageBytes = uriData.contentAsBytes();
            }
          case NetworkImageTarget(:final uri):
            final response =
                await http.get(uri).timeout(const Duration(seconds: 5));
            if (response.statusCode == 200) {
              imageBytes = response.bodyBytes;
            }
          case ResourceImageTarget(:final path):
            final data = await rootBundle.load(path);
            imageBytes = data.buffer.asUint8List();
        }

        if (imageBytes != null && imageBytes.isNotEmpty) {
          final image = pw.MemoryImage(imageBytes);
          final double? boundedWidth = resolved.width != null
              ? (maxWidth != null
                  ? resolved.width!.clamp(1.0, maxWidth)
                  : resolved.width!)
              : null;
          final double? boundedHeight = resolved.height?.clamp(1.0, maxHeight);
          return pw.Padding(
            padding: pw.EdgeInsets.symmetric(vertical: verticalPadding),
            child: pw.Column(
              crossAxisAlignment: crossAxisAlignment,
              mainAxisSize: pw.MainAxisSize.min,
              children: [
                pw.ConstrainedBox(
                  constraints: pw.BoxConstraints(
                    maxWidth: maxWidth ?? double.infinity,
                    maxHeight: maxHeight,
                  ),
                  child: pw.Image(
                    image,
                    width: boundedWidth,
                    height: boundedHeight,
                    fit: pw.BoxFit.contain,
                  ),
                ),
                if (showCaption && alt.isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 4),
                    child: pw.Text(
                      alt,
                      style: pw.TextStyle(
                        font: fonts.regular,
                        fontSize: 8.5,
                        color: _textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          );
        }
      } catch (_) {
        // Ignore image load error and fallback
      }
    }

    // Fallback if image not found or cannot be loaded
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(vertical: verticalPadding.clamp(2.0, 4.0)),
      child: pw.Text(
        alt.isNotEmpty ? '[Image: $alt]' : '[Image: $src]',
        style: pw.TextStyle(
          font: fonts.regular,
          fontSize: 9,
          color: _textMuted,
        ),
      ),
    );
  }

  List<pw.TextSpan> _convertInlineNodes(
    List<md.Node> nodes, {
    pw.TextStyle? inheritedStyle,
  }) {
    final spans = <pw.TextSpan>[];

    for (final node in nodes) {
      if (node is md.Text) {
        spans.add(pw.TextSpan(
          text: node.text,
          style: inheritedStyle,
        ));
      } else if (node is md.Element) {
        switch (node.tag) {
          case 'strong':
          case 'b':
            spans.addAll(_convertInlineNodes(
              node.children ?? [],
              inheritedStyle: (inheritedStyle ?? const pw.TextStyle()).copyWith(
                font: fonts.bold,
              ),
            ));
            break;

          case 'em':
          case 'i':
            spans.addAll(_convertInlineNodes(
              node.children ?? [],
              inheritedStyle: (inheritedStyle ?? const pw.TextStyle()).copyWith(
                font: fonts.italic ?? fonts.regular,
                fontStyle: pw.FontStyle.italic,
              ),
            ));
            break;

          case 'code':
            spans.add(pw.TextSpan(
              text: node.textContent,
              style: (inheritedStyle ?? const pw.TextStyle()).copyWith(
                font: fonts.mono,
                fontSize: 9,
                color: _codeInlineColor,
              ),
            ));
            break;

          case 'a':
            final href = node.attributes['href'] ?? '';
            final text = node.textContent;
            spans.add(pw.TextSpan(
              text: text.isNotEmpty ? text : href,
              style: (inheritedStyle ?? const pw.TextStyle()).copyWith(
                color: _linkBlue,
                decoration: pw.TextDecoration.underline,
              ),
            ));
            break;

          case 'del':
            spans.addAll(_convertInlineNodes(
              node.children ?? [],
              inheritedStyle: (inheritedStyle ?? const pw.TextStyle()).copyWith(
                decoration: pw.TextDecoration.lineThrough,
              ),
            ));
            break;

          case 'img':
            final alt = node.attributes['alt'] ?? '';
            final src = node.attributes['src'] ?? '';
            final label = alt.isNotEmpty ? alt : src;
            if (label.isNotEmpty) {
              spans.add(pw.TextSpan(
                text: '[Image: $label]',
                style: (inheritedStyle ?? const pw.TextStyle()).copyWith(
                  color: _textMuted,
                ),
              ));
            }
            break;

          default:
            if (node.children != null && node.children!.isNotEmpty) {
              spans.addAll(_convertInlineNodes(
                node.children!,
                inheritedStyle: inheritedStyle,
              ));
            } else {
              spans.add(pw.TextSpan(
                text: node.textContent,
                style: inheritedStyle,
              ));
            }
            break;
        }
      }
    }

    return spans;
  }
}
