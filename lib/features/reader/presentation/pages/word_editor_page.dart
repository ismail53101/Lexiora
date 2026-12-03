import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

// =============================================================================
// SECTION 1: ENUMS & DOCUMENT DATA MODELS
// =============================================================================

enum BlockType { paragraph, image, table, pageBreak }

enum ParagraphStyleType {
  normal,
  title,
  subtitle,
  heading1,
  heading2,
  heading3,
  heading4,
  quote,
  code,
}

enum ListType { none, bullet, numbered, checklist }

enum TextAlignOption { left, center, right, justify }

enum ImageAlignment { left, center, right }

enum ImageWrapMode { inlineBlock, squareLeft, squareRight, topAndBottom }

enum TableBorderStyle { all, outer, horizontal, none }

enum PageSizeOption { a4, letter }

enum PageOrientation { portrait, landscape }

enum PageNumberPosition {
  none,
  headerLeft,
  headerCenter,
  headerRight,
  footerLeft,
  footerCenter,
  footerRight,
}

enum ToolbarCategory { text, paragraph, insert, document }

/// Inline formatting attributes for a run of text.
class TextStyleAttributes {
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikethrough;
  final bool superscript;
  final bool subscript;
  final String? fontFamily;
  final double? fontSize;
  final int? colorValue;
  final int? highlightColorValue;
  final String? linkUrl;

  const TextStyleAttributes({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikethrough = false,
    this.superscript = false,
    this.subscript = false,
    this.fontFamily,
    this.fontSize,
    this.colorValue,
    this.highlightColorValue,
    this.linkUrl,
  });

  static const Object _sentinel = Object();

  TextStyleAttributes copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strikethrough,
    bool? superscript,
    bool? subscript,
    Object? fontFamily = _sentinel,
    Object? fontSize = _sentinel,
    Object? colorValue = _sentinel,
    Object? highlightColorValue = _sentinel,
    Object? linkUrl = _sentinel,
  }) {
    return TextStyleAttributes(
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strikethrough: strikethrough ?? this.strikethrough,
      superscript: superscript ?? this.superscript,
      subscript: subscript ?? this.subscript,
      fontFamily:
          fontFamily == _sentinel ? this.fontFamily : fontFamily as String?,
      fontSize: fontSize == _sentinel ? this.fontSize : fontSize as double?,
      colorValue:
          colorValue == _sentinel ? this.colorValue : colorValue as int?,
      highlightColorValue: highlightColorValue == _sentinel
          ? this.highlightColorValue
          : highlightColorValue as int?,
      linkUrl: linkUrl == _sentinel ? this.linkUrl : linkUrl as String?,
    );
  }

  TextStyleAttributes cleared() => const TextStyleAttributes();

  Map<String, dynamic> toJson() => {
        if (bold) 'bold': true,
        if (italic) 'italic': true,
        if (underline) 'underline': true,
        if (strikethrough) 'strikethrough': true,
        if (superscript) 'superscript': true,
        if (subscript) 'subscript': true,
        if (fontFamily != null) 'fontFamily': fontFamily,
        if (fontSize != null) 'fontSize': fontSize,
        if (colorValue != null) 'colorValue': colorValue,
        if (highlightColorValue != null)
          'highlightColorValue': highlightColorValue,
        if (linkUrl != null) 'linkUrl': linkUrl,
      };

  factory TextStyleAttributes.fromJson(Map<String, dynamic> json) {
    return TextStyleAttributes(
      bold: json['bold'] as bool? ?? false,
      italic: json['italic'] as bool? ?? false,
      underline: json['underline'] as bool? ?? false,
      strikethrough: json['strikethrough'] as bool? ?? false,
      superscript: json['superscript'] as bool? ?? false,
      subscript: json['subscript'] as bool? ?? false,
      fontFamily: json['fontFamily'] as String?,
      fontSize: (json['fontSize'] as num?)?.toDouble(),
      colorValue: json['colorValue'] as int?,
      highlightColorValue: json['highlightColorValue'] as int?,
      linkUrl: json['linkUrl'] as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TextStyleAttributes &&
        other.bold == bold &&
        other.italic == italic &&
        other.underline == underline &&
        other.strikethrough == strikethrough &&
        other.superscript == superscript &&
        other.subscript == subscript &&
        other.fontFamily == fontFamily &&
        other.fontSize == fontSize &&
        other.colorValue == colorValue &&
        other.highlightColorValue == highlightColorValue &&
        other.linkUrl == linkUrl;
  }

  @override
  int get hashCode => Object.hash(
        bold,
        italic,
        underline,
        strikethrough,
        superscript,
        subscript,
        fontFamily,
        fontSize,
        colorValue,
        highlightColorValue,
        linkUrl,
      );
}

/// A contiguous run of text sharing the same inline formatting.
class TextRun {
  String text;
  TextStyleAttributes style;

  TextRun({
    required this.text,
    this.style = const TextStyleAttributes(),
  });

  TextRun copyWith({String? text, TextStyleAttributes? style}) {
    return TextRun(
      text: text ?? this.text,
      style: style ?? this.style,
    );
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        'style': style.toJson(),
      };

  factory TextRun.fromJson(Map<String, dynamic> json) {
    return TextRun(
      text: json['text'] as String? ?? '',
      style: json['style'] is Map<String, dynamic>
          ? TextStyleAttributes.fromJson(json['style'] as Map<String, dynamic>)
          : const TextStyleAttributes(),
    );
  }
}

/// Paragraph-level attributes.
class ParagraphAttributes {
  final ParagraphStyleType styleType;
  final TextAlignOption alignment;
  final ListType listType;
  final int listLevel;
  final bool isChecked;
  final double indentLeft;
  final double firstLineIndent;
  final double spaceBefore;
  final double spaceAfter;
  final double lineSpacing;

  const ParagraphAttributes({
    this.styleType = ParagraphStyleType.normal,
    this.alignment = TextAlignOption.left,
    this.listType = ListType.none,
    this.listLevel = 0,
    this.isChecked = false,
    this.indentLeft = 0.0,
    this.firstLineIndent = 0.0,
    this.spaceBefore = 0.0,
    this.spaceAfter = 6.0,
    this.lineSpacing = 1.25,
  });

  ParagraphAttributes copyWith({
    ParagraphStyleType? styleType,
    TextAlignOption? alignment,
    ListType? listType,
    int? listLevel,
    bool? isChecked,
    double? indentLeft,
    double? firstLineIndent,
    double? spaceBefore,
    double? spaceAfter,
    double? lineSpacing,
  }) {
    return ParagraphAttributes(
      styleType: styleType ?? this.styleType,
      alignment: alignment ?? this.alignment,
      listType: listType ?? this.listType,
      listLevel: listLevel ?? this.listLevel,
      isChecked: isChecked ?? this.isChecked,
      indentLeft: indentLeft ?? this.indentLeft,
      firstLineIndent: firstLineIndent ?? this.firstLineIndent,
      spaceBefore: spaceBefore ?? this.spaceBefore,
      spaceAfter: spaceAfter ?? this.spaceAfter,
      lineSpacing: lineSpacing ?? this.lineSpacing,
    );
  }

  Map<String, dynamic> toJson() => {
        'styleType': styleType.name,
        'alignment': alignment.name,
        'listType': listType.name,
        'listLevel': listLevel,
        'isChecked': isChecked,
        'indentLeft': indentLeft,
        'firstLineIndent': firstLineIndent,
        'spaceBefore': spaceBefore,
        'spaceAfter': spaceAfter,
        'lineSpacing': lineSpacing,
      };

  factory ParagraphAttributes.fromJson(Map<String, dynamic> json) {
    return ParagraphAttributes(
      styleType: ParagraphStyleType.values.firstWhere(
        (e) => e.name == json['styleType'],
        orElse: () => ParagraphStyleType.normal,
      ),
      alignment: TextAlignOption.values.firstWhere(
        (e) => e.name == json['alignment'],
        orElse: () => TextAlignOption.left,
      ),
      listType: ListType.values.firstWhere(
        (e) => e.name == json['listType'],
        orElse: () => ListType.none,
      ),
      listLevel: (json['listLevel'] as num?)?.toInt() ?? 0,
      isChecked: json['isChecked'] as bool? ?? false,
      indentLeft: (json['indentLeft'] as num?)?.toDouble() ?? 0.0,
      firstLineIndent: (json['firstLineIndent'] as num?)?.toDouble() ?? 0.0,
      spaceBefore: (json['spaceBefore'] as num?)?.toDouble() ?? 0.0,
      spaceAfter: (json['spaceAfter'] as num?)?.toDouble() ?? 6.0,
      lineSpacing: (json['lineSpacing'] as num?)?.toDouble() ?? 1.25,
    );
  }
}

/// Base class for all document blocks.
abstract class DocumentBlock {
  final String id;
  BlockType get type;

  DocumentBlock({required this.id});

  Map<String, dynamic> toJson();
  DocumentBlock deepCopy();

  static DocumentBlock fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String? ?? 'paragraph';
    switch (typeStr) {
      case 'image':
        return ImageBlock.fromJson(json);
      case 'table':
        return TableBlock.fromJson(json);
      case 'pageBreak':
        return PageBreakBlock.fromJson(json);
      case 'paragraph':
      default:
        return ParagraphBlock.fromJson(json);
    }
  }
}

/// Rich text paragraph block.
class ParagraphBlock extends DocumentBlock {
  List<TextRun> runs;
  ParagraphAttributes attributes;

  ParagraphBlock({
    required super.id,
    List<TextRun>? runs,
    this.attributes = const ParagraphAttributes(),
  }) : runs = runs ?? [TextRun(text: '')];

  @override
  BlockType get type => BlockType.paragraph;

  String get plainText => runs.map((r) => r.text).join();

  bool get isEmpty => plainText.isEmpty;

  /// Normalizes runs by removing empty runs (keeping at least one) and merging
  /// adjacent runs that share identical formatting.
  void normalizeRuns() {
    final cleaned = <TextRun>[];
    for (final run in runs) {
      if (run.text.isEmpty) continue;
      if (cleaned.isNotEmpty && cleaned.last.style == run.style) {
        cleaned.last.text += run.text;
      } else {
        cleaned.add(run.copyWith());
      }
    }
    if (cleaned.isEmpty) {
      final preservedStyle =
          runs.isNotEmpty ? runs.first.style : const TextStyleAttributes();
      cleaned.add(TextRun(text: '', style: preservedStyle));
    }
    runs = cleaned;
  }

  /// Returns the TextStyleAttributes active at [offset].
  TextStyleAttributes styleAt(int offset) {
    if (runs.isEmpty) return const TextStyleAttributes();
    int pos = 0;
    for (final run in runs) {
      final end = pos + run.text.length;
      if (offset <= end) return run.style;
      pos = end;
    }
    return runs.last.style;
  }

  /// Replaces character range [start, end) with [replacement] using [style].
  void replaceRange(
    int start,
    int end,
    String replacement, {
    TextStyleAttributes? style,
  }) {
    final total = plainText.length;
    final s = start.clamp(0, total);
    final e = end.clamp(s, total);
    final effectiveStyle = style ?? styleAt(s);

    final newRuns = <TextRun>[];
    int pos = 0;
    bool inserted = false;

    for (final run in runs) {
      final rStart = pos;
      final rEnd = pos + run.text.length;
      pos = rEnd;

      if (rEnd <= s) {
        newRuns.add(run.copyWith());
      } else if (rStart >= e) {
        if (!inserted && replacement.isNotEmpty) {
          newRuns.add(TextRun(text: replacement, style: effectiveStyle));
          inserted = true;
        }
        newRuns.add(run.copyWith());
      } else {
        // Overlapping run
        if (rStart < s) {
          newRuns.add(TextRun(
            text: run.text.substring(0, s - rStart),
            style: run.style,
          ));
        }
        if (!inserted && replacement.isNotEmpty) {
          newRuns.add(TextRun(text: replacement, style: effectiveStyle));
          inserted = true;
        }
        if (rEnd > e) {
          newRuns.add(TextRun(
            text: run.text.substring(e - rStart),
            style: run.style,
          ));
        }
      }
    }

    if (!inserted && replacement.isNotEmpty) {
      newRuns.add(TextRun(text: replacement, style: effectiveStyle));
    }
    if (newRuns.isEmpty) {
      newRuns.add(TextRun(text: '', style: effectiveStyle));
    }
    runs = newRuns;
    normalizeRuns();
  }

  /// Applies a transform to the style of characters in [start, end).
  void formatRange(
    int start,
    int end,
    TextStyleAttributes Function(TextStyleAttributes current) transform,
  ) {
    final total = plainText.length;
    if (total == 0) {
      runs = [
        TextRun(
          text: '',
          style: transform(
            runs.isNotEmpty ? runs.first.style : const TextStyleAttributes(),
          ),
        ),
      ];
      return;
    }
    final s = start.clamp(0, total);
    final e = end.clamp(s, total);
    if (s == e) return;

    final newRuns = <TextRun>[];
    int pos = 0;
    for (final run in runs) {
      final rStart = pos;
      final rEnd = pos + run.text.length;
      pos = rEnd;

      if (rEnd <= s || rStart >= e) {
        newRuns.add(run.copyWith());
      } else {
        if (rStart < s) {
          newRuns.add(TextRun(
            text: run.text.substring(0, s - rStart),
            style: run.style,
          ));
        }
        final overlapStart = math.max(rStart, s) - rStart;
        final overlapEnd = math.min(rEnd, e) - rStart;
        newRuns.add(TextRun(
          text: run.text.substring(overlapStart, overlapEnd),
          style: transform(run.style),
        ));
        if (rEnd > e) {
          newRuns.add(TextRun(
            text: run.text.substring(e - rStart),
            style: run.style,
          ));
        }
      }
    }
    runs = newRuns;
    normalizeRuns();
  }

  /// Splits this paragraph at [offset] and returns the right-hand runs.
  List<TextRun> splitAt(int offset) {
    final total = plainText.length;
    final splitPos = offset.clamp(0, total);
    final left = <TextRun>[];
    final right = <TextRun>[];

    int pos = 0;
    for (final run in runs) {
      final rStart = pos;
      final rEnd = pos + run.text.length;
      pos = rEnd;

      if (rEnd <= splitPos) {
        left.add(run.copyWith());
      } else if (rStart >= splitPos) {
        right.add(run.copyWith());
      } else {
        final cut = splitPos - rStart;
        left.add(TextRun(text: run.text.substring(0, cut), style: run.style));
        right.add(TextRun(text: run.text.substring(cut), style: run.style));
      }
    }

    runs = left.isEmpty
        ? [TextRun(text: '', style: styleAt(splitPos))]
        : left;
    normalizeRuns();

    if (right.isEmpty) {
      return [TextRun(text: '', style: styleAt(splitPos))];
    }
    return right;
  }

  @override
  ParagraphBlock deepCopy() => ParagraphBlock(
        id: id,
        runs: runs.map((r) => r.copyWith()).toList(),
        attributes: attributes,
      );

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': 'paragraph',
        'runs': runs.map((r) => r.toJson()).toList(),
        'attributes': attributes.toJson(),
      };

  factory ParagraphBlock.fromJson(Map<String, dynamic> json) {
    final rawRuns = json['runs'] as List<dynamic>? ?? [];
    final runs = rawRuns
        .whereType<Map<String, dynamic>>()
        .map(TextRun.fromJson)
        .toList();
    return ParagraphBlock(
      id: json['id'] as String? ?? _generateId(),
      runs: runs.isEmpty ? [TextRun(text: '')] : runs,
      attributes: json['attributes'] is Map<String, dynamic>
          ? ParagraphAttributes.fromJson(
              json['attributes'] as Map<String, dynamic>)
          : const ParagraphAttributes(),
    );
  }
}

/// Embedded image block with base64 persistence, dimensions, alignment, and wrap.
class ImageBlock extends DocumentBlock {
  String base64Data;
  double width;
  double height;
  double aspectRatio;
  ImageAlignment alignment;
  ImageWrapMode wrapMode;
  String? caption;

  ImageBlock({
    required super.id,
    required this.base64Data,
    this.width = 240,
    this.height = 180,
    this.aspectRatio = 4 / 3,
    this.alignment = ImageAlignment.center,
    this.wrapMode = ImageWrapMode.inlineBlock,
    this.caption,
  });

  Uint8List get bytes => base64Decode(base64Data);

  @override
  BlockType get type => BlockType.image;

  @override
  ImageBlock deepCopy() => ImageBlock(
        id: id,
        base64Data: base64Data,
        width: width,
        height: height,
        aspectRatio: aspectRatio,
        alignment: alignment,
        wrapMode: wrapMode,
        caption: caption,
      );

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': 'image',
        'base64Data': base64Data,
        'width': width,
        'height': height,
        'aspectRatio': aspectRatio,
        'alignment': alignment.name,
        'wrapMode': wrapMode.name,
        if (caption != null) 'caption': caption,
      };

  factory ImageBlock.fromJson(Map<String, dynamic> json) {
    return ImageBlock(
      id: json['id'] as String? ?? _generateId(),
      base64Data: json['base64Data'] as String? ?? '',
      width: (json['width'] as num?)?.toDouble() ?? 240,
      height: (json['height'] as num?)?.toDouble() ?? 180,
      aspectRatio: (json['aspectRatio'] as num?)?.toDouble() ?? (4 / 3),
      alignment: ImageAlignment.values.firstWhere(
        (e) => e.name == json['alignment'],
        orElse: () => ImageAlignment.center,
      ),
      wrapMode: ImageWrapMode.values.firstWhere(
        (e) => e.name == json['wrapMode'],
        orElse: () => ImageWrapMode.inlineBlock,
      ),
      caption: json['caption'] as String?,
    );
  }
}

/// Cell data inside a TableBlock.
class TableCellData {
  List<TextRun> runs;
  TextAlignOption alignment;
  int? backgroundColorValue;
  int colSpan;
  int rowSpan;
  bool isMergedPlaceholder;

  TableCellData({
    List<TextRun>? runs,
    this.alignment = TextAlignOption.left,
    this.backgroundColorValue,
    this.colSpan = 1,
    this.rowSpan = 1,
    this.isMergedPlaceholder = false,
  }) : runs = runs ?? [TextRun(text: '')];

  String get plainText => runs.map((r) => r.text).join();

  TableCellData deepCopy() => TableCellData(
        runs: runs.map((r) => r.copyWith()).toList(),
        alignment: alignment,
        backgroundColorValue: backgroundColorValue,
        colSpan: colSpan,
        rowSpan: rowSpan,
        isMergedPlaceholder: isMergedPlaceholder,
      );

  Map<String, dynamic> toJson() => {
        'runs': runs.map((r) => r.toJson()).toList(),
        'alignment': alignment.name,
        if (backgroundColorValue != null)
          'backgroundColorValue': backgroundColorValue,
        'colSpan': colSpan,
        'rowSpan': rowSpan,
        if (isMergedPlaceholder) 'isMergedPlaceholder': true,
      };

  factory TableCellData.fromJson(Map<String, dynamic> json) {
    final rawRuns = json['runs'] as List<dynamic>? ?? [];
    final runs = rawRuns
        .whereType<Map<String, dynamic>>()
        .map(TextRun.fromJson)
        .toList();
    return TableCellData(
      runs: runs.isEmpty ? [TextRun(text: '')] : runs,
      alignment: TextAlignOption.values.firstWhere(
        (e) => e.name == json['alignment'],
        orElse: () => TextAlignOption.left,
      ),
      backgroundColorValue: json['backgroundColorValue'] as int?,
      colSpan: (json['colSpan'] as num?)?.toInt() ?? 1,
      rowSpan: (json['rowSpan'] as num?)?.toInt() ?? 1,
      isMergedPlaceholder: json['isMergedPlaceholder'] as bool? ?? false,
    );
  }
}

/// Editable table block supporting rows, columns, merge/split, borders, and styling.
class TableBlock extends DocumentBlock {
  int rows;
  int cols;
  List<List<TableCellData>> cells;
  ImageAlignment alignment;
  TableBorderStyle borderStyle;
  int borderColorValue;

  TableBlock({
    required super.id,
    required this.rows,
    required this.cols,
    List<List<TableCellData>>? cells,
    this.alignment = ImageAlignment.center,
    this.borderStyle = TableBorderStyle.all,
    this.borderColorValue = 0xFFB0BEC5,
  }) : cells = cells ??
            List.generate(
              rows,
              (_) => List.generate(cols, (_) => TableCellData()),
            );

  @override
  BlockType get type => BlockType.table;

  void addRow({int? atIndex}) {
    final idx = (atIndex ?? rows).clamp(0, rows);
    cells.insert(idx, List.generate(cols, (_) => TableCellData()));
    rows++;
  }

  bool deleteRow(int index) {
    if (rows <= 1 || index < 0 || index >= rows) return false;
    cells.removeAt(index);
    rows--;
    return true;
  }

  void addColumn({int? atIndex}) {
    final idx = (atIndex ?? cols).clamp(0, cols);
    for (final row in cells) {
      row.insert(idx, TableCellData());
    }
    cols++;
  }

  bool deleteColumn(int index) {
    if (cols <= 1 || index < 0 || index >= cols) return false;
    for (final row in cells) {
      row.removeAt(index);
    }
    cols--;
    return true;
  }

  /// Merges [r, c] with its right neighbor (or below if at last column).
  bool mergeAdjacentCell(int r, int c) {
    if (r < 0 || r >= rows || c < 0 || c >= cols) return false;
    final cell = cells[r][c];
    if (cell.isMergedPlaceholder) return false;

    final targetCol = c + cell.colSpan;
    if (targetCol < cols && !cells[r][targetCol].isMergedPlaceholder) {
      final neighbor = cells[r][targetCol];
      final combinedText = [
        cell.plainText,
        neighbor.plainText,
      ].where((t) => t.isNotEmpty).join(' ');
      cell.runs = [
        TextRun(
          text: combinedText,
          style: cell.runs.isNotEmpty
              ? cell.runs.first.style
              : const TextStyleAttributes(),
        ),
      ];
      cell.colSpan += neighbor.colSpan;
      neighbor.isMergedPlaceholder = true;
      neighbor.runs = [TextRun(text: '')];
      return true;
    }

    final targetRow = r + cell.rowSpan;
    if (targetRow < rows && !cells[targetRow][c].isMergedPlaceholder) {
      final neighbor = cells[targetRow][c];
      final combinedText = [
        cell.plainText,
        neighbor.plainText,
      ].where((t) => t.isNotEmpty).join(' ');
      cell.runs = [
        TextRun(
          text: combinedText,
          style: cell.runs.isNotEmpty
              ? cell.runs.first.style
              : const TextStyleAttributes(),
        ),
      ];
      cell.rowSpan += neighbor.rowSpan;
      neighbor.isMergedPlaceholder = true;
      neighbor.runs = [TextRun(text: '')];
      return true;
    }
    return false;
  }

  /// Splits a merged cell back into individual 1x1 cells.
  bool splitCell(int r, int c) {
    if (r < 0 || r >= rows || c < 0 || c >= cols) return false;
    final cell = cells[r][c];
    if (cell.colSpan <= 1 && cell.rowSpan <= 1) return false;
    for (int rr = r; rr < math.min(rows, r + cell.rowSpan); rr++) {
      for (int cc = c; cc < math.min(cols, c + cell.colSpan); cc++) {
        if (rr == r && cc == c) continue;
        cells[rr][cc] = TableCellData();
      }
    }
    cell.colSpan = 1;
    cell.rowSpan = 1;
    return true;
  }

  @override
  TableBlock deepCopy() => TableBlock(
        id: id,
        rows: rows,
        cols: cols,
        cells: cells
            .map((row) => row.map((cell) => cell.deepCopy()).toList())
            .toList(),
        alignment: alignment,
        borderStyle: borderStyle,
        borderColorValue: borderColorValue,
      );

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': 'table',
        'rows': rows,
        'cols': cols,
        'cells': cells
            .map((row) => row.map((cell) => cell.toJson()).toList())
            .toList(),
        'alignment': alignment.name,
        'borderStyle': borderStyle.name,
        'borderColorValue': borderColorValue,
      };

  factory TableBlock.fromJson(Map<String, dynamic> json) {
    final rows = (json['rows'] as num?)?.toInt() ?? 2;
    final cols = (json['cols'] as num?)?.toInt() ?? 2;
    final rawCells = json['cells'] as List<dynamic>? ?? [];
    final cells = rawCells
        .whereType<List<dynamic>>()
        .map(
          (row) => row
              .whereType<Map<String, dynamic>>()
              .map(TableCellData.fromJson)
              .toList(),
        )
        .toList();
    return TableBlock(
      id: json['id'] as String? ?? _generateId(),
      rows: cells.isNotEmpty ? cells.length : rows,
      cols: cells.isNotEmpty && cells.first.isNotEmpty
          ? cells.first.length
          : cols,
      cells: cells.isNotEmpty ? cells : null,
      alignment: ImageAlignment.values.firstWhere(
        (e) => e.name == json['alignment'],
        orElse: () => ImageAlignment.center,
      ),
      borderStyle: TableBorderStyle.values.firstWhere(
        (e) => e.name == json['borderStyle'],
        orElse: () => TableBorderStyle.all,
      ),
      borderColorValue: json['borderColorValue'] as int? ?? 0xFFB0BEC5,
    );
  }
}

/// Explicit page break block.
class PageBreakBlock extends DocumentBlock {
  PageBreakBlock({required super.id});

  @override
  BlockType get type => BlockType.pageBreak;

  @override
  PageBreakBlock deepCopy() => PageBreakBlock(id: id);

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': 'pageBreak',
      };

  factory PageBreakBlock.fromJson(Map<String, dynamic> json) {
    return PageBreakBlock(
      id: json['id'] as String? ?? _generateId(),
    );
  }
}

/// Header or Footer configuration.
class HeaderFooterConfig {
  final String text;
  final bool bold;
  final bool italic;
  final double fontSize;
  final int? colorValue;
  final TextAlignOption alignment;

  const HeaderFooterConfig({
    this.text = '',
    this.bold = false,
    this.italic = false,
    this.fontSize = 11.0,
    this.colorValue,
    this.alignment = TextAlignOption.left,
  });

  HeaderFooterConfig copyWith({
    String? text,
    bool? bold,
    bool? italic,
    double? fontSize,
    int? colorValue,
    TextAlignOption? alignment,
  }) {
    return HeaderFooterConfig(
      text: text ?? this.text,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      fontSize: fontSize ?? this.fontSize,
      colorValue: colorValue ?? this.colorValue,
      alignment: alignment ?? this.alignment,
    );
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        'bold': bold,
        'italic': italic,
        'fontSize': fontSize,
        if (colorValue != null) 'colorValue': colorValue,
        'alignment': alignment.name,
      };

  factory HeaderFooterConfig.fromJson(Map<String, dynamic> json) {
    return HeaderFooterConfig(
      text: json['text'] as String? ?? '',
      bold: json['bold'] as bool? ?? false,
      italic: json['italic'] as bool? ?? false,
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 11.0,
      colorValue: json['colorValue'] as int?,
      alignment: TextAlignOption.values.firstWhere(
        (e) => e.name == json['alignment'],
        orElse: () => TextAlignOption.left,
      ),
    );
  }
}

/// Page layout settings (A4/Letter, Portrait/Landscape, Margins, Header/Footer, Page Numbers).
class PageSettings {
  final PageSizeOption pageSize;
  final PageOrientation orientation;
  final double marginTop;
  final double marginBottom;
  final double marginLeft;
  final double marginRight;
  final HeaderFooterConfig header;
  final HeaderFooterConfig footer;
  final bool showPageNumbers;
  final PageNumberPosition pageNumberPosition;

  const PageSettings({
    this.pageSize = PageSizeOption.a4,
    this.orientation = PageOrientation.portrait,
    this.marginTop = 36.0,
    this.marginBottom = 36.0,
    this.marginLeft = 36.0,
    this.marginRight = 36.0,
    this.header = const HeaderFooterConfig(),
    this.footer = const HeaderFooterConfig(),
    this.showPageNumbers = true,
    this.pageNumberPosition = PageNumberPosition.footerRight,
  });

  /// Logical canvas width in logical pixels (scaled for mobile readability).
  double get logicalWidth {
    final baseW = pageSize == PageSizeOption.a4 ? 595.0 : 612.0;
    final baseH = pageSize == PageSizeOption.a4 ? 842.0 : 792.0;
    return orientation == PageOrientation.portrait ? baseW : baseH;
  }

  double get logicalHeight {
    final baseW = pageSize == PageSizeOption.a4 ? 595.0 : 612.0;
    final baseH = pageSize == PageSizeOption.a4 ? 842.0 : 792.0;
    return orientation == PageOrientation.portrait ? baseH : baseW;
  }

  PageSettings copyWith({
    PageSizeOption? pageSize,
    PageOrientation? orientation,
    double? marginTop,
    double? marginBottom,
    double? marginLeft,
    double? marginRight,
    HeaderFooterConfig? header,
    HeaderFooterConfig? footer,
    bool? showPageNumbers,
    PageNumberPosition? pageNumberPosition,
  }) {
    return PageSettings(
      pageSize: pageSize ?? this.pageSize,
      orientation: orientation ?? this.orientation,
      marginTop: marginTop ?? this.marginTop,
      marginBottom: marginBottom ?? this.marginBottom,
      marginLeft: marginLeft ?? this.marginLeft,
      marginRight: marginRight ?? this.marginRight,
      header: header ?? this.header,
      footer: footer ?? this.footer,
      showPageNumbers: showPageNumbers ?? this.showPageNumbers,
      pageNumberPosition: pageNumberPosition ?? this.pageNumberPosition,
    );
  }

  Map<String, dynamic> toJson() => {
        'pageSize': pageSize.name,
        'orientation': orientation.name,
        'marginTop': marginTop,
        'marginBottom': marginBottom,
        'marginLeft': marginLeft,
        'marginRight': marginRight,
        'header': header.toJson(),
        'footer': footer.toJson(),
        'showPageNumbers': showPageNumbers,
        'pageNumberPosition': pageNumberPosition.name,
      };

  factory PageSettings.fromJson(Map<String, dynamic> json) {
    return PageSettings(
      pageSize: PageSizeOption.values.firstWhere(
        (e) => e.name == json['pageSize'],
        orElse: () => PageSizeOption.a4,
      ),
      orientation: PageOrientation.values.firstWhere(
        (e) => e.name == json['orientation'],
        orElse: () => PageOrientation.portrait,
      ),
      marginTop: (json['marginTop'] as num?)?.toDouble() ?? 36.0,
      marginBottom: (json['marginBottom'] as num?)?.toDouble() ?? 36.0,
      marginLeft: (json['marginLeft'] as num?)?.toDouble() ?? 36.0,
      marginRight: (json['marginRight'] as num?)?.toDouble() ?? 36.0,
      header: json['header'] is Map<String, dynamic>
          ? HeaderFooterConfig.fromJson(json['header'] as Map<String, dynamic>)
          : const HeaderFooterConfig(),
      footer: json['footer'] is Map<String, dynamic>
          ? HeaderFooterConfig.fromJson(json['footer'] as Map<String, dynamic>)
          : const HeaderFooterConfig(),
      showPageNumbers: json['showPageNumbers'] as bool? ?? true,
      pageNumberPosition: PageNumberPosition.values.firstWhere(
        (e) => e.name == json['pageNumberPosition'],
        orElse: () => PageNumberPosition.footerRight,
      ),
    );
  }
}

/// Top-level WordDocument model.
class WordDocument {
  final String id;
  String title;
  DateTime createdAt;
  DateTime updatedAt;
  List<DocumentBlock> blocks;
  PageSettings pageSettings;

  WordDocument({
    String? id,
    this.title = 'Untitled Document',
    DateTime? createdAt,
    DateTime? updatedAt,
    List<DocumentBlock>? blocks,
    this.pageSettings = const PageSettings(),
  })  : id = id ?? _generateId(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now(),
        blocks = blocks ?? [ParagraphBlock(id: _generateId())];

  WordDocument deepCopy() => WordDocument(
        id: id,
        title: title,
        createdAt: createdAt,
        updatedAt: updatedAt,
        blocks: blocks.map((b) => b.deepCopy()).toList(),
        pageSettings: pageSettings,
      );

  Map<String, dynamic> toJson() => {
        'version': 1,
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'blocks': blocks.map((b) => b.toJson()).toList(),
        'pageSettings': pageSettings.toJson(),
      };

  factory WordDocument.fromJson(Map<String, dynamic> json) {
    final rawBlocks = json['blocks'] as List<dynamic>? ?? [];
    final blocks = rawBlocks
        .whereType<Map<String, dynamic>>()
        .map(DocumentBlock.fromJson)
        .toList();
    return WordDocument(
      id: json['id'] as String? ?? _generateId(),
      title: json['title'] as String? ?? 'Untitled Document',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      blocks: blocks.isEmpty ? [ParagraphBlock(id: _generateId())] : blocks,
      pageSettings: json['pageSettings'] is Map<String, dynamic>
          ? PageSettings.fromJson(json['pageSettings'] as Map<String, dynamic>)
          : const PageSettings(),
    );
  }
}

/// Live document statistics.
class DocumentStats {
  final int wordCount;
  final int charCountNoSpaces;
  final int charCountWithSpaces;
  final int paragraphCount;
  final int pageCount;

  const DocumentStats({
    required this.wordCount,
    required this.charCountNoSpaces,
    required this.charCountWithSpaces,
    required this.paragraphCount,
    required this.pageCount,
  });

  static DocumentStats compute(WordDocument doc) {
    int words = 0;
    int charsNoSpaces = 0;
    int charsWithSpaces = 0;
    int paragraphs = 0;
    int pages = 1;

    final wordRegex = RegExp(r'\S+');

    for (final block in doc.blocks) {
      if (block is ParagraphBlock) {
        paragraphs++;
        final text = block.plainText;
        charsWithSpaces += text.length;
        charsNoSpaces += text.replaceAll(RegExp(r'\s+'), '').length;
        words += wordRegex.allMatches(text).length;
      } else if (block is TableBlock) {
        for (final row in block.cells) {
          for (final cell in row) {
            if (cell.isMergedPlaceholder) continue;
            final text = cell.plainText;
            charsWithSpaces += text.length;
            charsNoSpaces += text.replaceAll(RegExp(r'\s+'), '').length;
            words += wordRegex.allMatches(text).length;
          }
        }
      } else if (block is PageBreakBlock) {
        pages++;
      }
    }

    return DocumentStats(
      wordCount: words,
      charCountNoSpaces: charsNoSpaces,
      charCountWithSpaces: charsWithSpaces,
      paragraphCount: paragraphs,
      pageCount: pages,
    );
  }
}

/// Search match location inside a paragraph block.
class FindMatch {
  final String blockId;
  final int start;
  final int end;

  const FindMatch({
    required this.blockId,
    required this.start,
    required this.end,
  });
}

int _idCounter = 0;
String _generateId() {
  _idCounter++;
  return 'blk_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
}

// =============================================================================
// SECTION 2: UNDO / REDO MANAGER
// =============================================================================

class _EditorSnapshot {
  final WordDocument document;
  final String? activeBlockId;
  final int cursorOffset;

  _EditorSnapshot({
    required this.document,
    this.activeBlockId,
    this.cursorOffset = 0,
  });
}

class _UndoRedoManager {
  final List<_EditorSnapshot> _undoStack = [];
  final List<_EditorSnapshot> _redoStack = [];
  static const int maxSteps = 100;
  DateTime _lastPushTime = DateTime.fromMillisecondsSinceEpoch(0);

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  void clear() {
    _undoStack.clear();
    _redoStack.clear();
  }

  void push(
    WordDocument doc, {
    String? activeBlockId,
    int cursorOffset = 0,
    bool coalesceTyping = false,
  }) {
    final now = DateTime.now();
    if (coalesceTyping &&
        _undoStack.isNotEmpty &&
        now.difference(_lastPushTime).inMilliseconds < 700) {
      _redoStack.clear();
      return;
    }
    _lastPushTime = now;
    _undoStack.add(_EditorSnapshot(
      document: doc.deepCopy(),
      activeBlockId: activeBlockId,
      cursorOffset: cursorOffset,
    ));
    if (_undoStack.length > maxSteps) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  _EditorSnapshot? undo(
    WordDocument currentDoc, {
    String? activeBlockId,
    int cursorOffset = 0,
  }) {
    if (_undoStack.isEmpty) return null;
    _redoStack.add(_EditorSnapshot(
      document: currentDoc.deepCopy(),
      activeBlockId: activeBlockId,
      cursorOffset: cursorOffset,
    ));
    return _undoStack.removeLast();
  }

  _EditorSnapshot? redo(
    WordDocument currentDoc, {
    String? activeBlockId,
    int cursorOffset = 0,
  }) {
    if (_redoStack.isEmpty) return null;
    _undoStack.add(_EditorSnapshot(
      document: currentDoc.deepCopy(),
      activeBlockId: activeBlockId,
      cursorOffset: cursorOffset,
    ));
    return _redoStack.removeLast();
  }
}

// =============================================================================
// SECTION 3: RICH TEXT EDITING CONTROLLER
// =============================================================================

/// Custom TextEditingController that renders inline TextRuns, ParagraphStyle,
/// hyperlinks, and Find highlights while preserving 1-to-1 character offsets
/// with Flutter's native Android/iOS TextField & IME.
class RichBlockEditingController extends TextEditingController {
  ParagraphBlock block;
  TextStyleAttributes activeTypingStyle;
  bool isDarkCanvas;
  List<FindMatch> matchesForBlock;
  FindMatch? activeMatch;

  String _lastSyncedText;

  RichBlockEditingController({
    required this.block,
    this.activeTypingStyle = const TextStyleAttributes(),
    this.isDarkCanvas = false,
    this.matchesForBlock = const [],
    this.activeMatch,
  })  : _lastSyncedText = block.plainText,
        super(text: block.plainText);

  void syncFromBlock(ParagraphBlock updatedBlock) {
    block = updatedBlock;
    final nextText = updatedBlock.plainText;
    if (text != nextText) {
      final sel = selection;
      _lastSyncedText = nextText;
      value = value.copyWith(
        text: nextText,
        selection: TextSelection.collapsed(
          offset: sel.baseOffset.clamp(0, nextText.length),
        ),
        composing: TextRange.empty,
      );
    } else {
      _lastSyncedText = nextText;
    }
  }

  /// Applies text diffs from native IME/keyboard input into [block.runs].
  void commitTextChangeToBlock(String newText) {
    if (newText == _lastSyncedText) return;
    final oldText = _lastSyncedText;

    // Find common prefix
    int prefix = 0;
    final minLen = math.min(oldText.length, newText.length);
    while (prefix < minLen && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }

    // Find common suffix
    int oldSuffix = oldText.length;
    int newSuffix = newText.length;
    while (oldSuffix > prefix &&
        newSuffix > prefix &&
        oldText.codeUnitAt(oldSuffix - 1) == newText.codeUnitAt(newSuffix - 1)) {
      oldSuffix--;
      newSuffix--;
    }

    final inserted = newText.substring(prefix, newSuffix);
    final styleForInsert = inserted.isNotEmpty ? activeTypingStyle : null;
    block.replaceRange(prefix, oldSuffix, inserted, style: styleForInsert);
    _lastSyncedText = newText;
  }

  static TextStyle baseStyleForParagraph(
    ParagraphAttributes attrs, {
    required bool isDarkCanvas,
  }) {
    final defaultColor = isDarkCanvas ? const Color(0xFFE6E8EC) : const Color(0xFF1F2328);
    switch (attrs.styleType) {
      case ParagraphStyleType.title:
        return TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          color: defaultColor,
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.subtitle:
        return TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w400,
          color: isDarkCanvas ? const Color(0xFFA0A8B3) : const Color(0xFF57606A),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.heading1:
        return TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w700,
          color: isDarkCanvas ? const Color(0xFF79B8FF) : const Color(0xFF1B4F9C),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.heading2:
        return TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: isDarkCanvas ? const Color(0xFF9ECBFF) : const Color(0xFF245FB3),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.heading3:
        return TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
          color: defaultColor,
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.heading4:
        return TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          fontStyle: FontStyle.italic,
          color: defaultColor,
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.quote:
        return TextStyle(
          fontSize: 14.5,
          fontStyle: FontStyle.italic,
          color: isDarkCanvas ? const Color(0xFFB3BAC4) : const Color(0xFF4A5568),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.code:
        return TextStyle(
          fontSize: 13,
          fontFamily: 'monospace',
          color: isDarkCanvas ? const Color(0xFFD2A8FF) : const Color(0xFF24292F),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.normal:
        return TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w400,
          color: defaultColor,
          height: attrs.lineSpacing,
        );
    }
  }

  TextStyle _resolveRunStyle(TextStyle base, TextStyleAttributes attrs) {
    final decorations = <TextDecoration>[];
    if (attrs.underline || attrs.linkUrl != null) {
      decorations.add(TextDecoration.underline);
    }
    if (attrs.strikethrough ||
        (block.attributes.listType == ListType.checklist &&
            block.attributes.isChecked)) {
      decorations.add(TextDecoration.lineThrough);
    }

    double? effectiveSize = attrs.fontSize ?? base.fontSize;
    final fontFeatures = <ui.FontFeature>[];
    if (attrs.superscript) {
      effectiveSize = (effectiveSize ?? 14.5) * 0.72;
      fontFeatures.add(const ui.FontFeature.superscripts());
    } else if (attrs.subscript) {
      effectiveSize = (effectiveSize ?? 14.5) * 0.72;
      fontFeatures.add(const ui.FontFeature.subscripts());
    }

    Color? textColor = attrs.colorValue != null ? Color(attrs.colorValue!) : base.color;
    if (attrs.linkUrl != null && attrs.colorValue == null) {
      textColor = isDarkCanvas ? const Color(0xFF58A6FF) : const Color(0xFF0969DA);
    }
    if (block.attributes.listType == ListType.checklist &&
        block.attributes.isChecked &&
        attrs.colorValue == null) {
      textColor = textColor?.withOpacity(0.55);
    }

    return base.copyWith(
      fontWeight: attrs.bold ? FontWeight.w700 : base.fontWeight,
      fontStyle: attrs.italic ? FontStyle.italic : base.fontStyle,
      decoration: decorations.isEmpty
          ? TextDecoration.none
          : TextDecoration.combine(decorations),
      decorationColor: textColor,
      fontFamily: attrs.fontFamily ?? base.fontFamily,
      fontSize: effectiveSize,
      color: textColor,
      backgroundColor: attrs.highlightColorValue != null
          ? Color(attrs.highlightColorValue!)
          : null,
      fontFeatures: fontFeatures.isEmpty ? null : fontFeatures,
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = baseStyleForParagraph(
      block.attributes,
      isDarkCanvas: isDarkCanvas,
    );
    final currentText = text;
    if (currentText.isEmpty) {
      return TextSpan(style: base, text: '');
    }

    // Build character-accurate spans from block.runs
    final children = <InlineSpan>[];
    int pos = 0;

    for (final run in block.runs) {
      if (run.text.isEmpty) continue;
      final rStart = pos;
      final rEnd = pos + run.text.length;
      pos = rEnd;

      final runStyle = _resolveRunStyle(base, run.style);

      // Split run by any overlapping Find matches
      final overlapping = matchesForBlock
          .where((m) => m.end > rStart && m.start < rEnd)
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));

      if (overlapping.isEmpty) {
        children.add(TextSpan(text: run.text, style: runStyle));
      } else {
        int cursor = rStart;
        for (final m in overlapping) {
          final mStart = math.max(rStart, m.start);
          final mEnd = math.min(rEnd, m.end);
          if (mStart > cursor) {
            children.add(TextSpan(
              text: run.text.substring(cursor - rStart, mStart - rStart),
              style: runStyle,
            ));
          }
          final isCurrent = activeMatch != null &&
              activeMatch!.blockId == m.blockId &&
              activeMatch!.start == m.start &&
              activeMatch!.end == m.end;
          children.add(TextSpan(
            text: run.text.substring(mStart - rStart, mEnd - rStart),
            style: runStyle.copyWith(
              backgroundColor: isCurrent
                  ? const Color(0xFFFF9800)
                  : const Color(0xFFFFEB3B),
              color: Colors.black,
            ),
          ));
          cursor = mEnd;
        }
        if (cursor < rEnd) {
          children.add(TextSpan(
            text: run.text.substring(cursor - rStart),
            style: runStyle,
          ));
        }
      }
    }

    // Safety fallback if runs drifted from text length
    if (pos != currentText.length) {
      return TextSpan(text: currentText, style: base);
    }

    return TextSpan(style: base, children: children);
  }
}

// =============================================================================
// SECTION 4: PERSISTENCE & PURE-DART EXPORT (DOCX, PDF, TXT)
// =============================================================================

class _DocumentStorageService {
  static Future<Directory> _docsDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/word_editor_docs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<File> saveDocument(WordDocument doc) async {
    doc.updatedAt = DateTime.now();
    final dir = await _docsDir();
    final file = File('${dir.path}/${doc.id}.wdoc.json');
    final encoded = jsonEncode(doc.toJson());
    await file.writeAsString(encoded, flush: true);
    return file;
  }

  static Future<List<WordDocument>> listDocuments() async {
    try {
      final dir = await _docsDir();
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.wdoc.json'))
          .toList();
      final docs = <WordDocument>[];
      for (final file in files) {
        try {
          final raw = await file.readAsString();
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            docs.add(WordDocument.fromJson(decoded));
          }
        } catch (_) {
          // Skip corrupted file without crashing the list
        }
      }
      docs.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return docs;
    } catch (_) {
      return [];
    }
  }

  static Future<void> deleteDocument(String id) async {
    final dir = await _docsDir();
    final file = File('${dir.path}/$id.wdoc.json');
    if (await file.exists()) {
      await file.delete();
    }
  }
}

/// Pure-Dart export service for TXT, DOCX (OpenXML ZIP), and PDF 1.4.
class _WordExportService {
  static String toPlainText(WordDocument doc) {
    final buf = StringBuffer();
    if (doc.pageSettings.header.text.isNotEmpty) {
      buf.writeln('[Header: ${doc.pageSettings.header.text}]');
      buf.writeln();
    }

    int numCounter = 0;
    for (final block in doc.blocks) {
      if (block is ParagraphBlock) {
        if (block.attributes.listType == ListType.numbered) {
          numCounter++;
        } else {
          numCounter = 0;
        }
        final prefix = switch (block.attributes.listType) {
          ListType.bullet => '• ',
          ListType.numbered => '$numCounter. ',
          ListType.checklist => block.attributes.isChecked ? '[x] ' : '[ ] ',
          ListType.none => '',
        };
        buf.writeln('$prefix${block.plainText}');
      } else if (block is TableBlock) {
        numCounter = 0;
        for (final row in block.cells) {
          final cols = row
              .where((c) => !c.isMergedPlaceholder)
              .map((c) => c.plainText)
              .join(' | ');
          buf.writeln('| $cols |');
        }
        buf.writeln();
      } else if (block is ImageBlock) {
        numCounter = 0;
        buf.writeln('[Image${block.caption != null ? ': ${block.caption}' : ''}]');
      } else if (block is PageBreakBlock) {
        numCounter = 0;
        buf.writeln('\n--- Page Break ---\n');
      }
    }

    if (doc.pageSettings.footer.text.isNotEmpty) {
      buf.writeln();
      buf.writeln('[Footer: ${doc.pageSettings.footer.text}]');
    }
    return buf.toString();
  }

  static Future<File> exportTxt(WordDocument doc) async {
    final dir = await getTemporaryDirectory();
    final safeName = _sanitizeFileName(doc.title);
    final file = File('${dir.path}/$safeName.txt');
    await file.writeAsString(toPlainText(doc), flush: true);
    return file;
  }

  static Future<File> exportDocx(WordDocument doc) async {
    final dir = await getTemporaryDirectory();
    final safeName = _sanitizeFileName(doc.title);
    final file = File('${dir.path}/$safeName.docx');

    final zipEntries = <_ZipEntry>[];
    final mediaRels = <String>[];
    final hyperlinkRels = <String, String>{};
    int relIdCounter = 2; // rId1 reserved for styles

    // Collect images & hyperlinks
    int imgIndex = 1;
    final imageRelMap = <String, String>{};
    for (final block in doc.blocks) {
      if (block is ImageBlock && block.base64Data.isNotEmpty) {
        final rId = 'rId${relIdCounter++}';
        final mediaName = 'media/image$imgIndex.png';
        imgIndex++;
        imageRelMap[block.id] = rId;
        mediaRels.add(
          '<Relationship Id="$rId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="$mediaName"/>',
        );
        zipEntries.add(_ZipEntry('word/$mediaName', block.bytes));
      } else if (block is ParagraphBlock) {
        for (final run in block.runs) {
          if (run.style.linkUrl != null &&
              !hyperlinkRels.containsKey(run.style.linkUrl)) {
            final rId = 'rId${relIdCounter++}';
            hyperlinkRels[run.style.linkUrl!] = rId;
          }
        }
      }
    }

    // Header & Footer relationships
    String? headerRelId;
    if (doc.pageSettings.header.text.isNotEmpty ||
        (doc.pageSettings.showPageNumbers &&
            doc.pageSettings.pageNumberPosition.name.startsWith('header'))) {
      headerRelId = 'rId${relIdCounter++}';
      mediaRels.add(
        '<Relationship Id="$headerRelId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>',
      );
      zipEntries.add(_ZipEntry(
        'word/header1.xml',
        utf8.encode(_buildHeaderFooterXml(
          isHeader: true,
          config: doc.pageSettings.header,
          includePageNumber: doc.pageSettings.showPageNumbers &&
              doc.pageSettings.pageNumberPosition.name.startsWith('header'),
        )),
      ));
    }

    String? footerRelId;
    if (doc.pageSettings.footer.text.isNotEmpty ||
        (doc.pageSettings.showPageNumbers &&
            doc.pageSettings.pageNumberPosition.name.startsWith('footer'))) {
      footerRelId = 'rId${relIdCounter++}';
      mediaRels.add(
        '<Relationship Id="$footerRelId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>',
      );
      zipEntries.add(_ZipEntry(
        'word/footer1.xml',
        utf8.encode(_buildHeaderFooterXml(
          isHeader: false,
          config: doc.pageSettings.footer,
          includePageNumber: doc.pageSettings.showPageNumbers &&
              doc.pageSettings.pageNumberPosition.name.startsWith('footer'),
        )),
      ));
    }

    for (final entry in hyperlinkRels.entries) {
      mediaRels.add(
        '<Relationship Id="${entry.value}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="${_xmlEscape(entry.key)}" TargetMode="External"/>',
      );
    }

    // [Content_Types].xml
    zipEntries.add(_ZipEntry(
      '[Content_Types].xml',
      utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  ${headerRelId != null ? '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>' : ''}
  ${footerRelId != null ? '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>' : ''}
</Types>'''),
    ));

    // _rels/.rels
    zipEntries.add(_ZipEntry(
      '_rels/.rels',
      utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>'''),
    ));

    // word/_rels/document.xml.rels
    zipEntries.add(_ZipEntry(
      'word/_rels/document.xml.rels',
      utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  ${mediaRels.join('\n  ')}
</Relationships>'''),
    ));

    // word/document.xml
    final bodyXml = StringBuffer();
    int numCounter = 0;
    for (final block in doc.blocks) {
      if (block is ParagraphBlock) {
        if (block.attributes.listType == ListType.numbered) {
          numCounter++;
        } else {
          numCounter = 0;
        }
        bodyXml.writeln(_buildParagraphXml(block, hyperlinkRels, numCounter));
      } else if (block is PageBreakBlock) {
        numCounter = 0;
        bodyXml.writeln('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      } else if (block is TableBlock) {
        numCounter = 0;
        bodyXml.writeln(_buildTableXml(block));
      } else if (block is ImageBlock && imageRelMap.containsKey(block.id)) {
        numCounter = 0;
        bodyXml.writeln(
          _buildImageXml(block, imageRelMap[block.id]!),
        );
      }
    }

    // Page size in twips (1 pt = 20 twips)
    final pgW = (doc.pageSettings.logicalWidth * 20).round();
    final pgH = (doc.pageSettings.logicalHeight * 20).round();
    final mTop = (doc.pageSettings.marginTop * 20).round();
    final mBottom = (doc.pageSettings.marginBottom * 20).round();
    final mLeft = (doc.pageSettings.marginLeft * 20).round();
    final mRight = (doc.pageSettings.marginRight * 20).round();

    final documentXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
  xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
  xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
  <w:body>
    $bodyXml
    <w:sectPr>
      ${headerRelId != null ? '<w:headerReference w:type="default" r:id="$headerRelId"/>' : ''}
      ${footerRelId != null ? '<w:footerReference w:type="default" r:id="$footerRelId"/>' : ''}
      <w:pgSz w:w="$pgW" w:h="$pgH" ${doc.pageSettings.orientation == PageOrientation.landscape ? 'w:orient="landscape"' : ''}/>
      <w:pgMar w:top="$mTop" w:right="$mRight" w:bottom="$mBottom" w:left="$mLeft" w:header="720" w:footer="720" w:gutter="0"/>
    </w:sectPr>
  </w:body>
</w:document>''';

    zipEntries.add(_ZipEntry('word/document.xml', utf8.encode(documentXml)));
    final zipBytes = _buildZip(zipEntries);
    await file.writeAsBytes(zipBytes, flush: true);
    return file;
  }

  static String _buildHeaderFooterXml({
    required bool isHeader,
    required HeaderFooterConfig config,
    required bool includePageNumber,
  }) {
    final tag = isHeader ? 'hdr' : 'ftr';
    final align = switch (config.alignment) {
      TextAlignOption.center => 'center',
      TextAlignOption.right => 'right',
      TextAlignOption.justify => 'both',
      TextAlignOption.left => 'left',
    };
    final pageField = includePageNumber
        ? '<w:r><w:t xml:space="preserve">  Page </w:t></w:r><w:fldSimple w:instr="PAGE"/>'
        : '';
    return '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:$tag xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:p>
    <w:pPr><w:jc w:val="$align"/></w:pPr>
    <w:r>
      <w:rPr>
        ${config.bold ? '<w:b/>' : ''}
        ${config.italic ? '<w:i/>' : ''}
        <w:sz w:val="${(config.fontSize * 2).round()}"/>
      </w:rPr>
      <w:t xml:space="preserve">${_xmlEscape(config.text)}</w:t>
    </w:r>
    $pageField
  </w:p>
</w:$tag>''';
  }

  static String _buildParagraphXml(
    ParagraphBlock block,
    Map<String, String> hyperlinkRels,
    int numCounter,
  ) {
    final attrs = block.attributes;
    final align = switch (attrs.alignment) {
      TextAlignOption.center => 'center',
      TextAlignOption.right => 'right',
      TextAlignOption.justify => 'both',
      TextAlignOption.left => 'left',
    };
    final leftTwips = ((attrs.indentLeft + attrs.listLevel * 24) * 20).round();
    final firstLineTwips = (attrs.firstLineIndent * 20).round();
    final beforeTwips = (attrs.spaceBefore * 20).round();
    final afterTwips = (attrs.spaceAfter * 20).round();
    final lineTwips = (attrs.lineSpacing * 240).round();

    final listPrefix = switch (attrs.listType) {
      ListType.bullet => '• ',
      ListType.numbered => '$numCounter. ',
      ListType.checklist => attrs.isChecked ? '☑ ' : '☐ ',
      ListType.none => '',
    };

    final runsXml = StringBuffer();
    if (listPrefix.isNotEmpty) {
      runsXml.write(
        '<w:r><w:t xml:space="preserve">${_xmlEscape(listPrefix)}</w:t></w:r>',
      );
    }

    final baseStyle = RichBlockEditingController.baseStyleForParagraph(
      attrs,
      isDarkCanvas: false,
    );

    for (final run in block.runs) {
      final rPr = StringBuffer('<w:rPr>');
      if (run.style.bold || (baseStyle.fontWeight?.index ?? 3) >= 5) {
        rPr.write('<w:b/>');
      }
      if (run.style.italic || baseStyle.fontStyle == FontStyle.italic) {
        rPr.write('<w:i/>');
      }
      if (run.style.underline || run.style.linkUrl != null) {
        rPr.write('<w:u w:val="single"/>');
      }
      if (run.style.strikethrough) {
        rPr.write('<w:strike/>');
      }
      if (run.style.superscript) {
        rPr.write('<w:vertAlign w:val="superscript"/>');
      } else if (run.style.subscript) {
        rPr.write('<w:vertAlign w:val="subscript"/>');
      }
      final sz = ((run.style.fontSize ?? baseStyle.fontSize ?? 12) * 2).round();
      rPr.write('<w:sz w:val="$sz"/>');
      if (run.style.colorValue != null) {
        final hex = (run.style.colorValue! & 0xFFFFFF)
            .toRadixString(16)
            .padLeft(6, '0')
            .toUpperCase();
        rPr.write('<w:color w:val="$hex"/>');
      }
      if (run.style.fontFamily != null) {
        rPr.write('<w:rFonts w:ascii="${_xmlEscape(run.style.fontFamily!)}"/>');
      }
      rPr.write('</w:rPr>');

      final rXml =
          '<w:r>$rPr<w:t xml:space="preserve">${_xmlEscape(run.text)}</w:t></w:r>';
      if (run.style.linkUrl != null && hyperlinkRels.containsKey(run.style.linkUrl)) {
        runsXml.write(
          '<w:hyperlink r:id="${hyperlinkRels[run.style.linkUrl]}">$rXml</w:hyperlink>',
        );
      } else {
        runsXml.write(rXml);
      }
    }

    return '''<w:p>
  <w:pPr>
    <w:jc w:val="$align"/>
    <w:ind w:left="$leftTwips" w:firstLine="$firstLineTwips"/>
    <w:spacing w:before="$beforeTwips" w:after="$afterTwips" w:line="$lineTwips" w:lineRule="auto"/>
  </w:pPr>
  $runsXml
</w:p>''';
  }

  static String _buildTableXml(TableBlock table) {
    final rowsXml = StringBuffer();
    for (final row in table.cells) {
      rowsXml.write('<w:tr>');
      for (final cell in row) {
        if (cell.isMergedPlaceholder) continue;
        final fillHex = cell.backgroundColorValue != null
            ? (cell.backgroundColorValue! & 0xFFFFFF)
                .toRadixString(16)
                .padLeft(6, '0')
                .toUpperCase()
            : null;
        rowsXml.write('<w:tc><w:tcPr>');
        if (cell.colSpan > 1) {
          rowsXml.write('<w:gridSpan w:val="${cell.colSpan}"/>');
        }
        if (fillHex != null) {
          rowsXml.write('<w:shd w:val="clear" w:color="auto" w:fill="$fillHex"/>');
        }
        rowsXml.write('</w:tcPr>');
        rowsXml.write(
          '<w:p><w:r><w:t xml:space="preserve">${_xmlEscape(cell.plainText)}</w:t></w:r></w:p></w:tc>',
        );
      }
      rowsXml.write('</w:tr>');
    }
    return '''<w:tbl>
  <w:tblPr>
    <w:tblBorders>
      <w:top w:val="single" w:sz="4" w:space="0" w:color="auto"/>
      <w:left w:val="single" w:sz="4" w:space="0" w:color="auto"/>
      <w:bottom w:val="single" w:sz="4" w:space="0" w:color="auto"/>
      <w:right w:val="single" w:sz="4" w:space="0" w:color="auto"/>
      <w:insideH w:val="single" w:sz="4" w:space="0" w:color="auto"/>
      <w:insideV w:val="single" w:sz="4" w:space="0" w:color="auto"/>
    </w:tblBorders>
  </w:tblPr>
  $rowsXml
</w:tbl>''';
  }

  static String _buildImageXml(ImageBlock img, String rId) {
    final cx = (img.width * 9525).round();
    final cy = (img.height * 9525).round();
    final align = switch (img.alignment) {
      ImageAlignment.left => 'left',
      ImageAlignment.right => 'right',
      ImageAlignment.center => 'center',
    };
    return '''<w:p>
  <w:pPr><w:jc w:val="$align"/></w:pPr>
  <w:r>
    <w:drawing>
      <wp:inline>
        <wp:extent cx="$cx" cy="$cy"/>
        <wp:docPr id="1" name="Image"/>
        <a:graphic>
          <a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">
            <pic:pic>
              <pic:nvPicPr><pic:cNvPr id="0" name="Image"/><pic:cNvPicPr/></pic:nvPicPr>
              <pic:blipFill><a:blip r:embed="$rId"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>
              <pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>
            </pic:pic>
          </a:graphicData>
        </a:graphic>
      </wp:inline>
    </w:drawing>
  </w:r>
</w:p>''';
  }

  /// Pure-Dart multi-page PDF 1.4 generator preserving page size, orientation,
  /// margins, headers, footers, page numbers, text wrapping, headings, lists,
  /// and tables.
  static Future<File> exportPdf(WordDocument doc) async {
    final dir = await getTemporaryDirectory();
    final safeName = _sanitizeFileName(doc.title);
    final file = File('${dir.path}/$safeName.pdf');

    final ps = doc.pageSettings;
    final pageW = ps.logicalWidth;
    final pageH = ps.logicalHeight;
    final contentW = pageW - ps.marginLeft - ps.marginRight;

    final pagesContent = <StringBuffer>[StringBuffer()];
    double y = pageH - ps.marginTop;

    void nextPage() {
      pagesContent.add(StringBuffer());
      y = pageH - ps.marginTop;
    }

    int numCounter = 0;
    for (final block in doc.blocks) {
      if (block is PageBreakBlock) {
        numCounter = 0;
        nextPage();
        continue;
      }
      if (block is ParagraphBlock) {
        if (block.attributes.listType == ListType.numbered) {
          numCounter++;
        } else {
          numCounter = 0;
        }
        final baseStyle = RichBlockEditingController.baseStyleForParagraph(
          block.attributes,
          isDarkCanvas: false,
        );
        final fontSize = baseStyle.fontSize ?? 12.0;
        final isBold = (baseStyle.fontWeight?.index ?? 3) >= 5 ||
            (block.runs.isNotEmpty && block.runs.first.style.bold);
        final fontKey = isBold ? '/F2' : '/F1';
        final prefix = switch (block.attributes.listType) {
          ListType.bullet => '* ',
          ListType.numbered => '$numCounter. ',
          ListType.checklist => block.attributes.isChecked ? '[x] ' : '[ ] ',
          ListType.none => '',
        };
        final fullText = '$prefix${block.plainText}';
        final indent = block.attributes.indentLeft + block.attributes.listLevel * 18.0;
        final maxChars = math.max(12, ((contentW - indent) / (fontSize * 0.52)).floor());
        final wrappedLines = _wrapText(fullText, maxChars);
        final lineHeight = fontSize * block.attributes.lineSpacing;

        y -= block.attributes.spaceBefore;
        for (final line in wrappedLines) {
          if (y - lineHeight < ps.marginBottom) {
            nextPage();
          }
          final x = ps.marginLeft + indent;
          pagesContent.last.writeln(
            'BT $fontKey ${fontSize.toStringAsFixed(1)} Tf ${x.toStringAsFixed(1)} ${y.toStringAsFixed(1)} Td (${_pdfEscape(line)}) Tj ET',
          );
          y -= lineHeight;
        }
        y -= block.attributes.spaceAfter;
      } else if (block is TableBlock) {
        numCounter = 0;
        const rowH = 22.0;
        final colW = contentW / math.max(1, block.cols);
        for (final row in block.cells) {
          if (y - rowH < ps.marginBottom) {
            nextPage();
          }
          for (int c = 0; c < row.length; c++) {
            final cell = row[c];
            if (cell.isMergedPlaceholder) continue;
            final cellX = ps.marginLeft + c * colW;
            final spanW = colW * cell.colSpan;
            pagesContent.last.writeln(
              '0.7 w ${cellX.toStringAsFixed(1)} ${(y - rowH + 6).toStringAsFixed(1)} ${spanW.toStringAsFixed(1)} ${rowH.toStringAsFixed(1)} re S',
            );
            final txt = cell.plainText;
            final clipped = txt.length > 24 ? '${txt.substring(0, 21)}...' : txt;
            pagesContent.last.writeln(
              'BT /F1 10.5 Tf ${(cellX + 4).toStringAsFixed(1)} ${(y - 10).toStringAsFixed(1)} Td (${_pdfEscape(clipped)}) Tj ET',
            );
          }
          y -= rowH;
        }
        y -= 8;
      } else if (block is ImageBlock) {
        numCounter = 0;
        if (y - 28 < ps.marginBottom) nextPage();
        pagesContent.last.writeln(
          'BT /F1 11 Tf ${ps.marginLeft.toStringAsFixed(1)} ${y.toStringAsFixed(1)} Td ([Embedded Image ${block.width.round()}x${block.height.round()}]) Tj ET',
        );
        y -= 24;
      }
    }

    // Add Headers, Footers & Page Numbers to every page
    final totalPages = pagesContent.length;
    for (int i = 0; i < totalPages; i++) {
      final buf = pagesContent[i];
      if (ps.header.text.isNotEmpty) {
        buf.writeln(
          'BT /F1 ${ps.header.fontSize.toStringAsFixed(1)} Tf ${ps.marginLeft.toStringAsFixed(1)} ${(pageH - 22).toStringAsFixed(1)} Td (${_pdfEscape(ps.header.text)}) Tj ET',
        );
      }
      if (ps.footer.text.isNotEmpty) {
        buf.writeln(
          'BT /F1 ${ps.footer.fontSize.toStringAsFixed(1)} Tf ${ps.marginLeft.toStringAsFixed(1)} 18 Td (${_pdfEscape(ps.footer.text)}) Tj ET',
        );
      }
      if (ps.showPageNumbers && ps.pageNumberPosition != PageNumberPosition.none) {
        final label = 'Page ${i + 1} of $totalPages';
        final py = ps.pageNumberPosition.name.startsWith('header')
            ? pageH - 22
            : 18.0;
        final px = ps.pageNumberPosition.name.endsWith('Right')
            ? pageW - ps.marginRight - 65
            : ps.pageNumberPosition.name.endsWith('Center')
                ? (pageW / 2) - 30
                : ps.marginLeft;
        buf.writeln(
          'BT /F1 10 Tf ${px.toStringAsFixed(1)} ${py.toStringAsFixed(1)} Td (${_pdfEscape(label)}) Tj ET',
        );
      }
    }

    // Assemble PDF 1.4 objects
    final objects = <String>[];
    // 1: Catalog, 2: Pages, 3: F1 Helvetica, 4: F2 Helvetica-Bold
    final pageIds = <int>[];
    int nextObjId = 5;
    for (int i = 0; i < pagesContent.length; i++) {
      pageIds.add(nextObjId);
      nextObjId += 2;
    }

    objects.add('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
    objects.add(
      '2 0 obj\n<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] /Count ${pageIds.length} >>\nendobj\n',
    );
    objects.add(
      '3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n',
    );
    objects.add(
      '4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>\nendobj\n',
    );

    for (int i = 0; i < pagesContent.length; i++) {
      final pId = pageIds[i];
      final cId = pId + 1;
      final stream = pagesContent[i].toString();
      objects.add(
        '$pId 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pageW.toStringAsFixed(0)} ${pageH.toStringAsFixed(0)}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents $cId 0 R >>\nendobj\n',
      );
      objects.add(
        '$cId 0 obj\n<< /Length ${stream.length} >>\nstream\n$stream\nendstream\nendobj\n',
      );
    }

    final pdfOut = StringBuffer('%PDF-1.4\n');
    final offsets = <int>[0];
    for (final obj in objects) {
      offsets.add(pdfOut.length);
      pdfOut.write(obj);
    }
    final xrefStart = pdfOut.length;
    pdfOut.writeln('xref');
    pdfOut.writeln('0 ${objects.length + 1}');
    pdfOut.writeln('0000000000 65535 f ');
    for (int i = 1; i < offsets.length; i++) {
      pdfOut.writeln('${offsets[i].toString().padLeft(10, '0')} 00000 n ');
    }
    pdfOut.writeln('trailer');
    pdfOut.writeln('<< /Size ${objects.length + 1} /Root 1 0 R >>');
    pdfOut.writeln('startxref');
    pdfOut.writeln('$xrefStart');
    pdfOut.writeln('%%EOF');

    await file.writeAsBytes(latin1.encode(pdfOut.toString()), flush: true);
    return file;
  }

  static List<String> _wrapText(String text, int maxChars) {
    if (text.isEmpty) return [''];
    final lines = <String>[];
    for (final rawLine in text.split('\n')) {
      if (rawLine.length <= maxChars) {
        lines.add(rawLine);
        continue;
      }
      int idx = 0;
      while (idx < rawLine.length) {
        int end = math.min(idx + maxChars, rawLine.length);
        if (end < rawLine.length) {
          final space = rawLine.lastIndexOf(' ', end);
          if (space > idx) end = space + 1;
        }
        lines.add(rawLine.substring(idx, end).trimRight());
        idx = end;
      }
    }
    return lines;
  }

  static String _pdfEscape(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll('(', '\\(')
      .replaceAll(')', '\\)')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');

  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _sanitizeFileName(String name) {
    final cleaned = name.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_\- ]'), '_');
    return cleaned.isEmpty ? 'document' : cleaned.replaceAll(' ', '_');
  }
}

class _ZipEntry {
  final String name;
  final List<int> bytes;
  _ZipEntry(this.name, this.bytes);
}

/// Minimal pure-Dart ZIP builder using raw Deflate (ZLibCodec(raw: true)).
Uint8List _buildZip(List<_ZipEntry> entries) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  final rawDeflate = ZLibCodec(raw: true);

  for (final entry in entries) {
    final nameBytes = utf8.encode(entry.name);
    final crc = _crc32(entry.bytes);
    final compressed = rawDeflate.encode(entry.bytes);
    final localOffset = out.length;

    // Local file header
    out.add(_u32(0x04034B50));
    out.add(_u16(20));
    out.add(_u16(0));
    out.add(_u16(8)); // Deflate
    out.add(_u16(0));
    out.add(_u16(0));
    out.add(_u32(crc));
    out.add(_u32(compressed.length));
    out.add(_u32(entry.bytes.length));
    out.add(_u16(nameBytes.length));
    out.add(_u16(0));
    out.add(nameBytes);
    out.add(compressed);

    // Central directory header
    central.add(_u32(0x02014B50));
    central.add(_u16(20));
    central.add(_u16(20));
    central.add(_u16(0));
    central.add(_u16(8));
    central.add(_u16(0));
    central.add(_u16(0));
    central.add(_u32(crc));
    central.add(_u32(compressed.length));
    central.add(_u32(entry.bytes.length));
    central.add(_u16(nameBytes.length));
    central.add(_u16(0));
    central.add(_u16(0));
    central.add(_u16(0));
    central.add(_u16(0));
    central.add(_u32(0));
    central.add(_u32(localOffset));
    central.add(nameBytes);
  }

  final centralOffset = out.length;
  final centralBytes = central.toBytes();
  out.add(centralBytes);

  // End of central directory
  out.add(_u32(0x06054B50));
  out.add(_u16(0));
  out.add(_u16(0));
  out.add(_u16(entries.length));
  out.add(_u16(entries.length));
  out.add(_u32(centralBytes.length));
  out.add(_u32(centralOffset));
  out.add(_u16(0));

  return out.toBytes();
}

List<int> _u16(int v) => [v & 0xFF, (v >> 8) & 0xFF];
List<int> _u32(int v) => [
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ];

int _crc32(List<int> data) {
  int crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (int i = 0; i < 8; i++) {
      final mask = -(crc & 1);
      crc = (crc >> 1) ^ (0xEDB88320 & mask);
    }
  }
  return crc ^ 0xFFFFFFFF;
}

// =============================================================================
// SECTION 5: PRIMARY WIDGET - WordEditor
// =============================================================================

class WordEditor extends StatefulWidget {
  /// Optional existing document to open.
  final WordDocument? initialDocument;

  /// Optional callback invoked whenever the document is saved.
  final ValueChanged<WordDocument>? onDocumentSaved;

  /// Initial dark mode state (defaults to system/theme brightness if null).
  final bool? initialDarkMode;

  const WordEditor({
    super.key,
    this.initialDocument,
    this.onDocumentSaved,
    this.initialDarkMode,
  });

  @override
  State<WordEditor> createState() => _WordEditorState();
}

class _WordEditorState extends State<WordEditor> {
  late WordDocument _doc;
  final _UndoRedoManager _undoRedo = _UndoRedoManager();

  // Controllers & FocusNodes keyed by block.id
  final Map<String, RichBlockEditingController> _blockControllers = {};
  final Map<String, FocusNode> _blockFocusNodes = {};
  final Map<String, GlobalKey> _blockKeys = {};

  // Table cell controllers keyed by "tableId:r:c"
  final Map<String, TextEditingController> _tableCellControllers = {};
  final Map<String, FocusNode> _tableCellFocusNodes = {};

  final ScrollController _verticalScrollController = ScrollController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _findController = TextEditingController();
  final TextEditingController _replaceController = TextEditingController();

  // Active editor state
  String? _activeBlockId;
  String? _selectedImageBlockId;
  String? _selectedTableBlockId;
  int? _selectedTableRow;
  int? _selectedTableCol;
  bool _allBlocksSelected = false;

  TextStyleAttributes _activeTypingStyle = const TextStyleAttributes();
  ToolbarCategory _toolbarCategory = ToolbarCategory.text;
  bool _isDirty = false;
  bool _isSaving = false;
  bool _isEditingTitle = false;
  bool _darkMode = false;
  double _zoomScale = 1.0;
  double _baseZoomScale = 1.0;

  // Find & Replace state
  bool _showFindBar = false;
  bool _showReplaceRow = false;
  bool _caseSensitiveFind = false;
  List<FindMatch> _findMatches = [];
  int _activeMatchIndex = -1;

  // Autosave & Stats
  Timer? _autosaveTimer;
  Timer? _statsTimer;
  DocumentStats _stats = const DocumentStats(
    wordCount: 0,
    charCountNoSpaces: 0,
    charCountWithSpaces: 0,
    paragraphCount: 1,
    pageCount: 1,
  );

  // Internal rich-text clipboard
  List<TextRun>? _internalCopiedRuns;

  final ImagePicker _imagePicker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _doc = widget.initialDocument?.deepCopy() ?? WordDocument();
    _titleController.text = _doc.title;
    _stats = DocumentStats.compute(_doc);
    _syncControllersWithDoc();
    if (_doc.blocks.isNotEmpty && _doc.blocks.first is ParagraphBlock) {
      _activeBlockId = _doc.blocks.first.id;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.initialDarkMode != null) {
      _darkMode = widget.initialDarkMode!;
    } else {
      _darkMode = Theme.of(context).brightness == Brightness.dark;
    }
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _statsTimer?.cancel();
    if (_isDirty) {
      // Best-effort flush on exit
      _DocumentStorageService.saveDocument(_doc);
    }
    for (final c in _blockControllers.values) {
      c.dispose();
    }
    for (final f in _blockFocusNodes.values) {
      f.dispose();
    }
    for (final c in _tableCellControllers.values) {
      c.dispose();
    }
    for (final f in _tableCellFocusNodes.values) {
      f.dispose();
    }
    _verticalScrollController.dispose();
    _titleController.dispose();
    _findController.dispose();
    _replaceController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // CONTROLLER & FOCUS MANAGEMENT
  // ---------------------------------------------------------------------------

  void _syncControllersWithDoc() {
    final validBlockIds = _doc.blocks.map((b) => b.id).toSet();

    // Dispose removed paragraph controllers
    _blockControllers.keys
        .where((id) => !validBlockIds.contains(id))
        .toList()
        .forEach((id) {
      _blockControllers.remove(id)?.dispose();
      _blockFocusNodes.remove(id)?.dispose();
      _blockKeys.remove(id);
    });

    for (final block in _doc.blocks) {
      _blockKeys.putIfAbsent(block.id, () => GlobalKey());
      if (block is ParagraphBlock) {
        final existing = _blockControllers[block.id];
        final blockMatches =
            _findMatches.where((m) => m.blockId == block.id).toList();
        final activeMatch = (_activeMatchIndex >= 0 &&
                _activeMatchIndex < _findMatches.length)
            ? _findMatches[_activeMatchIndex]
            : null;

        if (existing == null) {
          final ctrl = RichBlockEditingController(
            block: block,
            activeTypingStyle: _activeTypingStyle,
            isDarkCanvas: _darkMode,
            matchesForBlock: blockMatches,
            activeMatch: activeMatch,
          );
          final focus = FocusNode();
          focus.addListener(() {
            if (focus.hasFocus) {
              _onParagraphFocused(block.id);
            }
          });
          ctrl.addListener(() {
            if (_activeBlockId == block.id) {
              _onSelectionOrTextCursorMoved(block, ctrl);
            }
          });
          _blockControllers[block.id] = ctrl;
          _blockFocusNodes[block.id] = focus;
        } else {
          existing.isDarkCanvas = _darkMode;
          existing.matchesForBlock = blockMatches;
          existing.activeMatch = activeMatch;
          existing.syncFromBlock(block);
        }
      }
    }
  }

  void _onParagraphFocused(String blockId) {
    if (!mounted) return;
    setState(() {
      _activeBlockId = blockId;
      _selectedImageBlockId = null;
      _selectedTableBlockId = null;
      _selectedTableRow = null;
      _selectedTableCol = null;
      _allBlocksSelected = false;
    });
    final block = _findParagraph(blockId);
    final ctrl = _blockControllers[blockId];
    if (block != null && ctrl != null) {
      final offset = ctrl.selection.baseOffset.clamp(0, block.plainText.length);
      _activeTypingStyle = block.styleAt(offset);
      ctrl.activeTypingStyle = _activeTypingStyle;
    }
  }

  void _onSelectionOrTextCursorMoved(
    ParagraphBlock block,
    RichBlockEditingController ctrl,
  ) {
    if (!ctrl.selection.isValid) return;
    if (ctrl.selection.isCollapsed) {
      final offset = ctrl.selection.baseOffset.clamp(0, block.plainText.length);
      final style = block.styleAt(offset);
      if (style != _activeTypingStyle) {
        _activeTypingStyle = style;
        ctrl.activeTypingStyle = style;
        if (mounted) setState(() {});
      }
    } else {
      // Trigger contextual toolbar update when selection changes
      if (mounted) setState(() {});
    }
  }

  ParagraphBlock? _findParagraph(String? id) {
    if (id == null) return null;
    for (final b in _doc.blocks) {
      if (b is ParagraphBlock && b.id == id) return b;
    }
    return null;
  }

  int _indexOfBlock(String? id) {
    if (id == null) return -1;
    return _doc.blocks.indexWhere((b) => b.id == id);
  }

  void _markDirty({bool scheduleStats = true}) {
    _isDirty = true;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(seconds: 2), () {
      _saveDocument(silent: true);
    });
    if (scheduleStats) {
      _statsTimer?.cancel();
      _statsTimer = Timer(const Duration(milliseconds: 250), () {
        if (mounted) {
          setState(() {
            _stats = DocumentStats.compute(_doc);
          });
        }
      });
    }
  }

  void _recordUndoSnapshot({bool coalesceTyping = false}) {
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    final offset = ctrl?.selection.baseOffset ?? 0;
    _undoRedo.push(
      _doc,
      activeBlockId: _activeBlockId,
      cursorOffset: offset < 0 ? 0 : offset,
      coalesceTyping: coalesceTyping,
    );
  }

  // ---------------------------------------------------------------------------
  // TEXT EDITING, ENTER, BACKSPACE, CLIPBOARD
  // ---------------------------------------------------------------------------

  void _handleParagraphChanged(ParagraphBlock block, String newValue) {
    final ctrl = _blockControllers[block.id];
    if (ctrl == null) return;

    // Detect newline insertion (Enter key pressed on Android/iOS/Desktop)
    if (newValue.contains('\n')) {
      final nlIndex = newValue.indexOf('\n');
      final beforeNl = newValue.substring(0, nlIndex);
      final afterNl = newValue.substring(nlIndex + 1);

      _recordUndoSnapshot();
      // Commit text before newline
      ctrl.commitTextChangeToBlock(beforeNl + afterNl);
      _splitParagraphAt(block, beforeNl.length);
      return;
    }

    _recordUndoSnapshot(coalesceTyping: true);
    ctrl.commitTextChangeToBlock(newValue);
    _markDirty();
    if (_showFindBar && _findController.text.isNotEmpty) {
      _runFind(_findController.text, jumpToFirst: false);
    }
    setState(() {});
  }

  void _splitParagraphAt(ParagraphBlock block, int offset) {
    final idx = _indexOfBlock(block.id);
    if (idx < 0) return;

    // Word behavior: Pressing Enter on an empty list/checklist item exits list mode
    if (block.attributes.listType != ListType.none && block.isEmpty) {
      block.attributes = block.attributes.copyWith(
        listType: ListType.none,
        listLevel: 0,
        isChecked: false,
      );
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      return;
    }

    final rightRuns = block.splitAt(offset);
    final nextAttrs = switch (block.attributes.styleType) {
      ParagraphStyleType.title ||
      ParagraphStyleType.subtitle ||
      ParagraphStyleType.heading1 ||
      ParagraphStyleType.heading2 ||
      ParagraphStyleType.heading3 ||
      ParagraphStyleType.heading4 =>
        block.attributes.copyWith(
          styleType: ParagraphStyleType.normal,
          isChecked: false,
        ),
      _ => block.attributes.copyWith(isChecked: false),
    };

    final newBlock = ParagraphBlock(
      id: _generateId(),
      runs: rightRuns,
      attributes: nextAttrs,
    );

    _doc.blocks.insert(idx + 1, newBlock);
    _syncControllersWithDoc();
    _markDirty();

    setState(() {
      _activeBlockId = newBlock.id;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _blockFocusNodes[newBlock.id]?.requestFocus();
      final nextCtrl = _blockControllers[newBlock.id];
      if (nextCtrl != null) {
        nextCtrl.selection = const TextSelection.collapsed(offset: 0);
      }
      _ensureBlockVisible(newBlock.id);
    });
  }

  void _handleBackspaceAtStart(ParagraphBlock block) {
    final idx = _indexOfBlock(block.id);
    if (idx <= 0) return;

    _recordUndoSnapshot();

    // If in a list/checklist at offset 0, un-list first
    if (block.attributes.listType != ListType.none) {
      block.attributes = block.attributes.copyWith(
        listType: ListType.none,
        listLevel: 0,
        isChecked: false,
      );
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      return;
    }

    final prev = _doc.blocks[idx - 1];
    if (prev is ParagraphBlock) {
      final joinOffset = prev.plainText.length;
      final mergedRuns = [
        ...prev.runs.map((r) => r.copyWith()),
        ...block.runs.map((r) => r.copyWith()),
      ];
      prev.runs = mergedRuns;
      prev.normalizeRuns();
      _doc.blocks.removeAt(idx);
      _syncControllersWithDoc();
      _markDirty();

      setState(() {
        _activeBlockId = prev.id;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _blockFocusNodes[prev.id]?.requestFocus();
        _blockControllers[prev.id]?.selection =
            TextSelection.collapsed(offset: joinOffset);
      });
    } else if (prev is PageBreakBlock) {
      _doc.blocks.removeAt(idx - 1);
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
    }
  }

  void _ensureBlockVisible(String blockId) {
    final ctx = _blockKeys[blockId]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // SELECTION, COPY, CUT, PASTE, SELECT ALL
  // ---------------------------------------------------------------------------

  bool get _hasTextSelection {
    if (_allBlocksSelected) return true;
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    return ctrl != null && ctrl.selection.isValid && !ctrl.selection.isCollapsed;
  }

  void _selectAllDocument() {
    setState(() {
      _allBlocksSelected = true;
      _selectedImageBlockId = null;
      _selectedTableBlockId = null;
    });
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    if (ctrl != null) {
      ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    }
  }

  void _selectCurrentParagraph() {
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    if (ctrl == null) return;
    ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    setState(() {
      _allBlocksSelected = false;
    });
  }

  Future<void> _copySelection() async {
    if (_allBlocksSelected) {
      final plain = _WordExportService.toPlainText(_doc);
      await Clipboard.setData(ClipboardData(text: plain));
      _showToast('Copied document text');
      return;
    }
    final block = _findParagraph(_activeBlockId);
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    if (block == null || ctrl == null || ctrl.selection.isCollapsed) return;

    final start = ctrl.selection.start;
    final end = ctrl.selection.end;
    final selectedText = ctrl.text.substring(start, end);
    _internalCopiedRuns = _extractRuns(block, start, end);
    await Clipboard.setData(ClipboardData(text: selectedText));
    _showToast('Copied');
  }

  Future<void> _cutSelection() async {
    await _copySelection();
    _recordUndoSnapshot();
    if (_allBlocksSelected) {
      _doc.blocks = [ParagraphBlock(id: _generateId())];
      _allBlocksSelected = false;
      _syncControllersWithDoc();
      _activeBlockId = _doc.blocks.first.id;
      _markDirty();
      setState(() {});
      return;
    }
    final block = _findParagraph(_activeBlockId);
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    if (block == null || ctrl == null || ctrl.selection.isCollapsed) return;
    final start = ctrl.selection.start;
    final end = ctrl.selection.end;
    block.replaceRange(start, end, '');
    _syncControllersWithDoc();
    ctrl.selection = TextSelection.collapsed(offset: start);
    _markDirty();
    setState(() {});
  }

  Future<void> _pasteAtCursor() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final clipText = data?.text ?? '';
    if (clipText.isEmpty) return;

    final block = _findParagraph(_activeBlockId);
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    if (block == null || ctrl == null) return;

    _recordUndoSnapshot();
    final start = ctrl.selection.isValid ? ctrl.selection.start : block.plainText.length;
    final end = ctrl.selection.isValid ? ctrl.selection.end : start;

    // Use rich runs if clipboard matches our internal rich copy
    if (_internalCopiedRuns != null &&
        _internalCopiedRuns!.map((r) => r.text).join() == clipText) {
      int insertAt = start;
      block.replaceRange(start, end, '');
      for (final run in _internalCopiedRuns!) {
        block.replaceRange(insertAt, insertAt, run.text, style: run.style);
        insertAt += run.text.length;
      }
      _syncControllersWithDoc();
      ctrl.selection = TextSelection.collapsed(offset: insertAt);
    } else {
      final lines = clipText.split('\n');
      block.replaceRange(start, end, lines.first, style: _activeTypingStyle);
      int idx = _indexOfBlock(block.id);
      for (int i = 1; i < lines.length; i++) {
        _doc.blocks.insert(
          idx + i,
          ParagraphBlock(
            id: _generateId(),
            runs: [TextRun(text: lines[i], style: _activeTypingStyle)],
            attributes: block.attributes,
          ),
        );
      }
      _syncControllersWithDoc();
      if (lines.length == 1) {
        ctrl.selection = TextSelection.collapsed(offset: start + lines.first.length);
      }
    }
    _markDirty();
    setState(() {});
  }

  List<TextRun> _extractRuns(ParagraphBlock block, int start, int end) {
    final result = <TextRun>[];
    int pos = 0;
    for (final run in block.runs) {
      final rStart = pos;
      final rEnd = pos + run.text.length;
      pos = rEnd;
      if (rEnd <= start || rStart >= end) continue;
      final s = math.max(rStart, start) - rStart;
      final e = math.min(rEnd, end) - rStart;
      result.add(TextRun(text: run.text.substring(s, e), style: run.style));
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // FORMATTING ACTIONS (INLINE & PARAGRAPH)
  // ---------------------------------------------------------------------------

  void _applyInlineFormat(
    TextStyleAttributes Function(TextStyleAttributes current) transform,
  ) {
    _recordUndoSnapshot();

    if (_allBlocksSelected) {
      for (final b in _doc.blocks) {
        if (b is ParagraphBlock) {
          b.formatRange(0, b.plainText.length, transform);
        }
      }
      _activeTypingStyle = transform(_activeTypingStyle);
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      return;
    }

    // If inside a table cell, format the table cell's first run
    if (_selectedTableBlockId != null &&
        _selectedTableRow != null &&
        _selectedTableCol != null) {
      final table = _doc.blocks
          .whereType<TableBlock>()
          .firstWhere((t) => t.id == _selectedTableBlockId);
      final cell = table.cells[_selectedTableRow!][_selectedTableCol!];
      for (final run in cell.runs) {
        run.style = transform(run.style);
      }
      _markDirty();
      setState(() {});
      return;
    }

    final block = _findParagraph(_activeBlockId);
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    if (block == null || ctrl == null) {
      _activeTypingStyle = transform(_activeTypingStyle);
      setState(() {});
      return;
    }

    if (ctrl.selection.isValid && !ctrl.selection.isCollapsed) {
      final s = ctrl.selection.start;
      final e = ctrl.selection.end;
      block.formatRange(s, e, transform);
      _activeTypingStyle = block.styleAt(e);
      ctrl.activeTypingStyle = _activeTypingStyle;
      _syncControllersWithDoc();
      ctrl.selection = TextSelection(baseOffset: s, extentOffset: e);
      _markDirty();
      setState(() {});
    } else {
      _activeTypingStyle = transform(_activeTypingStyle);
      ctrl.activeTypingStyle = _activeTypingStyle;
      if (block.isEmpty) {
        block.runs = [TextRun(text: '', style: _activeTypingStyle)];
      }
      setState(() {});
    }
  }

  void _applyParagraphTransform(
    ParagraphAttributes Function(ParagraphAttributes current) transform,
  ) {
    _recordUndoSnapshot();
    if (_allBlocksSelected) {
      for (final b in _doc.blocks) {
        if (b is ParagraphBlock) {
          b.attributes = transform(b.attributes);
        }
      }
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      return;
    }
    final block = _findParagraph(_activeBlockId);
    if (block == null) return;
    block.attributes = transform(block.attributes);
    _syncControllersWithDoc();
    _markDirty();
    setState(() {});
  }

  void _applyHeadingStyle(ParagraphStyleType styleType) {
    final defaultSpacingAfter = switch (styleType) {
      ParagraphStyleType.title => 10.0,
      ParagraphStyleType.subtitle => 12.0,
      ParagraphStyleType.heading1 => 8.0,
      ParagraphStyleType.heading2 => 6.0,
      _ => 6.0,
    };
    final defaultSpacingBefore = switch (styleType) {
      ParagraphStyleType.heading1 => 14.0,
      ParagraphStyleType.heading2 => 10.0,
      ParagraphStyleType.heading3 => 8.0,
      _ => 0.0,
    };
    _applyParagraphTransform(
      (a) => a.copyWith(
        styleType: styleType,
        spaceBefore: defaultSpacingBefore,
        spaceAfter: defaultSpacingAfter,
      ),
    );
  }

  void _toggleList(ListType targetType) {
    _applyParagraphTransform((a) {
      if (a.listType == targetType) {
        return a.copyWith(
          listType: ListType.none,
          listLevel: 0,
          isChecked: false,
        );
      }
      return a.copyWith(listType: targetType, isChecked: false);
    });
  }

  void _changeIndentation(bool increase) {
    _applyParagraphTransform((a) {
      if (a.listType != ListType.none) {
        final nextLevel = (a.listLevel + (increase ? 1 : -1)).clamp(0, 4);
        return a.copyWith(listLevel: nextLevel);
      }
      final nextIndent = (a.indentLeft + (increase ? 24.0 : -24.0)).clamp(0.0, 144.0);
      return a.copyWith(indentLeft: nextIndent);
    });
  }

  // ---------------------------------------------------------------------------
  // UNDO & REDO
  // ---------------------------------------------------------------------------

  void _performUndo() {
    final snap = _undoRedo.undo(
      _doc,
      activeBlockId: _activeBlockId,
      cursorOffset: _blockControllers[_activeBlockId]?.selection.baseOffset ?? 0,
    );
    if (snap == null) return;
    _restoreSnapshot(snap);
  }

  void _performRedo() {
    final snap = _undoRedo.redo(
      _doc,
      activeBlockId: _activeBlockId,
      cursorOffset: _blockControllers[_activeBlockId]?.selection.baseOffset ?? 0,
    );
    if (snap == null) return;
    _restoreSnapshot(snap);
  }

  void _restoreSnapshot(_EditorSnapshot snap) {
    _doc = snap.document.deepCopy();
    _titleController.text = _doc.title;
    _selectedImageBlockId = null;
    _selectedTableBlockId = null;
    _allBlocksSelected = false;
    _syncControllersWithDoc();
    _markDirty();
    setState(() {
      _activeBlockId = snap.activeBlockId ??
          (_doc.blocks.isNotEmpty ? _doc.blocks.first.id : null);
      _stats = DocumentStats.compute(_doc);
    });
    if (_activeBlockId != null && _blockControllers.containsKey(_activeBlockId)) {
      final ctrl = _blockControllers[_activeBlockId]!;
      ctrl.selection = TextSelection.collapsed(
        offset: snap.cursorOffset.clamp(0, ctrl.text.length),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // INSERT: IMAGE, TABLE, PAGE BREAK, HYPERLINK
  // ---------------------------------------------------------------------------

  Future<void> _pickAndInsertImage(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        _showError('Selected image is empty.');
        return;
      }

      // Decode dimensions to preserve aspect ratio
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final imgW = frame.image.width.toDouble();
      final imgH = frame.image.height.toDouble();
      final ratio = imgH > 0 ? imgW / imgH : 4 / 3;
      const initialW = 240.0;
      final initialH = initialW / ratio;

      _recordUndoSnapshot();
      final imageBlock = ImageBlock(
        id: _generateId(),
        base64Data: base64Encode(bytes),
        width: initialW,
        height: initialH,
        aspectRatio: ratio,
      );

      final insertIdx = _indexOfBlock(_activeBlockId);
      final pos = insertIdx >= 0 ? insertIdx + 1 : _doc.blocks.length;
      _doc.blocks.insert(pos, imageBlock);
      // Ensure there is always a paragraph after an image to continue typing
      if (pos + 1 >= _doc.blocks.length ||
          _doc.blocks[pos + 1] is! ParagraphBlock) {
        _doc.blocks.insert(pos + 1, ParagraphBlock(id: _generateId()));
      }

      _syncControllersWithDoc();
      _markDirty();
      setState(() {
        _selectedImageBlockId = imageBlock.id;
        _activeBlockId = null;
      });
    } catch (e) {
      _showError('Failed to import image: $e');
    }
  }

  void _insertTable(int rows, int cols) {
    _recordUndoSnapshot();
    final table = TableBlock(
      id: _generateId(),
      rows: rows,
      cols: cols,
    );
    final insertIdx = _indexOfBlock(_activeBlockId);
    final pos = insertIdx >= 0 ? insertIdx + 1 : _doc.blocks.length;
    _doc.blocks.insert(pos, table);
    if (pos + 1 >= _doc.blocks.length ||
        _doc.blocks[pos + 1] is! ParagraphBlock) {
      _doc.blocks.insert(pos + 1, ParagraphBlock(id: _generateId()));
    }
    _syncControllersWithDoc();
    _markDirty();
    setState(() {
      _selectedTableBlockId = table.id;
      _selectedTableRow = 0;
      _selectedTableCol = 0;
      _activeBlockId = null;
    });
  }

  void _insertPageBreak() {
    _recordUndoSnapshot();
    final insertIdx = _indexOfBlock(_activeBlockId);
    final pos = insertIdx >= 0 ? insertIdx + 1 : _doc.blocks.length;
    final pb = PageBreakBlock(id: _generateId());
    final nextPara = ParagraphBlock(id: _generateId());
    _doc.blocks.insert(pos, pb);
    _doc.blocks.insert(pos + 1, nextPara);
    _syncControllersWithDoc();
    _markDirty();
    setState(() {
      _activeBlockId = nextPara.id;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _blockFocusNodes[nextPara.id]?.requestFocus();
    });
  }

  // ---------------------------------------------------------------------------
  // FIND & REPLACE
  // ---------------------------------------------------------------------------

  void _runFind(String query, {bool jumpToFirst = true}) {
    if (query.isEmpty) {
      setState(() {
        _findMatches = [];
        _activeMatchIndex = -1;
      });
      _syncControllersWithDoc();
      return;
    }

    final matches = <FindMatch>[];
    final needle = _caseSensitiveFind ? query : query.toLowerCase();

    for (final block in _doc.blocks) {
      if (block is ParagraphBlock) {
        final haystack =
            _caseSensitiveFind ? block.plainText : block.plainText.toLowerCase();
        int idx = 0;
        while (true) {
          final found = haystack.indexOf(needle, idx);
          if (found < 0) break;
          matches.add(FindMatch(
            blockId: block.id,
            start: found,
            end: found + needle.length,
          ));
          idx = found + needle.length;
        }
      }
    }

    setState(() {
      _findMatches = matches;
      if (matches.isEmpty) {
        _activeMatchIndex = -1;
      } else if (jumpToFirst || _activeMatchIndex >= matches.length) {
        _activeMatchIndex = 0;
      } else if (_activeMatchIndex < 0) {
        _activeMatchIndex = 0;
      }
    });
    _syncControllersWithDoc();
    if (_activeMatchIndex >= 0 && _activeMatchIndex < _findMatches.length) {
      _ensureBlockVisible(_findMatches[_activeMatchIndex].blockId);
    }
  }

  void _stepMatch(int delta) {
    if (_findMatches.isEmpty) return;
    setState(() {
      _activeMatchIndex = (_activeMatchIndex + delta) % _findMatches.length;
      if (_activeMatchIndex < 0) {
        _activeMatchIndex += _findMatches.length;
      }
    });
    _syncControllersWithDoc();
    _ensureBlockVisible(_findMatches[_activeMatchIndex].blockId);
  }

  void _replaceCurrentMatch() {
    if (_activeMatchIndex < 0 || _activeMatchIndex >= _findMatches.length) return;
    final match = _findMatches[_activeMatchIndex];
    final block = _findParagraph(match.blockId);
    if (block == null) return;

    _recordUndoSnapshot();
    final replacement = _replaceController.text;
    block.replaceRange(match.start, match.end, replacement);
    _syncControllersWithDoc();
    _markDirty();
    _runFind(_findController.text, jumpToFirst: false);
  }

  void _replaceAllMatches() {
    final query = _findController.text;
    if (query.isEmpty || _findMatches.isEmpty) return;

    _recordUndoSnapshot();
    final replacement = _replaceController.text;
    final byBlock = <String, List<FindMatch>>{};
    for (final m in _findMatches) {
      byBlock.putIfAbsent(m.blockId, () => []).add(m);
    }

    int replacedCount = 0;
    for (final entry in byBlock.entries) {
      final block = _findParagraph(entry.key);
      if (block == null) continue;
      // Replace from back to front so offsets stay valid
      final sorted = entry.value..sort((a, b) => b.start.compareTo(a.start));
      for (final m in sorted) {
        block.replaceRange(m.start, m.end, replacement);
        replacedCount++;
      }
    }

    _syncControllersWithDoc();
    _markDirty();
    _runFind(query);
    _showToast('Replaced $replacedCount occurrences');
  }

  // ---------------------------------------------------------------------------
  // DOCUMENT MANAGEMENT, SAVE, EXPORT, SHARE
  // ---------------------------------------------------------------------------

  Future<void> _saveDocument({bool silent = false}) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await _DocumentStorageService.saveDocument(_doc);
      widget.onDocumentSaved?.call(_doc);
      if (mounted) {
        setState(() {
          _isDirty = false;
          _isSaving = false;
        });
        if (!silent) _showToast('Document saved');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        if (!silent) _showError('Failed to save document: $e');
      }
    }
  }

  void _newDocument() {
    _undoRedo.clear();
    _doc = WordDocument();
    _titleController.text = _doc.title;
    _activeBlockId = _doc.blocks.first.id;
    _selectedImageBlockId = null;
    _selectedTableBlockId = null;
    _allBlocksSelected = false;
    _isDirty = false;
    _syncControllersWithDoc();
    setState(() {
      _stats = DocumentStats.compute(_doc);
    });
  }

  Future<void> _confirmClearDocument() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Document?'),
        content: const Text(
          'This will remove all content in the current document. You can undo this action.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      _recordUndoSnapshot();
      _doc.blocks = [ParagraphBlock(id: _generateId())];
      _activeBlockId = _doc.blocks.first.id;
      _selectedImageBlockId = null;
      _selectedTableBlockId = null;
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
    }
  }

  Future<void> _exportAndShare(String format) async {
    try {
      File file;
      switch (format) {
        case 'docx':
          file = await _WordExportService.exportDocx(_doc);
          break;
        case 'pdf':
          file = await _WordExportService.exportPdf(_doc);
          break;
        case 'txt':
        default:
          file = await _WordExportService.exportTxt(_doc);
          break;
      }
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: _doc.title,
      );
    } catch (e) {
      _showError('Export/Share failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // UI FEEDBACK HELPERS
  // ---------------------------------------------------------------------------

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ));
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ));
  }

  // ---------------------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final uiBg = _darkMode ? const Color(0xFF121418) : const Color(0xFFE8ECF2);
    final surfaceBg = _darkMode ? const Color(0xFF1B1E24) : Colors.white;
    final textPrimary = _darkMode ? Colors.white : const Color(0xFF1F2328);

    return Theme(
      data: _darkMode
          ? ThemeData.dark(useMaterial3: true)
          : ThemeData.light(useMaterial3: true),
      child: Scaffold(
        backgroundColor: uiBg,
        resizeToAvoidBottomInset: true,
        appBar: _buildAppBar(surfaceBg, textPrimary),
        body: Column(
          children: [
            if (_showFindBar) _buildFindReplaceBar(surfaceBg, textPrimary),
            _buildContextualBar(surfaceBg),
            Expanded(
              child: GestureDetector(
                onScaleStart: (_) => _baseZoomScale = _zoomScale,
                onScaleUpdate: (details) {
                  if (details.pointerCount >= 2) {
                    setState(() {
                      _zoomScale =
                          (_baseZoomScale * details.scale).clamp(0.6, 2.0);
                    });
                  }
                },
                onTap: () {
                  // Deselect image/table if tapping outside
                  if (_selectedImageBlockId != null ||
                      _selectedTableBlockId != null) {
                    setState(() {
                      _selectedImageBlockId = null;
                      _selectedTableBlockId = null;
                    });
                  }
                },
                child: SingleChildScrollView(
                  controller: _verticalScrollController,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 16,
                  ),
                  child: Center(
                    child: _buildPagesColumn(),
                  ),
                ),
              ),
            ),
            _buildBottomToolbar(surfaceBg),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(Color surfaceBg, Color textPrimary) {
    return AppBar(
      backgroundColor: surfaceBg,
      elevation: 1,
      titleSpacing: 4,
      leading: IconButton(
        tooltip: 'Documents & File Menu',
        icon: const Icon(Icons.description_outlined),
        onPressed: _openDocumentMenuSheet,
      ),
      title: _isEditingTitle
          ? TextField(
              controller: _titleController,
              autofocus: true,
              style: TextStyle(
                color: textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                hintText: 'Document Title',
              ),
              onSubmitted: (val) {
                setState(() {
                  _doc.title = val.trim().isEmpty ? 'Untitled Document' : val.trim();
                  _titleController.text = _doc.title;
                  _isEditingTitle = false;
                  _markDirty(scheduleStats: false);
                });
              },
              onTapOutside: (_) {
                setState(() {
                  final val = _titleController.text.trim();
                  _doc.title = val.isEmpty ? 'Untitled Document' : val;
                  _isEditingTitle = false;
                  _markDirty(scheduleStats: false);
                });
              },
            )
          : GestureDetector(
              onTap: () => setState(() => _isEditingTitle = true),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          _doc.title,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (_isDirty)
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.amber,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  Text(
                    _isSaving
                        ? 'Saving...'
                        : _isDirty
                            ? 'Unsaved changes • ${_stats.wordCount} words'
                            : 'Saved • ${_stats.wordCount} words',
                    style: TextStyle(
                      fontSize: 11,
                      color: textPrimary.withOpacity(0.6),
                    ),
                  ),
                ],
              ),
            ),
      actions: [
        IconButton(
          tooltip: 'Undo',
          icon: const Icon(Icons.undo),
          onPressed: _undoRedo.canUndo ? _performUndo : null,
        ),
        IconButton(
          tooltip: 'Redo',
          icon: const Icon(Icons.redo),
          onPressed: _undoRedo.canRedo ? _performRedo : null,
        ),
        PopupMenuButton<String>(
          tooltip: 'More options',
          onSelected: (value) {
            switch (value) {
              case 'save':
                _saveDocument();
                break;
              case 'find':
                setState(() {
                  _showFindBar = !_showFindBar;
                  _showReplaceRow = false;
                });
                break;
              case 'replace':
                setState(() {
                  _showFindBar = true;
                  _showReplaceRow = true;
                });
                break;
              case 'select_all':
                _selectAllDocument();
                break;
              case 'word_count':
                _showWordCountDialog();
                break;
              case 'theme':
                setState(() {
                  _darkMode = !_darkMode;
                  _syncControllersWithDoc();
                });
                break;
              case 'zoom_in':
                setState(() => _zoomScale = (_zoomScale + 0.15).clamp(0.6, 2.0));
                break;
              case 'zoom_out':
                setState(() => _zoomScale = (_zoomScale - 0.15).clamp(0.6, 2.0));
                break;
              case 'zoom_reset':
                setState(() => _zoomScale = 1.0);
                break;
              case 'export_docx':
                _exportAndShare('docx');
                break;
              case 'export_pdf':
                _exportAndShare('pdf');
                break;
              case 'export_txt':
                _exportAndShare('txt');
                break;
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'save', child: Text('Save Now')),
            const PopupMenuItem(value: 'find', child: Text('Find')),
            const PopupMenuItem(value: 'replace', child: Text('Find & Replace')),
            const PopupMenuItem(value: 'select_all', child: Text('Select All')),
            const PopupMenuItem(value: 'word_count', child: Text('Word Count & Stats')),
            PopupMenuItem(
              value: 'theme',
              child: Text(_darkMode ? 'Light Mode' : 'Dark Mode'),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'zoom_in',
              child: Text('Zoom In (${(_zoomScale * 100).round()}%)'),
            ),
            const PopupMenuItem(value: 'zoom_out', child: Text('Zoom Out')),
            const PopupMenuItem(value: 'zoom_reset', child: Text('Reset Zoom (100%)')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'export_docx', child: Text('Share / Export DOCX')),
            const PopupMenuItem(value: 'export_pdf', child: Text('Share / Export PDF')),
            const PopupMenuItem(value: 'export_txt', child: Text('Share / Export TXT')),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // FIND & REPLACE BAR
  // ---------------------------------------------------------------------------

  Widget _buildFindReplaceBar(Color surfaceBg, Color textPrimary) {
    final matchLabel = _findMatches.isEmpty
        ? '0/0'
        : '${_activeMatchIndex + 1}/${_findMatches.length}';

    return Material(
      color: surfaceBg,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _findController,
                    style: TextStyle(fontSize: 14, color: textPrimary),
                    decoration: const InputDecoration(
                      hintText: 'Find in document...',
                      isDense: true,
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    onChanged: (q) => _runFind(q),
                  ),
                ),
                const SizedBox(width: 6),
                Text(matchLabel, style: const TextStyle(fontSize: 12)),
                IconButton(
                  tooltip: 'Case Sensitive',
                  icon: Icon(
                    Icons.text_fields,
                    size: 18,
                    color: _caseSensitiveFind
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  onPressed: () {
                    setState(() => _caseSensitiveFind = !_caseSensitiveFind);
                    _runFind(_findController.text);
                  },
                ),
                IconButton(
                  tooltip: 'Previous match',
                  icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                  onPressed: () => _stepMatch(-1),
                ),
                IconButton(
                  tooltip: 'Next match',
                  icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                  onPressed: () => _stepMatch(1),
                ),
                IconButton(
                  tooltip: 'Close search',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () {
                    setState(() {
                      _showFindBar = false;
                      _findMatches = [];
                      _activeMatchIndex = -1;
                    });
                    _syncControllersWithDoc();
                  },
                ),
              ],
            ),
            if (_showReplaceRow) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _replaceController,
                      style: TextStyle(fontSize: 14, color: textPrimary),
                      decoration: const InputDecoration(
                        hintText: 'Replace with...',
                        isDense: true,
                        border: OutlineInputBorder(),
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: _replaceCurrentMatch,
                    child: const Text('Replace'),
                  ),
                  TextButton(
                    onPressed: _replaceAllMatches,
                    child: const Text('All'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // CONTEXTUAL TOOLBAR (Text Selection / Image / Table / Hyperlink)
  // ---------------------------------------------------------------------------

  Widget _buildContextualBar(Color surfaceBg) {
    // 1. Image selected
    if (_selectedImageBlockId != null) {
      final img = _doc.blocks
          .whereType<ImageBlock>()
          .where((b) => b.id == _selectedImageBlockId)
          .firstOrNull;
      if (img != null) {
        return _contextualShell(
          surfaceBg,
          children: [
            const Text('Image:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
            IconButton(
              tooltip: 'Decrease size',
              icon: const Icon(Icons.zoom_out, size: 20),
              onPressed: () => _resizeImage(img, 0.85),
            ),
            IconButton(
              tooltip: 'Increase size',
              icon: const Icon(Icons.zoom_in, size: 20),
              onPressed: () => _resizeImage(img, 1.15),
            ),
            IconButton(
              tooltip: 'Align Left',
              icon: Icon(Icons.format_align_left,
                  size: 20,
                  color: img.alignment == ImageAlignment.left
                      ? Theme.of(context).colorScheme.primary
                      : null),
              onPressed: () {
                _recordUndoSnapshot();
                setState(() => img.alignment = ImageAlignment.left);
                _markDirty(scheduleStats: false);
              },
            ),
            IconButton(
              tooltip: 'Align Center',
              icon: Icon(Icons.format_align_center,
                  size: 20,
                  color: img.alignment == ImageAlignment.center
                      ? Theme.of(context).colorScheme.primary
                      : null),
              onPressed: () {
                _recordUndoSnapshot();
                setState(() => img.alignment = ImageAlignment.center);
                _markDirty(scheduleStats: false);
              },
            ),
            IconButton(
              tooltip: 'Align Right',
              icon: Icon(Icons.format_align_right,
                  size: 20,
                  color: img.alignment == ImageAlignment.right
                      ? Theme.of(context).colorScheme.primary
                      : null),
              onPressed: () {
                _recordUndoSnapshot();
                setState(() => img.alignment = ImageAlignment.right);
                _markDirty(scheduleStats: false);
              },
            ),
            IconButton(
              tooltip: 'Wrap Mode',
              icon: const Icon(Icons.wrap_text, size: 20),
              onPressed: () => _openImageWrapSheet(img),
            ),
            IconButton(
              tooltip: 'Preview Image',
              icon: const Icon(Icons.fullscreen, size: 20),
              onPressed: () => _previewImageDialog(img),
            ),
            IconButton(
              tooltip: 'Move Up',
              icon: const Icon(Icons.arrow_upward, size: 18),
              onPressed: () => _moveBlock(img.id, -1),
            ),
            IconButton(
              tooltip: 'Move Down',
              icon: const Icon(Icons.arrow_downward, size: 18),
              onPressed: () => _moveBlock(img.id, 1),
            ),
            IconButton(
              tooltip: 'Delete Image',
              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
              onPressed: () => _deleteBlock(img.id),
            ),
          ],
        );
      }
    }

    // 2. Table selected
    if (_selectedTableBlockId != null) {
      final table = _doc.blocks
          .whereType<TableBlock>()
          .where((t) => t.id == _selectedTableBlockId)
          .firstOrNull;
      if (table != null) {
        final r = _selectedTableRow ?? 0;
        final c = _selectedTableCol ?? 0;
        return _contextualShell(
          surfaceBg,
          children: [
            const Text('Table:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
            TextButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Row', style: TextStyle(fontSize: 12)),
              onPressed: () {
                _recordUndoSnapshot();
                setState(() => table.addRow(atIndex: r + 1));
                _markDirty();
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.remove, size: 16),
              label: const Text('Row', style: TextStyle(fontSize: 12)),
              onPressed: () {
                _recordUndoSnapshot();
                setState(() {
                  if (table.deleteRow(r)) {
                    _selectedTableRow = (_selectedTableRow ?? 0).clamp(0, table.rows - 1);
                  }
                });
                _markDirty();
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Col', style: TextStyle(fontSize: 12)),
              onPressed: () {
                _recordUndoSnapshot();
                setState(() => table.addColumn(atIndex: c + 1));
                _markDirty();
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.remove, size: 16),
              label: const Text('Col', style: TextStyle(fontSize: 12)),
              onPressed: () {
                _recordUndoSnapshot();
                setState(() {
                  if (table.deleteColumn(c)) {
                    _selectedTableCol = (_selectedTableCol ?? 0).clamp(0, table.cols - 1);
                  }
                });
                _markDirty();
              },
            ),
            IconButton(
              tooltip: 'Merge Cell',
              icon: const Icon(Icons.call_merge, size: 20),
              onPressed: () {
                _recordUndoSnapshot();
                if (!table.mergeAdjacentCell(r, c)) {
                  _showToast('No adjacent cell to merge');
                }
                _markDirty();
                setState(() {});
              },
            ),
            IconButton(
              tooltip: 'Split Cell',
              icon: const Icon(Icons.call_split, size: 20),
              onPressed: () {
                _recordUndoSnapshot();
                if (!table.splitCell(r, c)) {
                  _showToast('Cell is not merged');
                }
                _markDirty();
                setState(() {});
              },
            ),
            IconButton(
              tooltip: 'Table Formatting',
              icon: const Icon(Icons.palette_outlined, size: 20),
              onPressed: () => _openTableFormattingSheet(table, r, c),
            ),
            IconButton(
              tooltip: 'Delete Table',
              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
              onPressed: () => _deleteBlock(table.id),
            ),
          ],
        );
      }
    }

    // 3. Text Selection OR Cursor on Hyperlink
    final activeLink = _activeTypingStyle.linkUrl;
    if (_hasTextSelection || activeLink != null) {
      return _contextualShell(
        surfaceBg,
        children: [
          if (_hasTextSelection) ...[
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: _copySelection,
            ),
            IconButton(
              tooltip: 'Cut',
              icon: const Icon(Icons.cut, size: 18),
              onPressed: _cutSelection,
            ),
            IconButton(
              tooltip: 'Bold',
              icon: const Icon(Icons.format_bold, size: 20),
              onPressed: () => _applyInlineFormat((s) => s.copyWith(bold: !s.bold)),
            ),
            IconButton(
              tooltip: 'Italic',
              icon: const Icon(Icons.format_italic, size: 20),
              onPressed: () =>
                  _applyInlineFormat((s) => s.copyWith(italic: !s.italic)),
            ),
            IconButton(
              tooltip: 'Highlight',
              icon: const Icon(Icons.highlight, size: 20),
              onPressed: () => _openColorPickerSheet(isHighlight: true),
            ),
            IconButton(
              tooltip: 'Clear Formatting',
              icon: const Icon(Icons.format_clear, size: 20),
              onPressed: () => _applyInlineFormat((s) => s.cleared()),
            ),
          ],
          if (activeLink != null) ...[
            const VerticalDivider(width: 12),
            TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open Link', style: TextStyle(fontSize: 12)),
              onPressed: () => _launchExternalUrl(activeLink),
            ),
            TextButton.icon(
              icon: const Icon(Icons.edit, size: 16),
              label: const Text('Edit Link', style: TextStyle(fontSize: 12)),
              onPressed: _openHyperlinkDialog,
            ),
          ],
        ],
      );
    }

    return const SizedBox.shrink();
  }

  Widget _contextualShell(Color surfaceBg, {required List<Widget> children}) {
    return Container(
      height: 44,
      width: double.infinity,
      decoration: BoxDecoration(
        color: surfaceBg,
        border: Border(
          bottom: BorderSide(color: Colors.grey.withOpacity(0.25)),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: children),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // DOCUMENT PAGES & CANVAS RENDERING
  // ---------------------------------------------------------------------------

  Widget _buildPagesColumn() {
    final ps = _doc.pageSettings;
    final screenW = MediaQuery.of(context).size.width - 24;
    final targetW = math.min(screenW, ps.logicalWidth) * _zoomScale;
    final scaleRatio = targetW / ps.logicalWidth;

    // Split blocks into pages at PageBreakBlock boundaries
    final pages = <List<DocumentBlock>>[[]];
    for (final block in _doc.blocks) {
      if (block is PageBreakBlock) {
        pages.add([]);
      } else {
        pages.last.add(block);
      }
    }

    final pageBg = _darkMode ? const Color(0xFF1F232A) : Colors.white;
    final borderColor = _darkMode ? Colors.white12 : Colors.black12;

    return Column(
      children: [
        for (int p = 0; p < pages.length; p++) ...[
          Container(
            width: targetW,
            constraints: BoxConstraints(
              minHeight: ps.logicalHeight * scaleRatio * 0.65,
            ),
            margin: const EdgeInsets.only(bottom: 20),
            decoration: BoxDecoration(
              color: pageBg,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: borderColor),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(_darkMode ? 0.45 : 0.12),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                ps.marginLeft * scaleRatio,
                ps.marginTop * scaleRatio * 0.6,
                ps.marginRight * scaleRatio,
                ps.marginBottom * scaleRatio * 0.6,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeaderFooterArea(
                    isHeader: true,
                    pageNum: p + 1,
                    totalPages: pages.length,
                  ),
                  const SizedBox(height: 8),
                  ..._buildBlocksForPage(pages[p]),
                  const SizedBox(height: 24),
                  _buildHeaderFooterArea(
                    isHeader: false,
                    pageNum: p + 1,
                    totalPages: pages.length,
                  ),
                ],
              ),
            ),
          ),
          if (p < pages.length - 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.insert_page_break, size: 16, color: Colors.grey),
                  const SizedBox(width: 6),
                  Text(
                    'Page Break (Page ${p + 2})',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () {
                      // Remove the p-th PageBreakBlock
                      int seen = 0;
                      for (int i = 0; i < _doc.blocks.length; i++) {
                        if (_doc.blocks[i] is PageBreakBlock) {
                          if (seen == p) {
                            _recordUndoSnapshot();
                            _doc.blocks.removeAt(i);
                            _markDirty();
                            setState(() {});
                            break;
                          }
                          seen++;
                        }
                      }
                    },
                    child: const Icon(Icons.close, size: 16, color: Colors.red),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildHeaderFooterArea({
    required bool isHeader,
    required int pageNum,
    required int totalPages,
  }) {
    final ps = _doc.pageSettings;
    final config = isHeader ? ps.header : ps.footer;
    final posName = ps.pageNumberPosition.name;
    final showNumHere = ps.showPageNumbers &&
        ((isHeader && posName.startsWith('header')) ||
            (!isHeader && posName.startsWith('footer')));

    if (config.text.isEmpty && !showNumHere) {
      return const SizedBox.shrink();
    }

    final textAlign = switch (config.alignment) {
      TextAlignOption.center => TextAlign.center,
      TextAlignOption.right => TextAlign.right,
      TextAlignOption.justify => TextAlign.justify,
      TextAlignOption.left => TextAlign.left,
    };

    final mutedColor = _darkMode ? Colors.white54 : Colors.black54;
    final pageText = showNumHere ? 'Page $pageNum of $totalPages' : '';

    return GestureDetector(
      onTap: () => _openHeaderFooterDialog(isHeader: isHeader),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          border: Border(
            bottom: isHeader
                ? BorderSide(color: Colors.grey.withOpacity(0.15))
                : BorderSide.none,
            top: !isHeader
                ? BorderSide(color: Colors.grey.withOpacity(0.15))
                : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            if (showNumHere && posName.endsWith('Left'))
              Text(pageText, style: TextStyle(fontSize: 10.5, color: mutedColor)),
            Expanded(
              child: Text(
                config.text,
                textAlign: textAlign,
                style: TextStyle(
                  fontSize: config.fontSize,
                  fontWeight: config.bold ? FontWeight.bold : FontWeight.normal,
                  fontStyle: config.italic ? FontStyle.italic : FontStyle.normal,
                  color: config.colorValue != null
                      ? Color(config.colorValue!)
                      : mutedColor,
                ),
              ),
            ),
            if (showNumHere && posName.endsWith('Center'))
              Text(pageText, style: TextStyle(fontSize: 10.5, color: mutedColor)),
            if (showNumHere && posName.endsWith('Right'))
              Text(pageText, style: TextStyle(fontSize: 10.5, color: mutedColor)),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildBlocksForPage(List<DocumentBlock> pageBlocks) {
    final widgets = <Widget>[];
    final numberedCounters = <int, int>{};

    for (int i = 0; i < pageBlocks.length; i++) {
      final block = pageBlocks[i];

      // Support square-wrapped images alongside the next paragraph
      if (block is ImageBlock &&
          (block.wrapMode == ImageWrapMode.squareLeft ||
              block.wrapMode == ImageWrapMode.squareRight) &&
          i + 1 < pageBlocks.length &&
          pageBlocks[i + 1] is ParagraphBlock) {
        final nextPara = pageBlocks[i + 1] as ParagraphBlock;
        final imgWidget = _buildImageWidget(block, maxWidthOverride: 130);
        final paraWidget = _buildParagraphWidget(nextPara, numberedCounters);
        widgets.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: block.wrapMode == ImageWrapMode.squareLeft
                ? [imgWidget, const SizedBox(width: 10), Expanded(child: paraWidget)]
                : [Expanded(child: paraWidget), const SizedBox(width: 10), imgWidget],
          ),
        );
        i++; // Skip nextPara since it was paired
        continue;
      }

      if (block is ParagraphBlock) {
        if (block.attributes.listType != ListType.numbered) {
          numberedCounters.clear();
        }
        widgets.add(_buildParagraphWidget(block, numberedCounters));
      } else if (block is ImageBlock) {
        numberedCounters.clear();
        widgets.add(_buildImageWidget(block));
      } else if (block is TableBlock) {
        numberedCounters.clear();
        widgets.add(_buildTableWidget(block));
      }
    }
    return widgets;
  }

  Widget _buildParagraphWidget(
    ParagraphBlock block,
    Map<int, int> numberedCounters,
  ) {
    final ctrl = _blockControllers[block.id];
    final focus = _blockFocusNodes[block.id];
    if (ctrl == null || focus == null) return const SizedBox.shrink();

    final attrs = block.attributes;
    final align = switch (attrs.alignment) {
      TextAlignOption.center => TextAlign.center,
      TextAlignOption.right => TextAlign.right,
      TextAlignOption.justify => TextAlign.justify,
      TextAlignOption.left => TextAlign.left,
    };

    Widget? leadingPrefix;
    if (attrs.listType == ListType.bullet) {
      final bullets = ['•', '◦', '▪'];
      final symbol = bullets[attrs.listLevel % bullets.length];
      leadingPrefix = Padding(
        padding: const EdgeInsets.only(right: 8, top: 2),
        child: Text(symbol, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      );
    } else if (attrs.listType == ListType.numbered) {
      final lvl = attrs.listLevel;
      numberedCounters[lvl] = (numberedCounters[lvl] ?? 0) + 1;
      final count = numberedCounters[lvl]!;
      final label = lvl == 0
          ? '$count.'
          : lvl == 1
              ? '${String.fromCharCode(96 + ((count - 1) % 26) + 1)}.'
              : '$count)';
      leadingPrefix = Padding(
        padding: const EdgeInsets.only(right: 8, top: 2),
        child: Text(label, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
      );
    } else if (attrs.listType == ListType.checklist) {
      leadingPrefix = GestureDetector(
        onTap: () {
          _recordUndoSnapshot();
          setState(() {
            block.attributes = attrs.copyWith(isChecked: !attrs.isChecked);
          });
          _markDirty();
        },
        child: Padding(
          padding: const EdgeInsets.only(right: 8, top: 2),
          child: Icon(
            attrs.isChecked ? Icons.check_box : Icons.check_box_outline_blank,
            size: 20,
            color: attrs.isChecked ? Theme.of(context).colorScheme.primary : Colors.grey,
          ),
        ),
      );
    }

    final totalLeftIndent = attrs.indentLeft + (attrs.listLevel * 22.0);
    final isQuote = attrs.styleType == ParagraphStyleType.quote;
    final isCode = attrs.styleType == ParagraphStyleType.code;

    return RepaintBoundary(
      key: _blockKeys[block.id],
      child: Container(
        margin: EdgeInsets.only(
          top: attrs.spaceBefore,
          bottom: attrs.spaceAfter,
          left: totalLeftIndent,
        ),
        padding: isQuote
            ? const EdgeInsets.only(left: 12, top: 4, bottom: 4)
            : isCode
                ? const EdgeInsets.all(10)
                : EdgeInsets.zero,
        decoration: BoxDecoration(
          color: _allBlocksSelected
              ? Theme.of(context).colorScheme.primary.withOpacity(0.14)
              : isCode
                  ? (_darkMode ? const Color(0xFF161920) : const Color(0xFFF6F8FA))
                  : null,
          border: isQuote
              ? Border(
                  left: BorderSide(
                    color: Theme.of(context).colorScheme.primary,
                    width: 3,
                  ),
                )
              : null,
          borderRadius: isCode ? BorderRadius.circular(6) : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leadingPrefix != null) leadingPrefix,
            Expanded(
              child: Focus(
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.backspace &&
                      ctrl.selection.isCollapsed &&
                      ctrl.selection.baseOffset == 0) {
                    _handleBackspaceAtStart(block);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: ctrl,
                  focusNode: focus,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  textAlign: align,
                  scrollPadding: const EdgeInsets.only(bottom: 120, top: 40),
                  enableInteractiveSelection: true,
                  selectionControls: MaterialTextSelectionHandleControls(),
                  style: RichBlockEditingController.baseStyleForParagraph(
                    attrs,
                    isDarkCanvas: _darkMode,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 2),
                    hintText: _doc.blocks.length == 1 && block.isEmpty
                        ? 'Start typing your document...'
                        : null,
                    hintStyle: TextStyle(
                      color: _darkMode ? Colors.white30 : Colors.black26,
                    ),
                  ),
                  onChanged: (val) => _handleParagraphChanged(block, val),
                  onTap: () {
                    setState(() {
                      _activeBlockId = block.id;
                      _selectedImageBlockId = null;
                      _selectedTableBlockId = null;
                      _allBlocksSelected = false;
                    });
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // IMAGE WIDGET WITH RESIZE HANDLES
  // ---------------------------------------------------------------------------

  Widget _buildImageWidget(ImageBlock img, {double? maxWidthOverride}) {
    final isSelected = _selectedImageBlockId == img.id;
    final align = switch (img.alignment) {
      ImageAlignment.left => Alignment.centerLeft,
      ImageAlignment.right => Alignment.centerRight,
      ImageAlignment.center => Alignment.center,
    };

    final displayW = maxWidthOverride != null
        ? math.min(img.width, maxWidthOverride)
        : img.width;
    final displayH = displayW / (img.aspectRatio > 0 ? img.aspectRatio : 1.0);

    return Align(
      alignment: align,
      child: GestureDetector(
        onTap: () {
          FocusScope.of(context).unfocus();
          setState(() {
            _selectedImageBlockId = img.id;
            _selectedTableBlockId = null;
            _activeBlockId = null;
          });
        },
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: isSelected
              ? BoxDecoration(
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  ),
                )
              : null,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Image.memory(
                img.bytes,
                width: displayW,
                height: displayH,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Container(
                  width: 160,
                  height: 100,
                  color: Colors.grey.shade300,
                  child: const Center(child: Icon(Icons.broken_image)),
                ),
              ),
              if (isSelected)
                Positioned(
                  right: -10,
                  bottom: -10,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => _recordUndoSnapshot(),
                    onPanUpdate: (details) {
                      setState(() {
                        final nextW = (img.width + details.delta.dx).clamp(60.0, 500.0);
                        img.width = nextW;
                        img.height = nextW /
                            (img.aspectRatio > 0 ? img.aspectRatio : 1.0);
                      });
                      _markDirty(scheduleStats: false);
                    },
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(
                        Icons.open_in_full,
                        size: 13,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _resizeImage(ImageBlock img, double factor) {
    _recordUndoSnapshot();
    setState(() {
      img.width = (img.width * factor).clamp(60.0, 500.0);
      img.height = img.width / (img.aspectRatio > 0 ? img.aspectRatio : 1.0);
    });
    _markDirty(scheduleStats: false);
  }

  void _moveBlock(String blockId, int delta) {
    final idx = _indexOfBlock(blockId);
    final nextIdx = idx + delta;
    if (idx < 0 || nextIdx < 0 || nextIdx >= _doc.blocks.length) return;
    _recordUndoSnapshot();
    setState(() {
      final item = _doc.blocks.removeAt(idx);
      _doc.blocks.insert(nextIdx, item);
    });
    _markDirty(scheduleStats: false);
  }

  void _deleteBlock(String blockId) {
    _recordUndoSnapshot();
    _doc.blocks.removeWhere((b) => b.id == blockId);
    if (_doc.blocks.isEmpty) {
      _doc.blocks.add(ParagraphBlock(id: _generateId()));
    }
    _selectedImageBlockId = null;
    _selectedTableBlockId = null;
    _syncControllersWithDoc();
    _markDirty();
    setState(() {});
  }

  // ---------------------------------------------------------------------------
  // TABLE WIDGET
  // ---------------------------------------------------------------------------

  Widget _buildTableWidget(TableBlock table) {
    final isTableSelected = _selectedTableBlockId == table.id;
    final bColor = Color(table.borderColorValue);
    final borderSide = BorderSide(color: bColor, width: 1);

    final tableBorder = switch (table.borderStyle) {
      TableBorderStyle.all => TableBorder.all(color: bColor, width: 1),
      TableBorderStyle.outer => TableBorder(
          top: borderSide,
          bottom: borderSide,
          left: borderSide,
          right: borderSide,
        ),
      TableBorderStyle.horizontal => TableBorder(
          top: borderSide,
          bottom: borderSide,
          horizontalInside: borderSide,
        ),
      TableBorderStyle.none => const TableBorder(),
    };

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: isTableSelected
          ? BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.primary.withOpacity(0.5),
                width: 1.5,
              ),
            )
          : null,
      child: Table(
        border: tableBorder,
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          for (int r = 0; r < table.rows; r++)
            TableRow(
              children: [
                for (int c = 0; c < table.cols; c++)
                  _buildTableCellWidget(table, r, c),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildTableCellWidget(TableBlock table, int r, int c) {
    final cell = table.cells[r][c];
    if (cell.isMergedPlaceholder) {
      return const SizedBox.shrink();
    }
    final key = '${table.id}:$r:$c';
    final ctrl = _tableCellControllers.putIfAbsent(
      key,
      () => TextEditingController(text: cell.plainText),
    );
    if (ctrl.text != cell.plainText) {
      ctrl.text = cell.plainText;
    }
    final isActiveCell = _selectedTableBlockId == table.id &&
        _selectedTableRow == r &&
        _selectedTableCol == c;

    final cellAlign = switch (cell.alignment) {
      TextAlignOption.center => TextAlign.center,
      TextAlignOption.right => TextAlign.right,
      TextAlignOption.justify => TextAlign.justify,
      TextAlignOption.left => TextAlign.left,
    };

    final style = cell.runs.isNotEmpty
        ? cell.runs.first.style
        : const TextStyleAttributes();

    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedTableBlockId = table.id;
          _selectedTableRow = r;
          _selectedTableCol = c;
          _selectedImageBlockId = null;
          _activeBlockId = null;
        });
      },
      child: Container(
        color: cell.backgroundColorValue != null
            ? Color(cell.backgroundColorValue!)
            : isActiveCell
                ? Theme.of(context).colorScheme.primary.withOpacity(0.08)
                : null,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: TextField(
          controller: ctrl,
          maxLines: null,
          textAlign: cellAlign,
          style: TextStyle(
            fontSize: style.fontSize ?? 13,
            fontWeight: style.bold ? FontWeight.bold : FontWeight.normal,
            fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
            color: style.colorValue != null
                ? Color(style.colorValue!)
                : (_darkMode ? Colors.white : Colors.black87),
          ),
          decoration: const InputDecoration(
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
          onTap: () {
            setState(() {
              _selectedTableBlockId = table.id;
              _selectedTableRow = r;
              _selectedTableCol = c;
              _selectedImageBlockId = null;
              _activeBlockId = null;
            });
          },
          onChanged: (val) {
            _recordUndoSnapshot(coalesceTyping: true);
            cell.runs = [TextRun(text: val, style: style)];
            _markDirty();
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // BOTTOM TOOLBAR (TEXT, PARAGRAPH, INSERT, DOCUMENT)
  // ---------------------------------------------------------------------------

  Widget _buildBottomToolbar(Color surfaceBg) {
    final activePara = _findParagraph(_activeBlockId);
    final attrs = activePara?.attributes ?? const ParagraphAttributes();

    return Container(
      decoration: BoxDecoration(
        color: surfaceBg,
        border: Border(top: BorderSide(color: Colors.grey.withOpacity(0.25))),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Category tabs + Paste quick button
            SizedBox(
              height: 36,
              child: Row(
                children: [
                  _categoryTab(ToolbarCategory.text, 'Text'),
                  _categoryTab(ToolbarCategory.paragraph, 'Paragraph'),
                  _categoryTab(ToolbarCategory.insert, 'Insert'),
                  _categoryTab(ToolbarCategory.document, 'Document'),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Paste',
                    icon: const Icon(Icons.paste, size: 18),
                    onPressed: _pasteAtCursor,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            SizedBox(
              height: 46,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: switch (_toolbarCategory) {
                    ToolbarCategory.text => _buildTextToolbarActions(),
                    ToolbarCategory.paragraph => _buildParagraphToolbarActions(attrs),
                    ToolbarCategory.insert => _buildInsertToolbarActions(),
                    ToolbarCategory.document => _buildDocumentToolbarActions(),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryTab(ToolbarCategory cat, String label) {
    final selected = _toolbarCategory == cat;
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: () => setState(() => _toolbarCategory = cat),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? primary : null,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTextToolbarActions() {
    final s = _activeTypingStyle;
    final primary = Theme.of(context).colorScheme.primary;

    return [
      TextButton(
        onPressed: _openFontSheet,
        child: Text(
          '${s.fontFamily ?? 'Default'} • ${(s.fontSize ?? 14.5).round()}',
          style: const TextStyle(fontSize: 12.5),
        ),
      ),
      IconButton(
        tooltip: 'Decrease Font Size',
        icon: const Icon(Icons.text_decrease, size: 19),
        onPressed: () => _applyInlineFormat(
          (st) => st.copyWith(fontSize: ((st.fontSize ?? 14.5) - 2).clamp(8.0, 72.0)),
        ),
      ),
      IconButton(
        tooltip: 'Increase Font Size',
        icon: const Icon(Icons.text_increase, size: 19),
        onPressed: () => _applyInlineFormat(
          (st) => st.copyWith(fontSize: ((st.fontSize ?? 14.5) + 2).clamp(8.0, 72.0)),
        ),
      ),
      IconButton(
        tooltip: 'Bold',
        icon: Icon(Icons.format_bold, color: s.bold ? primary : null),
        onPressed: () => _applyInlineFormat((st) => st.copyWith(bold: !st.bold)),
      ),
      IconButton(
        tooltip: 'Italic',
        icon: Icon(Icons.format_italic, color: s.italic ? primary : null),
        onPressed: () =>
            _applyInlineFormat((st) => st.copyWith(italic: !st.italic)),
      ),
      IconButton(
        tooltip: 'Underline',
        icon: Icon(Icons.format_underlined, color: s.underline ? primary : null),
        onPressed: () =>
            _applyInlineFormat((st) => st.copyWith(underline: !st.underline)),
      ),
      IconButton(
        tooltip: 'Strikethrough',
        icon: Icon(Icons.strikethrough_s,
            color: s.strikethrough ? primary : null),
        onPressed: () => _applyInlineFormat(
            (st) => st.copyWith(strikethrough: !st.strikethrough)),
      ),
      IconButton(
        tooltip: 'Superscript',
        icon: Icon(Icons.superscript, color: s.superscript ? primary : null),
        onPressed: () => _applyInlineFormat((st) => st.copyWith(
              superscript: !st.superscript,
              subscript: false,
            )),
      ),
      IconButton(
        tooltip: 'Subscript',
        icon: Icon(Icons.subscript, color: s.subscript ? primary : null),
        onPressed: () => _applyInlineFormat((st) => st.copyWith(
              subscript: !st.subscript,
              superscript: false,
            )),
      ),
      IconButton(
        tooltip: 'Text Color',
        icon: Icon(
          Icons.format_color_text,
          color: s.colorValue != null ? Color(s.colorValue!) : null,
        ),
        onPressed: () => _openColorPickerSheet(isHighlight: false),
      ),
      IconButton(
        tooltip: 'Highlight Color',
        icon: Icon(
          Icons.format_color_fill,
          color: s.highlightColorValue != null
              ? Color(s.highlightColorValue!)
              : null,
        ),
        onPressed: () => _openColorPickerSheet(isHighlight: true),
      ),
      IconButton(
        tooltip: 'Clear Formatting',
        icon: const Icon(Icons.format_clear),
        onPressed: () => _applyInlineFormat((st) => st.cleared()),
      ),
    ];
  }

  List<Widget> _buildParagraphToolbarActions(ParagraphAttributes attrs) {
    final primary = Theme.of(context).colorScheme.primary;
    return [
      TextButton.icon(
        icon: const Icon(Icons.title, size: 18),
        label: Text(attrs.styleType.name, style: const TextStyle(fontSize: 12)),
        onPressed: _openHeadingsSheet,
      ),
      IconButton(
        tooltip: 'Align Left',
        icon: Icon(Icons.format_align_left,
            color: attrs.alignment == TextAlignOption.left ? primary : null),
        onPressed: () => _applyParagraphTransform(
            (a) => a.copyWith(alignment: TextAlignOption.left)),
      ),
      IconButton(
        tooltip: 'Align Center',
        icon: Icon(Icons.format_align_center,
            color: attrs.alignment == TextAlignOption.center ? primary : null),
        onPressed: () => _applyParagraphTransform(
            (a) => a.copyWith(alignment: TextAlignOption.center)),
      ),
      IconButton(
        tooltip: 'Align Right',
        icon: Icon(Icons.format_align_right,
            color: attrs.alignment == TextAlignOption.right ? primary : null),
        onPressed: () => _applyParagraphTransform(
            (a) => a.copyWith(alignment: TextAlignOption.right)),
      ),
      IconButton(
        tooltip: 'Justify',
        icon: Icon(Icons.format_align_justify,
            color: attrs.alignment == TextAlignOption.justify ? primary : null),
        onPressed: () => _applyParagraphTransform(
            (a) => a.copyWith(alignment: TextAlignOption.justify)),
      ),
      IconButton(
        tooltip: 'Bulleted List',
        icon: Icon(Icons.format_list_bulleted,
            color: attrs.listType == ListType.bullet ? primary : null),
        onPressed: () => _toggleList(ListType.bullet),
      ),
      IconButton(
        tooltip: 'Numbered List',
        icon: Icon(Icons.format_list_numbered,
            color: attrs.listType == ListType.numbered ? primary : null),
        onPressed: () => _toggleList(ListType.numbered),
      ),
      IconButton(
        tooltip: 'Checklist',
        icon: Icon(Icons.checklist,
            color: attrs.listType == ListType.checklist ? primary : null),
        onPressed: () => _toggleList(ListType.checklist),
      ),
      IconButton(
        tooltip: 'Increase Indent',
        icon: const Icon(Icons.format_indent_increase),
        onPressed: () => _changeIndentation(true),
      ),
      IconButton(
        tooltip: 'Decrease Indent',
        icon: const Icon(Icons.format_indent_decrease),
        onPressed: () => _changeIndentation(false),
      ),
      IconButton(
        tooltip: 'Spacing & Indentation',
        icon: const Icon(Icons.format_line_spacing),
        onPressed: () => _openParagraphSpacingSheet(attrs),
      ),
    ];
  }

  List<Widget> _buildInsertToolbarActions() {
    return [
      TextButton.icon(
        icon: const Icon(Icons.image_outlined, size: 19),
        label: const Text('Gallery'),
        onPressed: () => _pickAndInsertImage(ImageSource.gallery),
      ),
      TextButton.icon(
        icon: const Icon(Icons.camera_alt_outlined, size: 19),
        label: const Text('Camera'),
        onPressed: () => _pickAndInsertImage(ImageSource.camera),
      ),
      TextButton.icon(
        icon: const Icon(Icons.table_chart_outlined, size: 19),
        label: const Text('Table'),
        onPressed: _openInsertTableDialog,
      ),
      TextButton.icon(
        icon: const Icon(Icons.link, size: 19),
        label: const Text('Link'),
        onPressed: _openHyperlinkDialog,
      ),
      TextButton.icon(
        icon: const Icon(Icons.insert_page_break_outlined, size: 19),
        label: const Text('Page Break'),
        onPressed: _insertPageBreak,
      ),
    ];
  }

  List<Widget> _buildDocumentToolbarActions() {
    return [
      TextButton.icon(
        icon: const Icon(Icons.search, size: 18),
        label: const Text('Find'),
        onPressed: () => setState(() {
          _showFindBar = true;
          _showReplaceRow = false;
        }),
      ),
      TextButton.icon(
        icon: const Icon(Icons.find_replace, size: 18),
        label: const Text('Replace'),
        onPressed: () => setState(() {
          _showFindBar = true;
          _showReplaceRow = true;
        }),
      ),
      TextButton.icon(
        icon: const Icon(Icons.analytics_outlined, size: 18),
        label: Text('${_stats.wordCount} words'),
        onPressed: _showWordCountDialog,
      ),
      TextButton.icon(
        icon: const Icon(Icons.pages_outlined, size: 18),
        label: const Text('Page Layout'),
        onPressed: _openPageSettingsSheet,
      ),
      TextButton.icon(
        icon: const Icon(Icons.vertical_align_top, size: 18),
        label: const Text('Header'),
        onPressed: () => _openHeaderFooterDialog(isHeader: true),
      ),
      TextButton.icon(
        icon: const Icon(Icons.vertical_align_bottom, size: 18),
        label: const Text('Footer'),
        onPressed: () => _openHeaderFooterDialog(isHeader: false),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // DIALOGS & BOTTOM SHEETS
  // ---------------------------------------------------------------------------

  void _openColorPickerSheet({required bool isHighlight}) {
    final colors = <Color>[
      Colors.black,
      const Color(0xFF424242),
      const Color(0xFF1B4F9C),
      const Color(0xFF0969DA),
      const Color(0xFF2E7D32),
      const Color(0xFFC62828),
      const Color(0xFFAD1457),
      const Color(0xFF6A1B9A),
      const Color(0xFFEF6C00),
      const Color(0xFFFFEB3B),
      const Color(0xFFA5D6A7),
      const Color(0xFF81D4FA),
      const Color(0xFFF48FB1),
      const Color(0xFFFFCC80),
      const Color(0xFFE0E0E0),
      Colors.white,
    ];

    int r = 25, g = 118, b = 210;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final customColor = Color.fromARGB(255, r, g, b);
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      isHighlight ? 'Text Highlight Color' : 'Text Color',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        _applyInlineFormat((s) => isHighlight
                            ? s.copyWith(highlightColorValue: null)
                            : s.copyWith(colorValue: null));
                        Navigator.pop(ctx);
                      },
                      child: Text(isHighlight ? 'Remove Highlight' : 'Automatic'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: colors.map((c) {
                    return GestureDetector(
                      onTap: () {
                        _applyInlineFormat((s) => isHighlight
                            ? s.copyWith(highlightColorValue: c.value)
                            : s.copyWith(colorValue: c.value));
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.grey),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Text('Custom Color', style: TextStyle(fontWeight: FontWeight.w600)),
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: customColor,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.grey),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: r.toDouble(),
                        max: 255,
                        activeColor: Colors.red,
                        onChanged: (v) => setSheetState(() => r = v.round()),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: g.toDouble(),
                        max: 255,
                        activeColor: Colors.green,
                        onChanged: (v) => setSheetState(() => g = v.round()),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: b.toDouble(),
                        max: 255,
                        activeColor: Colors.blue,
                        onChanged: (v) => setSheetState(() => b = v.round()),
                      ),
                    ),
                    FilledButton(
                      onPressed: () {
                        _applyInlineFormat((s) => isHighlight
                            ? s.copyWith(highlightColorValue: customColor.value)
                            : s.copyWith(colorValue: customColor.value));
                        Navigator.pop(ctx);
                      },
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openFontSheet() {
    final families = ['Default', 'serif', 'sans-serif', 'monospace', 'cursive'];
    final sizes = [10.0, 11.0, 12.0, 14.0, 16.0, 18.0, 20.0, 24.0, 28.0, 36.0];

    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Font Family', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: families.map((f) {
                return ChoiceChip(
                  label: Text(f, style: TextStyle(fontFamily: f == 'Default' ? null : f)),
                  selected: (_activeTypingStyle.fontFamily ?? 'Default') == f,
                  onSelected: (_) {
                    _applyInlineFormat((s) => s.copyWith(
                          fontFamily: f == 'Default' ? null : f,
                        ));
                    Navigator.pop(ctx);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            const Text('Font Size', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: sizes.map((sz) {
                return ChoiceChip(
                  label: Text('${sz.round()}'),
                  selected: (_activeTypingStyle.fontSize ?? 14.5).round() == sz.round(),
                  onSelected: (_) {
                    _applyInlineFormat((s) => s.copyWith(fontSize: sz));
                    Navigator.pop(ctx);
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _openHeadingsSheet() {
    final styles = [
      (ParagraphStyleType.normal, 'Normal', 14.5, FontWeight.normal),
      (ParagraphStyleType.title, 'Title', 22.0, FontWeight.bold),
      (ParagraphStyleType.subtitle, 'Subtitle', 16.0, FontWeight.w400),
      (ParagraphStyleType.heading1, 'Heading 1', 19.0, FontWeight.bold),
      (ParagraphStyleType.heading2, 'Heading 2', 17.0, FontWeight.w600),
      (ParagraphStyleType.heading3, 'Heading 3', 15.0, FontWeight.w600),
      (ParagraphStyleType.heading4, 'Heading 4', 14.0, FontWeight.w600),
      (ParagraphStyleType.quote, 'Quote', 14.5, FontWeight.normal),
      (ParagraphStyleType.code, 'Code / Preformatted', 13.0, FontWeight.normal),
    ];

    showModalBottomSheet(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: styles.map((item) {
          return ListTile(
            title: Text(
              item.$2,
              style: TextStyle(
                fontSize: item.$3,
                fontWeight: item.$4,
                fontFamily: item.$1 == ParagraphStyleType.code ? 'monospace' : null,
                fontStyle: item.$1 == ParagraphStyleType.quote
                    ? FontStyle.italic
                    : FontStyle.normal,
              ),
            ),
            onTap: () {
              _applyHeadingStyle(item.$1);
              Navigator.pop(ctx);
            },
          );
        }).toList(),
      ),
    );
  }

  void _openParagraphSpacingSheet(ParagraphAttributes current) {
    double lineSpacing = current.lineSpacing;
    double spaceBefore = current.spaceBefore;
    double spaceAfter = current.spaceAfter;
    double firstLine = current.firstLineIndent;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Paragraph Spacing & Indentation',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Line Spacing:'),
                  const Spacer(),
                  for (final ls in [1.0, 1.15, 1.5, 2.0])
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(
                        label: Text('$ls'),
                        selected: (lineSpacing - ls).abs() < 0.05,
                        onSelected: (_) => setSheet(() => lineSpacing = ls),
                      ),
                    ),
                ],
              ),
              Row(
                children: [
                  SizedBox(width: 110, child: Text('Before: ${spaceBefore.round()}pt')),
                  Expanded(
                    child: Slider(
                      value: spaceBefore,
                      min: 0,
                      max: 36,
                      onChanged: (v) => setSheet(() => spaceBefore = v),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  SizedBox(width: 110, child: Text('After: ${spaceAfter.round()}pt')),
                  Expanded(
                    child: Slider(
                      value: spaceAfter,
                      min: 0,
                      max: 36,
                      onChanged: (v) => setSheet(() => spaceAfter = v),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: Text('1st Line: ${firstLine.round()}pt'),
                  ),
                  Expanded(
                    child: Slider(
                      value: firstLine,
                      min: 0,
                      max: 48,
                      onChanged: (v) => setSheet(() => firstLine = v),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () {
                    _applyParagraphTransform((a) => a.copyWith(
                          lineSpacing: lineSpacing,
                          spaceBefore: spaceBefore,
                          spaceAfter: spaceAfter,
                          firstLineIndent: firstLine,
                        ));
                    Navigator.pop(ctx);
                  },
                  child: const Text('Apply'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openInsertTableDialog() {
    int rows = 3;
    int cols = 3;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Insert Table'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Rows:'),
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: rows > 1 ? () => setDlg(() => rows--) : null,
                      ),
                      Text('$rows', style: const TextStyle(fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: rows < 12 ? () => setDlg(() => rows++) : null,
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Columns:'),
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: cols > 1 ? () => setDlg(() => cols--) : null,
                      ),
                      Text('$cols', style: const TextStyle(fontWeight: FontWeight.bold)),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: cols < 8 ? () => setDlg(() => cols++) : null,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _insertTable(rows, cols);
              },
              child: const Text('Insert'),
            ),
          ],
        ),
      ),
    );
  }

  void _openTableFormattingSheet(TableBlock table, int r, int c) {
    final cell = table.cells[r][c];
    final fills = [null, 0xFFE3F2FD, 0xFFE8F5E9, 0xFFFFF9C4, 0xFFFCE4EC, 0xFFEDE7F6];

    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Cell Background', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              children: fills.map((val) {
                return GestureDetector(
                  onTap: () {
                    _recordUndoSnapshot();
                    setState(() => cell.backgroundColorValue = val);
                    _markDirty(scheduleStats: false);
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: val != null ? Color(val) : Colors.transparent,
                      border: Border.all(color: Colors.grey),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: val == null ? const Icon(Icons.clear, size: 16) : null,
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            const Text('Table Borders', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: TableBorderStyle.values.map((bs) {
                return ChoiceChip(
                  label: Text(bs.name),
                  selected: table.borderStyle == bs,
                  onSelected: (_) {
                    _recordUndoSnapshot();
                    setState(() => table.borderStyle = bs);
                    _markDirty(scheduleStats: false);
                    Navigator.pop(ctx);
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _openHyperlinkDialog() {
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    final selectedText = (ctrl != null && ctrl.selection.isValid && !ctrl.selection.isCollapsed)
        ? ctrl.text.substring(ctrl.selection.start, ctrl.selection.end)
        : '';
    final textCtrl = TextEditingController(text: selectedText);
    final urlCtrl = TextEditingController(text: _activeTypingStyle.linkUrl ?? 'https://');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_activeTypingStyle.linkUrl != null ? 'Edit Link' : 'Insert Link'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: textCtrl,
              decoration: const InputDecoration(labelText: 'Display Text'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(labelText: 'URL (https://...)'),
              keyboardType: TextInputType.url,
            ),
          ],
        ),
        actions: [
          if (_activeTypingStyle.linkUrl != null)
            TextButton(
              onPressed: () {
                _applyInlineFormat((s) => s.copyWith(linkUrl: null));
                Navigator.pop(ctx);
              },
              child: const Text('Remove', style: TextStyle(color: Colors.red)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final url = urlCtrl.text.trim();
              final display = textCtrl.text.trim();
              if (url.isEmpty) return;

              final block = _findParagraph(_activeBlockId);
              if (block != null && ctrl != null) {
                _recordUndoSnapshot();
                if (ctrl.selection.isCollapsed && display.isNotEmpty) {
                  final offset = ctrl.selection.baseOffset.clamp(0, block.plainText.length);
                  block.replaceRange(
                    offset,
                    offset,
                    display,
                    style: _activeTypingStyle.copyWith(linkUrl: url),
                  );
                  _syncControllersWithDoc();
                } else {
                  _applyInlineFormat((s) => s.copyWith(linkUrl: url));
                }
                _markDirty();
                setState(() {});
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _launchExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) {
      _showError('Invalid URL: $rawUrl');
      return;
    }
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) _showError('Could not open $rawUrl');
    } catch (e) {
      _showError('Failed to open link: $e');
    }
  }

  void _openImageWrapSheet(ImageBlock img) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: ImageWrapMode.values.map((mode) {
          final label = switch (mode) {
            ImageWrapMode.inlineBlock => 'Inline / Block',
            ImageWrapMode.squareLeft => 'Square Wrap (Image Left)',
            ImageWrapMode.squareRight => 'Square Wrap (Image Right)',
            ImageWrapMode.topAndBottom => 'Top and Bottom',
          };
          return ListTile(
            title: Text(label),
            trailing: img.wrapMode == mode ? const Icon(Icons.check) : null,
            onTap: () {
              _recordUndoSnapshot();
              setState(() => img.wrapMode = mode);
              _markDirty(scheduleStats: false);
              Navigator.pop(ctx);
            },
          );
        }).toList(),
      ),
    );
  }

  void _previewImageDialog(ImageBlock img) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.memory(img.bytes, fit: BoxFit.contain),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  void _openPageSettingsSheet() {
    var ps = _doc.pageSettings;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Page Layout',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Size: '),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('A4'),
                    selected: ps.pageSize == PageSizeOption.a4,
                    onSelected: (_) =>
                        setSheet(() => ps = ps.copyWith(pageSize: PageSizeOption.a4)),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Letter'),
                    selected: ps.pageSize == PageSizeOption.letter,
                    onSelected: (_) => setSheet(
                        () => ps = ps.copyWith(pageSize: PageSizeOption.letter)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Orientation: '),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Portrait'),
                    selected: ps.orientation == PageOrientation.portrait,
                    onSelected: (_) => setSheet(() =>
                        ps = ps.copyWith(orientation: PageOrientation.portrait)),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Landscape'),
                    selected: ps.orientation == PageOrientation.landscape,
                    onSelected: (_) => setSheet(() =>
                        ps = ps.copyWith(orientation: PageOrientation.landscape)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Margins: '),
                  TextButton(
                    onPressed: () => setSheet(() => ps = ps.copyWith(
                          marginTop: 36,
                          marginBottom: 36,
                          marginLeft: 36,
                          marginRight: 36,
                        )),
                    child: const Text('Normal'),
                  ),
                  TextButton(
                    onPressed: () => setSheet(() => ps = ps.copyWith(
                          marginTop: 18,
                          marginBottom: 18,
                          marginLeft: 18,
                          marginRight: 18,
                        )),
                    child: const Text('Narrow'),
                  ),
                  TextButton(
                    onPressed: () => setSheet(() => ps = ps.copyWith(
                          marginTop: 54,
                          marginBottom: 54,
                          marginLeft: 54,
                          marginRight: 54,
                        )),
                    child: const Text('Wide'),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show Page Numbers'),
                value: ps.showPageNumbers,
                onChanged: (v) => setSheet(() => ps = ps.copyWith(showPageNumbers: v)),
              ),
              if (ps.showPageNumbers)
                DropdownButton<PageNumberPosition>(
                  value: ps.pageNumberPosition,
                  isExpanded: true,
                  items: PageNumberPosition.values
                      .where((p) => p != PageNumberPosition.none)
                      .map((p) => DropdownMenuItem(value: p, child: Text(p.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setSheet(() => ps = ps.copyWith(pageNumberPosition: v));
                    }
                  },
                ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () {
                    _recordUndoSnapshot();
                    setState(() => _doc.pageSettings = ps);
                    _markDirty(scheduleStats: false);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Apply'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openHeaderFooterDialog({required bool isHeader}) {
    final current = isHeader ? _doc.pageSettings.header : _doc.pageSettings.footer;
    final ctrl = TextEditingController(text: current.text);
    var config = current;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(isHeader ? 'Edit Header' : 'Edit Footer'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                decoration: InputDecoration(
                  labelText: isHeader ? 'Header Text' : 'Footer Text',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.format_bold,
                        color: config.bold ? Theme.of(context).colorScheme.primary : null),
                    onPressed: () =>
                        setDlg(() => config = config.copyWith(bold: !config.bold)),
                  ),
                  IconButton(
                    icon: Icon(Icons.format_italic,
                        color: config.italic ? Theme.of(context).colorScheme.primary : null),
                    onPressed: () =>
                        setDlg(() => config = config.copyWith(italic: !config.italic)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.format_align_left),
                    onPressed: () => setDlg(
                        () => config = config.copyWith(alignment: TextAlignOption.left)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.format_align_center),
                    onPressed: () => setDlg(
                        () => config = config.copyWith(alignment: TextAlignOption.center)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.format_align_right),
                    onPressed: () => setDlg(
                        () => config = config.copyWith(alignment: TextAlignOption.right)),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                _recordUndoSnapshot();
                final updated = config.copyWith(text: ctrl.text);
                setState(() {
                  _doc.pageSettings = isHeader
                      ? _doc.pageSettings.copyWith(header: updated)
                      : _doc.pageSettings.copyWith(footer: updated);
                });
                _markDirty(scheduleStats: false);
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showWordCountDialog() {
    final s = DocumentStats.compute(_doc);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Document Statistics'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _statRow('Words', '${s.wordCount}'),
            _statRow('Characters (no spaces)', '${s.charCountNoSpaces}'),
            _statRow('Characters (with spaces)', '${s.charCountWithSpaces}'),
            _statRow('Paragraphs', '${s.paragraphCount}'),
            _statRow('Pages', '${s.pageCount}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _statRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Future<void> _openDocumentMenuSheet() async {
    final savedDocs = await _DocumentStorageService.listDocuments();
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (ctx, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Document Menu',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.note_add_outlined, size: 18),
                  label: const Text('New Blank'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _newDocument();
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.save_outlined, size: 18),
                  label: const Text('Save'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _saveDocument();
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.drive_file_rename_outline, size: 18),
                  label: const Text('Rename'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    setState(() => _isEditingTitle = true);
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: const Text('Clear'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _confirmClearDocument();
                  },
                ),
              ],
            ),
            const Divider(height: 24),
            const Text('Saved Documents',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            if (savedDocs.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No saved documents yet.'),
              )
            else
              ...savedDocs.map((d) => ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(d.title),
                    subtitle: Text(
                      'Updated ${d.updatedAt.toLocal().toString().substring(0, 16)}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await _DocumentStorageService.deleteDocument(d.id);
                        if (ctx.mounted) Navigator.pop(ctx);
                        _openDocumentMenuSheet();
                      },
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _undoRedo.clear();
                      _doc = d.deepCopy();
                      _titleController.text = _doc.title;
                      _isDirty = false;
                      _syncControllersWithDoc();
                      setState(() {
                        _activeBlockId = _doc.blocks.isNotEmpty
                            ? _doc.blocks.first.id
                            : null;
                        _stats = DocumentStats.compute(_doc);
                      });
                    },
                  )),
          ],
        ),
      ),
    );
  }
}
