import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:lexiora/core/services/pdf_cover_service.dart';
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

enum TableCheckboxStyle { standard, miniTask, circular, filled, taskList }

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

class TextStyleAttributes {
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikethrough;
  final bool superscript;
  final bool subscript;
  final bool allCaps;
  final bool smallCaps;
  final bool shadow;
  /// 0 = single, 1 = double, 2 = wavy (only used when [underline] is true).
  final int underlineStyle;
  /// Extra space between letters, in points (null = normal).
  final double? letterSpacing;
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
    this.allCaps = false,
    this.smallCaps = false,
    this.shadow = false,
    this.underlineStyle = 0,
    this.letterSpacing,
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
    bool? allCaps,
    bool? smallCaps,
    bool? shadow,
    int? underlineStyle,
    Object? letterSpacing = _sentinel,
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
      allCaps: allCaps ?? this.allCaps,
      smallCaps: smallCaps ?? this.smallCaps,
      shadow: shadow ?? this.shadow,
      underlineStyle: underlineStyle ?? this.underlineStyle,
      letterSpacing: letterSpacing == _sentinel
          ? this.letterSpacing
          : letterSpacing as double?,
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
        if (allCaps) 'allCaps': true,
        if (smallCaps) 'smallCaps': true,
        if (shadow) 'shadow': true,
        if (underlineStyle != 0) 'underlineStyle': underlineStyle,
        if (letterSpacing != null) 'letterSpacing': letterSpacing,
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
      allCaps: json['allCaps'] as bool? ?? false,
      smallCaps: json['smallCaps'] as bool? ?? false,
      shadow: json['shadow'] as bool? ?? false,
      underlineStyle: (json['underlineStyle'] as num?)?.toInt() ?? 0,
      letterSpacing: (json['letterSpacing'] as num?)?.toDouble(),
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
        other.allCaps == allCaps &&
        other.smallCaps == smallCaps &&
        other.shadow == shadow &&
        other.underlineStyle == underlineStyle &&
        other.letterSpacing == letterSpacing &&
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
        allCaps,
        smallCaps,
        shadow,
        underlineStyle,
        letterSpacing,
        fontFamily,
        fontSize,
        colorValue,
        highlightColorValue,
        linkUrl,
      );
}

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

const List<int> _kHelvWidths = <int>[
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278,
  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
  1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
  333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
  556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584, 556,
  556, 556, 222, 556, 333, 1000, 556, 556, 333, 1000, 667, 333, 1000, 556, 611, 556,
  556, 222, 222, 333, 333, 350, 556, 1000, 333, 1000, 500, 333, 944, 556, 500, 667,
  278, 333, 556, 556, 556, 556, 260, 556, 333, 737, 370, 556, 584, 556, 737, 333,
  400, 584, 556, 556, 333, 556, 537, 278, 333, 556, 365, 556, 834, 834, 834, 611,
  667, 667, 667, 667, 667, 667, 1000, 722, 667, 667, 667, 667, 278, 278, 278, 278,
  722, 722, 778, 778, 778, 778, 778, 584, 778, 722, 722, 722, 722, 667, 667, 611,
  556, 556, 556, 556, 556, 556, 889, 500, 556, 556, 556, 556, 278, 278, 278, 278,
  556, 556, 556, 556, 556, 556, 556, 584, 611, 556, 556, 556, 556, 500, 556, 500,
];
const List<int> _kHelvBoldWidths = <int>[
  278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278,
  556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584, 584, 611,
  975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778,
  667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333, 278, 333, 584, 556,
  333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611,
  611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584, 556,
  556, 556, 278, 556, 500, 1000, 556, 556, 333, 1000, 667, 333, 1000, 556, 611, 556,
  556, 278, 278, 500, 500, 350, 556, 1000, 333, 1000, 556, 333, 944, 556, 500, 667,
  278, 333, 556, 556, 556, 556, 280, 556, 333, 737, 370, 556, 584, 556, 737, 333,
  400, 584, 556, 556, 333, 611, 556, 278, 333, 556, 365, 556, 834, 834, 834, 611,
  722, 722, 722, 722, 722, 722, 1000, 722, 667, 667, 667, 667, 278, 278, 278, 278,
  722, 722, 778, 778, 778, 778, 778, 584, 778, 722, 722, 722, 722, 667, 667, 611,
  556, 556, 556, 556, 556, 556, 889, 556, 556, 556, 556, 556, 278, 278, 278, 278,
  611, 611, 611, 611, 611, 611, 611, 584, 611, 611, 611, 611, 611, 556, 611, 556,
];

/// WinAnsi byte that the PDF writer really emits for [r] (63 = '?').
int _pdfWinAnsiByte(int r) {
  if (r == 0xA0) return 32;
  if (r >= 32 && r <= 126) return r;
  switch (r) {
    case 0x2018:
      return 0x91; // ‘
    case 0x2019:
      return 0x92; // ’
    case 0x201C:
      return 0x93; // “
    case 0x201D:
      return 0x94; // ”
    case 0x2022:
      return 0x95; // •
    case 0x2013:
      return 0x96; // –
    case 0x2014:
      return 0x97; // —
    case 0x2026:
      return 0x85; // …
    case 0x20AC:
      return 0x80; // €
    case 0x2122:
      return 0x99; // ™
    case 0x25E6:
      return 0x6F; // ◦ -> o
    case 0x25AA:
      return 0x95; // ▪ -> bullet
  }
  if (r >= 0xA1 && r <= 0xFF) return r;
  return 63;
}

/// Width in points of [s] when written in Helvetica / Helvetica-Bold (the
/// fonts the PDF actually uses). Measuring with the same metrics as the
/// output keeps word gaps correct, especially in large bold headings.
double _helvTextWidth(String s, bool bold, double size) {
  final table = bold ? _kHelvBoldWidths : _kHelvWidths;
  int sum = 0;
  for (final r in s.runes) {
    final byte = _pdfWinAnsiByte(r);
    final idx = byte - 32;
    sum += (idx >= 0 && idx < table.length) ? table[idx] : 556;
  }
  return sum * size / 1000.0;
}

const List<int> _kTimesRoman = <int>[
  250, 333, 408, 500, 500, 833, 778, 180, 333, 333, 500, 564, 250, 333, 250, 278,
  500, 500, 500, 500, 500, 500, 500, 500, 500, 500, 278, 278, 564, 564, 564, 444,
  921, 722, 667, 667, 722, 611, 556, 722, 722, 333, 389, 722, 611, 889, 722, 722,
  556, 722, 667, 556, 611, 722, 722, 944, 722, 722, 611, 333, 278, 333, 469, 500,
  333, 444, 500, 444, 500, 444, 333, 500, 500, 278, 278, 500, 278, 778, 500, 500,
  500, 500, 333, 389, 278, 500, 500, 722, 500, 500, 444, 480, 200, 480, 541, 500,
  500, 500, 333, 500, 444, 1000, 500, 500, 333, 1000, 556, 333, 889, 500, 611, 500,
  500, 333, 333, 444, 444, 350, 500, 1000, 333, 980, 389, 333, 722, 500, 444, 722,
  250, 333, 500, 500, 500, 500, 200, 500, 333, 760, 276, 500, 564, 500, 760, 333,
  400, 564, 500, 500, 333, 500, 453, 250, 333, 500, 310, 500, 750, 750, 750, 444,
  722, 722, 722, 722, 722, 722, 889, 667, 611, 611, 611, 611, 333, 333, 333, 333,
  722, 722, 722, 722, 722, 722, 722, 564, 722, 722, 722, 722, 722, 722, 556, 500,
  444, 444, 444, 444, 444, 444, 667, 444, 444, 444, 444, 444, 278, 278, 278, 278,
  500, 500, 500, 500, 500, 500, 500, 564, 500, 500, 500, 500, 500, 500, 500, 500,
];
const List<int> _kTimesBold = <int>[
  250, 333, 555, 500, 500, 1000, 833, 278, 333, 333, 500, 570, 250, 333, 250, 278,
  500, 500, 500, 500, 500, 500, 500, 500, 500, 500, 333, 333, 570, 570, 570, 500,
  930, 722, 667, 722, 722, 667, 611, 778, 778, 389, 500, 778, 667, 944, 722, 778,
  611, 778, 722, 556, 667, 722, 722, 1000, 722, 722, 667, 333, 278, 333, 581, 500,
  333, 500, 556, 444, 556, 444, 333, 500, 556, 278, 333, 556, 278, 833, 556, 500,
  556, 556, 444, 389, 333, 556, 500, 722, 500, 500, 444, 394, 220, 394, 520, 500,
  500, 500, 333, 500, 500, 1000, 500, 500, 333, 1000, 556, 333, 1000, 500, 667, 500,
  500, 333, 333, 500, 500, 350, 500, 1000, 333, 1000, 389, 333, 722, 500, 444, 722,
  250, 333, 500, 500, 500, 500, 220, 500, 333, 747, 300, 500, 570, 500, 747, 333,
  400, 570, 500, 500, 333, 556, 540, 250, 333, 500, 330, 500, 750, 750, 750, 500,
  722, 722, 722, 722, 722, 722, 1000, 722, 667, 667, 667, 667, 389, 389, 389, 389,
  722, 722, 778, 778, 778, 778, 778, 570, 778, 722, 722, 722, 722, 722, 611, 556,
  500, 500, 500, 500, 500, 500, 722, 444, 444, 444, 444, 444, 278, 278, 278, 278,
  500, 556, 500, 500, 500, 500, 500, 570, 500, 556, 556, 556, 556, 500, 556, 500,
];
const List<int> _kTimesItalic = <int>[
  250, 333, 420, 500, 500, 833, 778, 214, 333, 333, 500, 675, 250, 333, 250, 278,
  500, 500, 500, 500, 500, 500, 500, 500, 500, 500, 333, 333, 675, 675, 675, 500,
  920, 611, 611, 667, 722, 611, 611, 722, 722, 333, 444, 667, 556, 833, 667, 722,
  611, 722, 611, 500, 556, 722, 611, 833, 611, 556, 556, 389, 278, 389, 422, 500,
  333, 500, 500, 444, 500, 444, 278, 500, 500, 278, 278, 444, 278, 722, 500, 500,
  500, 500, 389, 389, 278, 500, 444, 667, 444, 444, 389, 400, 275, 400, 541, 500,
  500, 500, 333, 500, 556, 889, 500, 500, 333, 1000, 500, 333, 944, 500, 556, 500,
  500, 333, 333, 556, 556, 350, 500, 889, 333, 980, 389, 333, 667, 500, 389, 556,
  250, 389, 500, 500, 500, 500, 275, 500, 333, 760, 276, 500, 675, 500, 760, 333,
  400, 675, 500, 500, 333, 500, 523, 250, 333, 500, 310, 500, 750, 750, 750, 500,
  611, 611, 611, 611, 611, 611, 889, 667, 611, 611, 611, 611, 333, 333, 333, 333,
  722, 667, 722, 722, 722, 722, 722, 675, 722, 722, 722, 722, 722, 556, 611, 500,
  500, 500, 500, 500, 500, 500, 667, 444, 444, 444, 444, 444, 278, 278, 278, 278,
  500, 500, 500, 500, 500, 500, 500, 675, 500, 500, 500, 500, 500, 444, 500, 444,
];
const List<int> _kTimesBoldItalic = <int>[
  250, 389, 555, 500, 500, 833, 778, 278, 333, 333, 500, 570, 250, 333, 250, 278,
  500, 500, 500, 500, 500, 500, 500, 500, 500, 500, 333, 333, 570, 570, 570, 500,
  832, 667, 667, 667, 722, 667, 667, 722, 778, 389, 500, 667, 611, 889, 722, 722,
  611, 722, 667, 556, 611, 722, 667, 889, 667, 611, 611, 333, 278, 333, 570, 500,
  333, 500, 500, 444, 500, 444, 333, 500, 556, 278, 278, 500, 278, 778, 556, 500,
  500, 500, 389, 389, 278, 556, 444, 667, 500, 444, 389, 348, 220, 348, 570, 500,
  500, 500, 333, 500, 500, 1000, 500, 500, 333, 1000, 556, 333, 944, 500, 611, 500,
  500, 333, 333, 500, 500, 350, 500, 1000, 333, 1000, 389, 333, 722, 500, 389, 611,
  250, 389, 500, 500, 500, 500, 220, 500, 333, 747, 266, 500, 606, 500, 747, 333,
  400, 570, 500, 500, 333, 576, 500, 250, 333, 500, 300, 500, 750, 750, 750, 500,
  667, 667, 667, 667, 667, 667, 944, 667, 667, 667, 667, 667, 389, 389, 389, 389,
  722, 722, 722, 722, 722, 722, 722, 570, 722, 722, 722, 722, 722, 611, 611, 500,
  500, 500, 500, 500, 500, 500, 722, 444, 444, 444, 444, 444, 278, 278, 278, 278,
  500, 556, 500, 500, 500, 500, 500, 570, 500, 556, 556, 556, 556, 444, 500, 444,
];

const Set<String> _kRasterFonts = <String>{
  'Carlito',
  'Caladea',
  'Amiri',
  'NotoNastaliqUrdu',
  'NotoNaskhArabic',
};

bool _hasArabicScript(String t) {
  for (final r in t.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) ||
        (r >= 0xFB1D && r <= 0xFDFF) ||
        (r >= 0xFE70 && r <= 0xFEFF)) {
      return true;
    }
  }
  return false;
}

/// Width in points of [s] in the PDF base-14 font that is really used.
/// group: 0 = Helvetica, 1 = Times, 2 = Courier.
double _pdfTextWidth(String s, int group, bool bold, bool italic, double size) {
  if (group == 2) return s.runes.length * 0.6 * size;
  final List<int> table = group == 1
      ? (bold
          ? (italic ? _kTimesBoldItalic : _kTimesBold)
          : (italic ? _kTimesItalic : _kTimesRoman))
      : (bold ? _kHelvBoldWidths : _kHelvWidths);
  int sum = 0;
  for (final r in s.runes) {
    final idx = _pdfWinAnsiByte(r) - 32;
    sum += (idx >= 0 && idx < table.length) ? table[idx] : 500;
  }
  return sum * size / 1000.0;
}

class _RasterParagraph {
  final Uint8List stream;
  final double heightPt;
  _RasterParagraph(this.stream, this.heightPt);
}

const List<Color> _kGradBrand = <Color>[Color(0xFF7C4DFF), Color(0xFF448AFF)];
const List<Color> _kGradPill = <Color>[Color(0xFF6C63FF), Color(0xFFB06AFF)];
const List<Color> _kGradTeal = <Color>[Color(0xFF00BFA5), Color(0xFF2979FF)];
const List<Color> _kGradSunset = <Color>[Color(0xFFFF9800), Color(0xFFFF4081)];
const List<Color> _kGradOcean = <Color>[Color(0xFF2979FF), Color(0xFF00B0FF)];
const List<Color> _kGradItalic = <Color>[
  Color(0xFFFF8A65),
  Color(0xFFE040FB),
  Color(0xFF2979FF),
];
const List<Color> _kGradUnderline = <Color>[Color(0xFF3D5AFE), Color(0xFFE040FB)];

/// Paints [child] (drawn in white) with a diagonal colour gradient.
class _GradientMask extends StatelessWidget {
  final List<Color> colors;
  final Widget child;
  const _GradientMask({required this.colors, required this.child});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ).createShader(rect),
      child: child,
    );
  }
}

/// Crisp typographic toolbar glyphs (B  I  U  S  Aa  A+  A-  x²  x₂),
/// optionally filled with a colour gradient. Without a gradient they follow
/// the surrounding IconTheme colour.
class _Glyph extends StatelessWidget {
  final String text;
  final bool bold;
  final bool italic;
  final bool serif;
  final bool underline;
  final bool strike;
  final double size;
  final String? badge; // small mark top-right ("+", "-", "2")
  final String? sub; // small mark bottom-right
  final Color? color;
  final List<Color>? gradient;
  const _Glyph(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.serif = false,
    this.underline = false,
    this.strike = false,
    this.size = 19,
    this.badge,
    this.sub,
    this.color,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final c = gradient != null
        ? Colors.white
        : (color ??
            IconTheme.of(context).color ??
            DefaultTextStyle.of(context).style.color ??
            Colors.black87);
    final style = TextStyle(
      fontSize: size,
      height: 1.0,
      color: c,
      fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      fontFamily: serif ? 'serif' : null,
      decoration: TextDecoration.none,
    );
    final markStyle = TextStyle(
      fontSize: size * 0.58,
      height: 1.0,
      color: c,
      fontWeight: FontWeight.w900,
      decoration: TextDecoration.none,
    );
    final hasMark = badge != null || sub != null;
    Widget inner = Padding(
      padding: EdgeInsets.only(
        right: hasMark ? size * 0.5 : 0,
        bottom: underline ? size * 0.22 : 0,
      ),
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Text(text, style: style),
          if (strike) Container(height: 1.8, width: size * 0.95, color: c),
          if (underline)
            Positioned(
              left: 0,
              right: 0,
              bottom: -size * 0.2,
              child: Container(height: 2, color: c),
            ),
          if (badge != null)
            Positioned(
              right: -size * 0.46,
              top: -size * 0.12,
              child: Text(badge!, style: markStyle),
            ),
          if (sub != null)
            Positioned(
              right: -size * 0.46,
              bottom: -size * 0.12,
              child: Text(sub!, style: markStyle),
            ),
        ],
      ),
    );
    if (gradient != null) {
      inner = _GradientMask(colors: gradient!, child: inner);
    }
    return inner;
  }
}

/// One row of the Word-style Styles gallery.
class _StyleGalleryItem {
  final String id;
  final String label;
  final bool paragraph;
  final TextStyle style;
  final bool center;
  final bool lines;
  final bool smallCaps;
  final bool indent;
  const _StyleGalleryItem(
    this.id,
    this.label,
    this.paragraph,
    this.style, {
    this.center = false,
    this.lines = false,
    this.smallCaps = false,
    this.indent = false,
  });
}

/// Preview text in small capitals (lower-case letters -> smaller capitals).
TextSpan _smallCapsSpan(String text, TextStyle style) {
  final base = style.fontSize ?? 14;
  final spans = <TextSpan>[];
  for (final r in text.runes) {
    final ch = String.fromCharCode(r);
    final up = ch.toUpperCase();
    final lower = ch != up;
    spans.add(TextSpan(
      text: up,
      style: lower ? style.copyWith(fontSize: base * 0.8) : style,
    ));
  }
  return TextSpan(children: spans, style: style);
}

/// Upper-cases [s] without ever changing its length (the text field's
/// offsets must stay identical to the stored text).
String _upperKeepLen(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final u = ch.toUpperCase();
    b.write(u.length == ch.length ? u : ch);
  }
  return b.toString();
}

const Map<String, String> _kSuperChars = <String, String>{
  '0': '\u2070', '1': '\u00B9', '2': '\u00B2', '3': '\u00B3',
  '4': '\u2074', '5': '\u2075', '6': '\u2076', '7': '\u2077',
  '8': '\u2078', '9': '\u2079', '+': '\u207A', '-': '\u207B',
  '\u2212': '\u207B', '=': '\u207C', '(': '\u207D', ')': '\u207E',
  'n': '\u207F', 'i': '\u2071',
};
const Map<String, String> _kSubChars = <String, String>{
  '0': '\u2080', '1': '\u2081', '2': '\u2082', '3': '\u2083',
  '4': '\u2084', '5': '\u2085', '6': '\u2086', '7': '\u2087',
  '8': '\u2088', '9': '\u2089', '+': '\u208A', '-': '\u208B',
  '\u2212': '\u208B', '=': '\u208C', '(': '\u208D', ')': '\u208E',
  'a': '\u2090', 'e': '\u2091', 'o': '\u2092', 'x': '\u2093',
  'h': '\u2095', 'k': '\u2096', 'l': '\u2097', 'm': '\u2098',
  'n': '\u2099', 'p': '\u209A', 's': '\u209B', 't': '\u209C',
};

/// Font families bundled with the app -> name shown in the font picker.
const Map<String, String> _kFontLabels = <String, String>{
  'NotoNastaliqUrdu': 'نستعلیق  Nastaliq',
  'Amiri': 'امیری  Amiri',
  'NotoNaskhArabic': 'نسخ  Naskh',
  'Tinos': 'Times New Roman',
  'Carlito': 'Calibri',
  'Caladea': 'Cambria',
  'Cousine': 'Courier New',
};

/// Name written to a Word (.docx) file so Word uses its own matching font.
const Map<String, String> _kDocxFontNames = <String, String>{
  'Tinos': 'Times New Roman',
  'Carlito': 'Calibri',
  'Caladea': 'Cambria',
  'Cousine': 'Courier New',
  'Amiri': 'Amiri',
  'NotoNastaliqUrdu': 'Noto Nastaliq Urdu',
  'NotoNaskhArabic': 'Noto Naskh Arabic',
};

/// True when the first strong letter of [text] is Arabic-script (Urdu, Arabic,
/// Persian...). Used to switch a paragraph / table cell to right-to-left,
/// the same way Word picks the direction of a paragraph.
bool _textIsRtl(String text) {
  for (final r in text.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) ||
        (r >= 0xFB1D && r <= 0xFDFF) ||
        (r >= 0xFE70 && r <= 0xFEFF)) {
      return true;
    }
    if ((r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A) ||
        (r >= 0xC0 && r <= 0x24F)) {
      return false;
    }
  }
  return false;
}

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
  final String? bulletSymbol;
  final String? numberingFormat;
  /// Word's "Intense Quote" look (only used with ParagraphStyleType.quote).
  final bool intenseQuote;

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
    this.bulletSymbol,
    this.numberingFormat,
    this.intenseQuote = false,
  });

  static const Object _paSentinel = Object();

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
    Object? bulletSymbol = _paSentinel,
    Object? numberingFormat = _paSentinel,
    bool? intenseQuote,
  }) {
    return ParagraphAttributes(
      intenseQuote: intenseQuote ?? this.intenseQuote,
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
      bulletSymbol: bulletSymbol == _paSentinel
          ? this.bulletSymbol
          : bulletSymbol as String?,
      numberingFormat: numberingFormat == _paSentinel
          ? this.numberingFormat
          : numberingFormat as String?,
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
        if (bulletSymbol != null) 'bulletSymbol': bulletSymbol,
        if (numberingFormat != null) 'numberingFormat': numberingFormat,
        if (intenseQuote) 'intenseQuote': true,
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
      bulletSymbol: json['bulletSymbol'] as String?,
      numberingFormat: json['numberingFormat'] as String?,
      intenseQuote: json['intenseQuote'] as bool? ?? false,
    );
  }
}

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

class ImageBlock extends DocumentBlock {
  String base64Data;
  double width;
  double height;
  double aspectRatio;
  /// Image opacity from 0.0 (transparent) to 1.0 (fully visible).
  double opacity;
  /// Paint-time position offset inside the page.
  double offsetX;
  double offsetY;
  ImageAlignment alignment;
  ImageWrapMode wrapMode;
  String? caption;

  ImageBlock({
    required super.id,
    required this.base64Data,
    this.width = 240,
    this.height = 180,
    this.aspectRatio = 4 / 3,
    this.opacity = 1.0,
    this.offsetX = 0,
    this.offsetY = 0,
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
        opacity: opacity,
        offsetX: offsetX,
        offsetY: offsetY,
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
        'opacity': opacity,
        'offsetX': offsetX,
        'offsetY': offsetY,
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
      opacity: ((json['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
      offsetX: (json['offsetX'] as num?)?.toDouble() ?? 0,
      offsetY: (json['offsetY'] as num?)?.toDouble() ?? 0,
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

class TableCellData {
  List<TextRun> runs;
  TextAlignOption alignment;
  int? backgroundColorValue;
  int colSpan;
  int rowSpan;
  bool isMergedPlaceholder;
  bool checkboxEnabled;
  bool checkboxChecked;
  bool checkboxAfterText;
  TableCheckboxStyle checkboxStyle;

  TableCellData({
    List<TextRun>? runs,
    this.alignment = TextAlignOption.left,
    this.backgroundColorValue,
    this.colSpan = 1,
    this.rowSpan = 1,
    this.isMergedPlaceholder = false,
    this.checkboxEnabled = false,
    this.checkboxChecked = false,
    this.checkboxAfterText = false,
    this.checkboxStyle = TableCheckboxStyle.standard,
  }) : runs = runs ?? [TextRun(text: '')];

  String get plainText => runs.map((r) => r.text).join();

  TableCellData deepCopy() => TableCellData(
        runs: runs.map((r) => r.copyWith()).toList(),
        alignment: alignment,
        backgroundColorValue: backgroundColorValue,
        colSpan: colSpan,
        rowSpan: rowSpan,
        isMergedPlaceholder: isMergedPlaceholder,
        checkboxEnabled: checkboxEnabled,
        checkboxChecked: checkboxChecked,
        checkboxAfterText: checkboxAfterText,
        checkboxStyle: checkboxStyle,
      );

  Map<String, dynamic> toJson() => {
        'runs': runs.map((r) => r.toJson()).toList(),
        'alignment': alignment.name,
        if (backgroundColorValue != null)
          'backgroundColorValue': backgroundColorValue,
        'colSpan': colSpan,
        'rowSpan': rowSpan,
        if (isMergedPlaceholder) 'isMergedPlaceholder': true,
        if (checkboxEnabled) 'checkboxEnabled': true,
        if (checkboxChecked) 'checkboxChecked': true,
        if (checkboxAfterText) 'checkboxAfterText': true,
        if (checkboxStyle != TableCheckboxStyle.standard)
          'checkboxStyle': checkboxStyle.name,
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
      checkboxEnabled: json['checkboxEnabled'] as bool? ?? false,
      checkboxChecked: json['checkboxChecked'] as bool? ?? false,
      checkboxAfterText: json['checkboxAfterText'] as bool? ?? false,
      checkboxStyle: TableCheckboxStyle.values.firstWhere(
        (e) => e.name == json['checkboxStyle'],
        orElse: () => TableCheckboxStyle.standard,
      ),
    );
  }
}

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
    this.borderColorValue = 0xFF000000,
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

    // The current editor grid supports visible horizontal spans. Do not
    // create a vertical span that the row-based renderer cannot display.
    return false;
  }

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
      borderColorValue: json['borderColorValue'] as int? ?? 0xFF000000,
    );
  }
}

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
    this.marginTop = 38.0,
    this.marginBottom = 38.0,
    this.marginLeft = 36.0,
    this.marginRight = 36.0,
    this.header = const HeaderFooterConfig(),
    this.footer = const HeaderFooterConfig(),
    this.showPageNumbers = true,
    this.pageNumberPosition = PageNumberPosition.footerRight,
  });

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

  double get aspectRatio => logicalWidth / logicalHeight;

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
      marginTop: (json['marginTop'] as num?)?.toDouble() ?? 38.0,
      marginBottom: (json['marginBottom'] as num?)?.toDouble() ?? 38.0,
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

  static DocumentStats compute(WordDocument doc, {int? computedPages}) {
    int words = 0;
    int charsNoSpaces = 0;
    int charsWithSpaces = 0;
    int paragraphs = 0;
    int explicitPages = 1;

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
        explicitPages++;
      }
    }

    return DocumentStats(
      wordCount: words,
      charCountNoSpaces: charsNoSpaces,
      charCountWithSpaces: charsWithSpaces,
      paragraphCount: paragraphs,
      pageCount: computedPages ?? explicitPages,
    );
  }
}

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
// SECTION 2: PURE-DART ZIP READER & XML PARSER + DOCX IMPORTER
// =============================================================================

/// Minimal pure-Dart ZIP archive reader (supports Stored=0 & Deflate=8).
class _PureZipReader {
  static Map<String, Uint8List> read(Uint8List bytes) {
    final files = <String, Uint8List>{};
    if (bytes.length < 22) {
      throw const FormatException('File is too small to be a valid .docx archive.');
    }

    // Locate End of Central Directory (0x06054B50) from the end
    int eocdOffset = -1;
    final minOffset = math.max(0, bytes.length - 65557);
    for (int i = bytes.length - 22; i >= minOffset; i--) {
      if (bytes[i] == 0x50 &&
          bytes[i + 1] == 0x4B &&
          bytes[i + 2] == 0x05 &&
          bytes[i + 3] == 0x06) {
        eocdOffset = i;
        break;
      }
    }
    if (eocdOffset < 0) {
      throw const FormatException('Invalid .docx file (ZIP directory not found).');
    }

    final bd = ByteData.sublistView(bytes);
    final totalEntries = bd.getUint16(eocdOffset + 10, Endian.little);
    final centralOffset = bd.getUint32(eocdOffset + 16, Endian.little);

    int pos = centralOffset;
    final rawInflate = ZLibDecoder(raw: true);

    for (int i = 0; i < totalEntries && pos + 46 <= bytes.length; i++) {
      final sig = bd.getUint32(pos, Endian.little);
      if (sig != 0x02014B50) break;

      final method = bd.getUint16(pos + 10, Endian.little);
      final compSize = bd.getUint32(pos + 20, Endian.little);
      final nameLen = bd.getUint16(pos + 28, Endian.little);
      final extraLen = bd.getUint16(pos + 30, Endian.little);
      final commentLen = bd.getUint16(pos + 32, Endian.little);
      final localOffset = bd.getUint32(pos + 42, Endian.little);

      final name = utf8.decode(
        bytes.sublist(pos + 46, pos + 46 + nameLen),
        allowMalformed: true,
      );
      pos += 46 + nameLen + extraLen + commentLen;

      if (name.endsWith('/') || localOffset + 30 > bytes.length) continue;

      final lSig = bd.getUint32(localOffset, Endian.little);
      if (lSig != 0x04034B50) continue;

      final lNameLen = bd.getUint16(localOffset + 26, Endian.little);
      final lExtraLen = bd.getUint16(localOffset + 28, Endian.little);
      final dataStart = localOffset + 30 + lNameLen + lExtraLen;
      final dataEnd = math.min(bytes.length, dataStart + compSize);
      if (dataStart > dataEnd) continue;

      final slice = bytes.sublist(dataStart, dataEnd);
      if (method == 0) {
        files[name] = slice;
      } else if (method == 8) {
        try {
          files[name] = Uint8List.fromList(rawInflate.convert(slice));
        } catch (_) {
          // Fallback if zlib header present
          files[name] = Uint8List.fromList(zlib.decode(slice));
        }
      }
    }
    return files;
  }
}

/// Lightweight pure-Dart XML DOM node for parsing OpenXML documents.
class _XmlNode {
  final String name;
  final Map<String, String> attributes;
  final List<_XmlNode> children;
  String text;

  _XmlNode(
    this.name, {
    Map<String, String>? attributes,
    List<_XmlNode>? children,
    this.text = '',
  })  : attributes = attributes ?? {},
        children = children ?? [];

  String get localName {
    final idx = name.indexOf(':');
    return idx >= 0 ? name.substring(idx + 1) : name;
  }

  _XmlNode? firstChild(String local) {
    for (final c in children) {
      if (c.localName == local) return c;
    }
    return null;
  }

  Iterable<_XmlNode> findChildren(String local) =>
      children.where((c) => c.localName == local);

  String? attr(String key) {
    if (attributes.containsKey(key)) return attributes[key];
    for (final e in attributes.entries) {
      final kLocal = e.key.contains(':') ? e.key.split(':').last : e.key;
      if (kLocal == key) return e.value;
    }
    return null;
  }

  String get innerText {
    if (children.isEmpty) return text;
    final buf = StringBuffer(text);
    for (final c in children) {
      buf.write(c.innerText);
    }
    return buf.toString();
  }
}

class _PureXmlParser {
  final String src;
  int _pos = 0;

  _PureXmlParser(this.src);

  static _XmlNode parse(String xml) {
    final p = _PureXmlParser(xml);
    return p._parseRoot();
  }

  _XmlNode _parseRoot() {
    final root = _XmlNode('root');
    while (_pos < src.length) {
      _skipMisc();
      if (_pos >= src.length) break;
      if (src[_pos] == '<') {
        if (src.startsWith('<?', _pos) ||
            src.startsWith('<!', _pos)) {
          _skipSpecial();
        } else if (src.startsWith('</', _pos)) {
          break;
        } else {
          root.children.add(_parseElement());
        }
      } else {
        _pos++;
      }
    }
    return root;
  }

  void _skipMisc() {
    while (_pos < src.length) {
      final c = src.codeUnitAt(_pos);
      if (c <= 32) {
        _pos++;
      } else {
        break;
      }
    }
  }

  void _skipSpecial() {
    if (src.startsWith('<!--', _pos)) {
      final end = src.indexOf('-->', _pos + 4);
      _pos = end >= 0 ? end + 3 : src.length;
    } else if (src.startsWith('<![CDATA[', _pos)) {
      final end = src.indexOf(']]>', _pos + 9);
      _pos = end >= 0 ? end + 3 : src.length;
    } else {
      final end = src.indexOf('>', _pos);
      _pos = end >= 0 ? end + 1 : src.length;
    }
  }

  _XmlNode _parseElement() {
    _pos++; // skip '<'
    final nameStart = _pos;
    while (_pos < src.length && !_isWsOrTagEnd(src.codeUnitAt(_pos))) {
      _pos++;
    }
    final name = src.substring(nameStart, _pos);
    final attrs = <String, String>{};

    while (_pos < src.length) {
      _skipMisc();
      if (_pos >= src.length) break;
      if (src.startsWith('/>', _pos)) {
        _pos += 2;
        return _XmlNode(name, attributes: attrs);
      }
      if (src[_pos] == '>') {
        _pos++;
        break;
      }
      // Parse attribute
      final aStart = _pos;
      while (_pos < src.length &&
          src[_pos] != '=' &&
          src[_pos] != '>' &&
          !_isWsOrTagEnd(src.codeUnitAt(_pos))) {
        _pos++;
      }
      final aName = src.substring(aStart, _pos);
      _skipMisc();
      if (_pos < src.length && src[_pos] == '=') {
        _pos++;
        _skipMisc();
        if (_pos < src.length && (src[_pos] == '"' || src[_pos] == "'")) {
          final quote = src[_pos++];
          final vStart = _pos;
          final vEnd = src.indexOf(quote, _pos);
          if (vEnd >= 0) {
            attrs[aName] = _unescape(src.substring(vStart, vEnd));
            _pos = vEnd + 1;
          } else {
            _pos = src.length;
          }
        }
      }
    }

    final node = _XmlNode(name, attributes: attrs);
    while (_pos < src.length) {
      if (src.startsWith('</', _pos)) {
        final closeEnd = src.indexOf('>', _pos);
        _pos = closeEnd >= 0 ? closeEnd + 1 : src.length;
        break;
      } else if (src.startsWith('<![CDATA[', _pos)) {
        final end = src.indexOf(']]>', _pos + 9);
        if (end >= 0) {
          node.text += src.substring(_pos + 9, end);
          _pos = end + 3;
        } else {
          _pos = src.length;
        }
      } else if (src.startsWith('<?', _pos) || src.startsWith('<!--', _pos)) {
        _skipSpecial();
      } else if (src[_pos] == '<') {
        node.children.add(_parseElement());
      } else {
        final tStart = _pos;
        final nextLt = src.indexOf('<', _pos);
        _pos = nextLt >= 0 ? nextLt : src.length;
        node.text += _unescape(src.substring(tStart, _pos));
      }
    }
    return node;
  }

  bool _isWsOrTagEnd(int c) =>
      c <= 32 || c == 62 /* > */ || c == 47 /* / */;

  static String _unescape(String s) {
    if (!s.contains('&')) return s;
    return s
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code != null ? String.fromCharCode(code) : m.group(0)!;
        })
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return code != null ? String.fromCharCode(code) : m.group(0)!;
        });
  }
}

/// Imports .docx, .wdoc.json, and .txt files into a [WordDocument].
class _DocumentImporter {
  static Future<WordDocument> fromFile(File file) async {
    final bytes = await file.readAsBytes();
    final name = file.path.split(Platform.pathSeparator).last;
    return fromBytes(bytes, fileName: name);
  }

  static Future<WordDocument> fromBytes(
    Uint8List bytes, {
    String? fileName,
  }) async {
    final lower = (fileName ?? '').toLowerCase();
    final title = (fileName ?? 'Imported Document')
        .replaceAll(RegExp(r'\.(docx|wdoc\.json|json|txt)$', caseSensitive: false), '');

    // 1. Native .wdoc.json
    if (lower.endsWith('.json')) {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map<String, dynamic>) {
        return WordDocument.fromJson(decoded);
      }
      throw const FormatException('Invalid .wdoc.json structure.');
    }

    // 2. Plain text .txt
    if (lower.endsWith('.txt')) {
      final text = utf8.decode(bytes, allowMalformed: true);
      final lines = text.split(RegExp(r'\r?\n'));
      final blocks = lines
          .map((l) => ParagraphBlock(id: _generateId(), runs: [TextRun(text: l)]))
          .toList();
      return WordDocument(
        title: title,
        blocks: blocks.isEmpty ? [ParagraphBlock(id: _generateId())] : blocks,
      );
    }

    // 3. .docx OpenXML ZIP
    final archive = _PureZipReader.read(bytes);
    Uint8List? findArchiveEntry(String target) {
      if (archive.containsKey(target)) return archive[target];
      final lowerTarget = target.toLowerCase();
      for (final e in archive.entries) {
        if (e.key.toLowerCase() == lowerTarget) return e.value;
      }
      return null;
    }

    String decodeXml(Uint8List raw) {
      var s = utf8.decode(raw, allowMalformed: true);
      if (s.startsWith('\uFEFF')) s = s.substring(1);
      return s;
    }

    final docXmlBytes = findArchiveEntry('word/document.xml');
    if (docXmlBytes == null) {
      // Fallback: check if it's actually JSON or plain text saved with wrong ext
      final asText = utf8.decode(bytes, allowMalformed: true).trimLeft();
      if (asText.startsWith('{')) {
        final decoded = jsonDecode(asText);
        if (decoded is Map<String, dynamic>) {
          return WordDocument.fromJson(decoded);
        }
      }
      throw const FormatException('No word/document.xml found inside .docx file.');
    }

    // Parse relationships (hyperlinks & images)
    final rels = <String, String>{};
    final relsBytes = findArchiveEntry('word/_rels/document.xml.rels');
    if (relsBytes != null) {
      final relsDom = _PureXmlParser.parse(utf8.decode(relsBytes, allowMalformed: true));
      void walkRels(_XmlNode node) {
        if (node.localName == 'Relationship') {
          final id = node.attr('Id');
          final target = node.attr('Target');
          if (id != null && target != null) rels[id] = target;
        }
        for (final c in node.children) {
          walkRels(c);
        }
      }
      walkRels(relsDom);
    }

    // Parse numbering.xml (bullet vs decimal)
    final abstractNumFormats = <String, String>{};
    final numToAbstract = <String, String>{};
    final numBytes = findArchiveEntry('word/numbering.xml');
    if (numBytes != null) {
      final numDom = _PureXmlParser.parse(utf8.decode(numBytes, allowMalformed: true));
      void walkNum(_XmlNode node) {
        if (node.localName == 'abstractNum') {
          final absId = node.attr('abstractNumId');
          final lvl = node.firstChild('lvl');
          final fmt = lvl?.firstChild('numFmt')?.attr('val');
          if (absId != null && fmt != null) abstractNumFormats[absId] = fmt;
        } else if (node.localName == 'num') {
          final nId = node.attr('numId');
          final absId = node.firstChild('abstractNumId')?.attr('val');
          if (nId != null && absId != null) numToAbstract[nId] = absId;
        }
        for (final c in node.children) {
          walkNum(c);
        }
      }
      walkNum(numDom);
    }

    final docDom = _PureXmlParser.parse(decodeXml(docXmlBytes));
    final body = _findFirstDescendant(docDom, 'body') ?? docDom;

    final blocks = <DocumentBlock>[];
    PageSettings pageSettings = const PageSettings();

    Future<void> processNode(_XmlNode node) async {
      switch (node.localName) {
        case 'p':
          await _parseParagraphIntoBlocks(
            node,
            blocks,
            rels,
            archive,
            numToAbstract,
            abstractNumFormats,
          );
          break;
        case 'tbl':
          blocks.add(_parseTable(node));
          break;
        case 'sdt':
          final content = node.firstChild('sdtContent');
          if (content != null) {
            for (final child in content.children) {
              await processNode(child);
            }
          }
          break;
        case 'AlternateContent':
          final choice = node.firstChild('Choice') ?? node.firstChild('Fallback');
          if (choice != null) {
            for (final child in choice.children) {
              await processNode(child);
            }
          }
          break;
        case 'sectPr':
          pageSettings = _parseSectPr(node, pageSettings);
          break;
      }
    }

    for (final child in body.children) {
      await processNode(child);
    }

    // Parse header1.xml / footer1.xml if present
    final hdrBytes = findArchiveEntry('word/header1.xml');
    if (hdrBytes != null) {
      final hdrDom = _PureXmlParser.parse(utf8.decode(hdrBytes, allowMalformed: true));
      final hdrText = _extractPlainText(hdrDom).trim();
      if (hdrText.isNotEmpty) {
        pageSettings = pageSettings.copyWith(
          header: HeaderFooterConfig(text: hdrText),
        );
      }
    }
    final ftrBytes = findArchiveEntry('word/footer1.xml');
    if (ftrBytes != null) {
      final ftrDom = _PureXmlParser.parse(utf8.decode(ftrBytes, allowMalformed: true));
      final ftrText = _extractPlainText(ftrDom).trim();
      if (ftrText.isNotEmpty) {
        pageSettings = pageSettings.copyWith(
          footer: HeaderFooterConfig(text: ftrText),
        );
      }
    }

    if (blocks.isEmpty) {
      // Fallback: extract any text nodes so document is never blank
      final fallback = _extractPlainText(body).trim();
      blocks.add(ParagraphBlock(
        id: _generateId(),
        runs: [TextRun(text: fallback)],
      ));
    }

    return WordDocument(
      title: title,
      blocks: blocks,
      pageSettings: pageSettings,
    );
  }

  static _XmlNode? _findFirstDescendant(_XmlNode node, String local) {
    if (node.localName == local) return node;
    for (final c in node.children) {
      final found = _findFirstDescendant(c, local);
      if (found != null) return found;
    }
    return null;
  }

  static String _extractPlainText(_XmlNode node) {
    final buf = StringBuffer();
    void walk(_XmlNode n) {
      if (n.localName == 't' || n.localName == 'delText') {
        buf.write(n.text);
      } else if (n.localName == 'tab') {
        buf.write('\t');
      } else if (n.localName == 'br') {
        buf.write('\n');
      }
      for (final c in n.children) {
        walk(c);
      }
    }
    walk(node);
    return buf.toString();
  }

  static PageSettings _parseSectPr(_XmlNode sectPr, PageSettings current) {
    final pgSz = sectPr.firstChild('pgSz');
    final pgMar = sectPr.firstChild('pgMar');
    var ps = current;

    if (pgSz != null) {
      final wTwips = int.tryParse(pgSz.attr('w') ?? '') ?? 11906;
      final hTwips = int.tryParse(pgSz.attr('h') ?? '') ?? 16838;
      final orient = pgSz.attr('orient') == 'landscape' || wTwips > hTwips
          ? PageOrientation.landscape
          : PageOrientation.portrait;
      // Letter is 12240 twips wide (8.5in), A4 is 11906 twips wide
      final size = (wTwips - 12240).abs() < (wTwips - 11906).abs()
          ? PageSizeOption.letter
          : PageSizeOption.a4;
      ps = ps.copyWith(pageSize: size, orientation: orient);
    }

    if (pgMar != null) {
      double twipsToPt(String? v, double fallback) {
        final t = double.tryParse(v ?? '');
        return t != null ? (t / 20.0).clamp(12.0, 72.0) : fallback;
      }

      ps = ps.copyWith(
        marginTop: twipsToPt(pgMar.attr('top'), ps.marginTop),
        marginBottom: twipsToPt(pgMar.attr('bottom'), ps.marginBottom),
        marginLeft: twipsToPt(pgMar.attr('left'), ps.marginLeft),
        marginRight: twipsToPt(pgMar.attr('right'), ps.marginRight),
      );
    }
    return ps;
  }

  static Future<void> _parseParagraphIntoBlocks(
    _XmlNode pNode,
    List<DocumentBlock> blocks,
    Map<String, String> rels,
    Map<String, Uint8List> archive,
    Map<String, String> numToAbstract,
    Map<String, String> abstractNumFormats,
  ) async {
    final pPr = pNode.firstChild('pPr');
    var attrs = const ParagraphAttributes();

    if (pPr != null) {
      final pStyle = pPr.firstChild('pStyle')?.attr('val')?.toLowerCase() ?? '';
      final styleType = switch (pStyle) {
        'title' => ParagraphStyleType.title,
        'subtitle' => ParagraphStyleType.subtitle,
        'heading1' || '1' => ParagraphStyleType.heading1,
        'heading2' || '2' => ParagraphStyleType.heading2,
        'heading3' || '3' => ParagraphStyleType.heading3,
        'heading4' || '4' => ParagraphStyleType.heading4,
        'quote' || 'intensequote' => ParagraphStyleType.quote,
        'code' => ParagraphStyleType.code,
        _ => ParagraphStyleType.normal,
      };

      final jc = pPr.firstChild('jc')?.attr('val');
      final align = switch (jc) {
        'center' => TextAlignOption.center,
        'right' || 'end' => TextAlignOption.right,
        'both' || 'distribute' => TextAlignOption.justify,
        _ => TextAlignOption.left,
      };

      double indentLeft = 0;
      double firstLine = 0;
      final ind = pPr.firstChild('ind');
      if (ind != null) {
        indentLeft = ((double.tryParse(ind.attr('left') ?? '') ?? 0) / 20.0)
            .clamp(0.0, 144.0);
        firstLine = ((double.tryParse(ind.attr('firstLine') ?? '') ?? 0) / 20.0)
            .clamp(0.0, 72.0);
      }

      ListType listType = ListType.none;
      int listLevel = 0;
      final numPr = pPr.firstChild('numPr');
      if (numPr != null) {
        final ilvl = int.tryParse(numPr.firstChild('ilvl')?.attr('val') ?? '') ?? 0;
        final numId = numPr.firstChild('numId')?.attr('val');
        listLevel = ilvl.clamp(0, 4);
        final absId = numId != null ? numToAbstract[numId] : null;
        final fmt = absId != null ? abstractNumFormats[absId] : null;
        listType = (fmt == 'decimal' || fmt == 'lowerLetter' || fmt == 'lowerRoman')
            ? ListType.numbered
            : ListType.bullet;
      } else if (pStyle.contains('listbullet')) {
        listType = ListType.bullet;
      }

      // Paragraph spacing written by the app (and by Word) is read back, so a
      // saved document re-opens with the same gaps between paragraphs.
      double? spBefore;
      double? spAfter;
      double? spLine;
      final sp = pPr.firstChild('spacing');
      if (sp != null) {
        final b = double.tryParse(sp.attr('before') ?? '');
        final a = double.tryParse(sp.attr('after') ?? '');
        final l = double.tryParse(sp.attr('line') ?? '');
        final rule = sp.attr('lineRule');
        if (b != null) spBefore = (b / 20.0).clamp(0.0, 72.0);
        if (a != null) spAfter = (a / 20.0).clamp(0.0, 72.0);
        if (l != null && (rule == null || rule == 'auto')) {
          spLine = (l / 240.0).clamp(0.9, 3.0);
        }
      }

      attrs = attrs.copyWith(
        styleType: styleType,
        alignment: align,
        indentLeft: indentLeft,
        firstLineIndent: firstLine,
        listType: listType,
        listLevel: listLevel,
        intenseQuote: pStyle == 'intensequote',
        spaceBefore: spBefore,
        spaceAfter: spAfter,
        lineSpacing: spLine,
      );
    }

    final runs = <TextRun>[];
    bool hasPageBreak = false;

    Future<void> parseRun(_XmlNode rNode, {String? linkUrl}) async {
      final rPr = rNode.firstChild('rPr');
      var style = TextStyleAttributes(linkUrl: linkUrl);

      if (rPr != null) {
        bool isOn(_XmlNode? n) {
          if (n == null) return false;
          final v = n.attr('val');
          return v == null || (v != '0' && v != 'false');
        }

        final bold = isOn(rPr.firstChild('b'));
        final italic = isOn(rPr.firstChild('i'));
        final uNode = rPr.firstChild('u');
        final underline = uNode != null && uNode.attr('val') != 'none';
        final strike = isOn(rPr.firstChild('strike'));
        final vert = rPr.firstChild('vertAlign')?.attr('val');
        final szHalf = double.tryParse(rPr.firstChild('sz')?.attr('val') ?? '');
        final colorHex = rPr.firstChild('color')?.attr('val');
        int? colorVal;
        if (colorHex != null &&
            colorHex != 'auto' &&
            RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(colorHex)) {
          colorVal = int.parse('FF$colorHex', radix: 16);
        }
        final hlName = rPr.firstChild('highlight')?.attr('val');
        int? hlVal = _mapWordHighlight(hlName);
        if (hlVal == null) {
          final shdFill = rPr.firstChild('shd')?.attr('fill');
          if (shdFill != null &&
              RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(shdFill)) {
            hlVal = int.parse('FF$shdFill', radix: 16);
          }
        }
        final font = rPr.firstChild('rFonts')?.attr('ascii');

        style = style.copyWith(
          bold: bold,
          italic: italic,
          underline: underline,
          strikethrough: strike,
          superscript: vert == 'superscript',
          subscript: vert == 'subscript',
          fontSize: (attrs.styleType == ParagraphStyleType.normal && szHalf != null)
              ? (szHalf / 2.0).clamp(9.0, 32.0)
              : null,
          colorValue: colorVal,
          highlightColorValue: hlVal,
          fontFamily: font,
        );
      }

      Future<void> handleDrawingOrPict(_XmlNode dpNode) async {
        final blip = _findFirstDescendant(dpNode, 'blip') ??
            _findFirstDescendant(dpNode, 'imagedata');
        final rId = blip?.attr('embed') ?? blip?.attr('id');
        if (rId != null && rels.containsKey(rId)) {
          final target = rels[rId]!;
          final mediaKey = target.startsWith('word/')
              ? target
              : 'word/${target.replaceFirst(RegExp(r'^/'), '')}';
          Uint8List? imgBytes = archive[mediaKey];
          if (imgBytes == null) {
            final lowerKey = mediaKey.toLowerCase();
            for (final e in archive.entries) {
              if (e.key.toLowerCase() == lowerKey) {
                imgBytes = e.value;
                break;
              }
            }
          }
          if (imgBytes != null && imgBytes.isNotEmpty) {
            double ratio = 4 / 3;
            double w = 220;
            try {
              final codec = await ui.instantiateImageCodec(imgBytes);
              final frame = await codec.getNextFrame();
              if (frame.image.height > 0) {
                ratio = frame.image.width / frame.image.height;
                w = math.min(260.0, frame.image.width.toDouble());
              }
            } catch (_) {}
            blocks.add(ImageBlock(
              id: _generateId(),
              base64Data: base64Encode(imgBytes),
              width: w,
              height: w / ratio,
              aspectRatio: ratio,
              offsetX: 0,
              offsetY: 0,
              alignment: switch (attrs.alignment) {
                TextAlignOption.left => ImageAlignment.left,
                TextAlignOption.right => ImageAlignment.right,
                _ => ImageAlignment.center,
              },
            ));
          }
        }
        final txbx = _findFirstDescendant(dpNode, 'txbxContent');
        if (txbx != null) {
          for (final tp in txbx.findChildren('p')) {
            await _parseParagraphIntoBlocks(
              tp,
              blocks,
              rels,
              archive,
              numToAbstract,
              abstractNumFormats,
            );
          }
        }
      }

      for (final child in rNode.children) {
        if (child.localName == 't' || child.localName == 'delText') {
          if (child.text.isNotEmpty) {
            runs.add(TextRun(text: child.text, style: style));
          }
        } else if (child.localName == 'tab') {
          runs.add(TextRun(text: '    ', style: style));
        } else if (child.localName == 'br') {
          if (child.attr('type') == 'page') {
            hasPageBreak = true;
          } else {
            runs.add(TextRun(text: ' ', style: style));
          }
        } else if (child.localName == 'AlternateContent') {
          final choice =
              child.firstChild('Choice') ?? child.firstChild('Fallback');
          if (choice != null) {
            for (final c in choice.children) {
              if (c.localName == 'drawing' || c.localName == 'pict') {
                await handleDrawingOrPict(c);
              }
            }
          }
        } else if (child.localName == 'drawing' || child.localName == 'pict') {
          await handleDrawingOrPict(child);
        }
      }
    }

    for (final child in pNode.children) {
      if (child.localName == 'r') {
        await parseRun(child);
      } else if (child.localName == 'hyperlink') {
        final rId = child.attr('id');
        final url = rId != null ? rels[rId] : null;
        for (final hr in child.findChildren('r')) {
          await parseRun(hr, linkUrl: url);
        }
      }
    }

    if (runs.isNotEmpty || !hasPageBreak) {
      final para = ParagraphBlock(
        id: _generateId(),
        runs: runs.isEmpty ? [TextRun(text: '')] : runs,
        attributes: attrs,
      );
      para.normalizeRuns();
      blocks.add(para);
    }
    if (hasPageBreak) {
      blocks.add(PageBreakBlock(id: _generateId()));
    }
  }

  static TableBlock _parseTable(_XmlNode tblNode) {
    final rowNodes = tblNode.findChildren('tr').toList();
    final rowsData = <List<TableCellData>>[];
    int maxCols = 1;

    for (final tr in rowNodes) {
      final rowCells = <TableCellData>[];
      for (final tc in tr.findChildren('tc')) {
        final tcPr = tc.firstChild('tcPr');
        final gridSpan =
            int.tryParse(tcPr?.firstChild('gridSpan')?.attr('val') ?? '') ?? 1;
        final shdFill = tcPr?.firstChild('shd')?.attr('fill');
        int? bgVal;
        if (shdFill != null &&
            shdFill != 'auto' &&
            RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(shdFill)) {
          bgVal = int.parse('FF$shdFill', radix: 16);
        }
        final cellText = tc
            .findChildren('p')
            .map(_extractPlainText)
            .where((s) => s.isNotEmpty)
            .join('\n');
        rowCells.add(TableCellData(
          runs: [TextRun(text: cellText)],
          backgroundColorValue: bgVal,
          colSpan: gridSpan,
        ));
        for (int g = 1; g < gridSpan; g++) {
          rowCells.add(TableCellData(isMergedPlaceholder: true));
        }
      }
      if (rowCells.length > maxCols) maxCols = rowCells.length;
      if (rowCells.isNotEmpty) rowsData.add(rowCells);
    }

    for (final row in rowsData) {
      while (row.length < maxCols) {
        row.add(TableCellData());
      }
    }

    return TableBlock(
      id: _generateId(),
      rows: rowsData.isEmpty ? 1 : rowsData.length,
      cols: maxCols,
      cells: rowsData.isEmpty ? null : rowsData,
    );
  }

  static int? _mapWordHighlight(String? name) {
    return switch (name) {
      'yellow' => 0xFFFFEB3B,
      'green' => 0xFFA5D6A7,
      'cyan' => 0xFF80DEEA,
      'magenta' => 0xFFF48FB1,
      'blue' => 0xFF90CAF9,
      'red' => 0xFFEF9A9A,
      'lightGray' => 0xFFE0E0E0,
      _ => null,
    };
  }
}

// =============================================================================
// SECTION 3: UNDO / REDO MANAGER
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
// SECTION 4: RICH TEXT EDITING CONTROLLER
// =============================================================================

/// Imported documents usually carry an explicit black text colour. On a dark
/// canvas that text would be invisible, so dark colours are lightened (hue is
/// kept, so a dark blue becomes a light blue and black becomes light grey).
Color _adaptTextColorForCanvas(Color c, {required bool darkCanvas}) {
  if (!darkCanvas || c.alpha == 0) return c;
  if (c.computeLuminance() >= 0.35) return c;
  final hsl = HSLColor.fromColor(c);
  final double lightness = hsl.saturation < 0.12 ? 0.90 : 0.72;
  return hsl.withLightness(math.max(hsl.lightness, lightness)).toColor();
}

class RichBlockEditingController extends TextEditingController {
  ParagraphBlock block;
  TextStyleAttributes activeTypingStyle;
  bool isDarkCanvas;
  List<FindMatch> matchesForBlock;
  FindMatch? activeMatch;
  /// Physical size of one document point (set by the page every build).
  double textScale = 1.0;

  /// Part of this paragraph covered by a document-level (cross-paragraph)
  /// selection. Painted as a background in [buildTextSpan]; it never changes
  /// the text, so it cannot disturb editing.
  TextRange? crossRange;

  void setCrossRange(TextRange? r) {
    if (r == crossRange) return;
    crossRange = r;
    notifyListeners();
  }

  void _emit(List<InlineSpan> out, String t, int absStart, TextStyle st,
      Color selColor) {
    final r = crossRange;
    if (r == null || r.isCollapsed) {
      out.add(TextSpan(text: t, style: st));
      return;
    }
    final absEnd = absStart + t.length;
    final a = math.max(absStart, r.start);
    final b = math.min(absEnd, r.end);
    if (a >= b) {
      out.add(TextSpan(text: t, style: st));
      return;
    }
    if (a > absStart) {
      out.add(TextSpan(text: t.substring(0, a - absStart), style: st));
    }
    out.add(TextSpan(
      text: t.substring(a - absStart, b - absStart),
      style: st.copyWith(backgroundColor: selColor),
    ));
    if (b < absEnd) {
      out.add(TextSpan(text: t.substring(b - absStart), style: st));
    }
  }

  String _lastSyncedText;

  static const String listSentinel = '\u200B';

  RichBlockEditingController({
    required this.block,
    this.activeTypingStyle = const TextStyleAttributes(),
    this.isDarkCanvas = false,
    this.matchesForBlock = const [],
    this.activeMatch,
  })  : _lastSyncedText = (block.isEmpty &&
                block.attributes.listType != ListType.none)
            ? listSentinel
            : block.plainText,
        super(
          text: (block.isEmpty &&
                  block.attributes.listType != ListType.none)
              ? listSentinel
              : block.plainText,
        );

  void syncFromBlock(ParagraphBlock updatedBlock) {
    block = updatedBlock;
    final bool needSentinel =
        updatedBlock.isEmpty && updatedBlock.attributes.listType != ListType.none;
    final nextText = needSentinel ? listSentinel : updatedBlock.plainText;
    if (text != nextText) {
      final sel = selection;
      _lastSyncedText = nextText;
      value = value.copyWith(
        text: nextText,
        selection: TextSelection.collapsed(
          offset: needSentinel ? 1 : sel.baseOffset.clamp(0, nextText.length),
        ),
        composing: TextRange.empty,
      );
    } else {
      _lastSyncedText = nextText;
    }
  }

  void commitTextChangeToBlock(String newText) {
    final cleanNew = newText.replaceAll(listSentinel, '');
    final oldText = _lastSyncedText.replaceAll(listSentinel, '');
    if (cleanNew == oldText) {
      _lastSyncedText = newText;
      return;
    }
    newText = cleanNew;

    int prefix = 0;
    final minLen = math.min(oldText.length, newText.length);
    while (prefix < minLen && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }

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
    double scale = 1.0,
  }) {
    final s = _unscaledBaseStyle(attrs, isDarkCanvas: isDarkCanvas);
    if (scale == 1.0) return s;
    return s.copyWith(fontSize: (s.fontSize ?? 12.5) * scale);
  }

  static TextStyle _unscaledBaseStyle(
    ParagraphAttributes attrs, {
    required bool isDarkCanvas,
  }) {
    final defaultColor = isDarkCanvas ? const Color(0xFFE6E8EC) : const Color(0xFF1A1D21);
    switch (attrs.styleType) {
      case ParagraphStyleType.title:
        return TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          color: defaultColor,
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.subtitle:
        return TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: isDarkCanvas ? const Color(0xFFA0A8B3) : const Color(0xFF57606A),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.heading1:
        return TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: isDarkCanvas ? const Color(0xFF79B8FF) : const Color(0xFF1B4F9C),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.heading2:
        return TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          color: isDarkCanvas ? const Color(0xFF9ECBFF) : const Color(0xFF245FB3),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.heading3:
        return TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: defaultColor,
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.heading4:
        return TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          fontStyle: FontStyle.italic,
          color: defaultColor,
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.quote:
        return TextStyle(
          fontSize: 13,
          fontStyle: FontStyle.italic,
          color: attrs.intenseQuote
              ? (isDarkCanvas ? const Color(0xFF79B8FF) : const Color(0xFF1F4E79))
              : (isDarkCanvas ? const Color(0xFFB3BAC4) : const Color(0xFF404040)),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.code:
        return TextStyle(
          fontSize: 12,
          fontFamily: 'monospace',
          color: isDarkCanvas ? const Color(0xFFD2A8FF) : const Color(0xFF24292F),
          height: attrs.lineSpacing,
        );
      case ParagraphStyleType.normal:
        return TextStyle(
          fontSize: 12.5,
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

    double? effectiveSize =
        attrs.fontSize != null ? attrs.fontSize! * textScale : base.fontSize;
    final fontFeatures = <ui.FontFeature>[];
    if (attrs.superscript) {
      effectiveSize = (effectiveSize ?? 12.5 * textScale) * 0.72;
    } else if (attrs.subscript) {
      effectiveSize = (effectiveSize ?? 12.5 * textScale) * 0.72;
    }

    Color? textColor = attrs.colorValue != null
        ? _adaptTextColorForCanvas(Color(attrs.colorValue!),
            darkCanvas: isDarkCanvas)
        : base.color;
    final bool isLink = attrs.linkUrl != null;
    final Color linkColor =
        isDarkCanvas ? const Color(0xFF58A6FF) : const Color(0xFF0969DA);
    if (isLink && attrs.colorValue == null) {
      textColor = linkColor;
    }
    if (block.attributes.listType == ListType.checklist &&
        block.attributes.isChecked &&
        attrs.colorValue == null) {
      textColor = textColor?.withOpacity(0.55);
    }

    return base.copyWith(
      fontWeight: attrs.bold
          ? FontWeight.w700
          : (isLink ? FontWeight.w500 : base.fontWeight),
      fontStyle: attrs.italic ? FontStyle.italic : base.fontStyle,
      decoration: decorations.isEmpty
          ? TextDecoration.none
          : TextDecoration.combine(decorations),
      decorationColor: isLink ? linkColor : textColor,
      decorationThickness: isLink ? 1.6 : null,
      decorationStyle: attrs.underlineStyle == 1
          ? TextDecorationStyle.double
          : attrs.underlineStyle == 2
              ? TextDecorationStyle.wavy
              : TextDecorationStyle.solid,
      letterSpacing: attrs.letterSpacing != null
          ? attrs.letterSpacing! * textScale
          : null,
      shadows: attrs.shadow
          ? [
              Shadow(
                color: (isDarkCanvas ? Colors.black : Colors.black45)
                    .withOpacity(isDarkCanvas ? 0.8 : 0.45),
                offset: Offset(1.2 * textScale, 1.2 * textScale),
                blurRadius: 1.6 * textScale,
              ),
            ]
          : null,
      fontFamily: attrs.fontFamily ?? base.fontFamily,
      fontSize: effectiveSize,
      color: textColor,
      backgroundColor: attrs.highlightColorValue != null
          ? Color(attrs.highlightColorValue!)
          : (isLink ? linkColor.withOpacity(0.12) : null),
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
      scale: textScale,
    );
    final currentText = text;
    final Color selColor =
        Theme.of(context).colorScheme.primary.withOpacity(0.32);
    if (currentText.isEmpty) {
      return TextSpan(style: base, text: '');
    }
    if (currentText == listSentinel && block.isEmpty) {
      return TextSpan(style: base, text: listSentinel);
    }

    final children = <InlineSpan>[];
    int pos = 0;

    for (final run in block.runs) {
      if (run.text.isEmpty) continue;
      final rStart = pos;
      final rEnd = pos + run.text.length;
      pos = rEnd;

      final runStyle = _resolveRunStyle(base, run.style);
      final bool capsOn = run.style.allCaps || run.style.smallCaps;
      final String rt = capsOn ? _upperKeepLen(run.text) : run.text;
      final overlapping = matchesForBlock
          .where((m) => m.end > rStart && m.start < rEnd)
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));

      if (overlapping.isEmpty && run.style.smallCaps && !run.style.allCaps) {
        // Small caps: lower-case letters become smaller capitals.
        final small = runStyle.copyWith(
          fontSize: (runStyle.fontSize ?? 12.5 * textScale) * 0.8,
        );
        int i = 0;
        while (i < run.text.length) {
          final bool lower = run.text[i] != run.text[i].toUpperCase();
          int j = i + 1;
          while (j < run.text.length &&
              (run.text[j] != run.text[j].toUpperCase()) == lower) {
            j++;
          }
          _emit(children, rt.substring(i, j), rStart + i,
              lower ? small : runStyle, selColor);
          i = j;
        }
      } else if (overlapping.isEmpty &&
          (run.style.superscript || run.style.subscript)) {
        // Real raised / lowered glyphs (x², H₂O). Characters that have a
        // Unicode super/subscript form are swapped (same length, display
        // only); the rest are just made smaller.
        final map = run.style.superscript ? _kSuperChars : _kSubChars;
        final full = runStyle.copyWith(
          fontSize: (runStyle.fontSize ?? 12.5 * textScale) / 0.72,
        );
        int i = 0;
        while (i < rt.length) {
          final bool mapped = map.containsKey(rt[i]);
          int j = i + 1;
          while (j < rt.length && map.containsKey(rt[j]) == mapped) {
            j++;
          }
          final part = rt.substring(i, j);
          if (mapped) {
            final b = StringBuffer();
            for (int k = 0; k < part.length; k++) {
              b.write(map[part[k]]);
            }
            _emit(children, b.toString(), rStart + i, full, selColor);
          } else {
            _emit(children, part, rStart + i, runStyle, selColor);
          }
          i = j;
        }
      } else if (overlapping.isEmpty) {
        _emit(children, rt, rStart, runStyle, selColor);
      } else {
        int cursor = rStart;
        for (final m in overlapping) {
          final mStart = math.max(rStart, m.start);
          final mEnd = math.min(rEnd, m.end);
          if (mStart > cursor) {
            _emit(children, rt.substring(cursor - rStart, mStart - rStart),
                cursor, runStyle, selColor);
          }
          final isCurrent = activeMatch != null &&
              activeMatch!.blockId == m.blockId &&
              activeMatch!.start == m.start &&
              activeMatch!.end == m.end;
          children.add(TextSpan(
            text: rt.substring(mStart - rStart, mEnd - rStart),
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
          _emit(children, rt.substring(cursor - rStart), cursor,
              runStyle, selColor);
        }
      }
    }

    if (pos != currentText.length) {
      return TextSpan(text: currentText, style: base);
    }
    return TextSpan(style: base, children: children);
  }
}

// =============================================================================
// SECTION 5: PERSISTENCE & PURE-DART EXPORT (DOCX, PDF, TXT)
// =============================================================================

class _DocumentStorageService {
  static Future<Directory> _docsDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/darsnexa_word_docs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<File> saveDocument(WordDocument doc) async {
    doc.updatedAt = DateTime.now();
    final dir = await _docsDir();
    final file = File('${dir.path}/${doc.id}.wdoc.json');
    await file.writeAsString(jsonEncode(doc.toJson()), flush: true);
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
        } catch (_) {}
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
    final file = File('${dir.path}/${_sanitizeFileName(doc.title)}.txt');
    await file.writeAsString(toPlainText(doc), flush: true);
    return file;
  }

  static Future<File> exportDocx(WordDocument doc) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_sanitizeFileName(doc.title)}.docx');

    final zipEntries = <_ZipEntry>[];
    final mediaRels = <String>[];
    final hyperlinkRels = <String, String>{};
    int relIdCounter = 2;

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
            hyperlinkRels[run.style.linkUrl!] = 'rId${relIdCounter++}';
          }
        }
      }
    }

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

    mediaRels.add(
      '<Relationship Id="rId${relIdCounter++}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>',
    );
    mediaRels.add(
      '<Relationship Id="rId${relIdCounter++}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/>',
    );
    for (final entry in hyperlinkRels.entries) {
      mediaRels.add(
        '<Relationship Id="${entry.value}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="${_xmlEscape(entry.key)}" TargetMode="External"/>',
      );
    }

    zipEntries.add(_ZipEntry(
      '[Content_Types].xml',
      utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>
  ${headerRelId != null ? '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>' : ''}
  ${footerRelId != null ? '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>' : ''}
</Types>'''),
    ));

    zipEntries.add(_ZipEntry(
      '_rels/.rels',
      utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>'''),
    ));

    zipEntries.add(_ZipEntry(
      'word/_rels/document.xml.rels',
      utf8.encode('''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  ${mediaRels.join('\n  ')}
</Relationships>'''),
    ));

    final bodyXml = StringBuffer();
    int numCounter = 0;
    int numberedLists = 0;
    bool prevNumbered = false;
    bool usesBullets = false;
    for (final block in doc.blocks) {
      if (block is ParagraphBlock) {
        int numId = 0;
        if (block.attributes.listType == ListType.numbered) {
          numCounter++;
          if (!prevNumbered) numberedLists++;
          numId = 100 + numberedLists;
          prevNumbered = true;
        } else {
          numCounter = 0;
          prevNumbered = false;
          if (block.attributes.listType == ListType.bullet) {
            numId = 1;
            usesBullets = true;
          }
        }
        bodyXml.writeln(_buildParagraphXml(block, hyperlinkRels, numCounter,
            numId: numId));
      } else if (block is PageBreakBlock) {
        numCounter = 0;
        prevNumbered = false;
        bodyXml.writeln('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      } else if (block is TableBlock) {
        numCounter = 0;
        bodyXml.writeln(_buildTableXml(block));
      } else if (block is ImageBlock && imageRelMap.containsKey(block.id)) {
        numCounter = 0;
        bodyXml.writeln(_buildImageXml(block, imageRelMap[block.id]!));
      }
    }

    // Exact paper sizes in twips (A4 = 11906 x 16838, Letter = 12240 x 15840)
    // so Word / WPS report a true A4 page instead of "Custom size".
    final bool isLandscape =
        doc.pageSettings.orientation == PageOrientation.landscape;
    final bool isA4Page = doc.pageSettings.pageSize == PageSizeOption.a4;
    final int shortTwips = isA4Page ? 11906 : 12240;
    final int longTwips = isA4Page ? 16838 : 15840;
    final pgW = isLandscape ? longTwips : shortTwips;
    final pgH = isLandscape ? shortTwips : longTwips;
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
    zipEntries.add(_ZipEntry(
        'word/styles.xml', utf8.encode(_buildStylesXml())));
    zipEntries.add(_ZipEntry('word/numbering.xml',
        utf8.encode(_buildNumberingXml(numberedLists, usesBullets))));
    await file.writeAsBytes(_buildZip(zipEntries), flush: true);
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
    int numCounter, {
    int numId = 0,
  }) {
    final attrs = block.attributes;
    final align = switch (attrs.alignment) {
      TextAlignOption.center => 'center',
      TextAlignOption.right => 'right',
      TextAlignOption.justify => 'both',
      TextAlignOption.left => 'left',
    };
    final bool isList =
        attrs.listType == ListType.bullet || attrs.listType == ListType.numbered;
    final leftTwips = (attrs.indentLeft * 20).round();
    final firstLineTwips = (attrs.firstLineIndent * 20).round();
    final beforeTwips = (attrs.spaceBefore * 20).round();
    final afterTwips = (attrs.spaceAfter * 20).round();
    final lineTwips = (attrs.lineSpacing * 240).round();

    // Bullets / numbers are real Word lists (numbering.xml); only checklists
    // keep a text glyph.
    final listPrefix = switch (attrs.listType) {
      ListType.checklist => attrs.isChecked ? '☑ ' : '☐ ',
      _ => '',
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
      // Children are written in the order the OOXML schema requires.
      final rPr = StringBuffer('<w:rPr>');
      if (run.style.fontFamily != null) {
        final fn = _xmlEscape(
            _kDocxFontNames[run.style.fontFamily!] ?? run.style.fontFamily!);
        rPr.write('<w:rFonts w:ascii="$fn" w:hAnsi="$fn" w:cs="$fn"/>');
      }
      if (run.style.bold || (baseStyle.fontWeight?.index ?? 3) >= 5) {
        rPr.write('<w:b/>');
      }
      if (run.style.italic || baseStyle.fontStyle == FontStyle.italic) {
        rPr.write('<w:i/>');
      }
      if (run.style.allCaps) rPr.write('<w:caps/>');
      if (run.style.smallCaps) rPr.write('<w:smallCaps/>');
      if (run.style.strikethrough) rPr.write('<w:strike/>');
      if (run.style.shadow) rPr.write('<w:shadow/>');
      final int? runColor = run.style.colorValue ??
          (attrs.styleType != ParagraphStyleType.normal &&
                  baseStyle.color != null
              ? baseStyle.color!.value
              : null);
      if (runColor != null) {
        final hex = (runColor & 0xFFFFFF)
            .toRadixString(16)
            .padLeft(6, '0')
            .toUpperCase();
        rPr.write('<w:color w:val="$hex"/>');
      }
      if (run.style.letterSpacing != null) {
        rPr.write('<w:spacing w:val="${(run.style.letterSpacing! * 20).round()}"/>');
      }
      final sz = ((run.style.fontSize ?? baseStyle.fontSize ?? 12) * 2).round();
      rPr.write('<w:sz w:val="$sz"/>');
      if (run.style.underline || run.style.linkUrl != null) {
        final uv = run.style.underline
            ? (run.style.underlineStyle == 1
                ? 'double'
                : run.style.underlineStyle == 2
                    ? 'wave'
                    : 'single')
            : 'single';
        rPr.write('<w:u w:val="$uv"/>');
      }
      if (run.style.highlightColorValue != null) {
        final hx = (run.style.highlightColorValue! & 0xFFFFFF)
            .toRadixString(16)
            .padLeft(6, '0')
            .toUpperCase();
        rPr.write('<w:shd w:val="clear" w:color="auto" w:fill="$hx"/>');
      }
      if (run.style.superscript) {
        rPr.write('<w:vertAlign w:val="superscript"/>');
      } else if (run.style.subscript) {
        rPr.write('<w:vertAlign w:val="subscript"/>');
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

    final String? styleId = switch (attrs.styleType) {
      ParagraphStyleType.title => 'Title',
      ParagraphStyleType.subtitle => 'Subtitle',
      ParagraphStyleType.heading1 => 'Heading1',
      ParagraphStyleType.heading2 => 'Heading2',
      ParagraphStyleType.heading3 => 'Heading3',
      ParagraphStyleType.heading4 => 'Heading4',
      ParagraphStyleType.quote => attrs.intenseQuote ? 'IntenseQuote' : 'Quote',
      ParagraphStyleType.code => 'Code',
      _ => null,
    };
    final int? outline = switch (attrs.styleType) {
      ParagraphStyleType.heading1 => 0,
      ParagraphStyleType.heading2 => 1,
      ParagraphStyleType.heading3 => 2,
      ParagraphStyleType.heading4 => 3,
      _ => null,
    };
    final pPr = StringBuffer('<w:pPr>');
    if (styleId != null) pPr.write('<w:pStyle w:val="$styleId"/>');
    if (isList && numId > 0) {
      pPr.write(
          '<w:numPr><w:ilvl w:val="${attrs.listLevel.clamp(0, 4)}"/><w:numId w:val="$numId"/></w:numPr>');
    }
    if (attrs.styleType == ParagraphStyleType.quote && attrs.intenseQuote) {
      pPr.write('<w:pBdr>'
          '<w:top w:val="single" w:sz="6" w:space="6" w:color="1F4E79"/>'
          '<w:bottom w:val="single" w:sz="6" w:space="6" w:color="1F4E79"/>'
          '</w:pBdr>');
    }
    pPr.write(
        '<w:spacing w:before="$beforeTwips" w:after="$afterTwips" w:line="$lineTwips" w:lineRule="auto"/>');
    if (!isList) {
      pPr.write('<w:ind w:left="$leftTwips" w:firstLine="$firstLineTwips"/>');
    }
    pPr.write('<w:jc w:val="$align"/>');
    if (outline != null) pPr.write('<w:outlineLvl w:val="$outline"/>');
    pPr.write('</w:pPr>');
    return '<w:p>$pPr$runsXml</w:p>';
  }

  /// word/styles.xml: the same sizes / weights / colours as the editor's own
  /// paragraph styles, so Word shows headings, title and quotes like the app.
  static String _buildStylesXml() {
    String hex(Color c) =>
        (c.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    String style(String id, String name, ParagraphStyleType t,
        {String? basedOn = 'Normal', int? outline, bool intense = false}) {
      final b = RichBlockEditingController.baseStyleForParagraph(
        ParagraphAttributes(styleType: t, intenseQuote: intense),
        isDarkCanvas: false,
      );
      final sz = ((b.fontSize ?? 12.5) * 2).round();
      final bold = (b.fontWeight?.index ?? 3) >= 5;
      final ital = b.fontStyle == FontStyle.italic;
      final color = b.color != null ? '<w:color w:val="${hex(b.color!)}"/>' : '';
      final fam = b.fontFamily == 'monospace'
          ? '<w:rFonts w:ascii="Courier New" w:hAnsi="Courier New" w:cs="Courier New"/>'
          : '';
      return '<w:style w:type="paragraph" w:styleId="$id"><w:name w:val="$name"/>'
          '${basedOn != null ? '<w:basedOn w:val="$basedOn"/>' : ''}<w:qFormat/>'
          '<w:pPr>${outline != null ? '<w:keepNext/><w:outlineLvl w:val="$outline"/>' : ''}</w:pPr>'
          '<w:rPr>$fam${bold ? '<w:b/>' : ''}${ital ? '<i/>'.replaceAll('<i/>', '<w:i/>') : ''}$color<w:sz w:val="$sz"/></w:rPr></w:style>';
    }

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults><w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:sz w:val="25"/>'
        '</w:rPr></w:rPrDefault></w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
        '${style('Title', 'Title', ParagraphStyleType.title)}'
        '${style('Subtitle', 'Subtitle', ParagraphStyleType.subtitle)}'
        '${style('Heading1', 'heading 1', ParagraphStyleType.heading1, outline: 0)}'
        '${style('Heading2', 'heading 2', ParagraphStyleType.heading2, outline: 1)}'
        '${style('Heading3', 'heading 3', ParagraphStyleType.heading3, outline: 2)}'
        '${style('Heading4', 'heading 4', ParagraphStyleType.heading4, outline: 3)}'
        '${style('Quote', 'Quote', ParagraphStyleType.quote)}'
        '${style('IntenseQuote', 'Intense Quote', ParagraphStyleType.quote, intense: true)}'
        '${style('Code', 'Code', ParagraphStyleType.code)}'
        '</w:styles>';
  }

  /// word/numbering.xml: one bullet list (numId 1) and one decimal list per
  /// numbered run (numId 101, 102, ...), each restarting at 1.
  static String _buildNumberingXml(int numberedLists, bool usesBullets) {
    String lvls(String fmt, String text0) {
      final b = StringBuffer();
      for (int i = 0; i < 5; i++) {
        final left = 720 + i * 360;
        final lvlText = fmt == 'bullet' ? '\u2022' : '%${i + 1}.';
        b.write('<w:lvl w:ilvl="$i"><w:start w:val="1"/><w:numFmt w:val="$fmt"/>'
            '<w:lvlText w:val="$lvlText"/><w:lvlJc w:val="left"/>'
            '<w:pPr><w:ind w:left="$left" w:hanging="360"/></w:pPr></w:lvl>');
      }
      return b.toString();
    }

    final nums = StringBuffer();
    nums.write('<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>');
    for (int k = 1; k <= numberedLists; k++) {
      nums.write('<w:num w:numId="${100 + k}"><w:abstractNumId w:val="1"/>'
          '<w:lvlOverride w:ilvl="0"><w:startOverride w:val="1"/></w:lvlOverride></w:num>');
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:abstractNum w:abstractNumId="0"><w:multiLevelType w:val="hybridMultilevel"/>${lvls('bullet', '')}</w:abstractNum>'
        '<w:abstractNum w:abstractNumId="1"><w:multiLevelType w:val="hybridMultilevel"/>${lvls('decimal', '')}</w:abstractNum>'
        '$nums</w:numbering>';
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
        if (cell.colSpan > 1) rowsXml.write('<w:gridSpan w:val="${cell.colSpan}"/>');
        if (fillHex != null) {
          rowsXml.write('<w:shd w:val="clear" w:color="auto" w:fill="$fillHex"/>');
        }
        rowsXml.write('</w:tcPr>');
        final checkboxGlyph = cell.checkboxEnabled
            ? (cell.checkboxAfterText
                ? ' ${cell.checkboxChecked ? '\u2612' : '\u2610'}'
                : '${cell.checkboxChecked ? '\u2612' : '\u2610'} ')
            : '';
        rowsXml.write(
          '<w:p><w:r><w:t xml:space="preserve">${checkboxGlyph}${_xmlEscape(cell.plainText)}</w:t></w:r></w:p></w:tc>',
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
              <pic:blipFill><a:blip r:embed="$rId"><a:alphaModFix amt="${(img.opacity * 100000).round()}"/></a:blip><a:stretch><a:fillRect/></a:stretch></pic:blipFill>
              <pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>
            </pic:pic>
          </a:graphicData>
        </a:graphic>
      </wp:inline>
    </w:drawing>
  </w:r>
</w:p>''';
  }

  static Future<File> exportPdf(WordDocument doc) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_sanitizeFileName(doc.title)}.pdf');

    final ps = doc.pageSettings;
    final bool pdfLandscape = ps.orientation == PageOrientation.landscape;
    final bool pdfA4 = ps.pageSize == PageSizeOption.a4;
    final double shortPt = pdfA4 ? 595.28 : 612.0;
    final double longPt = pdfA4 ? 841.89 : 792.0;
    final pageW = pdfLandscape ? longPt : shortPt;
    final pageH = pdfLandscape ? shortPt : longPt;
    final contentW = pageW - ps.marginLeft - ps.marginRight;
    final headerReserve = ps.header.text.trim().isEmpty
        ? 0.0
        : ps.header.fontSize + 18.5;
    final footerReserve = ps.footer.text.trim().isEmpty
        ? 0.0
        : ps.footer.fontSize + 6.0;
    final contentBottom = ps.marginBottom + footerReserve;

    final pagesContent = <StringBuffer>[StringBuffer()];
    final pageImages = <List<String>>[<String>[]];
    final imageObjects = <String, Uint8List>{};
    double y = pageH - ps.marginTop - headerReserve;

    void nextPage() {
      pagesContent.add(StringBuffer());
      pageImages.add(<String>[]);
      y = pageH - ps.marginTop - headerReserve;
    }

    int imageCounter = 0;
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
        final fontSize = baseStyle.fontSize ?? 12.5;
        final baseColor = baseStyle.color ?? const Color(0xFF1A1D21);
        final baseBold = (baseStyle.fontWeight?.index ?? 3) >= 5;
        final baseItalic = baseStyle.fontStyle == FontStyle.italic;
        final isQuote = block.attributes.styleType == ParagraphStyleType.quote;
        final isCode = block.attributes.styleType == ParagraphStyleType.code;
        final quoteInset = isQuote ? 28.0 : (isCode ? 8.0 : 0.0);
        final indent = block.attributes.indentLeft +
            block.attributes.listLevel * 20.0 + quoteInset;
        final lineStartX = ps.marginLeft + indent;
        final lineEndX = pageW - ps.marginRight - quoteInset -
            (isCode ? 8.0 : 0.0);
        final availableLineWidth = math.max(1.0, lineEndX - lineStartX);
        final lineHeight = fontSize * block.attributes.lineSpacing;
        final paragraphTextDirection =
            _textIsRtl(block.plainText) ? TextDirection.rtl : TextDirection.ltr;
        final prefix = switch (block.attributes.listType) {
          ListType.bullet => '${block.attributes.bulletSymbol ?? (block.attributes.listLevel % 3 == 0 ? '•' : block.attributes.listLevel % 3 == 1 ? '◦' : '▪')} ',
          ListType.numbered => '$numCounter. ',
          ListType.checklist => block.attributes.isChecked ? '☑ ' : '☐ ',
          ListType.none => '',
        };

        // Use Flutter's real font metrics instead of the old fixed
        // rune-count estimate, which compressed paragraphs and changed
        // wrapping and pagination compared with the Word editing surface.
        final laidOutLines = <List<Map<String, Object>>>[];
        var currentLine = <Map<String, Object>>[];
        double currentLineWidth = 0;

        void finishLine() {
          if (currentLine.isEmpty) {
            laidOutLines.add(<Map<String, Object>>[]);
          } else {
            laidOutLines.add(currentLine);
          }
          currentLine = <Map<String, Object>>[];
          currentLineWidth = 0;
        }

        final bool needsRaster = block.runs.any((r) =>
                r.text.isNotEmpty &&
                (_hasArabicScript(r.text) ||
                    _kRasterFonts.contains(r.style.fontFamily))) ||
            _kRasterFonts.contains(baseStyle.fontFamily);

        String pdfRgb(Color c) =>
            '${(c.red / 255).toStringAsFixed(3)} '
            '${(c.green / 255).toStringAsFixed(3)} '
            '${(c.blue / 255).toStringAsFixed(3)}';

        void drawRunText(String text, TextStyleAttributes style) {
          final bold = style.bold || baseBold;
          final italic = style.italic || baseItalic;
          final family = style.fontFamily ?? baseStyle.fontFamily;
          final int group = (family == 'Tinos' || family == 'serif')
              ? 1
              : (family == 'Cousine' || family == 'monospace')
                  ? 2
                  : 0;
          final fontKey =
              '/F${group * 4 + (bold && italic ? 4 : bold ? 2 : italic ? 3 : 1)}';
          final baseSz = style.fontSize ?? fontSize;
          final isScript = style.superscript || style.subscript;
          final effectiveSize = baseSz * (isScript ? 0.72 : 1.0);
          final rise = style.superscript
              ? baseSz * 0.36
              : style.subscript
                  ? -baseSz * 0.14
                  : 0.0;
          final color = style.colorValue != null
              ? Color(style.colorValue!)
              : baseColor;
          final spacing = style.letterSpacing ?? 0.0;
          final underline = style.underline || style.linkUrl != null;

          for (final tokenMatch in RegExp(r'\s+|\S+').allMatches(text)) {
            final token = tokenMatch.group(0)!;
            final parts = token.split('\n');
            for (int partIndex = 0; partIndex < parts.length; partIndex++) {
              final rawPart = parts[partIndex]
                  .replaceAll('\u2611', '[x]')
                  .replaceAll('\u2610', '[ ]');
              if (rawPart.isNotEmpty) {
                final pieces = <(String, double)>[];
                if (style.smallCaps && !style.allCaps) {
                  int i = 0;
                  while (i < rawPart.length) {
                    final lower = rawPart[i] != rawPart[i].toUpperCase();
                    int j = i + 1;
                    while (j < rawPart.length &&
                        (rawPart[j] != rawPart[j].toUpperCase()) == lower) {
                      j++;
                    }
                    pieces.add((
                      rawPart.substring(i, j).toUpperCase(),
                      lower ? effectiveSize * 0.8 : effectiveSize,
                    ));
                    i = j;
                  }
                } else {
                  pieces.add((
                    style.allCaps ? rawPart.toUpperCase() : rawPart,
                    effectiveSize,
                  ));
                }
                final widths = <double>[];
                double tokenW = 0;
                for (final pc in pieces) {
                  final w = _pdfTextWidth(pc.$1, group, bold, italic, pc.$2) +
                      spacing * pc.$1.runes.length;
                  widths.add(w);
                  tokenW += w;
                }
                // Measured with the real PDF font metrics, never the
                // editor's font, so word gaps stay correct.
                if (rawPart.trim().isNotEmpty &&
                    currentLineWidth + tokenW > availableLineWidth &&
                    currentLine.isNotEmpty) {
                  finishLine();
                }
                for (int pi = 0; pi < pieces.length; pi++) {
                  currentLine.add({
                    'text': pieces[pi].$1,
                    'fontKey': fontKey,
                    'size': pieces[pi].$2,
                    'color': color,
                    'width': widths[pi],
                    'spacing': spacing,
                    'rise': rise,
                    'underline': underline,
                    'ustyle': style.underlineStyle,
                    'strike': style.strikethrough,
                    'shadow': style.shadow,
                    'highlight': style.highlightColorValue ?? 0,
                  });
                  currentLineWidth += widths[pi];
                }
              }
              if (partIndex < parts.length - 1) finishLine();
            }
          }
        }

        y -= block.attributes.spaceBefore;
        // The top rule must sit above the full font ascent, not through
        // the first line's glyphs. A fixed 8pt gap is too small for larger
        // quote fonts and causes the rule to strike through the text.
        final double quotePad = isQuote
            ? (block.attributes.intenseQuote
                ? math.max(15.0, fontSize * 1.25)
                : 3.0)
            : 0.0;
        if (isQuote) y -= quotePad;
        if (isCode) y -= 8.0;
        // Where the (Intense Quote) top rule goes, and on which page.
        double quoteTopY = y + quotePad;
        int quotePage = pagesContent.length - 1;

        if (needsRaster) {
          // Urdu / Calibri / Cambria ... : draw the paragraph exactly like the
          // editor does (real shaping, fonts, underline, highlight) and embed
          // it as a picture.
          final img = await _rasterizeParagraph(
            block: block,
            prefix: prefix,
            base: baseStyle,
            widthPt: availableLineWidth,
            rtl: paragraphTextDirection == TextDirection.rtl,
          );
          if (img != null) {
            double drawW = availableLineWidth;
            double drawH = img.heightPt;
            final maxH = pageH - ps.marginTop - contentBottom - headerReserve;
            if (maxH > 50 && drawH > maxH) {
              final f = maxH / drawH;
              drawH *= f;
              drawW *= f;
            }
            if (y - drawH - (isQuote ? quotePad * 2 : 0) < contentBottom) {
              nextPage();
              quoteTopY = y + quotePad;
              quotePage = pagesContent.length - 1;
            }
            final name = 'Im${imageCounter++}';
            imageObjects[name] = img.stream;
            final bottom = y - drawH;
            final xPos = paragraphTextDirection == TextDirection.rtl
                ? lineStartX + (availableLineWidth - drawW)
                : lineStartX;
            pagesContent.last.writeln(
              'q ${drawW.toStringAsFixed(2)} 0 0 ${drawH.toStringAsFixed(2)} '
              '${xPos.toStringAsFixed(2)} ${bottom.toStringAsFixed(2)} cm /$name Do Q',
            );
            pageImages.last.add(name);
            y = bottom;
            if (isQuote) {
              final quoteMarkSize = math.max(18.0, fontSize * 1.65);
              pagesContent[quotePage]
                ..writeln(
                  'BT /F2 ${quoteMarkSize.toStringAsFixed(1)} Tf '
                  '${pdfRgb(baseColor)} rg '
                  '${(ps.marginLeft + 2).toStringAsFixed(1)} '
                  '${(quoteTopY - 2).toStringAsFixed(1)} Td '
                  '(${_pdfEscape('\u201C')}) Tj ET',
                )
                ..writeln(
                  'BT /F2 ${quoteMarkSize.toStringAsFixed(1)} Tf '
                  '${pdfRgb(baseColor)} rg '
                  '${(pageW - ps.marginRight - quoteMarkSize * 0.62).toStringAsFixed(1)} '
                  '${(bottom - lineHeight * 0.35).toStringAsFixed(1)} Td '
                  '(${_pdfEscape('\u201D')}) Tj ET',
                );
            }
          }
        } else {
          if (prefix.isNotEmpty) drawRunText(prefix, const TextStyleAttributes());
          for (final run in block.runs) {
            if (run.text.isNotEmpty) drawRunText(run.text, run.style);
          }
          if (currentLine.isNotEmpty || laidOutLines.isEmpty) finishLine();

          // Keep a quote paragraph and its ornaments together when it fits on
          // one page. Pagination must consider the full paragraph after images.
          final quoteBlockHeight = laidOutLines.length * lineHeight + quotePad * 2;
          final fullPageContentHeight = pageH - ps.marginTop -
              contentBottom - headerReserve;
          if (isQuote &&
              quoteBlockHeight <= fullPageContentHeight &&
              y - quoteBlockHeight < contentBottom) {
            nextPage();
            quoteTopY = y + quotePad;
            quotePage = pagesContent.length - 1;
          }
          final quoteFirstBaseline = y;

          for (final line in laidOutLines) {
            if (y - lineHeight < contentBottom) nextPage();
            final lineWidth = line.fold<double>(
              0,
              (sum, segment) => sum + (segment['width'] as double),
            );
            final alignmentOffset = switch (block.attributes.alignment) {
              TextAlignOption.center =>
                math.max(0.0, (availableLineWidth - lineWidth) / 2),
              TextAlignOption.right =>
                math.max(0.0, availableLineWidth - lineWidth),
              TextAlignOption.justify => 0.0,
              TextAlignOption.left
                  when paragraphTextDirection == TextDirection.rtl =>
                math.max(0.0, availableLineWidth - lineWidth),
              _ => 0.0,
            };
            // Pass 1: highlight rectangles (behind the text).
            double hx = lineStartX + alignmentOffset;
            for (final seg in line) {
              final w = seg['width'] as double;
              final hl = seg['highlight'] as int;
              if ((hl >> 24) != 0) {
                final sz = seg['size'] as double;
                pagesContent.last.writeln(
                  '${pdfRgb(Color(hl))} rg ${hx.toStringAsFixed(2)} '
                  '${(y - sz * 0.22).toStringAsFixed(2)} ${w.toStringAsFixed(2)} '
                  '${(sz * 1.05).toStringAsFixed(2)} re f',
                );
              }
              hx += w;
            }
            // Pass 2: text, shadow and underline / strikethrough.
            double drawX = lineStartX + alignmentOffset;
            for (final segment in line) {
              final segmentText = segment['text'] as String;
              final segmentColor = segment['color'] as Color;
              final segmentSize = segment['size'] as double;
              final segmentFontKey = segment['fontKey'] as String;
              final segW = segment['width'] as double;
              final sp = (segment['spacing'] as double).toStringAsFixed(2);
              final rise = segment['rise'] as double;
              final ty = y + rise;
              if (segment['shadow'] as bool && segmentText.trim().isNotEmpty) {
                pagesContent.last.writeln(
                  'BT $segmentFontKey ${segmentSize.toStringAsFixed(1)} Tf '
                  '0.55 0.55 0.55 rg $sp Tc '
                  '${(drawX + 0.7).toStringAsFixed(1)} ${(ty - 0.7).toStringAsFixed(1)} Td '
                  '(${_pdfEscape(segmentText)}) Tj 0 Tc ET',
                );
              }
              pagesContent.last.writeln(
                'BT $segmentFontKey ${segmentSize.toStringAsFixed(1)} Tf '
                '${pdfRgb(segmentColor)} rg $sp Tc '
                '${drawX.toStringAsFixed(1)} ${ty.toStringAsFixed(1)} Td '
                '(${_pdfEscape(segmentText)}) Tj 0 Tc ET',
              );
              final lw = math.max(0.5, segmentSize * 0.055);
              if (segment['underline'] as bool) {
                final uy = ty - segmentSize * 0.13;
                final ust = segment['ustyle'] as int;
                final c = pdfRgb(segmentColor);
                if (ust == 2) {
                  final sb = StringBuffer(
                      '$c RG ${lw.toStringAsFixed(2)} w ${drawX.toStringAsFixed(2)} ${uy.toStringAsFixed(2)} m ');
                  double px = drawX;
                  bool up = true;
                  while (px < drawX + segW) {
                    px = math.min(px + 2.0, drawX + segW);
                    sb.write(
                        '${px.toStringAsFixed(2)} ${(uy + (up ? 0.9 : -0.9)).toStringAsFixed(2)} l ');
                    up = !up;
                  }
                  sb.write('S');
                  pagesContent.last.writeln(sb.toString());
                } else {
                  pagesContent.last.writeln(
                    '$c RG ${lw.toStringAsFixed(2)} w ${drawX.toStringAsFixed(2)} '
                    '${uy.toStringAsFixed(2)} m ${(drawX + segW).toStringAsFixed(2)} ${uy.toStringAsFixed(2)} l S',
                  );
                  if (ust == 1) {
                    final uy2 = uy - lw * 2.4;
                    pagesContent.last.writeln(
                      '${drawX.toStringAsFixed(2)} ${uy2.toStringAsFixed(2)} m '
                      '${(drawX + segW).toStringAsFixed(2)} ${uy2.toStringAsFixed(2)} l S',
                    );
                  }
                }
              }
              if (segment['strike'] as bool) {
                final sy = ty + segmentSize * 0.28;
                pagesContent.last.writeln(
                  '${pdfRgb(segmentColor)} RG ${lw.toStringAsFixed(2)} w '
                  '${drawX.toStringAsFixed(2)} ${sy.toStringAsFixed(2)} m '
                  '${(drawX + segW).toStringAsFixed(2)} ${sy.toStringAsFixed(2)} l S',
                );
              }
              drawX += segW;
            }
            y -= lineHeight;
          }
          if (isQuote) {
            final quoteColor = baseColor;
            final lastBaseline = quoteFirstBaseline -
                math.max(0, laidOutLines.length - 1) * lineHeight;
            final quoteMarkSize = math.max(18.0, fontSize * 1.65);
            pagesContent[quotePage]
              ..writeln(
                'BT /F2 ${quoteMarkSize.toStringAsFixed(1)} Tf '
                '${pdfRgb(quoteColor)} rg '
                '${(ps.marginLeft + 2).toStringAsFixed(1)} '
                '${(quoteFirstBaseline - 2).toStringAsFixed(1)} Td '
                '(${_pdfEscape('\u201C')}) Tj ET',
              )
              ..writeln(
                'BT /F2 ${quoteMarkSize.toStringAsFixed(1)} Tf '
                '${pdfRgb(quoteColor)} rg '
                '${(pageW - ps.marginRight - quoteMarkSize * 0.62).toStringAsFixed(1)} '
                '${(lastBaseline - lineHeight * 0.35).toStringAsFixed(1)} Td '
                '(${_pdfEscape('\u201D')}) Tj ET',
              );
          }
        }
        if (isQuote) {
          y -= quotePad;
          if (block.attributes.intenseQuote) {
            // Word's "Intense Quote": a rule above and below the paragraph.
            final rule = '${pdfRgb(baseColor)} RG 0.75 w';
            pagesContent[quotePage].writeln(
              '$rule ${lineStartX.toStringAsFixed(2)} ${quoteTopY.toStringAsFixed(2)} m '
              '${lineEndX.toStringAsFixed(2)} ${quoteTopY.toStringAsFixed(2)} l S',
            );
            pagesContent[quotePage].writeln(
              '$rule ${lineStartX.toStringAsFixed(2)} ${y.toStringAsFixed(2)} m '
              '${lineEndX.toStringAsFixed(2)} ${y.toStringAsFixed(2)} l S',
            );
          }
        }
        if (isCode) y -= 8.0;
        y -= block.attributes.spaceAfter;
      } else if (block is TableBlock) {
        numCounter = 0;
        const rowH = 22.0;
        final colW = contentW / math.max(1, block.cols);
        for (final row in block.cells) {
          if (y - rowH < contentBottom) nextPage();
          for (int c = 0; c < row.length; c++) {
            final cell = row[c];
            if (cell.isMergedPlaceholder) continue;
            final cellX = ps.marginLeft + c * colW;
            final spanW = colW * cell.colSpan;
            pagesContent.last.writeln(
              '0.7 w $cellX ${y - rowH + 6} $spanW $rowH re S',
            );
            final txt = cell.plainText;
            final clipped = txt.length > 24 ? '${txt.substring(0, 21)}...' : txt;
            pagesContent.last.writeln(
              'BT /F1 10.5 Tf ${cellX + 4} ${y - 10} Td (${_pdfEscape(clipped)}) Tj ET',
            );
          }
          y -= rowH;
        }
        y -= 8;
      } else if (block is ImageBlock) {
        numCounter = 0;
        if (block.base64Data.isEmpty) continue;
        try {
          final codec = await ui.instantiateImageCodec(block.bytes);
          final frame = await codec.getNextFrame();
          final image = frame.image;
          final width = image.width;
          final height = image.height;
          final rgbaData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          image.dispose();
          codec.dispose();
          if (rgbaData == null || width <= 0 || height <= 0) continue;

          // Encode RGB scanlines with PNG predictor rows, then Flate-compress
          // them for a standards-compliant PDF image XObject.
          final rgba = rgbaData.buffer.asUint8List(
            rgbaData.offsetInBytes,
            rgbaData.lengthInBytes,
          );
          final pngRows = BytesBuilder(copy: false);
          for (int row = 0; row < height; row++) {
            pngRows.addByte(0);
            final rowStart = row * width * 4;
            final rgb = Uint8List(width * 3);
            for (int col = 0; col < width; col++) {
              final src = rowStart + col * 4;
              final dst = col * 3;
              final alpha = rgba[src + 3] / 255.0;
              rgb[dst] = (rgba[src] * alpha + 255 * (1 - alpha)).round();
              rgb[dst + 1] = (rgba[src + 1] * alpha + 255 * (1 - alpha)).round();
              rgb[dst + 2] = (rgba[src + 2] * alpha + 255 * (1 - alpha)).round();
            }
            pngRows.add(rgb);
          }
          final compressed = Uint8List.fromList(ZLibEncoder().convert(pngRows.takeBytes()));
          final imageName = 'Im${imageCounter++}';
          final imageStream = BytesBuilder(copy: false)
            ..add(ascii.encode(
              '<< /Type /XObject /Subtype /Image /Width $width /Height $height '
              '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode '
              '/DecodeParms << /Predictor 15 /Colors 3 /BitsPerComponent 8 /Columns $width >> '
              '/Length ${compressed.length} >>\nstream\n',
            ))
            ..add(compressed)
            ..add(ascii.encode('\nendstream'));
          imageObjects[imageName] = imageStream.takeBytes();

          var drawW = math.min(block.width, contentW);
          var drawH = drawW / (block.aspectRatio > 0 ? block.aspectRatio : width / height);
          if (drawH > pageH - ps.marginTop - ps.marginBottom) {
            drawH = pageH - ps.marginTop - ps.marginBottom;
            drawW = drawH * (block.aspectRatio > 0 ? block.aspectRatio : width / height);
          }
          if (y - drawH < contentBottom) nextPage();
          final x = switch (block.alignment) {
            ImageAlignment.left => ps.marginLeft,
            ImageAlignment.right => pageW - ps.marginRight - drawW,
            ImageAlignment.center => ps.marginLeft + (contentW - drawW) / 2,
          };
          final bottom = y - drawH;
          pagesContent.last.writeln(
            'q $drawW 0 0 $drawH $x $bottom cm /$imageName Do Q',
          );
          pageImages.last.add(imageName);
          y = bottom - 12;
        } catch (_) {
          // Keep exporting the remaining document if one image is unreadable.
        }
      }
    }

    final totalPages = pagesContent.length;
    for (int i = 0; i < totalPages; i++) {
      final buf = pagesContent[i];
      if (ps.header.text.isNotEmpty) {
        final color = Color(ps.header.colorValue ?? 0x8A000000);
        final width = ps.header.text.runes.length * ps.header.fontSize * 0.52;
        final x = switch (ps.header.alignment) {
          TextAlignOption.center => (pageW - width) / 2,
          TextAlignOption.right => pageW - ps.marginRight - width,
          TextAlignOption.left || TextAlignOption.justify => ps.marginLeft,
        };
        final fontKey = ps.header.bold && ps.header.italic
            ? '/F4'
            : ps.header.bold
                ? '/F2'
                : ps.header.italic
                    ? '/F3'
                    : '/F1';
        buf.writeln(
          // PDF headers are anchored to the physical page top, independently
          // of the body top margin. This keeps them in the header band rather
          // than dropping them down to the first body-text line.
          'q /GSHeader gs ${(color.red / 255).toStringAsFixed(3)} ${(color.green / 255).toStringAsFixed(3)} ${(color.blue / 255).toStringAsFixed(3)} rg BT $fontKey ${ps.header.fontSize.toStringAsFixed(1)} Tf ${x.toStringAsFixed(1)} ${(pageH - 8.0 - ps.header.fontSize).toStringAsFixed(1)} Td (${_pdfEscape(ps.header.text)}) Tj ET Q',
        );
      }
      if (ps.footer.text.isNotEmpty) {
        final color = Color(ps.footer.colorValue ?? 0x8A000000);
        final width = ps.footer.text.runes.length * ps.footer.fontSize * 0.52;
        final x = switch (ps.footer.alignment) {
          TextAlignOption.center => (pageW - width) / 2,
          TextAlignOption.right => pageW - ps.marginRight - width,
          TextAlignOption.left || TextAlignOption.justify => ps.marginLeft,
        };
        final fontKey = ps.footer.bold && ps.footer.italic
            ? '/F4'
            : ps.footer.bold
                ? '/F2'
                : ps.footer.italic
                    ? '/F3'
                    : '/F1';
        buf.writeln(
          'q /GSFooter gs ${(color.red / 255).toStringAsFixed(3)} ${(color.green / 255).toStringAsFixed(3)} ${(color.blue / 255).toStringAsFixed(3)} rg BT $fontKey ${ps.footer.fontSize.toStringAsFixed(1)} Tf ${x.toStringAsFixed(1)} ${(ps.marginBottom + 2).toStringAsFixed(1)} Td (${_pdfEscape(ps.footer.text)}) Tj ET Q',
        );
      }
      if (ps.showPageNumbers && ps.pageNumberPosition != PageNumberPosition.none) {
        final label = 'Page ${i + 1} of $totalPages';
        final py = ps.pageNumberPosition.name.startsWith('header') ? pageH - 22 : 18.0;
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

    final objects = <Uint8List>[];
    Uint8List objectBytes(String body) => Uint8List.fromList(ascii.encode(body));
    Uint8List streamObject(Uint8List dictionaryAndStream) =>
        Uint8List.fromList(ascii.encode(''));

    objects.add(objectBytes('<< /Type /Catalog /Pages 2 0 R >>'));
    objects.add(objectBytes(
      '<< /Type /Pages /Kids [${List.generate(totalPages, (i) => '${15 + imageObjects.length + i * 2} 0 R').join(' ')}] /Count $totalPages >>',
    ));
    objects.add(objectBytes('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>'));
    objects.add(objectBytes('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'));
    objects.add(objectBytes('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Oblique /Encoding /WinAnsiEncoding >>'));
    objects.add(objectBytes('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-BoldOblique /Encoding /WinAnsiEncoding >>'));
    for (final f in const [
      'Times-Roman', 'Times-Bold', 'Times-Italic', 'Times-BoldItalic',
      'Courier', 'Courier-Bold', 'Courier-Oblique', 'Courier-BoldOblique',
    ]) {
      objects.add(objectBytes('<< /Type /Font /Subtype /Type1 /BaseFont /$f /Encoding /WinAnsiEncoding >>'));
    }

    for (final entry in imageObjects.entries) {
      objects.add(entry.value);
    }
    for (int i = 0; i < totalPages; i++) {
      final pageId = 15 + imageObjects.length + i * 2;
      final contentId = pageId + 1;
      final xObjects = pageImages[i]
          .map((name) => '/$name ${15 + imageObjects.keys.toList().indexOf(name)} 0 R')
          .join(' ');
      final resourceXObject = xObjects.isEmpty ? '' : '/XObject << $xObjects >>';
      final stream = ascii.encode(pagesContent[i].toString());
      objects.add(objectBytes(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pageW.toStringAsFixed(2)} ${pageH.toStringAsFixed(2)}] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R /F3 5 0 R /F4 6 0 R /F5 7 0 R /F6 8 0 R /F7 9 0 R /F8 10 0 R /F9 11 0 R /F10 12 0 R /F11 13 0 R /F12 14 0 R >> '
        '/ExtGState << /GSHeader << /Type /ExtGState /ca ${(Color(ps.header.colorValue ?? 0x8A000000).alpha / 255).toStringAsFixed(3)} /CA ${(Color(ps.header.colorValue ?? 0x8A000000).alpha / 255).toStringAsFixed(3)} >> '
        '/GSFooter << /Type /ExtGState /ca ${(Color(ps.footer.colorValue ?? 0x8A000000).alpha / 255).toStringAsFixed(3)} /CA ${(Color(ps.footer.colorValue ?? 0x8A000000).alpha / 255).toStringAsFixed(3)} >> >> '
        '$resourceXObject >> /Contents $contentId 0 R >>',
      ));
      objects.add(Uint8List.fromList([
        ...ascii.encode('<< /Length ${stream.length} >>\nstream\n'),
        ...stream,
        ...ascii.encode('\nendstream'),
      ]));
    }

    final output = BytesBuilder(copy: false);
    final offsets = <int>[0];
    output.add(ascii.encode('%PDF-1.4\n'));
    var currentOffset = ascii.encode('%PDF-1.4\n').length;
    for (int i = 0; i < objects.length; i++) {
      offsets.add(currentOffset);
      final header = ascii.encode('${i + 1} 0 obj\n');
      final footer = ascii.encode('\nendobj\n');
      output.add(header);
      output.add(objects[i]);
      output.add(footer);
      currentOffset += header.length + objects[i].length + footer.length;
    }
    final xrefStart = currentOffset;
    final xref = StringBuffer()
      ..writeln('xref')
      ..writeln('0 ${objects.length + 1}')
      ..writeln('0000000000 65535 f ');
    for (int i = 1; i < offsets.length; i++) {
      xref.writeln('${offsets[i].toString().padLeft(10, '0')} 00000 n ');
    }
    xref
      ..writeln('trailer')
      ..writeln('<< /Size ${objects.length + 1} /Root 1 0 R >>')
      ..writeln('startxref')
      ..writeln(xrefStart)
      ..writeln('%%EOF');
    output.add(ascii.encode(xref.toString()));

    await file.writeAsBytes(output.takeBytes(), flush: true);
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

  /// Draws one paragraph with the editor's own text engine (real Urdu shaping,
  /// bundled fonts, underline, highlight, ...) and returns it as a PDF image
  /// XObject (RGB, Flate) together with its height in points.
  static Future<_RasterParagraph?> _rasterizeParagraph({
    required ParagraphBlock block,
    required String prefix,
    required TextStyle base,
    required double widthPt,
    required bool rtl,
    double scale = 3.0,
  }) async {
    try {
      final attrs = block.attributes;
      final k = scale;
      final baseSize = base.fontSize ?? 12.5;
      final baseBold = (base.fontWeight?.index ?? 3) >= 5;
      final baseItalic = base.fontStyle == FontStyle.italic;
      final baseColor = base.color ?? const Color(0xFF1A1D21);

      TextStyle styleFor(TextStyleAttributes st, {double sizeFactor = 1.0}) {
        final size = (st.fontSize ?? baseSize) *
            ((st.superscript || st.subscript) ? 0.72 : 1.0) *
            sizeFactor;
        final color =
            st.colorValue != null ? Color(st.colorValue!) : baseColor;
        final deco = <TextDecoration>[];
        if (st.underline || st.linkUrl != null) deco.add(TextDecoration.underline);
        if (st.strikethrough) deco.add(TextDecoration.lineThrough);
        return TextStyle(
          fontSize: size * k,
          fontFamily: st.fontFamily ?? base.fontFamily,
          fontWeight: (st.bold || baseBold) ? FontWeight.w700 : FontWeight.w400,
          fontStyle: (st.italic || baseItalic) ? FontStyle.italic : FontStyle.normal,
          color: color,
          backgroundColor: st.highlightColorValue != null
              ? Color(st.highlightColorValue!)
              : null,
          letterSpacing: st.letterSpacing != null ? st.letterSpacing! * k : null,
          decoration:
              deco.isEmpty ? TextDecoration.none : TextDecoration.combine(deco),
          decorationColor: color,
          decorationStyle: st.underlineStyle == 1
              ? TextDecorationStyle.double
              : st.underlineStyle == 2
                  ? TextDecorationStyle.wavy
                  : TextDecorationStyle.solid,
          shadows: st.shadow
              ? [
                  Shadow(
                    color: const Color(0x73000000),
                    offset: Offset(1.2 * k, 1.2 * k),
                    blurRadius: 1.6 * k,
                  ),
                ]
              : null,
          height: attrs.lineSpacing,
        );
      }

      final spans = <InlineSpan>[];
      if (prefix.isNotEmpty) {
        spans.add(TextSpan(
            text: prefix, style: styleFor(const TextStyleAttributes())));
      }
      for (final run in block.runs) {
        if (run.text.isEmpty) continue;
        final st = run.style;
        if (st.smallCaps && !st.allCaps) {
          int i = 0;
          final t = run.text;
          while (i < t.length) {
            final lower = t[i] != t[i].toUpperCase();
            int j = i + 1;
            while (j < t.length && (t[j] != t[j].toUpperCase()) == lower) {
              j++;
            }
            spans.add(TextSpan(
              text: _upperKeepLen(t.substring(i, j)),
              style: styleFor(st, sizeFactor: lower ? 0.8 : 1.0),
            ));
            i = j;
          }
        } else if (st.superscript || st.subscript) {
          final map = st.superscript ? _kSuperChars : _kSubChars;
          final t = st.allCaps ? _upperKeepLen(run.text) : run.text;
          int i = 0;
          while (i < t.length) {
            final mapped = map.containsKey(t[i]);
            int j = i + 1;
            while (j < t.length && map.containsKey(t[j]) == mapped) {
              j++;
            }
            final part = t.substring(i, j);
            if (mapped) {
              final b = StringBuffer();
              for (int q = 0; q < part.length; q++) {
                b.write(map[part[q]]);
              }
              spans.add(TextSpan(
                  text: b.toString(),
                  style: styleFor(st, sizeFactor: 1 / 0.72)));
            } else {
              spans.add(TextSpan(text: part, style: styleFor(st)));
            }
            i = j;
          }
        } else {
          spans.add(TextSpan(
            text: st.allCaps ? _upperKeepLen(run.text) : run.text,
            style: styleFor(st),
          ));
        }
      }

      final painter = TextPainter(
        text: TextSpan(
            style: styleFor(const TextStyleAttributes()), children: spans),
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        textAlign: switch (attrs.alignment) {
          TextAlignOption.center => TextAlign.center,
          TextAlignOption.right => TextAlign.right,
          TextAlignOption.justify => TextAlign.justify,
          TextAlignOption.left => rtl ? TextAlign.right : TextAlign.left,
        },
        textScaler: TextScaler.noScaling,
      )..layout(minWidth: widthPt * k, maxWidth: widthPt * k);

      final int w = (widthPt * k).ceil();
      final int h = math.max(1, painter.height.ceil());
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Paint()..color = const Color(0xFFFFFFFF),
      );
      painter.paint(canvas, Offset.zero);
      final heightPt = painter.height / k;
      painter.dispose();
      final picture = recorder.endRecording();
      final image = await picture.toImage(w, h);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      picture.dispose();
      if (data == null) return null;
      final rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);

      final rows = BytesBuilder(copy: false);
      for (int row = 0; row < h; row++) {
        rows.addByte(0);
        final rgb = Uint8List(w * 3);
        final rowStart = row * w * 4;
        for (int col = 0; col < w; col++) {
          final src = rowStart + col * 4;
          final dst = col * 3;
          rgb[dst] = rgba[src];
          rgb[dst + 1] = rgba[src + 1];
          rgb[dst + 2] = rgba[src + 2];
        }
        rows.add(rgb);
      }
      final compressed =
          Uint8List.fromList(ZLibEncoder().convert(rows.takeBytes()));
      final out = BytesBuilder(copy: false)
        ..add(ascii.encode(
          '<< /Type /XObject /Subtype /Image /Width $w /Height $h '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode '
          '/DecodeParms << /Predictor 15 /Colors 3 /BitsPerComponent 8 /Columns $w >> '
          '/Length ${compressed.length} >>\nstream\n',
        ))
        ..add(compressed)
        ..add(ascii.encode('\nendstream'));
      return _RasterParagraph(out.takeBytes(), heightPt);
    } catch (_) {
      return null;
    }
  }

  /// Escapes [s] for a PDF literal string in WinAnsiEncoding. Typographic
  /// characters (quotes, bullets, dashes) become octal escapes AFTER the
  /// backslash/parenthesis escaping, so "\223" is not turned into "\\223".
  static String _pdfEscape(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      final byte = _pdfWinAnsiByte(r);
      if (byte == 0x5C) {
        b.write(r'\\');
      } else if (byte == 0x28) {
        b.write(r'\(');
      } else if (byte == 0x29) {
        b.write(r'\)');
      } else if (byte >= 32 && byte <= 126) {
        b.writeCharCode(byte);
      } else {
        b.write('\\${byte.toRadixString(8).padLeft(3, '0')}');
      }
    }
    return b.toString();
  }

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

Uint8List _buildZip(List<_ZipEntry> entries) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  final rawDeflate = ZLibCodec(raw: true);

  for (final entry in entries) {
    final nameBytes = utf8.encode(entry.name);
    final crc = _crc32(entry.bytes);
    final compressed = rawDeflate.encode(entry.bytes);
    final localOffset = out.length;

    out.add(_u32(0x04034B50));
    out.add(_u16(20));
    out.add(_u16(0));
    out.add(_u16(8));
    out.add(_u16(0));
    out.add(_u16(0));
    out.add(_u32(crc));
    out.add(_u32(compressed.length));
    out.add(_u32(entry.bytes.length));
    out.add(_u16(nameBytes.length));
    out.add(_u16(0));
    out.add(nameBytes);
    out.add(compressed);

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
// SECTION 6: PRIMARY WIDGET - WordEditor (Darsnexa Modern UI/UX)
// =============================================================================

class _ImageBounds {
  const _ImageBounds({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
  });
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
}

/// Drag callbacks for [ImmediateMultiDragGestureRecognizer].
class _ImmediateDrag extends Drag {
  _ImmediateDrag(this._onUpdate, this._onDone);

  final void Function(DragUpdateDetails details) _onUpdate;
  final VoidCallback _onDone;

  @override
  void update(DragUpdateDetails details) => _onUpdate(details);

  @override
  void end(DragEndDetails details) => _onDone();

  @override
  void cancel() => _onDone();
}

/// A position in the document: paragraph id + character offset.
class _DocPos {
  final String blockId;
  final int offset;
  const _DocPos(this.blockId, this.offset);
  @override
  bool operator ==(Object other) =>
      other is _DocPos && other.blockId == blockId && other.offset == offset;
  @override
  int get hashCode => Object.hash(blockId, offset);
}

class _XSlice {
  final ParagraphBlock block;
  final int start;
  final int end;
  const _XSlice(this.block, this.start, this.end);
}

/// The platform handles of a single TextField cannot leave their paragraph,
/// so the editor draws its own handles (see _buildSelectionOverlay). This
/// hides the native range handles but keeps the native caret handle.
class _OwnHandleSelectionControls extends MaterialTextSelectionControls {
  _OwnHandleSelectionControls(this.hideAll);
  final bool Function() hideAll;

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    // Plain caret: show only the blinking line, never the teardrop handle.
    // Range handles are drawn by the editor itself (_buildSelectionOverlay).
    return const SizedBox.shrink();
  }
}

class WordEditor extends StatefulWidget {
  /// Optional pre-loaded WordDocument model.
  final WordDocument? initialDocument;

  /// Optional path to an existing .docx, .wdoc.json, or .txt file to open.
  final String? initialFilePath;

  /// Alias for [initialFilePath] for convenience in Darsnexa.
  final String? filePath;

  /// Optional [File] object to open directly from Darsnexa Library.
  final File? file;

  /// Optional document title override.
  final String? title;

  /// Optional raw bytes of an existing .docx, .wdoc.json, or .txt file.
  final Uint8List? initialFileBytes;

  /// Optional filename when opening from [initialFileBytes].
  final String? initialFileName;

  /// Optional callback invoked when the document is saved.
  final ValueChanged<WordDocument>? onDocumentSaved;

  /// When true, the host owns persistence; no internal .wdoc.json is written.
  final bool externalPersistence;

  /// Allow applying text highlights while in read-only mode (Notebook only).
  final bool allowReadModeHighlight;

  /// Initial UI dark mode state (defaults to system/theme brightness).
  final bool? initialDarkMode;

  /// Whether to open in Read/Preview mode first (like mobile Word/WPS).
  final bool startInReadMode;

  const WordEditor({
    super.key,
    this.initialDocument,
    this.initialFilePath,
    this.filePath,
    this.file,
    this.title,
    this.initialFileBytes,
    this.initialFileName,
    this.onDocumentSaved,
    this.externalPersistence = false,
    this.allowReadModeHighlight = false,
    this.initialDarkMode,
    this.startInReadMode = false,
  });

  @override
  State<WordEditor> createState() => _WordEditorState();
}

class _WordEditorState extends State<WordEditor> {
  late WordDocument _doc;
  final _UndoRedoManager _undoRedo = _UndoRedoManager();

  final Map<String, RichBlockEditingController> _blockControllers = {};
  final Map<String, FocusNode> _blockFocusNodes = {};
  final Map<String, GlobalKey> _blockKeys = {};
  final Map<int, GlobalKey> _pageKeys = {};

  final Map<String, TextEditingController> _tableCellControllers = {};
  final ScrollController _verticalScrollController = ScrollController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _findController = TextEditingController();
  final TextEditingController _replaceController = TextEditingController();

  String? _activeBlockId;
  String? _selectedImageBlockId;
  String? _selectedTableBlockId;
  int? _selectedTableRow;
  int? _selectedTableCol;
  bool _allBlocksSelected = false;
  DateTime? _selectAllAt;
  final Set<String> _selectedBlockIds = <String>{};

  TextStyleAttributes _activeTypingStyle = const TextStyleAttributes();
  ToolbarCategory _toolbarCategory = ToolbarCategory.text;
  bool _isDirty = false;
  bool _isSaving = false;
  bool _isLoadingFile = false;
  String? _loadError;
  bool _isEditingTitle = false;
  bool _isReadOnlyMode = false;
  bool _darkUi = true;
  // Text tab: compact single row by default, colours / highlight / more on demand.
  bool _textPanelExpanded = false;
  bool _darkPaper = false; // Crisp white A4 paper by default like mobile Word
  double _zoomScale = 1.0;
  double _readModeZoom = 1.0;
  final TransformationController _readModeTransformController = TransformationController();
  double _baseZoomScale = 1.0;
  static const double _minZoom = 0.5;
  static const double _maxZoom = 2.5;
  // Thin gap between pages (the page itself always spans the full width).
  static const double _pageGap = 8.0;
  final ScrollController _horizontalScrollController = ScrollController();
  // Reading/editing view. false = Word-style "mobile view": one continuous
  // page reflowed to the screen (pinch zoom reflows the text). true = "Print
  // Layout": real A4/Letter pages. Save / Print / PDF are always A4 either way.
  bool _printLayout = false;
  // On-screen size of document text at zoom 1.0 relative to its real size
  // (matches the Word app on a phone: about 65-70 characters per line).
  static const double _baseTextScale = 0.84;
  bool _imageDragActive = false;
  // Images are painted on a layer ABOVE the page text and follow a placeholder
  // that reserves their space in the text flow. That way an image can be
  // dragged anywhere and is still hit-testable (and selectable) where it is.
  final Map<String, LayerLink> _imageLinks = <String, LayerLink>{};
  final List<Widget> _imageOverlays = <Widget>[];
  final Map<String, double> _paraHeightCache = <String, double>{};
  int _pinchPointers = 0;
  double _pinchRefScale = 1.0;
  final Map<int, Offset> _activePointers = <int, Offset>{};
  double _pinchStartDistance = 0.0;
  double _pinchStartZoom = 1.0;
  double _imageGestureStartWidth = 0;
  double _imageGestureStartOffsetX = 0;
  double _imageGestureStartOffsetY = 0;
  Offset _imageGestureStartFocal = Offset.zero;
  // Set by _buildPagesColumn: how the page is currently laid out / scaled.
  double _pageScale = 1.0; // on-screen px per layout unit
  double _pageVirtualW = 595.0;
  double _pageVirtualH = 842.0;
  // Width of the text area in layout units (page width minus side margins).
  double _pageContentW = 523.0;
  double _tableRowMinH = 36.0;
  // Physical pixels per document point. Everything (fonts, margins, images,
  // tables) is laid out at its real on-screen size and multiplied by this, so
  // there is NO scaling transform above the text fields. A transform made the
  // text-field touch handling map taps to the wrong line (a long-press on the
  // last line selected a word three lines higher).
  double _layoutScale = 1.0;
  double _s(double v) => v * _layoutScale;
  final Map<String, FocusNode> _tableCellFocusNodes = <String, FocusNode>{};
  int _computedPageCount = 1;

  bool _showFindBar = false;
  bool _showReplaceRow = false;
  bool _caseSensitiveFind = false;
  List<FindMatch> _findMatches = [];
  int _activeMatchIndex = -1;

  Timer? _autosaveTimer;
  Timer? _statsTimer;
  DocumentStats _stats = const DocumentStats(
    wordCount: 0,
    charCountNoSpaces: 0,
    charCountWithSpaces: 0,
    paragraphCount: 1,
    pageCount: 1,
  );

  List<TextRun>? _internalCopiedRuns;

  // ---- document-level (cross-paragraph) selection ----
  bool _xActive = false; // selection spans / is held by the document model
  bool _xDragging = false;
  _DocPos? _xAnchor;
  _DocPos? _xExtent;
  _DocPos? _xFixed;
  bool _xDragMovesAnchor = false;
  Offset _xGrab = Offset.zero;
  Offset _xFinger = Offset.zero;
  Timer? _xAutoScroll;
  // Pointers currently touching the screen (used to detect a handle drag that
  // never reported its end, and to tell a real tap from a scroll).
  final Set<int> _xPointersDown = <int>{};
  // Height reserved for the floating contextual bar at the bottom of the page.
  static const double _kBottomBarClearance = 56.0;
  DateTime? _xGraceUntil;
  Offset? _selTapDownPos;
  DateTime? _selTapDownTime;
  bool _selTapMoved = false;
  bool _xSettingNative = false;
  TextSelection? _xNativeSel;
  Set<String> _xHighlightIds = <String>{};
  bool _selToolbarVisible = false;
  bool _lastNativeRange = false;
  bool _overlayRefreshQueued = false;
  final GlobalKey _viewportKey = GlobalKey();
  final ValueNotifier<int> _overlayTick = ValueNotifier<int>(0);
  late final TextSelectionControls _selControls =
      _OwnHandleSelectionControls(() => _xActive);
  final ImagePicker _imagePicker = ImagePicker();

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onXGlobalPointer);
    _verticalScrollController.addListener(_queueOverlayRefresh);
    _horizontalScrollController.addListener(_queueOverlayRefresh);
    _isReadOnlyMode = widget.startInReadMode;
    _doc = widget.initialDocument?.deepCopy() ?? WordDocument();
    if (_doc.pageSettings.header.text.trim().isEmpty) {
      _doc.pageSettings = _doc.pageSettings.copyWith(
        header: const HeaderFooterConfig(
          text: 'DarsNexa',
          italic: true,
          fontSize: 9,
          colorValue: 0xFF777777,
          alignment: TextAlignOption.center,
        ),
      );
    }
    _titleController.text = _doc.title;
    _stats = DocumentStats.compute(_doc);
    _syncControllersWithDoc();
    if (_doc.blocks.isNotEmpty && _doc.blocks.first is ParagraphBlock) {
      _activeBlockId = _doc.blocks.first.id;
    }

    if (_effectiveFilePath != null || widget.initialFileBytes != null) {
      _loadInitialExternalFile();
    }
  }

  String? get _effectiveFilePath =>
      widget.initialFilePath ?? widget.filePath ?? widget.file?.path;

  @override
  void didUpdateWidget(covariant WordEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldPath =
        oldWidget.initialFilePath ?? oldWidget.filePath ?? oldWidget.file?.path;
    if (_effectiveFilePath != oldPath ||
        widget.initialFileBytes != oldWidget.initialFileBytes) {
      if (_effectiveFilePath != null || widget.initialFileBytes != null) {
        _loadInitialExternalFile();
      }
    } else if (widget.initialDocument != oldWidget.initialDocument &&
        widget.initialDocument != null) {
      _undoRedo.clear();
      _doc = widget.initialDocument!.deepCopy();
      _titleController.text = _doc.title;
      _isDirty = false;
      _loadError = null;
      _syncControllersWithDoc();
      setState(() {
        _activeBlockId = _doc.blocks.whereType<ParagraphBlock>().firstOrNull?.id;
        _stats = DocumentStats.compute(_doc);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.initialDarkMode != null) {
      _darkUi = widget.initialDarkMode!;
    } else {
      _darkUi = Theme.of(context).brightness == Brightness.dark;
    }
  }

  Future<void> _loadInitialExternalFile() async {
    setState(() {
      _isLoadingFile = true;
      _loadError = null;
    });
    try {
      final WordDocument loaded;
      if (widget.initialFileBytes != null) {
        loaded = await _DocumentImporter.fromBytes(
          widget.initialFileBytes!,
          fileName: widget.initialFileName,
        );
      } else {
        loaded = await _loadFileFromPath(_effectiveFilePath!);
      }
      if (!mounted) return;
      _undoRedo.clear();
      _doc = loaded;
      if (widget.title != null && widget.title!.trim().isNotEmpty) {
        _doc.title = widget.title!.trim();
      }
      _titleController.text = _doc.title;
      _isDirty = false;
      _syncControllersWithDoc();
      setState(() {
        _isLoadingFile = false;
        _activeBlockId =
            _doc.blocks.whereType<ParagraphBlock>().firstOrNull?.id;
        _stats = DocumentStats.compute(_doc);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingFile = false;
        _loadError = 'Could not open file: $e';
      });
    }
  }

  Future<WordDocument> _loadFileFromPath(String rawPath) async {
    final trimmed = rawPath.trim();
    final File file = trimmed.startsWith('file://')
        ? File.fromUri(Uri.parse(trimmed))
        : File(trimmed);
    if (!await file.exists()) {
      throw FileSystemException('File not found', file.path);
    }
    return _DocumentImporter.fromFile(file);
  }

  Future<void> openExternalFile(String rawPath) async {
    setState(() {
      _isLoadingFile = true;
      _loadError = null;
    });
    try {
      final loaded = await _loadFileFromPath(rawPath);
      if (!mounted) return;
      _undoRedo.clear();
      _doc = loaded;
      _titleController.text = _doc.title;
      _isDirty = false;
      _syncControllersWithDoc();
      setState(() {
        _isLoadingFile = false;
        _activeBlockId =
            _doc.blocks.whereType<ParagraphBlock>().firstOrNull?.id;
        _stats = DocumentStats.compute(_doc);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingFile = false;
        _loadError = 'Could not open file: $e';
      });
    }
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _statsTimer?.cancel();
    if (_isDirty) {
      if (widget.onDocumentSaved != null) {
        widget.onDocumentSaved!(_doc.deepCopy());
      }
      if (!widget.externalPersistence) {
        _DocumentStorageService.saveDocument(_doc);
      }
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
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onXGlobalPointer);
    _xAutoScroll?.cancel();
    _overlayTick.dispose();
    _readModeTransformController.dispose();
    _verticalScrollController.dispose();
    _horizontalScrollController.dispose();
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
            isDarkCanvas: _darkPaper,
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
          existing.isDarkCanvas = _darkPaper;
          existing.matchesForBlock = blockMatches;
          existing.activeMatch = activeMatch;
          existing.syncFromBlock(block);
        }
      }
    }
    if (_xActive &&
        (_xAnchor == null ||
            _xExtent == null ||
            !validBlockIds.contains(_xAnchor!.blockId) ||
            !validBlockIds.contains(_xExtent!.blockId))) {
      _clearCrossSelection(collapseNative: false);
    }
  }

  void _onParagraphFocused(String blockId) {
    if (!mounted) return;
    // Focus returning to the same paragraph (e.g. after a menu or the
    // keyboard closes) must not wipe a document-wide selection.
    if (_xActive && blockId == _activeBlockId) return;
    // Select all in progress: a stray focus change keeps the selection.
    final sa = _selectAllAt;
    if (_xActive &&
        _allBlocksSelected &&
        sa != null &&
        DateTime.now().difference(sa).inMilliseconds < 1500) {
      return;
    }
    if (_xActive && !_xDragging) _clearCrossSelection(collapseNative: false);
    setState(() {
      _activeBlockId = blockId;
      _selectedImageBlockId = null;
      _selectedTableBlockId = null;
      _selectedTableRow = null;
      _selectedTableCol = null;
      _allBlocksSelected = false;
      _selectedBlockIds.clear();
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
    if (_xSettingNative) return;
    if (_xActive) {
      // The paragraph's native selection is only a placeholder while the
      // document selection is active; a different one means the user acted.
      if (!_xDragging && ctrl.selection != _xNativeSel) {
        final grace = _xGraceUntil;
        if (grace != null && DateTime.now().isBefore(grace)) {
          // Keyboard/IME echoed a different selection right after Select All:
          // put the placeholder back instead of dropping the selection.
          _nativePlaceholderSelection();
          return;
        }
        _clearCrossSelection(collapseNative: false);
      } else {
        return;
      }
    }
    // EditableText notifies its controller before the widget's onChanged
    // callback commits the new characters into ParagraphBlock. During that
    // short interval, reading styleAt() from the old block overwrites a
    // just-toggled typing style (superscript, subscript, caps, spacing, etc.)
    // with the previous run's style. Keep the pending typing style until the
    // text and document model are synchronized again.
    if (ctrl.selection.isCollapsed &&
        ctrl.text.replaceAll(RichBlockEditingController.listSentinel, '') !=
            block.plainText) {
      return;
    }

    final bool isRange = !ctrl.selection.isCollapsed;
    if (isRange != _lastNativeRange) {
      _lastNativeRange = isRange;
      if (isRange) _liftSelectionAboveBottom();
      if (!isRange) _selToolbarVisible = false;
      if (mounted) setState(() {});
      return;
    }
    if (ctrl.selection.isCollapsed) {
      final offset = ctrl.selection.baseOffset.clamp(0, block.plainText.length);
      // At a collapsed caret, use the character immediately before the caret
      // when available. styleAt(offset) reads the next run at a formatting
      // boundary (or the default style at end-of-text), which was resetting
      // superscript/subscript, caps and other typing formats before input.
      final styleOffset = offset > 0 ? offset - 1 : offset;
      final style = block.styleAt(styleOffset);
      if (style != _activeTypingStyle) {
        _activeTypingStyle = style;
        ctrl.activeTypingStyle = style;
        if (mounted) setState(() {});
      }
    } else {
      // Keep the Text ribbon in sync with the selected text, not the
      // previously active caret style. This is important when selecting a
      // differently formatted run and then choosing a formatting action.
      final selectedStyle = block.styleAt(
        ctrl.selection.start.clamp(0, block.plainText.length),
      );
      if (selectedStyle != _activeTypingStyle) {
        _activeTypingStyle = selectedStyle;
        ctrl.activeTypingStyle = selectedStyle;
      }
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
            _stats = DocumentStats.compute(_doc, computedPages: _computedPageCount);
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

  /// Converts a pasted plain-text line into a properly styled ParagraphBlock
  /// (detecting `- ` / `• ` bullets and numbered/short section headings).
  ParagraphBlock _buildSmartPastedBlock(
    String rawLine,
    ParagraphAttributes fallbackAttrs, {
    bool isFirstLine = false,
  }) {
    final trimmed = rawLine.trim();
    // Bullet line: "- item", "* item", "• item"
    final bulletMatch = RegExp(r'^[-*•]\s+(.+)$').firstMatch(trimmed);
    if (bulletMatch != null) {
      return ParagraphBlock(
        id: _generateId(),
        runs: [TextRun(text: bulletMatch.group(1)!, style: _activeTypingStyle)],
        attributes: fallbackAttrs.copyWith(
          styleType: ParagraphStyleType.normal,
          listType: ListType.bullet,
          isChecked: false,
        ),
      );
    }

    final bool endsLikeSentence = trimmed.endsWith('.') ||
        trimmed.endsWith(',') ||
        trimmed.endsWith(';') ||
        trimmed.endsWith(':');

    // Heading level from the numbering used in the pasted text:
    //   "1. Introduction"          -> Heading 1
    //   "A. Weak Institutions"     -> Heading 2
    //   "1.1 Background"           -> Heading 2
    //   "1.1.1 Details"            -> Heading 3
    ParagraphStyleType? level;
    if (!endsLikeSentence && trimmed.length <= 90) {
      if (RegExp(r'^\d+\.\d+\.\d+\.?\s+\S').hasMatch(trimmed)) {
        level = ParagraphStyleType.heading3;
      } else if (RegExp(r'^\d+\.\d+\.?\s+\S').hasMatch(trimmed)) {
        level = ParagraphStyleType.heading2;
      } else if (RegExp(r'^\d+[.)]\s+[A-Z]').hasMatch(trimmed)) {
        level = ParagraphStyleType.heading1;
      } else if (RegExp(r'^[A-Z][.)]\s+[A-Z]').hasMatch(trimmed)) {
        level = ParagraphStyleType.heading2;
      }
    }

    // Short un-numbered line such as "Conclusion", "References".
    final bool isShortTitleLine = trimmed.length >= 3 &&
        trimmed.length <= 55 &&
        !endsLikeSentence &&
        !trimmed.endsWith('?') &&
        RegExp(r'^[A-Z]').hasMatch(trimmed) &&
        trimmed.split(RegExp(r'\s+')).length <= 8;
    // First line of a paste into the top of the document: the page Title.
    final bool isTitleLine = isFirstLine &&
        level == null &&
        trimmed.length >= 3 &&
        trimmed.length <= 100 &&
        !endsLikeSentence &&
        RegExp(r'^[A-Z]').hasMatch(trimmed);

    if (level == null && isTitleLine) {
      return ParagraphBlock(
        id: _generateId(),
        runs: [TextRun(text: trimmed, style: _activeTypingStyle)],
        attributes: fallbackAttrs.copyWith(
          styleType: ParagraphStyleType.title,
          listType: ListType.none,
          spaceBefore: 0.0,
          spaceAfter: 12.0,
          isChecked: false,
        ),
      );
    }

    if (level != null || isShortTitleLine) {
      final t = level ?? ParagraphStyleType.heading1;
      final double before = switch (t) {
        ParagraphStyleType.heading1 => 12.0,
        ParagraphStyleType.heading2 => 10.0,
        _ => 8.0,
      };
      final double after = t == ParagraphStyleType.heading1 ? 6.0 : 4.0;
      return ParagraphBlock(
        id: _generateId(),
        runs: [
          TextRun(
            text: trimmed,
            style: _activeTypingStyle.copyWith(bold: true),
          ),
        ],
        attributes: fallbackAttrs.copyWith(
          styleType: t,
          listType: ListType.none,
          spaceBefore: before,
          spaceAfter: after,
          isChecked: false,
        ),
      );
    }

    // A whole line wrapped in quotation marks -> Quote style.
    if (RegExp('^["\u201C].{10,}["\u201D]\$').hasMatch(trimmed)) {
      return ParagraphBlock(
        id: _generateId(),
        runs: [TextRun(text: trimmed, style: _activeTypingStyle)],
        attributes: fallbackAttrs.copyWith(
          styleType: ParagraphStyleType.quote,
          listType: ListType.none,
          alignment: TextAlignOption.center,
          spaceBefore: 8.0,
          spaceAfter: 10.0,
          isChecked: false,
        ),
      );
    }

    return ParagraphBlock(
      id: _generateId(),
      runs: [TextRun(text: rawLine, style: _activeTypingStyle)],
      attributes: fallbackAttrs.copyWith(
        styleType: ParagraphStyleType.normal,
        listType: ListType.none,
        isChecked: false,
      ),
    );
  }

  /// The first pasted line lands in the current (empty) paragraph; give it the
  /// same smart styling (Title / heading / bullet) as the lines after it.
  void _styleFirstPastedLine(ParagraphBlock block, String line) {
    final smart = _buildSmartPastedBlock(
      line,
      block.attributes,
      isFirstLine: _indexOfBlock(block.id) == 0,
    );
    final a = smart.attributes;
    if (a.styleType == ParagraphStyleType.normal &&
        a.listType == ListType.none) {
      return; // plain text: leave the paragraph as it is
    }
    block.attributes = a;
    block.runs = smart.runs;
    block.normalizeRuns();
  }

  void _handleParagraphChanged(ParagraphBlock block, String newValue) {
    final ctrl = _blockControllers[block.id];
    if (ctrl == null) return;

    if (_xActive) {
      _handleTypingOverCross(block, ctrl, newValue);
      return;
    }

    // Android soft-keyboard Backspace on an empty list item deletes the
    // zero-width sentinel, giving newValue == ''.
    if (!_allBlocksSelected &&
        block.isEmpty &&
        block.attributes.listType != ListType.none &&
        newValue.isEmpty) {
      _handleBackspaceAtStart(block);
      return;
    }

    newValue = newValue.replaceAll(RichBlockEditingController.listSentinel, '');

    // Whole document is selected (Select All): typing or Delete replaces it all.
    if (_allBlocksSelected) {
      _recordUndoSnapshot();
      _allBlocksSelected = false;
      _selectedBlockIds.clear();
      block.runs = [
        TextRun(text: newValue.replaceAll('\n', ''), style: _activeTypingStyle),
      ];
      block.normalizeRuns();
      _doc.blocks = [block];
      _syncControllersWithDoc();
      ctrl.selection = TextSelection.collapsed(offset: block.plainText.length);
      _markDirty();
      setState(() {});
      return;
    }

    if (newValue.contains('\n')) {
      final normalized =
          newValue.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
      final lines = normalized.split('\n');
      if (lines.length == 2) {
        final nlIndex = normalized.indexOf('\n');
        final beforeNl = normalized.substring(0, nlIndex);
        final afterNl = normalized.substring(nlIndex + 1);
        _recordUndoSnapshot();
        ctrl.commitTextChangeToBlock(beforeNl + afterNl);
        _splitParagraphAt(block, beforeNl.length);
        return;
      }
      // Multi-line paste (e.g. from Gboard clipboard): create a ParagraphBlock
      // for every pasted line and auto-detect headings/bullets.
      _recordUndoSnapshot();
      final bool wasEmptyBlock = block.isEmpty;
      ctrl.commitTextChangeToBlock(lines.first);
      if (wasEmptyBlock) _styleFirstPastedLine(block, lines.first);
      final idx = _indexOfBlock(block.id);
      ParagraphBlock? lastInserted;
      if (idx >= 0) {
        for (int i = 1; i < lines.length; i++) {
          final nb = _buildSmartPastedBlock(lines[i], block.attributes);
          _doc.blocks.insert(idx + i, nb);
          lastInserted = nb;
        }
      }
      _syncControllersWithDoc();
      _markDirty();
      setState(() {
        if (lastInserted != null) _activeBlockId = lastInserted.id;
        _stats = DocumentStats.compute(_doc, computedPages: _computedPageCount);
      });
      if (lastInserted != null) {
        final targetId = lastInserted.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _blockFocusNodes[targetId]?.requestFocus();
          final lc = _blockControllers[targetId];
          if (lc != null) {
            lc.selection = TextSelection.collapsed(offset: lc.text.length);
          }
          _ensureBlockVisible(targetId);
        });
      }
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

    if (block.attributes.listType != ListType.none && block.isEmpty) {
      block.attributes = block.attributes.copyWith(
        listType: ListType.none,
        listLevel: 0,
        isChecked: false,
        bulletSymbol: null,
        numberingFormat: null,
      );
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      return;
    }

    final rightRuns = block.splitAt(offset);
    final nextAttrs = switch (block.attributes.styleType) {
      ParagraphStyleType.title ||
      ParagraphStyleType.subtitle =>
        block.attributes.copyWith(
          styleType: ParagraphStyleType.normal,
          listType: ListType.none,
          listLevel: 0,
          isChecked: false,
          bulletSymbol: null,
          numberingFormat: null,
        ),
      ParagraphStyleType.heading1 ||
      ParagraphStyleType.heading2 ||
      ParagraphStyleType.heading3 ||
      ParagraphStyleType.heading4 ||
      ParagraphStyleType.quote =>
        block.attributes.copyWith(
          styleType: ParagraphStyleType.normal,
          intenseQuote: false,
          alignment: TextAlignOption.left,
          spaceBefore: 0.0,
          spaceAfter: 6.0,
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

    // Backspace at the start of an empty Quote paragraph should exit the
    // quote style first, rather than merging it back into the previous quote
    // and making the quote formatting appear to come back.
    if (block.isEmpty &&
        block.attributes.styleType == ParagraphStyleType.quote) {
      block.attributes = block.attributes.copyWith(
        styleType: ParagraphStyleType.normal,
        intenseQuote: false,
        alignment: TextAlignOption.left,
        spaceBefore: 0.0,
        spaceAfter: 6.0,
      );
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      return;
    }

    if (block.attributes.listType != ListType.none) {
      block.attributes = block.attributes.copyWith(
        listType: ListType.none,
        listLevel: 0,
        isChecked: false,
        bulletSymbol: null,
        numberingFormat: null,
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
    if (_xActive) return true;
    if (_allBlocksSelected || _selectedBlockIds.isNotEmpty) return true;
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    return ctrl != null && ctrl.selection.isValid && !ctrl.selection.isCollapsed;
  }

  void _selectAllBelow() {
    _clearCrossSelection();
    final startId = _selectedBlockIds.isNotEmpty
        ? _selectedBlockIds.first
        : _activeBlockId;
    if (startId == null) return;
    final idx = _indexOfBlock(startId);
    if (idx < 0) return;
    setState(() {
      _selectedBlockIds.clear();
      for (int i = idx; i < _doc.blocks.length; i++) {
        if (_doc.blocks[i] is ParagraphBlock) {
          _selectedBlockIds.add(_doc.blocks[i].id);
        }
      }
    });
  }

  void _extendSelectionToNextParagraph() {
    _clearCrossSelection();
    final baseId = _selectedBlockIds.isNotEmpty
        ? _selectedBlockIds.last
        : _activeBlockId;
    if (baseId == null) return;
    final idx = _indexOfBlock(baseId);
    if (idx < 0) return;
    setState(() {
      if (_selectedBlockIds.isEmpty && _activeBlockId != null) {
        _selectedBlockIds.add(_activeBlockId!);
      }
      for (int i = idx + 1; i < _doc.blocks.length; i++) {
        if (_doc.blocks[i] is ParagraphBlock) {
          _selectedBlockIds.add(_doc.blocks[i].id);
          break;
        }
      }
    });
  }

  void _selectAllDocument() {
    final paras = _doc.blocks.whereType<ParagraphBlock>().toList();
    if (paras.isEmpty || _isReadOnlyMode) return;
    _xDragging = false;
    _xAutoScroll?.cancel();
    _xAutoScroll = null;
    _xFixed = null;
    _selectedBlockIds.clear();
    _selectedImageBlockId = null;
    _selectedTableBlockId = null;

    final first = paras.first;
    final last = paras.last;
    // Stay in the paragraph the user is in. Moving focus to the first
    // paragraph made Android hand focus straight back and the selection
    // collapsed to that single paragraph.
    final String act = _findParagraph(_activeBlockId) != null
        ? _activeBlockId!
        : first.id;
    _activeBlockId = act;
    _allBlocksSelected = true;
    _selectAllAt = DateTime.now();
    _editableStateOf(act)?.hideToolbar();

    _xGraceUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    _setSelection(
      _DocPos(first.id, 0),
      _DocPos(last.id, last.plainText.length),
    );
    setState(() {
      _allBlocksSelected = true;
      _selToolbarVisible = true;
      _lastNativeRange = true;
    });
    _queueOverlayRefresh();

    // Keep the keyboard available for Backspace / typing over the selection.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isReadOnlyMode) return;
      final f = _blockFocusNodes[act];
      if (f != null && !f.hasFocus) f.requestFocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    });
  }

  /// A tap (not a scroll) anywhere on the page releases the selection.
  void _clearSelectionOnTap() {
    if (_xDragging) return;
    final sa = _selectAllAt;
    if (sa != null && DateTime.now().difference(sa).inMilliseconds < 900) {
      return;
    }
    final had = _xActive || _allBlocksSelected || _selectedBlockIds.isNotEmpty;
    if (!had) return;
    _clearCrossSelection(collapseNative: true);
    _xAnchor = null;
    _xExtent = null;
    _allBlocksSelected = false;
    _selectedBlockIds.clear();
    _selToolbarVisible = false;
    _lastNativeRange = false;
    if (mounted) setState(() {});
    _queueOverlayRefresh();
  }

  void _onXGlobalPointer(PointerEvent e) {
    if (e is PointerDownEvent) {
      _xPointersDown.add(e.pointer);
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _xPointersDown.remove(e.pointer);
      if (_xPointersDown.isEmpty && _xDragging) {
        // Safety net: a handle drag whose end callback never arrived (for
        // example the handle widget was rebuilt mid-gesture). Without this
        // the auto-scroll timer kept running and re-selected the text.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _xDragging && _xPointersDown.isEmpty) {
            _xHandleDragEnd();
          }
        });
      }
    }
  }

  /// Clears visual/native selection after a normal Copy action.
  /// Cut opts out because it still needs the original range to delete.
  void _clearSelectionAfterCopy() {
    final activeId = _activeBlockId;
    final ctrl = activeId != null ? _blockControllers[activeId] : null;

    // A completed Copy must terminate the entire document-handle gesture.
    // In particular, _clearCrossSelection intentionally preserves anchors
    // during a live drag, so stop the drag before clearing its endpoints.
    _xDragging = false;
    _xAutoScroll?.cancel();
    _xAutoScroll = null;
    _xFixed = null;
    _xDragMovesAnchor = false;
    _xGrab = Offset.zero;
    _xFinger = Offset.zero;

    _clearCrossSelection(collapseNative: false);
    _xAnchor = null;
    _xExtent = null;
    _xNativeSel = null;

    // Clear any custom cross-paragraph paint and collapse the native range so
    // Android cannot leave either endpoint lollipop attached to the old range.
    for (final id in _blockControllers.keys) {
      _blockControllers[id]?.setCrossRange(null);
    }
    _xHighlightIds.clear();
    if (ctrl != null && ctrl.selection.isValid && !ctrl.selection.isCollapsed) {
      final offset = ctrl.selection.extentOffset.clamp(0, ctrl.text.length);
      _xSettingNative = true;
      ctrl.selection = TextSelection.collapsed(offset: offset);
      _xSettingNative = false;
    }
    if (activeId != null) _editableStateOf(activeId)?.hideToolbar();

    _allBlocksSelected = false;
    _selectedBlockIds.clear();
    _selToolbarVisible = false;
    _lastNativeRange = false;

    if (mounted) setState(() {});
    _queueOverlayRefresh();
  }

  /// The native toolbar's "Select all" only selected the current paragraph.
  /// It now selects the whole document, like Word.
  Widget _paragraphContextMenu(
    BuildContext context,
    EditableTextState editableTextState,
  ) {
    final items = List<ContextMenuButtonItem>.of(
      editableTextState.contextMenuButtonItems,
    );
    for (int i = 0; i < items.length; i++) {
      if (items[i].type == ContextMenuButtonType.selectAll) {
        items[i] = ContextMenuButtonItem(
          type: ContextMenuButtonType.selectAll,
          onPressed: () {
            editableTextState.hideToolbar();
            _selectAllDocument();
          },
        );
      } else if (items[i].type == ContextMenuButtonType.paste) {
        items[i] = ContextMenuButtonItem(
          type: ContextMenuButtonType.paste,
          onPressed: () {
            editableTextState.hideToolbar();
            _pasteAtCursor();
          },
        );
      }
    }
    // Flutter hides "Select all" once a whole paragraph is selected; the
    // document-wide Select all must still be reachable from there.
    if (!items.any((i) => i.type == ContextMenuButtonType.selectAll)) {
      items.add(ContextMenuButtonItem(
        type: ContextMenuButtonType.selectAll,
        onPressed: () {
          editableTextState.hideToolbar();
          _selectAllDocument();
        },
      ));
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: editableTextState.contextMenuAnchors,
      buttonItems: items,
    );
  }

  Future<void> _copySelection({bool clearSelection = true}) async {
    if (_xActive) {
      final text = _allBlocksSelected
          ? _WordExportService.toPlainText(_doc)
          : _crossSlices()
              .map((x) => x.block.plainText.substring(x.start, x.end))
              .join('\n');
      if (text.isEmpty) return;
      _internalCopiedRuns = null;
      await Clipboard.setData(ClipboardData(text: text));
      if (clearSelection && mounted) _clearSelectionAfterCopy();
      _showToast('Copied');
      return;
    }
    if (_selectedBlockIds.isNotEmpty) {
      final count = _selectedBlockIds.length;
      final text = _doc.blocks
          .whereType<ParagraphBlock>()
          .where((b) => _selectedBlockIds.contains(b.id))
          .map((b) => b.plainText)
          .join('\n');
      await Clipboard.setData(ClipboardData(text: text));
      if (clearSelection && mounted) _clearSelectionAfterCopy();
      _showToast('Copied $count paragraphs');
      return;
    }
    if (_allBlocksSelected) {
      await Clipboard.setData(
        ClipboardData(text: _WordExportService.toPlainText(_doc)),
      );
      if (clearSelection && mounted) _clearSelectionAfterCopy();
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
    if (clearSelection && mounted) _clearSelectionAfterCopy();
    _showToast('Copied');
  }

  Future<void> _cutSelection() async {
    if (_xActive) {
      await _copySelection(clearSelection: false);
      _recordUndoSnapshot();
      _deleteCrossRangeCore();
      _markDirty();
      if (mounted) setState(() {});
      return;
    }
    await _copySelection(clearSelection: false);
    _recordUndoSnapshot();
    if (_selectedBlockIds.isNotEmpty) {
      _doc.blocks.removeWhere((b) => _selectedBlockIds.contains(b.id));
      _selectedBlockIds.clear();
      if (_doc.blocks.isEmpty) {
        _doc.blocks.add(ParagraphBlock(id: _generateId()));
      }
      _syncControllersWithDoc();
      _activeBlockId = _doc.blocks.whereType<ParagraphBlock>().firstOrNull?.id;
      _markDirty();
      setState(() {});
      return;
    }
    if (_allBlocksSelected) {
      _doc.blocks = [ParagraphBlock(id: _generateId())];
      _allBlocksSelected = false;
      _selectedBlockIds.clear();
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

    final bool hadCross = _xActive;
    if (hadCross) {
      _recordUndoSnapshot();
      _deleteCrossRangeCore();
    }
    final block = _findParagraph(_activeBlockId);
    final ctrl = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
    if (block == null || ctrl == null) return;

    if (!hadCross) _recordUndoSnapshot();
    final start = ctrl.selection.isValid ? ctrl.selection.start : block.plainText.length;
    final end = ctrl.selection.isValid ? ctrl.selection.end : start;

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
      final lines = clipText
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n')
          .split('\n');
      final bool wasEmptyBlock = block.plainText.isEmpty;
      block.replaceRange(start, end, lines.first, style: _activeTypingStyle);
      if (wasEmptyBlock && lines.length > 1) {
        _styleFirstPastedLine(block, lines.first);
      }
      int idx = _indexOfBlock(block.id);
      for (int i = 1; i < lines.length; i++) {
        _doc.blocks.insert(
          idx + i,
          _buildSmartPastedBlock(lines[i], block.attributes),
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
  // FORMATTING ACTIONS
  // ---------------------------------------------------------------------------

  void _applyInlineFormat(
    TextStyleAttributes Function(TextStyleAttributes current) transform,
  ) {
    _recordUndoSnapshot();

    if (_xActive) {
      for (final sl in _crossSlices()) {
        sl.block.formatRange(sl.start, sl.end, transform);
      }
      _activeTypingStyle = transform(_activeTypingStyle);
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      _clearSelectionAfterCopy();
      return;
    }

    if (_selectedBlockIds.isNotEmpty) {
      for (final b in _doc.blocks) {
        if (b is ParagraphBlock && _selectedBlockIds.contains(b.id)) {
          b.formatRange(0, b.plainText.length, transform);
        }
      }
      _activeTypingStyle = transform(_activeTypingStyle);
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      _clearSelectionAfterCopy();
      return;
    }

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
      _clearSelectionAfterCopy();
      return;
    }

    if (_selectedTableBlockId != null &&
        _selectedTableRow != null &&
        _selectedTableCol != null) {
      final table = _doc.blocks
          .whereType<TableBlock>()
          .firstWhere((t) => t.id == _selectedTableBlockId);
      final cell = table.cells[_selectedTableRow!][_selectedTableCol!];
      if (cell.runs.isEmpty) {
        cell.runs = [TextRun(text: '', style: transform(_activeTypingStyle))];
      } else {
        for (final run in cell.runs) {
          run.style = transform(run.style);
        }
      }
      _activeTypingStyle = transform(_activeTypingStyle);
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
      // Read the style from inside the formatted range. Using the exclusive
      // end offset can pick up the next run's old style when the selection
      // ends exactly at a run boundary, leaving the Text ribbon out of sync.
      _activeTypingStyle = block.styleAt(s);
      ctrl.activeTypingStyle = _activeTypingStyle;
      _syncControllersWithDoc();
      // Selection is released after formatting (same as after Copy); the
      // caret stays at the end of the formatted text.
      _xSettingNative = true;
      ctrl.selection = TextSelection.collapsed(offset: e);
      _xSettingNative = false;
      _markDirty();
      setState(() {});
      _clearSelectionAfterCopy();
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
    if (_xActive) {
      for (final sl in _crossSlices()) {
        sl.block.attributes = transform(sl.block.attributes);
      }
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
      return;
    }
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

  void _applyHeadingStyle(
    ParagraphStyleType styleType, {
    bool intenseQuote = false,
    TextAlignOption? alignment,
    double? indentLeft,
    double? lineSpacing,
    double? spaceBefore,
    double? spaceAfter,
  }) {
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
        intenseQuote: intenseQuote,
        // Leaving a Quote style returns to left alignment, like Word.
        alignment: alignment ??
            (a.styleType == ParagraphStyleType.quote
                ? TextAlignOption.left
                : a.alignment),
        indentLeft: indentLeft ?? (a.indentLeft == 36.0 ? 0.0 : a.indentLeft),
        lineSpacing: lineSpacing ?? a.lineSpacing,
        spaceBefore: spaceBefore ?? defaultSpacingBefore,
        spaceAfter: spaceAfter ?? defaultSpacingAfter,
      ),
    );

    // Text coming from a .docx carries an explicit font size on every run
    // (e.g. 12pt). That size beats the heading style, which is why a new
    // "Heading 1" looked smaller than the headings already in the document.
    // Applying a heading therefore clears the explicit size and colour, so the
    // style (Word-proportioned: Title 30, H1 20, H2 16.5, H3 14.5, H4 13)
    // decides how it looks.
    if (styleType != ParagraphStyleType.normal) {
      final targets = _xActive
          ? _crossSlices().map((x) => x.block).toList()
          : _allBlocksSelected
          ? _doc.blocks.whereType<ParagraphBlock>().toList()
          : <ParagraphBlock>[
              if (_findParagraph(_activeBlockId) != null)
                _findParagraph(_activeBlockId)!,
            ];
      for (final b in targets) {
        b.formatRange(
          0,
          b.plainText.length,
          (st) => st.copyWith(fontSize: null, colorValue: null),
        );
      }
      _activeTypingStyle =
          _activeTypingStyle.copyWith(fontSize: null, colorValue: null);
      final ctrl =
          _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
      ctrl?.activeTypingStyle = _activeTypingStyle;
      _syncControllersWithDoc();
      _markDirty();
      setState(() {});
    }
  }

  void _toggleList(ListType targetType) {
    _applyParagraphTransform((a) {
      if (a.listType == targetType) {
        return a.copyWith(listType: ListType.none, listLevel: 0, isChecked: false);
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
  // DOCUMENT-LEVEL (CROSS-PARAGRAPH) TEXT SELECTION
  //
  // Every paragraph is its own TextField, so the platform selection handles
  // can never leave their paragraph. This layer keeps ONE selection for the
  // whole document (anchor + extent = paragraph id + character offset),
  // draws its own handles above the pages, maps the finger position to a
  // paragraph and character through the paragraphs' RenderEditable, and
  // paints the selected characters via RichBlockEditingController.crossRange.
  // While the selection spans paragraphs the focused paragraph only holds a
  // placeholder native selection so keyboard typing / Backspace still arrive.
  // ---------------------------------------------------------------------------

  void _queueOverlayRefresh() {
    if (_overlayRefreshQueued) return;
    _overlayRefreshQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _overlayRefreshQueued = false;
      if (mounted) _overlayTick.value++;
    });
  }

  EditableTextState? _editableStateOf(String id) {
    final ctx = _blockKeys[id]?.currentContext;
    if (ctx == null) return null;
    EditableTextState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is EditableTextState) {
        found = e.state as EditableTextState;
        return;
      }
      e.visitChildren(visit);
    }

    (ctx as Element).visitChildren(visit);
    return found;
  }

  Rect? _caretGlobalRect(_DocPos p) {
    final st = _editableStateOf(p.blockId);
    if (st == null) return null;
    final re = st.renderEditable;
    if (!re.attached || !re.hasSize) return null;
    final ctrl = _blockControllers[p.blockId];
    final off = p.offset.clamp(0, ctrl?.text.length ?? 0);
    final r = re.getLocalRectForCaret(TextPosition(offset: off));
    return MatrixUtils.transformRect(re.getTransformTo(null), r);
  }

  /// Paragraph + character under a global screen point.
  _DocPos? _posAtGlobal(Offset g) {
    String? bestId;
    double bestDist = double.infinity;
    String? firstId;
    String? lastId;
    double lastBottom = 0;
    double firstTop = 0;
    for (final b in _doc.blocks) {
      if (b is! ParagraphBlock) continue;
      final ro = _blockKeys[b.id]?.currentContext?.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      final top = ro.localToGlobal(Offset.zero).dy;
      final bottom = top + ro.size.height;
      if (firstId == null) {
        firstId = b.id;
        firstTop = top;
      }
      lastId = b.id;
      lastBottom = bottom;
      final d = g.dy < top ? top - g.dy : (g.dy > bottom ? g.dy - bottom : 0.0);
      if (d < bestDist) {
        bestDist = d;
        bestId = b.id;
      }
      if (top > g.dy) break; // later paragraphs are only further away
    }
    if (bestId == null) return null;
    final block = _findParagraph(bestId);
    if (block == null) return null;
    final len = block.plainText.length;
    if (bestId == firstId && g.dy < firstTop) return _DocPos(bestId, 0);
    if (bestId == lastId && g.dy > lastBottom) return _DocPos(bestId, len);
    final st = _editableStateOf(bestId);
    if (st == null) return null;
    final re = st.renderEditable;
    if (!re.attached || !re.hasSize) return null;
    final reTop = re.localToGlobal(Offset.zero).dy;
    final y = g.dy.clamp(reTop + 1, reTop + re.size.height - 1).toDouble();
    final tp = re.getPositionForPoint(Offset(g.dx, y));
    return _DocPos(bestId, tp.offset.clamp(0, len));
  }

  (_DocPos, _DocPos)? _xRangeNormalized() {
    final a = _xAnchor;
    final b = _xExtent;
    if (a == null || b == null) return null;
    final ia = _indexOfBlock(a.blockId);
    final ib = _indexOfBlock(b.blockId);
    if (ia < 0 || ib < 0) return null;
    final c = ia != ib ? ia.compareTo(ib) : a.offset.compareTo(b.offset);
    return c <= 0 ? (a, b) : (b, a);
  }

  /// Paragraphs (with character ranges) covered by the document selection.
  List<_XSlice> _crossSlices() {
    final r = _xRangeNormalized();
    if (r == null) return const <_XSlice>[];
    final si = _indexOfBlock(r.$1.blockId);
    final ei = _indexOfBlock(r.$2.blockId);
    final out = <_XSlice>[];
    for (int i = si; i <= ei; i++) {
      final b = _doc.blocks[i];
      if (b is! ParagraphBlock) continue;
      final len = b.plainText.length;
      final s = i == si ? r.$1.offset.clamp(0, len) : 0;
      final e = i == ei ? r.$2.offset.clamp(0, len) : len;
      out.add(_XSlice(b, s, e < s ? s : e));
    }
    return out;
  }

  /// What the handles show: the document model while dragging / spanning
  /// paragraphs, otherwise the focused paragraph's own range selection.
  (_DocPos, _DocPos)? _overlaySelection() {
    if (_allBlocksSelected || _selectedBlockIds.isNotEmpty) return null;
    if ((_xDragging || _xActive) && _xAnchor != null && _xExtent != null) {
      return (_xAnchor!, _xExtent!);
    }
    final id = _activeBlockId;
    if (id == null) return null;
    final ctrl = _blockControllers[id];
    final focus = _blockFocusNodes[id];
    final block = _findParagraph(id);
    if (ctrl == null || focus == null || block == null) return null;
    if (!focus.hasFocus) return null;
    final sel = ctrl.selection;
    if (!sel.isValid || sel.isCollapsed) return null;
    final n = block.plainText.length;
    return (
      _DocPos(id, sel.baseOffset.clamp(0, n)),
      _DocPos(id, sel.extentOffset.clamp(0, n)),
    );
  }

  void _refreshHighlights() {
    final r = _xRangeNormalized();
    final now = <String>{};
    if (r != null) {
      final si = _indexOfBlock(r.$1.blockId);
      final ei = _indexOfBlock(r.$2.blockId);
      for (int i = si; i <= ei; i++) {
        final b = _doc.blocks[i];
        if (b is! ParagraphBlock) continue;
        final c = _blockControllers[b.id];
        if (c == null) continue;
        final len = c.text.length;
        final s = i == si ? r.$1.offset.clamp(0, len) : 0;
        final e = i == ei ? r.$2.offset.clamp(0, len) : len;
        c.setCrossRange(e > s ? TextRange(start: s, end: e) : null);
        now.add(b.id);
      }
    }
    for (final id in _xHighlightIds) {
      if (!now.contains(id)) _blockControllers[id]?.setCrossRange(null);
    }
    _xHighlightIds = now;
  }

  void _clearCrossSelection({bool collapseNative = true}) {
    final had = _xActive;
    final id = _activeBlockId;
    _xActive = false;
    if (!_xDragging) {
      _xAnchor = null;
      _xExtent = null;
    }
    _xNativeSel = null;
    for (final hid in _xHighlightIds) {
      _blockControllers[hid]?.setCrossRange(null);
    }
    _xHighlightIds = <String>{};
    if (had) {
      _selToolbarVisible = false;
      final c = id != null ? _blockControllers[id] : null;
      if (collapseNative && c != null && c.selection.isValid) {
        _xSettingNative = true;
        c.selection = TextSelection.collapsed(offset: c.selection.extentOffset);
        _xSettingNative = false;
      }
    }
  }

  void _nativePlaceholderSelection() {
    final id = _activeBlockId;
    final c = id != null ? _blockControllers[id] : null;
    if (c == null) return;
    final want = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    _xNativeSel = want;
    if (c.selection != want) {
      _xSettingNative = true;
      c.selection = want;
      _xSettingNative = false;
    }
  }

  void _setSelection(_DocPos a, _DocPos b) {
    final act = _activeBlockId;
    final ctrl = act != null ? _blockControllers[act] : null;
    _xAnchor = a;
    _xExtent = b;
    if (ctrl != null && a.blockId == act && b.blockId == act) {
      // Still inside the focused paragraph: use the native selection.
      final wasActive = _xActive;
      if (wasActive) {
        _xActive = false;
        _xNativeSel = null;
        for (final hid in _xHighlightIds) {
          _blockControllers[hid]?.setCrossRange(null);
        }
        _xHighlightIds = <String>{};
      }
      ctrl.selection = TextSelection(
        baseOffset: a.offset.clamp(0, ctrl.text.length),
        extentOffset: b.offset.clamp(0, ctrl.text.length),
      );
      if (wasActive && mounted) setState(() {});
    } else {
      final wasActive = _xActive;
      _xActive = true;
      _nativePlaceholderSelection();
      _refreshHighlights();
      if (!wasActive && mounted) setState(() {});
    }
    _queueOverlayRefresh();
  }

  void _xHandleDragStart(bool isAnchor, Offset finger) {
    final sel = _overlaySelection();
    if (sel == null) return;
    final moving = isAnchor ? sel.$1 : sel.$2;
    final fixed = isAnchor ? sel.$2 : sel.$1;
    final rect = _caretGlobalRect(moving);
    _xDragMovesAnchor = isAnchor;
    _xFixed = fixed;
    _xAnchor = sel.$1;
    _xExtent = sel.$2;
    _xGrab = rect == null
        ? Offset.zero
        : finger - Offset(rect.left, rect.center.dy);
    _xFinger = finger;
    _xDragging = true;
    _selToolbarVisible = false;
    final act = _activeBlockId;
    if (act != null) _editableStateOf(act)?.hideToolbar();
    _xAutoScroll?.cancel();
    _xAutoScroll = Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _xAutoScrollTick(),
    );
    setState(() {});
  }

  void _xHandleDragUpdate(Offset finger) {
    if (!_xDragging) return;
    _xFinger = finger;
    _xApplyFinger();
  }

  void _xApplyFinger() {
    final fixed = _xFixed;
    if (fixed == null) return;
    final pos = _posAtGlobal(_xFinger - _xGrab);
    if (pos == null) return;
    final a = _xDragMovesAnchor ? pos : fixed;
    final b = _xDragMovesAnchor ? fixed : pos;
    if (_xAnchor == a && _xExtent == b) return;
    _setSelection(a, b);
  }

  void _xAutoScrollTick() {
    if (!_xDragging) return;
    if (_xPointersDown.isEmpty) {
      // Finger already lifted but the drag never ended: stop it now.
      _xHandleDragEnd();
      return;
    }
    if (!_verticalScrollController.hasClients) return;
    final box = _viewportKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    const zone = 72.0;
    const maxStep = 18.0;
    final y = _xFinger.dy;
    double delta = 0;
    if (y < top + zone) {
      delta = -((top + zone - y) / zone).clamp(0.0, 1.0).toDouble() * maxStep;
    } else if (y > bottom - zone) {
      delta = ((y - (bottom - zone)) / zone).clamp(0.0, 1.0).toDouble() * maxStep;
    }
    if (delta == 0) return;
    final pos = _verticalScrollController.position;
    final next =
        (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
    if (next == pos.pixels) return;
    _verticalScrollController.jumpTo(next);
    _xApplyFinger();
  }

  void _xHandleDragEnd() {
    if (!_xDragging) return;
    _xDragging = false;
    _xAutoScroll?.cancel();
    _xAutoScroll = null;
    _xFixed = null;
    final a = _xAnchor;
    final b = _xExtent;
    if (_xActive && a != null && b != null && a == b) {
      // Collapsed in another paragraph: turn into a normal caret.
      _clearCrossSelection(collapseNative: false);
      final c = _blockControllers[a.blockId];
      _blockFocusNodes[a.blockId]?.requestFocus();
      if (c != null) {
        c.selection = TextSelection.collapsed(
          offset: a.offset.clamp(0, c.text.length),
        );
      }
      _activeBlockId = a.blockId;
    }
    if (!_xActive) {
      _xAnchor = null;
      _xExtent = null;
    }
    _selToolbarVisible = _overlaySelection() != null;
    if (mounted) setState(() {});
    _queueOverlayRefresh();
  }

  /// Deletes the document selection (any number of paragraphs). The caller
  /// records the undo snapshot and marks the document dirty.
  void _deleteCrossRangeCore() {
    // A Select All range represents the entire Word document, not merely the
    // paragraph text spans used to paint cross-paragraph selection handles.
    // Backspace/Delete must therefore remove every block (including tables,
    // images and page breaks), then leave an editable blank paragraph.
    if (_allBlocksSelected) {
      final blank = ParagraphBlock(id: _generateId());
      _doc.blocks = [blank];
      _allBlocksSelected = false;
      _selectedBlockIds.clear();
      _selectedImageBlockId = null;
      _selectedTableBlockId = null;
      _clearCrossSelection(collapseNative: false);
      _syncControllersWithDoc();
      _activeBlockId = blank.id;
      final controller = _blockControllers[blank.id];
      if (controller != null) {
        controller.selection = const TextSelection.collapsed(offset: 0);
      }
      _blockFocusNodes[blank.id]?.requestFocus();
      _markDirty();
      return;
    }

    final r = _xRangeNormalized();
    if (r == null) {
      _clearCrossSelection(collapseNative: false);
      return;
    }
    final s = r.$1;
    final e = r.$2;
    final si = _indexOfBlock(s.blockId);
    final ei = _indexOfBlock(e.blockId);
    final sb = _doc.blocks[si];
    final eb = _doc.blocks[ei];
    if (sb is! ParagraphBlock || eb is! ParagraphBlock) {
      _clearCrossSelection(collapseNative: false);
      return;
    }
    if (si == ei) {
      sb.replaceRange(s.offset, e.offset, '');
    } else {
      final remove = <String>{};
      // Everything between the two ends goes (paragraphs, tables, images).
      for (int i = si + 1; i < ei; i++) {
        remove.add(_doc.blocks[i].id);
      }
      sb.replaceRange(s.offset, sb.plainText.length, '');
      eb.replaceRange(0, e.offset, '');
      sb.runs = [...sb.runs, ...eb.runs.map((x) => x.copyWith())];
      sb.normalizeRuns();
      remove.add(eb.id);
      _doc.blocks.removeWhere((b) => remove.contains(b.id));
    }
    _clearCrossSelection(collapseNative: false);
    _syncControllersWithDoc();
    _activeBlockId = sb.id;
    final c = _blockControllers[sb.id];
    if (c != null) {
      c.selection = TextSelection.collapsed(
        offset: s.offset.clamp(0, c.text.length),
      );
    }
    _blockFocusNodes[sb.id]?.requestFocus();
  }

  /// Keyboard input while a document selection exists replaces the whole
  /// selection (like Word). The focused paragraph's placeholder selection
  /// covers its full text, so the new text arrives as the full value.
  void _handleTypingOverCross(
    ParagraphBlock block,
    RichBlockEditingController ctrl,
    String newValue,
  ) {
    final inserted = newValue
        .replaceAll(RichBlockEditingController.listSentinel, '')
        .replaceAll('\r', '');
    final r = _xRangeNormalized();
    if (r == null) {
      _clearCrossSelection(collapseNative: false);
      ctrl.syncFromBlock(block);
      return;
    }
    final start = r.$1;
    ctrl.syncFromBlock(block); // undo the placeholder replacement
    _recordUndoSnapshot();
    _deleteCrossRangeCore();
    final sb = _findParagraph(start.blockId);
    if (sb == null) {
      setState(() {});
      return;
    }
    final isNewline = inserted == '\n';
    final text = inserted.replaceAll('\n', '');
    int caret = start.offset.clamp(0, sb.plainText.length);
    if (text.isNotEmpty) {
      sb.replaceRange(caret, caret, text, style: _activeTypingStyle);
      caret += text.length;
    }
    _syncControllersWithDoc();
    final c = _blockControllers[sb.id];
    if (c != null) c.selection = TextSelection.collapsed(offset: caret);
    _markDirty();
    if (isNewline) {
      _splitParagraphAt(sb, caret);
      return;
    }
    setState(() {});
  }

  /// When a selection starts close to the bottom edge, scroll the page up a
  /// little so both handles and the Copy/Cut toolbar are fully reachable.
  void _liftSelectionAboveBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_verticalScrollController.hasClients) return;
      final sel = _overlaySelection();
      if (sel == null) return;
      final ca = _caretGlobalRect(sel.$1);
      final cb = _caretGlobalRect(sel.$2);
      final box = _viewportKey.currentContext?.findRenderObject();
      if (ca == null || cb == null || box is! RenderBox || !box.attached) {
        return;
      }
      final vp = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      final lowest = math.max(ca.bottom, cb.bottom);
      final limit = vp.bottom - _kBottomBarClearance - 70;
      // Only for selections that start near the bottom, never for huge ones.
      if (lowest <= limit || lowest > vp.bottom + 200) return;
      final pos = _verticalScrollController.position;
      final target = (pos.pixels + (lowest - limit))
          .clamp(0.0, pos.maxScrollExtent)
          .toDouble();
      if (target != pos.pixels) {
        _verticalScrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _buildSelectionOverlay() {
    return ValueListenableBuilder<int>(
      valueListenable: _overlayTick,
      builder: (context, _, __) {
        final sel = _overlaySelection();
        if (sel == null) return const SizedBox.shrink();
        final box = _viewportKey.currentContext?.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) {
          return const SizedBox.shrink();
        }
        final ca = _caretGlobalRect(sel.$1);
        final cb = _caretGlobalRect(sel.$2);
        if (ca == null || cb == null) return const SizedBox.shrink();
        final H = box.size.height;
        final W = box.size.width;
        final la = box.globalToLocal(Offset(ca.left, ca.bottom));
        final lb = box.globalToLocal(Offset(cb.left, cb.bottom));
        final ta = box.globalToLocal(Offset(ca.left, ca.top));
        final tb = box.globalToLocal(Offset(cb.left, cb.top));
        final double limitH = H - (_isReadOnlyMode ? 0.0 : _kBottomBarClearance - 8);
        bool visible(Offset p) => p.dy >= -2 && p.dy <= H - 6;
        final primary = Theme.of(context).colorScheme.primary;
        final bool aIsStart = _xRangeOrder(sel.$1, sel.$2) <= 0;

        Widget handle(String key, bool isAnchor, Offset at, bool isStart) {
          const d = 22.0;
          const r = Radius.circular(d / 2);
          return Positioned(
            key: ValueKey(key),
            left: at.dx - 28,
            top: at.dy - 2,
            width: 56,
            height: 52,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onPanStart: (d) => _xHandleDragStart(isAnchor, d.globalPosition),
              onPanUpdate: (d) => _xHandleDragUpdate(d.globalPosition),
              onPanEnd: (_) => _xHandleDragEnd(),
              onPanCancel: _xHandleDragEnd,
              child: Align(
                alignment: Alignment.topCenter,
                child: Transform.translate(
                  offset: Offset(isStart ? -d / 2 : d / 2, 2),
                  child: Container(
                    width: d,
                    height: d,
                    decoration: BoxDecoration(
                      color: primary,
                      borderRadius: BorderRadius.only(
                        topLeft: isStart ? r : Radius.zero,
                        topRight: isStart ? Radius.zero : r,
                        bottomLeft: r,
                        bottomRight: r,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        final children = <Widget>[
          if (visible(la)) handle('xh_anchor', true, la, aIsStart),
          if (visible(lb)) handle('xh_extent', false, lb, !aIsStart),
        ];

        if (_selToolbarVisible && !_xDragging) {
          final start = aIsStart ? ta : tb;
          final end = aIsStart ? lb : la;
          double? ty;
          if (start.dy >= 56 && start.dy <= limitH - 60) {
            ty = start.dy - 52;
          } else if (end.dy >= 0 && end.dy + 34 + 40 <= limitH) {
            ty = end.dy + 30;
          } else {
            ty = limitH / 2 - 20;
          }
          ty = ty.clamp(4.0, math.max(4.0, limitH - 48)).toDouble();
          final tx = (start.dx - 110).clamp(8.0, math.max(8.0, W - 268)).toDouble();
          children.add(Positioned(
            key: const ValueKey('xh_toolbar'),
            left: tx,
            top: ty,
            child: _buildSelectionToolbar(),
          ));
        }
        return Stack(clipBehavior: Clip.hardEdge, children: children);
      },
    );
  }

  int _xRangeOrder(_DocPos a, _DocPos b) {
    final ia = _indexOfBlock(a.blockId);
    final ib = _indexOfBlock(b.blockId);
    return ia != ib ? ia.compareTo(ib) : a.offset.compareTo(b.offset);
  }

  Widget _buildSelectionToolbar() {
    Widget btn(String label, VoidCallback onTap) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Text(label, style: const TextStyle(fontSize: 14)),
          ),
        );
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      color: _darkUi ? const Color(0xFF2B2E36) : Colors.white,
      child: DefaultTextStyle(
        style: TextStyle(
          color: _darkUi ? Colors.white : Colors.black87,
          fontSize: 14,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            btn('Copy', () => _copySelection()),
            if (_isReadOnlyMode && widget.allowReadModeHighlight)
              btn('Highlight', () {
                setState(() => _selToolbarVisible = false);
                _openColorPickerSheet(isHighlight: true);
              }),
            if (_isReadOnlyMode && widget.allowReadModeHighlight)
              btn('Remove highlight', () => _applyInlineFormat(
                    (style) => style.copyWith(highlightColorValue: null),
                  )),
            if (!_isReadOnlyMode) btn('Cut', () => _cutSelection()),
            if (!_isReadOnlyMode) btn('Paste', () => _pasteAtCursor()),
            btn('Select all', () {
              setState(() => _selToolbarVisible = false);
              _selectAllDocument();
            }),
          ],
        ),
      ),
    );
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
    _clearCrossSelection(collapseNative: false);
    _doc = snap.document.deepCopy();
    _titleController.text = _doc.title;
    _selectedImageBlockId = null;
    _selectedTableBlockId = null;
    _allBlocksSelected = false;
      _selectedBlockIds.clear();
    _syncControllersWithDoc();
    _markDirty();
    setState(() {
      _activeBlockId = snap.activeBlockId ??
          (_doc.blocks.isNotEmpty ? _doc.blocks.first.id : null);
      _stats = DocumentStats.compute(_doc, computedPages: _computedPageCount);
    });
    if (_activeBlockId != null && _blockControllers.containsKey(_activeBlockId)) {
      final ctrl = _blockControllers[_activeBlockId]!;
      ctrl.selection = TextSelection.collapsed(
        offset: snap.cursorOffset.clamp(0, ctrl.text.length),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // INSERT: IMAGE, TABLE, PAGE BREAK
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

      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final imgW = frame.image.width.toDouble();
      final imgH = frame.image.height.toDouble();
      final ratio = imgH > 0 ? imgW / imgH : 4 / 3;
      const initialW = 240.0;

      _recordUndoSnapshot();
      final imageBlock = ImageBlock(
        id: _generateId(),
        base64Data: base64Encode(bytes),
        width: initialW,
        height: initialW / ratio,
        aspectRatio: ratio,
      );

      final insertIdx = _indexOfBlock(_activeBlockId);
      final pos = insertIdx >= 0 ? insertIdx + 1 : _doc.blocks.length;
      _doc.blocks.insert(pos, imageBlock);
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
    final table = TableBlock(id: _generateId(), rows: rows, cols: cols);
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
      if (_activeMatchIndex < 0) _activeMatchIndex += _findMatches.length;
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
    block.replaceRange(match.start, match.end, _replaceController.text);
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
  // SAVE, OPEN, EXPORT, SHARE
  // ---------------------------------------------------------------------------

  Future<void> _saveDocument({bool silent = false}) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      if (!widget.externalPersistence) {
        await _DocumentStorageService.saveDocument(_doc);
      }
      widget.onDocumentSaved?.call(_doc.deepCopy());
      if (mounted) {
        setState(() {
          _isDirty = false;
          _isSaving = false;
        });
        if (!silent) _showToast('Saved');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        if (!silent) _showError('Failed to save: $e');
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
      _selectedBlockIds.clear();
    _isDirty = false;
    _loadError = null;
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
          'This removes all content in the current document. You can undo this action.',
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
      final File file = switch (format) {
        'docx' => await _WordExportService.exportDocx(_doc),
        'pdf' => await _WordExportService.exportPdf(_doc),
        _ => await _WordExportService.exportTxt(_doc),
      };
      await Share.shareXFiles([XFile(file.path)], subject: _doc.title);
    } catch (e) {
      _showError('Export/Share failed: $e');
    }
  }

  Future<void> _showSaveAsSheet() async {
    final formats = <({String id, String label, String extension, IconData icon})>[
      (id: 'docx', label: 'Word Document', extension: 'docx', icon: Icons.description_outlined),
      (id: 'pdf', label: 'PDF Document', extension: 'pdf', icon: Icons.picture_as_pdf_outlined),
      (id: 'txt', label: 'Plain Text', extension: 'txt', icon: Icons.text_snippet_outlined),
    ];
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Save As', style: Theme.of(sheetContext).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                'Choose a file format to save a separate copy.',
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final format in formats)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(format.icon),
                  title: Text(format.label),
                  subtitle: Text('.${format.extension}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheetContext, format.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await _saveAsFormat(selected);
  }

  Future<void> _saveAsFormat(String format) async {
    try {
      final File file = switch (format) {
        'docx' => await _WordExportService.exportDocx(_doc),
        'pdf' => await _WordExportService.exportPdf(_doc),
        'txt' => await _WordExportService.exportTxt(_doc),
        _ => throw ArgumentError('Unsupported export format: $format'),
      };
      final extension = format;
      final savedPath = await FilePicker.saveFile(
        dialogTitle: 'Save As',
        fileName: '${_doc.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.$extension',
        mimeType: switch (extension) {
          'pdf' => 'application/pdf',
          'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          _ => 'text/plain',
        },
        bytes: await file.readAsBytes(),
      );
      if (!mounted) return;
      if (savedPath == null) {
        _showToast('Save cancelled');
      } else {
        _showToast('Saved successfully');
      }
    } catch (e) {
      _showError('Save As failed: $e');
    }
  }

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
  // AUTOMATIC A4 PAGINATION (Video-Style Multi-Page Flow)
  // ---------------------------------------------------------------------------

  /// Real height of a paragraph when laid out at [width], measured with the
  /// same fonts/sizes it is painted with (cached), so page counts match what a
  /// real word processor produces instead of relying on a character estimate.
  double _measureParagraph(ParagraphBlock block, double width, {int? maxLines}) {
    final attrs = block.attributes;
    final sig = StringBuffer()
      ..write(block.id)
      ..write('|')
      ..write(width.round())
      ..write('|')
      ..write(maxLines ?? 0)
      ..write('|')
      ..write(attrs.styleType.index)
      ..write(':')
      ..write(attrs.lineSpacing)
      ..write(':')
      ..write(attrs.indentLeft)
      ..write(':')
      ..write(attrs.spaceBefore)
      ..write(':')
      ..write(attrs.spaceAfter)
      ..write(':')
      ..write(attrs.listType.index)
      ..write(':')
      ..write(attrs.listLevel);
    for (final r in block.runs) {
      sig.write(
          '|${r.text.hashCode}:${r.text.length}:${r.style.fontSize}:${r.style.bold}:${r.style.italic}:${r.style.fontFamily}');
    }
    final key = sig.toString();
    final cached = _paraHeightCache[key];
    if (cached != null) return cached;

    final base = RichBlockEditingController.baseStyleForParagraph(
      attrs,
      isDarkCanvas: _darkPaper,
    );
    final indent = attrs.indentLeft +
        attrs.listLevel * 20.0 +
        (attrs.listType == ListType.none ? 0.0 : 22.0);
    final painter = TextPainter(
      text: TextSpan(
        style: base,
        children: <InlineSpan>[
          for (final r in block.runs)
            TextSpan(
              text: r.text,
              style: TextStyle(
                fontSize: r.style.fontSize,
                fontWeight: r.style.bold ? FontWeight.w700 : null,
                fontStyle: r.style.italic ? FontStyle.italic : null,
                fontFamily: r.style.fontFamily,
              ),
            ),
        ],
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
    )..layout(maxWidth: math.max(40.0, width - indent));
    final h = painter.height + 3.0 + attrs.spaceBefore + attrs.spaceAfter;
    painter.dispose();
    if (_paraHeightCache.length > 4000) _paraHeightCache.clear();
    _paraHeightCache[key] = h;
    return h;
  }

  /// Splits document blocks into A4/Letter pages.
  ///
  /// Layout is done at the real page width ([targetPageWidth] is the page's
  /// logical width at the current zoom), so line breaks match what is painted.
  /// Rules that keep it looking like Word instead of leaving gaps:
  ///  * a heading/title is never left alone at the bottom of a page: it moves
  ///    to the next page together with the first lines of the block after it;
  ///  * a block that directly follows a heading always stays with it;
  ///  * a long paragraph is not pushed to the next page when most of it fits;
  ///    the page simply grows a little (pages are elastic), which avoids big
  ///    blank areas.
  List<List<DocumentBlock>> _paginateBlocks(double targetPageWidth) {
    final ps = _doc.pageSettings;
    final pageH = targetPageWidth / ps.aspectRatio;
    // Real margins plus room for the header/footer rows.
    final usableH = pageH - ps.marginTop - ps.marginBottom - 40.0;
    final contentW = targetPageWidth - ps.marginLeft - ps.marginRight;

    bool isHeadingStyle(ParagraphStyleType t) =>
        t == ParagraphStyleType.title ||
        t == ParagraphStyleType.subtitle ||
        t == ParagraphStyleType.heading1 ||
        t == ParagraphStyleType.heading2 ||
        t == ParagraphStyleType.heading3 ||
        t == ParagraphStyleType.heading4;

    double estimateBlockHeight(DocumentBlock block, {int? maxLines}) {
      if (block is ParagraphBlock) {
        return _measureParagraph(block, contentW, maxLines: maxLines);
      } else if (block is ImageBlock) {
        final shownW = math.min(block.width, contentW);
        final ratio = block.aspectRatio > 0 ? block.aspectRatio : 1.0;
        return shownW / ratio + 16;
      } else if (block is TableBlock) {
        return block.rows * 38.0 + 20;
      }
      return 24;
    }

    final blocks = _doc.blocks;
    final pages = <List<DocumentBlock>>[[]];
    double usedH = 0;
    bool lastWasHeading = false;

    for (int i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      if (block is PageBreakBlock) {
        pages.add([]);
        usedH = 0;
        lastWasHeading = false;
        continue;
      }
      final h = estimateBlockHeight(block);
      final bool isHeading =
          block is ParagraphBlock && isHeadingStyle(block.attributes.styleType);

      if (pages.last.isNotEmpty && !lastWasHeading) {
        final remaining = usableH - usedH;
        bool fits;
        if (isHeading) {
          // Heading + first lines of what follows must fit together.
          double need = h;
          if (i + 1 < blocks.length && blocks[i + 1] is! PageBreakBlock) {
            need += estimateBlockHeight(blocks[i + 1], maxLines: 3);
          }
          fits = need <= remaining;
        } else if (h <= remaining) {
          fits = true;
        } else if (block is ParagraphBlock) {
          // Most of the paragraph fits: let the page grow instead of leaving
          // a big blank area at the bottom.
          fits = remaining >= h * 0.5 && (h - remaining) <= pageH * 0.12;
        } else {
          fits = false;
        }
        if (!fits) {
          pages.add([]);
          usedH = 0;
        }
      }
      double used = h;
      if (pages.length > 1 && pages.last.isEmpty && block is ParagraphBlock) {
        used = math.max(0.0, h - block.attributes.spaceBefore);
      }
      pages.last.add(block);
      usedH += used;
      lastWasHeading = isHeading;
    }

    _computedPageCount = pages.length;
    return pages;
  }

  // ---------------------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_overlaySelection() != null) _queueOverlayRefresh();
    final uiBg = _darkUi ? const Color(0xFF14161A) : const Color(0xFFF0F2F5);
    final chromeBg = _darkUi ? const Color(0xFF1E2026) : Colors.white;
    final textPrimary = _darkUi ? const Color(0xFFF3F4F6) : const Color(0xFF1F2328);

    return Theme(
      data: _darkUi
          ? ThemeData.dark(useMaterial3: true)
          : ThemeData.light(useMaterial3: true),
      child: Scaffold(
        backgroundColor: uiBg,
        resizeToAvoidBottomInset: true,
        appBar: _buildModernAppBar(chromeBg, textPrimary),
        body: Column(
          children: [
            if (_showFindBar) _buildFindReplaceBar(chromeBg, textPrimary),
            Expanded(
              child: Stack(
                key: _viewportKey,
                children: [
                  Positioned.fill(
                    child: _isLoadingFile
                  ? const Center(child: CircularProgressIndicator())
                  : Listener(
                      onPointerDown: (event) {
                        if (_activePointers.isEmpty) {
                          _selTapDownPos = event.position;
                          _selTapDownTime = DateTime.now();
                          _selTapMoved = false;
                        } else {
                          _selTapMoved = true;
                        }
                        _activePointers[event.pointer] = event.position;
                        if (_activePointers.length == 2 && !(_isReadOnlyMode && widget.externalPersistence)) {
                          final pts = _activePointers.values.toList();
                          _pinchStartDistance = (pts[0] - pts[1]).distance;
                          _pinchStartZoom = _zoomScale;
                          setState(() {});
                        }
                      },
                      onPointerMove: (event) {
                        if (!_activePointers.containsKey(event.pointer)) return;
                        final tapStart = _selTapDownPos;
                        if (tapStart != null &&
                            (event.position - tapStart).distance > 14) {
                          _selTapMoved = true;
                        }
                        _activePointers[event.pointer] = event.position;
                        // Read Mode is handled by InteractiveViewer below. Do not
                        // run the editor's legacy manual pinch math at the same time.
                        if (!(_isReadOnlyMode && widget.externalPersistence) &&
                            _activePointers.length == 2 &&
                            _pinchStartDistance > 10) {
                          final pts = _activePointers.values.toList();
                          final dist = (pts[0] - pts[1]).distance;
                          final nextZoom = _pinchStartZoom * (dist / _pinchStartDistance);
                          _setZoomScale(nextZoom);
                        }
                      },
                      onPointerUp: (event) {
                        final tapMs = _selTapDownTime == null
                            ? 9999
                            : DateTime.now().difference(_selTapDownTime!).inMilliseconds;
                        final wasTap = !_selTapMoved &&
                            _activePointers.length == 1 &&
                            tapMs < 350;
                        if (wasTap) _clearSelectionOnTap();
                        final wasPinching = _activePointers.length >= 2;
                        _activePointers.remove(event.pointer);
                        if (wasPinching && _activePointers.length < 2) {
                          _pinchStartDistance = 0.0;
                          setState(() {});
                        }
                      },
                      onPointerCancel: (event) {
                        final wasPinching = _activePointers.length >= 2;
                        _activePointers.remove(event.pointer);
                        if (wasPinching && _activePointers.length < 2) {
                          _pinchStartDistance = 0.0;
                          setState(() {});
                        }
                      },
                      child: GestureDetector(
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          if (_selectedImageBlockId != null ||
                              _selectedTableBlockId != null) {
                            setState(() {
                              _selectedImageBlockId = null;
                              _selectedTableBlockId = null;
                            });
                          }
                        },
                        child: ColoredBox(
                          // Dark band shown between pages, like the reference.
                          color: _isReadOnlyMode
                              ? (_darkPaper ? const Color(0xFF1F232A) : Colors.white)
                              : (_darkUi
                                  ? const Color(0xFF0E0F11)
                                  : const Color(0xFF3A3C40)),
                          child: (_isReadOnlyMode && widget.externalPersistence)
                              ? LayoutBuilder(
                                  builder: (context, constraints) {
                                    return InteractiveViewer(
                                      transformationController:
                                          _readModeTransformController,
                                      alignment: Alignment.topLeft,
                                      constrained: false,
                                      clipBehavior: Clip.hardEdge,
                                      panEnabled: true,
                                      scaleEnabled: true,
                                      minScale: 0.65,
                                      maxScale: 4.0,
                                      boundaryMargin: EdgeInsets.zero,
                                      child: SizedBox(
                                        width: constraints.maxWidth,
                                        child: Padding(
                                          padding: const EdgeInsets.only(bottom: 24),
                                          child: _buildPagesColumn(),
                                        ),
                                      ),
                                    );
                                  },
                                )
                              : SingleChildScrollView(
                                  controller: _verticalScrollController,
                                  physics: _activePointers.length >= 2
                                      ? const NeverScrollableScrollPhysics()
                                      : null,
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: _kBottomBarClearance + 140.0,
                                    ),
                                    child: _buildPagesColumn(),
                                  ),
                                )
                        ),
                      ),
                    ),
                  ),
                  // Bar first, selection overlay (handles + Copy/Cut toolbar)
                  // on top of it so they never hide behind the bar.
                  if (!_isReadOnlyMode)
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: _buildContextualBar(chromeBg),
                    ),
                  Positioned.fill(child: _buildSelectionOverlay()),
                ],
              ),
            ),
            if (!_isReadOnlyMode) _buildModernBottomToolbar(chromeBg),
          ],
        ),
      ),
    );
  }
  void _setReadModeZoom(double value, Offset focalPoint) {
    final double next = value.clamp(0.65, 4.0).toDouble();
    _readModeZoom = next;
    _readModeTransformController.value = Matrix4.identity()
      ..translate(
        focalPoint.dx * (1.0 - next),
        focalPoint.dy * (1.0 - next),
      )
      ..scale(next);
  }

  void _setZoomScale(double value, {Offset? focalPoint}) {
    final double next = value.clamp(_minZoom, _maxZoom).toDouble();
    final double prev = _zoomScale;
    if ((next - prev).abs() < 0.001) return;
    final ratio = next / prev;
    final hasVertical = _verticalScrollController.hasClients;
    final hasHorizontal = _horizontalScrollController.hasClients;
    final verticalOffset = hasVertical ? _verticalScrollController.offset : 0.0;
    final horizontalOffset = hasHorizontal ? _horizontalScrollController.offset : 0.0;
    setState(() => _zoomScale = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (hasVertical && _verticalScrollController.hasClients) {
        final position = _verticalScrollController.position;
        final focalY = focalPoint?.dy ?? 0.0;
        final target = focalPoint == null
            ? verticalOffset * ratio
            : (verticalOffset + focalY) * ratio - focalY;
        _verticalScrollController.jumpTo(target.clamp(0.0, position.maxScrollExtent).toDouble());
      }
      if (hasHorizontal && _horizontalScrollController.hasClients) {
        final position = _horizontalScrollController.position;
        final focalX = focalPoint?.dx ?? 0.0;
        final target = focalPoint == null
            ? horizontalOffset * ratio
            : (horizontalOffset + focalX) * ratio - focalX;
        _horizontalScrollController.jumpTo(target.clamp(0.0, position.maxScrollExtent).toDouble());
      }
    });
  }

  PreferredSizeWidget _buildModernAppBar(Color chromeBg, Color textPrimary) {
    return AppBar(
      backgroundColor: chromeBg,
      elevation: 0,
      scrolledUnderElevation: 2,
      titleSpacing: 4,
      leadingWidth: 68,
      leading: TextButton(
        onPressed: () {
          if (!_isReadOnlyMode) {
            FocusScope.of(context).unfocus();
            _saveDocument(silent: true);
            setState(() => _isReadOnlyMode = true);
          } else {
            Navigator.maybePop(context);
          }
        },
        child: Text(
          _isReadOnlyMode ? 'Back' : 'Done',
          style: TextStyle(
            color: textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
      ),
      title: _isEditingTitle
          ? TextField(
              controller: _titleController,
              autofocus: true,
              style: TextStyle(
                color: textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                hintText: 'Document Title',
              ),
              onChanged: (val) {
                // Persist title edits immediately, even if the user presses
                // Android Back before submitting the keyboard.
                _doc.title = val.trim().isEmpty ? 'Untitled note' : val.trim();
                _markDirty(scheduleStats: false);
              },
              onSubmitted: (val) {
                setState(() {
                  _doc.title = val.trim().isEmpty ? 'Untitled note' : val.trim();
                  _titleController.text = _doc.title;
                  _isEditingTitle = false;
                  _markDirty(scheduleStats: false);
                });
                _saveDocument(silent: true);
              },
              onTapOutside: (_) {
                setState(() {
                  final val = _titleController.text.trim();
                  _doc.title = val.isEmpty ? 'Untitled note' : val;
                  _isEditingTitle = false;
                  _markDirty(scheduleStats: false);
                });
                _saveDocument(silent: true);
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
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (_isDirty) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Colors.amber,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    _isSaving
                        ? 'Saving...'
                        : '${_stats.wordCount} words • ${_doc.pageSettings.pageSize.name.toUpperCase()}',
                    style: TextStyle(
                      fontSize: 11,
                      color: textPrimary.withOpacity(0.55),
                    ),
                  ),
                ],
              ),
            ),
      actions: [
        if (widget.externalPersistence)
          SizedBox(
            width: 42,
            height: 48,
            child: IconButton(
              tooltip: _isReadOnlyMode ? 'Switch to Edit mode' : 'Switch to Read mode',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 42, height: 42),
              onPressed: () {
                FocusManager.instance.primaryFocus?.unfocus();
                if (!_isReadOnlyMode) _saveDocument(silent: true);
                if (_isReadOnlyMode) {
                  _readModeTransformController.value = Matrix4.identity();
                }
                setState(() => _isReadOnlyMode = !_isReadOnlyMode);
              },
              icon: Icon(
                _isReadOnlyMode ? Icons.edit_outlined : Icons.chrome_reader_mode_outlined,
                size: 21,
                color: textPrimary,
              ),
            ),
          ),
        if (!_isReadOnlyMode) ...[
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo_rounded, size: 21),
            onPressed: _undoRedo.canUndo ? _performUndo : null,
          ),
          IconButton(
            tooltip: 'Redo',
            icon: const Icon(Icons.redo_rounded, size: 21),
            onPressed: _undoRedo.canRedo ? _performRedo : null,
          ),
        ],
        IconButton(
          tooltip: 'Headings Outline',
          icon: const Icon(Icons.toc_rounded, size: 20),
          onPressed: _openHeadingsOutlineSheet,
        ),
        // Page count pill (matches video's page box)
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: _openPageNavigatorSheet,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              border: Border.all(color: textPrimary.withOpacity(0.55), width: 1.4),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              '$_computedPageCount',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: textPrimary,
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Save As / Export',
          icon: const Icon(Icons.ios_share_rounded, size: 20),
          onPressed: _showSaveAsSheet,
        ),
        PopupMenuButton<String>(
          tooltip: 'Menu',
          onSelected: (value) {
            switch (value) {
              case 'docs':
                _openDocumentMenuSheet();
                break;
              case 'find':
                setState(() {
                  _showFindBar = !_showFindBar;
                  _showReplaceRow = false;
                });
                break;
              case 'save':
                _saveDocument();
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
              case 'ui_theme':
                setState(() => _darkUi = !_darkUi);
                break;
              case 'print_layout':
                setState(() => _printLayout = !_printLayout);
                break;
              case 'paper_theme':
                setState(() {
                  _darkPaper = !_darkPaper;
                  _syncControllersWithDoc();
                });
                break;
              case 'zoom_in':
                _setZoomScale(_zoomScale + 0.15);
                break;
              case 'zoom_out':
                _setZoomScale(_zoomScale - 0.15);
                break;
              case 'zoom_reset':
                _setZoomScale(1.0);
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
            const PopupMenuItem(value: 'docs', child: Text('Open / Documents')),
            const PopupMenuItem(value: 'find', child: Text('Find')),
            const PopupMenuItem(value: 'save', child: Text('Save Now')),
            const PopupMenuItem(value: 'replace', child: Text('Find & Replace')),
            const PopupMenuItem(value: 'select_all', child: Text('Select All')),
            const PopupMenuItem(value: 'word_count', child: Text('Word Count & Stats')),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'ui_theme',
              child: Text(_darkUi ? 'Light App Theme' : 'Dark App Theme'),
            ),
            PopupMenuItem(
              value: 'paper_theme',
              child: Text(_darkPaper ? 'White Paper Canvas' : 'Dark Paper Canvas'),
            ),
            PopupMenuItem(
              value: 'print_layout',
              child: Text(_printLayout
                  ? 'Mobile View (reflow)'
                  : 'Print Layout (A4 pages)'),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'zoom_in',
              child: Text('Zoom In (${(_zoomScale * 100).round()}%)'),
            ),
            const PopupMenuItem(value: 'zoom_out', child: Text('Zoom Out')),
            const PopupMenuItem(value: 'zoom_reset', child: Text('Reset Zoom (100%)')),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'export_docx', child: Text('Export & Share DOCX')),
            const PopupMenuItem(value: 'export_pdf', child: Text('Export & Share PDF')),
            const PopupMenuItem(value: 'export_txt', child: Text('Export & Share TXT')),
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
                    decoration: InputDecoration(
                      hintText: 'Find in document...',
                      isDense: true,
                      filled: true,
                      fillColor: textPrimary.withOpacity(0.06),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                      decoration: InputDecoration(
                        hintText: 'Replace with...',
                        isDense: true,
                        filled: true,
                        fillColor: textPrimary.withOpacity(0.06),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
  // CONTEXTUAL TOOLBAR
  // ---------------------------------------------------------------------------

  Widget _buildContextualBar(Color surfaceBg) {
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
            const Icon(Icons.opacity, size: 19),
            SizedBox(
              width: 132,
              child: Slider(
                min: 0,
                max: 1,
                divisions: 20,
                value: img.opacity.clamp(0.0, 1.0),
                onChangeStart: (_) => _recordUndoSnapshot(),
                onChanged: (value) {
                  setState(() => img.opacity = value);
                  _markDirty(scheduleStats: false);
                },
              ),
            ),
            SizedBox(
              width: 38,
              child: Text('${(img.opacity * 100).round()}%',
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
            ),
            IconButton(
              tooltip: 'Delete Image',
              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
              onPressed: () => _deleteBlock(img.id),
            ),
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
          ],
        );
      }
    }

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
              tooltip: 'Checkbox Options',
              icon: const Icon(Icons.check_box_outline_blank, size: 20),
              onPressed: () => _openTableCheckboxDialog(table, r, c),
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
              tooltip: 'Text Highlight',
              icon: const Icon(Icons.border_color, size: 20),
              onPressed: () => _openColorPickerSheet(isHighlight: true),
            ),
            IconButton(
              tooltip: 'Remove Highlight',
              icon: const Icon(Icons.format_color_reset, size: 20),
              onPressed: () => _applyInlineFormat(
                (style) => style.copyWith(highlightColorValue: null),
              ),
            ),
            IconButton(
              tooltip: 'Clear Formatting',
              icon: const Icon(Icons.format_clear, size: 20),
              onPressed: () => _applyInlineFormat((s) => s.cleared()),
            ),
            TextButton.icon(
              icon: const Icon(Icons.playlist_add_check, size: 17),
              label: Text(
                _selectedBlockIds.isEmpty
                    ? '+ ¶'
                    : '+ ¶ (${_selectedBlockIds.length})',
                style: const TextStyle(fontSize: 12),
              ),
              onPressed: _extendSelectionToNextParagraph,
            ),
            TextButton(
              onPressed: _selectAllBelow,
              child: const Text('All Below', style: TextStyle(fontSize: 12)),
            ),
            TextButton(
              onPressed: _selectAllDocument,
              child: const Text('All', style: TextStyle(fontSize: 12)),
            ),
          ],
          if (activeLink != null) ...[
            const VerticalDivider(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0969DA).withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.link, size: 15, color: Color(0xFF0969DA)),
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: Text(
                      activeLink,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF0969DA),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open', style: TextStyle(fontSize: 12)),
              onPressed: () => _launchExternalUrl(activeLink),
            ),
            TextButton.icon(
              icon: const Icon(Icons.edit, size: 16),
              label: const Text('Edit', style: TextStyle(fontSize: 12)),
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
        border: Border(bottom: BorderSide(color: Colors.grey.withOpacity(0.2))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: children),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // A4 / LETTER MULTI-PAGE CANVAS (Video-Style)
  // ---------------------------------------------------------------------------

  Widget _buildPagesColumn() =>
      (_isReadOnlyMode || _printLayout) ? _buildPrintLayoutColumn() : _buildContinuousColumn();

  /// Word-style mobile view: the whole document is one continuous page that
  /// is reflowed to the screen width. Pinch zoom changes the text size and
  /// reflows (no sideways scrolling). The real A4 page count is still
  /// computed so the page indicator / stats match what gets saved or printed.
  Widget _buildContinuousColumn() {
    final ps = _doc.pageSettings;
    final screenW = MediaQuery.of(context).size.width;
    final zoom = _zoomScale.clamp(_minZoom, _maxZoom).toDouble();
    // Real on-screen scale of the text. No transform: the page is as wide as
    // the screen and every size is multiplied by L.
    final double L = _baseTextScale * zoom;
    _layoutScale = L;
    _pageScale = L;
    _pageVirtualW = screenW / L;
    _pageVirtualH = _pageVirtualW / ps.aspectRatio;
    // Word-style mobile view: small margins that are the same on the screen at
    // every zoom level, so text always runs close to all four edges.
    const double sideMarginPx = 22.0;
    const double vertMarginPx = 14.0;
    _pageContentW = (screenW - 2 * sideMarginPx) / L;
    // Page count of the printed/saved document (A4 or Letter, real layout).
    _paginateBlocks(ps.logicalWidth);

    final pageBg = _darkPaper ? const Color(0xFF1F232A) : Colors.white;
    final breakColor = _darkPaper ? Colors.white24 : Colors.black26;

    _imageOverlays.clear();
    final children = <Widget>[];
    var chunk = <DocumentBlock>[];
    void flush() {
      if (chunk.isEmpty) return;
      children.addAll(_buildBlocksForPage(chunk));
      chunk = <DocumentBlock>[];
    }

    for (final block in _doc.blocks) {
      if (block is PageBreakBlock) {
        flush();
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(child: Divider(color: breakColor, height: 1)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('Page break',
                    style: TextStyle(fontSize: 10, color: breakColor)),
              ),
              Expanded(child: Divider(color: breakColor, height: 1)),
            ],
          ),
        ));
      } else {
        chunk.add(block);
      }
    }
    flush();
    final overlays = List<Widget>.of(_imageOverlays);

    final Widget page = Container(
      key: _pageKeys.putIfAbsent(0, () => GlobalKey()),
      width: screenW,
      constraints: BoxConstraints(minHeight: _pageVirtualH * L),
      color: pageBg,
      padding: const EdgeInsets.fromLTRB(
        sideMarginPx,
        vertMarginPx,
        sideMarginPx,
        vertMarginPx,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );

    return SizedBox(
      width: screenW,
      child: overlays.isEmpty
          ? page
          : Stack(clipBehavior: Clip.none, children: [page, ...overlays]),
    );
  }

  /// Print Layout: real A4/Letter pages (see the comments inside).
  Widget _buildPrintLayoutColumn() {
    final ps = _doc.pageSettings;
    final screenW = MediaQuery.of(context).size.width;
    final zoom = _zoomScale.clamp(_minZoom, _maxZoom).toDouble();

    // The page layout is the REAL A4/Letter page (595pt wide), so line breaks
    // and the page count match Word/WPS (a 6-page document stays 6 pages).
    //  * zoom 1.0   : page fitted to the screen width.
    //  * zoom > 1.0 : the same page is just magnified (scroll sideways); text
    //                 does not reflow, so the page count never changes.
    //  * zoom < 1.0 : the page is laid out wider so it still fills the screen
    //                 (reflow), like the Word app's zoom-out.
    // Sizes are real pixels (document points x L): no scaling transform.
    final double L = screenW * zoom / ps.logicalWidth;
    _layoutScale = L;
    _pageScale = L;
    final virtualW = ps.logicalWidth / math.min(zoom, 1.0); // layout units
    final displayW = virtualW * L; // == screenW * max(zoom, 1)
    final virtualPageH = virtualW / ps.aspectRatio;
    _pageVirtualW = virtualW;
    _pageVirtualH = virtualPageH;
    _pageContentW = virtualW - ps.marginLeft - ps.marginRight;
    final pages = _paginateBlocks(virtualW);

    final pageBg = _darkPaper ? const Color(0xFF1F232A) : Colors.white;

    Widget buildPage(int p) {
      _imageOverlays.clear();
      final blockWidgets = _buildBlocksForPage(pages[p], atPageTop: p > 0);
      final overlays = List<Widget>.of(_imageOverlays);
      final Widget pageWidget = Container(
        key: _pageKeys.putIfAbsent(p, () => GlobalKey()),
        width: displayW,
        constraints: BoxConstraints(minHeight: virtualPageH * L),
        // Edge-to-edge page: no border, radius or shadow.
        color: pageBg,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            ps.marginLeft * L,
            ps.marginTop * L,
            ps.marginRight * L,
            ps.marginBottom * L,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...blockWidgets,
                ],
              ),
              Padding(
                padding: EdgeInsets.only(top: _s(16)),
                child: _buildHeaderFooterArea(
                  isHeader: false,
                  pageNum: p + 1,
                  totalPages: pages.length,
                ),
              ),
            ],
          ),
        ),
      );
      // Keep the header in a fixed page-top band instead of placing it
      // inside the body-margin padding. This matches the physical PDF header
      // position and prevents body content from pushing the header downward.
      final headerOverlay = Positioned(
        top: _s(6),
        left: ps.marginLeft * L,
        right: ps.marginRight * L,
        child: _buildHeaderFooterArea(
          isHeader: true,
          pageNum: p + 1,
          totalPages: pages.length,
        ),
      );
      return Stack(
        clipBehavior: Clip.none,
        children: [pageWidget, headerOverlay, ...overlays],
      );
    }

    final column = SizedBox(
      width: displayW,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int p = 0; p < pages.length; p++) ...[
            buildPage(p),
            if (p < pages.length - 1) const SizedBox(height: _pageGap),
          ],
        ],
      ),
    );
    if (displayW <= screenW + 0.5) return column;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      controller: _horizontalScrollController,
      child: column,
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

    final isEmpty = config.text.trim().isEmpty && !showNumHere;

    final textAlign = switch (config.alignment) {
      TextAlignOption.center => TextAlign.center,
      TextAlignOption.right => TextAlign.right,
      TextAlignOption.justify => TextAlign.justify,
      TextAlignOption.left => TextAlign.left,
    };

    final mutedColor = _darkPaper ? Colors.white54 : Colors.black54;
    final pageText = showNumHere ? '$pageNum / $totalPages' : '';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _isReadOnlyMode ? null : () => _openHeaderFooterDialog(isHeader: isHeader),
      child: Container(
        constraints: BoxConstraints(minHeight: _s(isEmpty ? 26 : 18)),
        padding: EdgeInsets.symmetric(vertical: _s(3)),
        child: Row(
          children: [
            if (showNumHere && posName.endsWith('Left'))
              Text(pageText, style: TextStyle(fontSize: _s(10), color: mutedColor)),
            Expanded(
              child: Text(
                config.text,
                textAlign: textAlign,
                style: TextStyle(
                  fontSize: config.fontSize * _layoutScale,
                  fontWeight: config.bold ? FontWeight.bold : FontWeight.normal,
                  fontStyle: config.italic ? FontStyle.italic : FontStyle.normal,
                  color: config.colorValue != null
                      ? Color(config.colorValue!)
                      : mutedColor,
                ),
              ),
            ),
            if (showNumHere && posName.endsWith('Center'))
              Text(pageText, style: TextStyle(fontSize: _s(10), color: mutedColor)),
            if (showNumHere && posName.endsWith('Right'))
              Text(pageText, style: TextStyle(fontSize: _s(10), color: mutedColor)),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildBlocksForPage(List<DocumentBlock> pageBlocks,
      {bool atPageTop = false}) {
    final widgets = <Widget>[];
    final numberedCounters = <int, int>{};

    for (int i = 0; i < pageBlocks.length; i++) {
      final block = pageBlocks[i];

      if (block is ImageBlock &&
          (block.wrapMode == ImageWrapMode.squareLeft ||
              block.wrapMode == ImageWrapMode.squareRight) &&
          i + 1 < pageBlocks.length &&
          pageBlocks[i + 1] is ParagraphBlock) {
        final nextPara = pageBlocks[i + 1] as ParagraphBlock;
        final imgWidget = _buildImageWidget(block, maxWidthOverride: 120);
        final paraWidget = _buildParagraphWidget(nextPara, numberedCounters);
        widgets.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: block.wrapMode == ImageWrapMode.squareLeft
                ? [imgWidget, SizedBox(width: _s(10)), Expanded(child: paraWidget)]
                : [Expanded(child: paraWidget), SizedBox(width: _s(10)), imgWidget],
          ),
        );
        i++;
        continue;
      }

      if (block is ParagraphBlock) {
        if (block.attributes.listType != ListType.numbered) {
          numberedCounters.clear();
        }
        widgets.add(_buildParagraphWidget(block, numberedCounters,
            atPageTop: atPageTop && i == 0));
      } else if (block is ImageBlock) {
        numberedCounters.clear();
        widgets.add(_withSelectAllTint(_buildImageWidget(block)));
      } else if (block is TableBlock) {
        numberedCounters.clear();
        widgets.add(_withSelectAllTint(_buildTableWidget(block)));
      }
    }
    return widgets;
  }

  /// While "Select all" is active, tables and images get the same selection
  /// tint as the paragraphs, so the whole document visibly looks selected.
  Widget _withSelectAllTint(Widget child) {
    if (!_allBlocksSelected) return child;
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              color: Theme.of(context).colorScheme.primary.withOpacity(0.24),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildParagraphWidget(
    ParagraphBlock block,
    Map<int, int> numberedCounters, {
    bool atPageTop = false,
  }) {
    final ctrl = _blockControllers[block.id];
    final focus = _blockFocusNodes[block.id];
    if (ctrl == null || focus == null) return const SizedBox.shrink();
    ctrl.textScale = _layoutScale;

    final attrs = block.attributes;
    final bool isRtl = _textIsRtl(block.plainText);
    final align = switch (attrs.alignment) {
      TextAlignOption.center => TextAlign.center,
      TextAlignOption.right => TextAlign.right,
      TextAlignOption.justify => TextAlign.justify,
      // Default (left) alignment follows the paragraph direction, so Urdu
      // starts at the right edge like in Word.
      TextAlignOption.left => isRtl ? TextAlign.right : TextAlign.left,
    };

    final paperTextColor = _darkPaper ? Colors.white : Colors.black87;
    final baseParaStyle = RichBlockEditingController.baseStyleForParagraph(
      attrs,
      isDarkCanvas: _darkPaper,
      scale: _layoutScale,
    );
    final double prefixFontSize =
        (block.runs.isNotEmpty && block.runs.first.style.fontSize != null)
            ? _s(block.runs.first.style.fontSize!)
            : (baseParaStyle.fontSize ?? _s(12.5));

    Widget? leadingPrefix;
    if (attrs.listType == ListType.bullet) {
      final bullets = ['•', '◦', '▪'];
      final symbol =
          attrs.bulletSymbol ?? bullets[attrs.listLevel % bullets.length];
      leadingPrefix = Padding(
        padding: EdgeInsets.only(right: _s(8), top: _s(1.5)),
        child: Text(
          symbol,
          style: TextStyle(
            fontSize: prefixFontSize,
            height: attrs.lineSpacing,
            fontWeight: FontWeight.bold,
            color: paperTextColor,
          ),
        ),
      );
    } else if (attrs.listType == ListType.numbered) {
      final lvl = attrs.listLevel;
      numberedCounters[lvl] = (numberedCounters[lvl] ?? 0) + 1;
      final count = numberedCounters[lvl]!;
      final fmt = attrs.numberingFormat ??
          (lvl == 0 ? '1.' : (lvl == 1 ? 'a.' : 'i.'));
      final label = _formatNumberingLabel(count, fmt);
      leadingPrefix = Padding(
        padding: EdgeInsets.only(right: _s(8), top: _s(1.5)),
        child: Text(
          label,
          style: TextStyle(
            fontSize: prefixFontSize,
            height: attrs.lineSpacing,
            fontWeight: FontWeight.w500,
            color: paperTextColor,
          ),
        ),
      );
    } else if (attrs.listType == ListType.checklist) {
      leadingPrefix = GestureDetector(
        onTap: _isReadOnlyMode
            ? null
            : () {
                _recordUndoSnapshot();
                setState(() {
                  block.attributes = attrs.copyWith(isChecked: !attrs.isChecked);
                });
                _markDirty();
              },
        child: Padding(
          padding: EdgeInsets.only(
            right: _s(8),
            top: _s(1.5) + math.max(0.0, (prefixFontSize - _s(16)) * 0.25),
          ),
          child: Icon(
            attrs.isChecked ? Icons.check_box : Icons.check_box_outline_blank,
            size: _s(17),
            color: attrs.isChecked ? Theme.of(context).colorScheme.primary : Colors.grey,
          ),
        ),
      );
    }

    final totalLeftIndent = attrs.indentLeft + (attrs.listLevel * 20.0);
    final isQuote = attrs.styleType == ParagraphStyleType.quote;
    final isCode = attrs.styleType == ParagraphStyleType.code;
    final Color quoteLine = _darkPaper
        ? const Color(0xFF79B8FF)
        : const Color(0xFF1F4E79);

    return RepaintBoundary(
      key: _blockKeys[block.id],
      child: Container(
        margin: EdgeInsets.only(
          // Like Word, space-before is dropped at the top of a page.
          top: atPageTop ? 0.0 : _s(attrs.spaceBefore),
          bottom: _s(attrs.spaceAfter),
          left: _s(totalLeftIndent + (isQuote ? 28.0 : 0.0)),
          right: _s(isQuote ? 28.0 : 0.0),
        ),
        padding: isQuote
            ? EdgeInsets.symmetric(
                vertical: _s(attrs.intenseQuote ? 8 : 3))
            : isCode
                ? EdgeInsets.all(_s(8))
                : EdgeInsets.zero,
        decoration: BoxDecoration(
          color: (_allBlocksSelected || _selectedBlockIds.contains(block.id))
              ? Theme.of(context).colorScheme.primary.withOpacity(0.24)
              : isCode
                  ? (_darkPaper ? const Color(0xFF161920) : const Color(0xFFF6F8FA))
                  : null,
          border: (isQuote && attrs.intenseQuote)
              ? Border(
                  top: BorderSide(color: quoteLine, width: _s(1)),
                  bottom: BorderSide(color: quoteLine, width: _s(1)),
                )
              : null,
          borderRadius: isCode ? BorderRadius.circular(6) : null,
        ),
        child: Builder(
          builder: (context) {
            final fieldWidget = Focus(
              onKeyEvent: (_, event) {
                if (!_isReadOnlyMode &&
                    _xActive &&
                    event is KeyDownEvent &&
                    (event.logicalKey == LogicalKeyboardKey.backspace ||
                        event.logicalKey == LogicalKeyboardKey.delete)) {
                  _recordUndoSnapshot();
                  _deleteCrossRangeCore();
                  _markDirty();
                  setState(() {});
                  return KeyEventResult.handled;
                }
                if (!_isReadOnlyMode &&
                    event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.backspace &&
                    ctrl.selection.isCollapsed &&
                    ctrl.selection.baseOffset == 0) {
                  _handleBackspaceAtStart(block);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextSelectionTheme(
                data: Theme.of(context).textSelectionTheme.copyWith(
                      selectionColor: _xActive ? Colors.transparent : null,
                    ),
                child: TextField(
                controller: ctrl,
                focusNode: focus,
                readOnly: _isReadOnlyMode,
                selectionControls: _selControls,
                showCursor: _xActive ? false : null,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                textAlign: align,
                textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                scrollPadding: const EdgeInsets.only(bottom: 120, top: 40),
                enableInteractiveSelection: true,
                // Use Flutter's platform-adaptive selection controls.
                // Keep handle movement responsive on Android.
                dragStartBehavior: DragStartBehavior.down,
                style: baseParaStyle,
                contextMenuBuilder: _paragraphContextMenu,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: _s(1.5)),
                  hintText: _doc.blocks.length == 1 && block.isEmpty && !_isReadOnlyMode
                      ? 'Start typing your document...'
                      : null,
                  hintStyle: TextStyle(
                    color: _darkPaper ? Colors.white30 : Colors.black26,
                  ),
                ),
                onChanged: (val) => _handleParagraphChanged(block, val),
                onTap: () {
                  _clearCrossSelection(collapseNative: false);
                  setState(() {
                    _activeBlockId = block.id;
                    _selectedImageBlockId = null;
                    _selectedTableBlockId = null;
                    _allBlocksSelected = false;
      _selectedBlockIds.clear();
                  });
                  _maybeOpenLinkAtCaret(block, ctrl);
                },
              ),
              ),
            );

            final bool attachPrefixInline = leadingPrefix != null &&
                (attrs.alignment == TextAlignOption.center ||
                    attrs.alignment == TextAlignOption.right);
            if (attachPrefixInline) {
              return Align(
                alignment: attrs.alignment == TextAlignOption.center
                    ? Alignment.center
                    : Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    leadingPrefix!,
                    Flexible(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: _s(24)),
                        child: IntrinsicWidth(child: fieldWidget),
                      ),
                    ),
                  ],
                ),
              );
            }

            final quoteField = isQuote
                ? Stack(
                    clipBehavior: Clip.none,
                    children: [
                      fieldWidget,
                      Positioned(
                        left: -_s(24),
                        top: -_s(11),
                        child: IgnorePointer(
                          child: Text(
                            '“',
                            style: TextStyle(
                              fontSize: _s(27),
                              height: 1,
                              color: quoteLine,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: -_s(24),
                        bottom: -_s(13),
                        child: IgnorePointer(
                          child: Text(
                            '”',
                            style: TextStyle(
                              fontSize: _s(27),
                              height: 1,
                              color: quoteLine,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : fieldWidget;

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (leadingPrefix != null) leadingPrefix!,
                Expanded(child: quoteField),
              ],
            );
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // IMAGE WIDGET WITH RESIZE HANDLES
  // ---------------------------------------------------------------------------

  /// Widest an image may be: the text area of the page at the current zoom.
  double _imageMaxWidth() {
    return math.max(60.0, _pageContentW);
  }

  double _clampRange(double v, double lo, double hi) =>
      lo > hi ? 0.0 : v.clamp(lo, hi).toDouble();

  /// How far (in layout units) the image's offset may go while it stays
  /// inside the page: measured from the placeholder that holds its place.
  _ImageBounds? _imageBounds(ImageBlock img, double shownW, double shownH) {
    final RenderObject? ro = _blockKeys[img.id]?.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.attached) return null;
    RenderStack? stack;
    RenderObject? p = ro.parent;
    while (p != null) {
      if (p is RenderStack) {
        stack = p;
        break;
      }
      p = p.parent;
    }
    if (stack == null || !stack.hasSize) return null;
    final double L = _layoutScale <= 0 ? 1.0 : _layoutScale;
    final Offset tl = ro.localToGlobal(Offset.zero, ancestor: stack);
    final double sidePx =
        math.max(0.0, (stack.size.width - _pageContentW * L) / 2);
    // All results are in document units (pixels / _layoutScale).
    return _ImageBounds(
      minX: (sidePx - tl.dx) / L,
      maxX: (stack.size.width - sidePx - shownW * L - tl.dx) / L,
      minY: -tl.dy / L,
      maxY: (stack.size.height - shownH * L - tl.dy) / L,
    );
  }

  /// Pulls an image back inside the page (after resize / zoom changes).
  void _reclampImage(ImageBlock img) {
    if (!mounted) return;
    final double ratio = img.aspectRatio > 0 ? img.aspectRatio : 1.0;
    final double shownW = math.min(img.width, _imageMaxWidth());
    final b = _imageBounds(img, shownW, shownW / ratio);
    if (b == null) return;
    final nx = _clampRange(img.offsetX, b.minX, b.maxX);
    final ny = _clampRange(img.offsetY, b.minY, b.maxY);
    if (nx != img.offsetX || ny != img.offsetY) {
      setState(() {
        img.offsetX = nx;
        img.offsetY = ny;
      });
    }
  }

  /// In the text flow an image is only a placeholder that reserves its space;
  /// the picture itself is added to [_imageOverlays] and painted above the
  /// text, following the placeholder. This lets it be dragged freely.
  Widget _buildImageWidget(ImageBlock img, {double? maxWidthOverride}) {
    final isSelected = !_isReadOnlyMode && _selectedImageBlockId == img.id;
    final align = switch (img.alignment) {
      ImageAlignment.left => Alignment.centerLeft,
      ImageAlignment.right => Alignment.centerRight,
      ImageAlignment.center => Alignment.center,
    };
    final double ratio = img.aspectRatio > 0 ? img.aspectRatio : 1.0;
    final double maxW = maxWidthOverride ?? _imageMaxWidth();
    final double displayW = math.min(img.width, maxW);
    final double displayH = displayW / ratio;
    final link = _imageLinks.putIfAbsent(img.id, () => LayerLink());

    _imageOverlays.add(KeyedSubtree(
      key: ValueKey('img_overlay_${img.id}'),
      child: _buildFloatingImage(img, link, displayW, displayH, isSelected),
    ));

    return Align(
      alignment: align,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: _s(8)),
        child: CompositedTransformTarget(
          link: link,
          child: SizedBox(
            key: _blockKeys[img.id],
            width: displayW * _layoutScale,
            height: displayH * _layoutScale,
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingImage(
    ImageBlock img,
    LayerLink link,
    double displayW,
    double displayH,
    bool isSelected,
  ) {
    final primary = Theme.of(context).colorScheme.primary;
    final double ratio = img.aspectRatio > 0 ? img.aspectRatio : 1.0;
    final double L = _layoutScale <= 0 ? 1.0 : _layoutScale;
    final double pw = displayW * L; // on-screen size in pixels
    final double ph = displayH * L;

    void resizeTo(double w) {
      setState(() {
        final nw = w.clamp(60.0, _imageMaxWidth()).toDouble();
        img.width = nw;
        img.height = nw / ratio;
      });
      _markDirty(scheduleStats: false);
      WidgetsBinding.instance.addPostFrameCallback((_) => _reclampImage(img));
    }

    void moveBy(Offset d) {
      setState(() {
        double nx = img.offsetX + d.dx;
        double ny = img.offsetY + d.dy;
        final b = _imageBounds(img, displayW, displayH);
        if (b != null) {
          nx = _clampRange(nx, b.minX, b.maxX);
          ny = _clampRange(ny, b.minY, b.maxY);
        }
        img.offsetX = nx;
        img.offsetY = ny;
      });
      _markDirty(scheduleStats: false);
    }

    Widget roundButton(IconData icon, VoidCallback onTap, {Color? bg}) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: bg ?? Colors.black.withOpacity(0.72),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.5),
          ),
          child: Icon(icon, size: 18, color: Colors.white),
        ),
      );
    }

    final Widget content = Container(
      width: pw,
      height: ph,
      // Painted on top, so the selection border never changes the layout.
      foregroundDecoration: isSelected
          ? BoxDecoration(border: Border.all(color: primary, width: 2))
          : null,
      child: Stack(
        children: [
          Opacity(
            opacity: img.opacity.clamp(0.0, 1.0),
            child: Image.memory(
            img.bytes,
            width: pw,
            height: ph,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => Container(
              width: 140,
              height: 90,
              color: Colors.grey.shade300,
              child: const Center(child: Icon(Icons.broken_image)),
            ),
            ),
          ),
          if (isSelected)
            Positioned(
              top: 6,
              left: 4,
              right: 4,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      roundButton(Icons.remove, () => resizeTo(img.width * 0.85)),
                      roundButton(Icons.add, () => resizeTo(img.width * 1.15)),
                      roundButton(
                        Icons.delete_outline,
                        () => _deleteBlock(img.id),
                        bg: Colors.red.shade600,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (isSelected)
            Positioned(
              right: 2,
              bottom: 2,
              child: _immediateDrag(
                onBegin: _recordUndoSnapshot,
                onMove: (d) => resizeTo(img.width + d.dx),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(
                    Icons.open_in_full,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    Widget tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_isReadOnlyMode) {
          _previewImageDialog(img);
          return;
        }
        FocusScope.of(context).unfocus();
        setState(() {
          _selectedImageBlockId = img.id;
          _selectedTableBlockId = null;
          _activeBlockId = null;
        });
      },
      child: content,
    );

    if (!_isReadOnlyMode) {
      // Press and hold the image, then drag it anywhere. A quick swipe still
      // scrolls the page, so reading is never disturbed.
      tappable = _holdAndDrag(
        onBegin: () {
          HapticFeedback.selectionClick();
          FocusScope.of(context).unfocus();
          _recordUndoSnapshot();
          setState(() {
            _selectedImageBlockId = img.id;
            _selectedTableBlockId = null;
            _activeBlockId = null;
          });
        },
        onMove: moveBy,
        child: tappable,
      );
    }

    return CompositedTransformFollower(
      link: link,
      showWhenUnlinked: false,
      offset: Offset(img.offsetX * L, img.offsetY * L),
      child: tappable,
    );
  }

  /// Long-press-then-drag (see [_immediateDrag] for the plain variant).
  Widget _holdAndDrag({
    required Widget child,
    required void Function(Offset deltaInPageUnits) onMove,
    VoidCallback? onBegin,
    VoidCallback? onFinish,
  }) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        DelayedMultiDragGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<
                DelayedMultiDragGestureRecognizer>(
          () => DelayedMultiDragGestureRecognizer(
            delay: const Duration(milliseconds: 280),
          ),
          (DelayedMultiDragGestureRecognizer recognizer) {
            recognizer.onStart = (Offset position) {
              if (_imageDragActive) return null;
              _imageDragActive = true;
              onBegin?.call();
              return _ImmediateDrag(
                (DragUpdateDetails d) {
                  final scale = _pageScale <= 0 ? 1.0 : _pageScale;
                  onMove(d.delta / scale);
                },
                () {
                  _imageDragActive = false;
                  _markDirty(scheduleStats: false);
                  onFinish?.call();
                },
              );
            };
          },
        ),
      },
      child: child,
    );
  }

  /// A drag that starts winning as soon as the finger moves, ahead of the
  /// surrounding scroll views. [onMove] receives the movement in page units.
  Widget _immediateDrag({
    required Widget child,
    required void Function(Offset deltaInPageUnits) onMove,
    VoidCallback? onBegin,
    VoidCallback? onFinish,
  }) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        ImmediateMultiDragGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<
                ImmediateMultiDragGestureRecognizer>(
          () => ImmediateMultiDragGestureRecognizer(),
          (ImmediateMultiDragGestureRecognizer recognizer) {
            recognizer.onStart = (Offset position) {
              // One finger drives the drag; a second finger is left to the
              // page-level pinch zoom.
              if (_imageDragActive) return null;
              _imageDragActive = true;
              onBegin?.call();
              return _ImmediateDrag(
                (DragUpdateDetails d) {
                  final scale = _pageScale <= 0 ? 1.0 : _pageScale;
                  onMove(d.delta / scale);
                },
                () {
                  _imageDragActive = false;
                  _markDirty(scheduleStats: false);
                  onFinish?.call();
                },
              );
            };
          },
        ),
      },
      child: child,
    );
  }

  void _resizeImage(ImageBlock img, double factor) {
    _recordUndoSnapshot();
    setState(() {
      img.width = (img.width * factor).clamp(60.0, _imageMaxWidth()).toDouble();
      img.height = img.width / (img.aspectRatio > 0 ? img.aspectRatio : 1.0);
    });
    _markDirty(scheduleStats: false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reclampImage(img));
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
    final Color bColor = _adaptTextColorForCanvas(
      Color(table.borderColorValue),
      darkCanvas: _darkPaper,
    );
    final side = BorderSide(color: bColor, width: 1);
    final contentPx = math.max(80.0, _pageContentW * _layoutScale);
    final availH = MediaQuery.of(context).size.height * 0.5;
    _tableRowMinH = (availH / math.max(1, table.rows))
        .clamp(_s(20), _s(36))
        .toDouble();

    return Container(
      width: contentPx,
      margin: EdgeInsets.symmetric(vertical: _s(8)),
      decoration: table.borderStyle == TableBorderStyle.outer
          ? BoxDecoration(border: Border.fromBorderSide(side))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int r = 0; r < table.rows; r++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int c = 0; c < table.cols; c++)
                    if (!table.cells[r][c].isMergedPlaceholder)
                      Expanded(
                        flex: math.max(1, table.cells[r][c].colSpan),
                        child: Container(
                          decoration: BoxDecoration(
                            border: switch (table.borderStyle) {
                              TableBorderStyle.all => Border(
                                  left: c == 0 ? side : BorderSide.none,
                                  right: side,
                                  top: r == 0 ? side : BorderSide.none,
                                  bottom: side,
                                ),
                              TableBorderStyle.outer => Border(
                                  left: c == 0 ? side : BorderSide.none,
                                  right: c + math.max(1, table.cells[r][c].colSpan) >= table.cols
                                      ? side
                                      : BorderSide.none,
                                  top: r == 0 ? side : BorderSide.none,
                                  bottom: r == table.rows - 1
                                      ? side
                                      : BorderSide.none,
                                ),
                              TableBorderStyle.horizontal => Border(
                                  top: r == 0 ? side : BorderSide.none,
                                  bottom: side,
                                ),
                              TableBorderStyle.none => null,
                            },
                          ),
                          constraints: BoxConstraints(minHeight: _tableRowMinH),
                          child: _buildTableCellWidget(table, r, c),
                        ),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTableCellWidget(TableBlock table, int r, int c) {
    final cell = table.cells[r][c];
    if (cell.isMergedPlaceholder) return const SizedBox.shrink();

    final key = '${table.id}:$r:$c';
    final ctrl = _tableCellControllers.putIfAbsent(
      key,
      () => TextEditingController(text: cell.plainText),
    );
    if (ctrl.text != cell.plainText) ctrl.text = cell.plainText;
    final focus = _tableCellFocusNodes.putIfAbsent(key, () => FocusNode());

    final bool cellRtl = _textIsRtl(cell.plainText);
    final cellAlign = switch (cell.alignment) {
      TextAlignOption.center => TextAlign.center,
      TextAlignOption.right => TextAlign.right,
      TextAlignOption.justify => TextAlign.justify,
      TextAlignOption.left => cellRtl ? TextAlign.right : TextAlign.left,
    };

    final style = cell.runs.isNotEmpty
        ? cell.runs.first.style
        : const TextStyleAttributes();

    void selectThisCell() {
      if (_selectedTableBlockId == table.id &&
          _selectedTableRow == r &&
          _selectedTableCol == c &&
          _selectedImageBlockId == null &&
          _activeBlockId == null &&
          !_allBlocksSelected) {
        return;
      }
      setState(() {
        _selectedTableBlockId = table.id;
        _selectedTableRow = r;
        _selectedTableCol = c;
        _selectedImageBlockId = null;
        _activeBlockId = null;
        _allBlocksSelected = false;
        _selectedBlockIds.clear();
      });
    }

    // After the keyboard has opened, scroll so the tapped cell sits in the
    // upper part of the visible area (clear of keyboard + bottom panels).
    void ensureCellVisibleAboveKeyboard() {
      for (final ms in const [140, 380, 720]) {
        Future.delayed(Duration(milliseconds: ms), () {
          if (!mounted || !focus.hasFocus) return;
          final ctx = focus.context;
          if (ctx != null && ctx.mounted) {
            Scrollable.ensureVisible(
              ctx,
              alignment: 0.3,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
            );
          }
        });
      }
    }

    final double fs = (style.fontSize ?? 12) * _layoutScale;
    final double vPad = math.max(_s(2), (_tableRowMinH - fs * 1.25) / 2);

    // The TextField fills the whole cell, so every tap goes through Flutter's
    // normal text-field path (caret at the tap, keyboard opens once and stays
    // open when moving to the next cell). No extra gesture layer, no manual
    // keyboard commands, no highlight on the tapped cell.
    return Container(
      color: cell.backgroundColorValue != null
          ? Color(cell.backgroundColorValue!)
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (cell.checkboxEnabled && !cell.checkboxAfterText)
            _buildTableCellCheckbox(cell),
          Expanded(
            child: TextField(
        key: ValueKey('tbl_cell_${table.id}_${r}_$c'),
        controller: ctrl,
        focusNode: focus,
        readOnly: _isReadOnlyMode,
        maxLines: null,
        minLines: 1,
        textAlign: cellAlign,
        textDirection: cellRtl ? TextDirection.rtl : TextDirection.ltr,
        scrollPadding: const EdgeInsets.only(bottom: 220, top: 60),
        style: TextStyle(
          fontSize: fs,
          fontWeight: style.bold ? FontWeight.bold : FontWeight.normal,
          fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
          fontFamily: style.fontFamily,
          color: style.colorValue != null
              ? _adaptTextColorForCanvas(Color(style.colorValue!),
                  darkCanvas: _darkPaper)
              : (_darkPaper ? Colors.white : Colors.black),
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: _s(6),
            vertical: vPad,
          ),
        ),
        onTap: () {
          if (_isReadOnlyMode) return;
          selectThisCell();
          ensureCellVisibleAboveKeyboard();
        },
        onChanged: (val) {
          _recordUndoSnapshot(coalesceTyping: true);
          cell.runs = [TextRun(text: val, style: style)];
          _markDirty();
        },
            ),
          ),
          if (cell.checkboxEnabled && cell.checkboxAfterText)
            _buildTableCellCheckbox(cell),
        ],
      ),
    );
  }

  Widget _buildTableCellCheckbox(TableCellData cell) {
    final style = cell.checkboxStyle;
    final isMini = style == TableCheckboxStyle.miniTask ||
        style == TableCheckboxStyle.taskList;
    final isCircular = style == TableCheckboxStyle.circular;
    final isFilled = style == TableCheckboxStyle.filled;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _s(3)),
      child: Transform.scale(
        scale: isMini ? 0.65 : 0.85,
        child: Checkbox(
          value: cell.checkboxChecked,
          shape: isCircular ? const CircleBorder() : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(isFilled ? 3 : 2),
          ),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          fillColor: isFilled
              ? WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Theme.of(context).colorScheme.primary
                      : null,
                )
              : null,
          onChanged: _isReadOnlyMode
              ? null
              : (checked) {
                  _recordUndoSnapshot();
                  setState(() => cell.checkboxChecked = checked ?? false);
                  _markDirty();
                },
        ),
      ),
    );
  }

  void _openTableCheckboxDialog(TableBlock table, int row, int col) {
    final target = table.cells[row][col];
    var selectedStyle = target.checkboxStyle;
    var placeAfterText = target.checkboxAfterText;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Checkbox Options'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Choose checkbox style',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                ...[
                  (TableCheckboxStyle.standard, 'Standard', Icons.check_box_outlined),
                  (TableCheckboxStyle.miniTask, 'Mini Task', Icons.task_alt_outlined),
                  (TableCheckboxStyle.circular, 'Circular', Icons.radio_button_unchecked),
                  (TableCheckboxStyle.filled, 'Filled', Icons.check_box),
                  (TableCheckboxStyle.taskList, 'Task List', Icons.playlist_add_check),
                ].map((option) => RadioListTile<TableCheckboxStyle>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: option.$1,
                      groupValue: selectedStyle,
                      title: Text(option.$2),
                      secondary: Icon(option.$3, size: 21),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedStyle = value);
                        }
                      },
                    )),
                const Divider(),
                const Text('Position',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                RadioListTile<bool>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: false,
                  groupValue: placeAfterText,
                  title: const Text('Left side'),
                  secondary: const Icon(Icons.align_horizontal_left),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => placeAfterText = value);
                    }
                  },
                ),
                RadioListTile<bool>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: true,
                  groupValue: placeAfterText,
                  title: const Text('Right side'),
                  secondary: const Icon(Icons.align_horizontal_right),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => placeAfterText = value);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            if (target.checkboxEnabled)
              TextButton(
                onPressed: () {
                  _recordUndoSnapshot();
                  setState(() {
                    target.checkboxEnabled = false;
                    target.checkboxChecked = false;
                    target.checkboxAfterText = false;
                    target.checkboxStyle = TableCheckboxStyle.standard;
                  });
                  _markDirty();
                  Navigator.pop(dialogContext);
                },
                child: const Text('Remove'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                _recordUndoSnapshot();
                setState(() {
                  target.checkboxEnabled = true;
                  target.checkboxStyle = selectedStyle;
                  target.checkboxAfterText = placeAfterText;
                });
                _markDirty();
                Navigator.pop(dialogContext);
              },
              child: Text(target.checkboxEnabled ? 'Apply' : 'Insert'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // MODERNIZED BOTTOM TOOLBAR (Darsnexa Pill UI)
  // ---------------------------------------------------------------------------

  Widget _buildModernBottomToolbar(Color chromeBg) {
    final activePara = _findParagraph(_activeBlockId);
    final attrs = activePara?.attributes ?? const ParagraphAttributes();
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      decoration: BoxDecoration(
        color: chromeBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: primary.withOpacity(_darkUi ? 0.18 : 0.10)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(_darkUi ? 0.32 : 0.07),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 7),
              child: Row(
                children: [
                  _modernCategoryChip(
                      ToolbarCategory.text, 'Text', null, _kGradBrand),
                  _modernCategoryChip(ToolbarCategory.paragraph, 'Paragraph',
                      const Icon(Icons.edit_note_rounded), _kGradTeal),
                  _modernCategoryChip(ToolbarCategory.insert, 'Insert',
                      const Icon(Icons.add_photo_alternate_rounded), _kGradSunset),
                  _modernCategoryChip(ToolbarCategory.document, 'Layout',
                      const Icon(Icons.space_dashboard_rounded), _kGradOcean),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Tooltip(
                      message: 'Paste',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(15),
                          onTap: _pasteAtCursor,
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(15),
                              color: _darkUi
                                  ? const Color(0xFF2B2F3A)
                                  : const Color(0xFFEFEAFF),
                              boxShadow: [
                                BoxShadow(
                                  color: _kGradBrand.first.withOpacity(0.28),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Center(
                              child: _GradientMask(
                                colors: _kGradBrand,
                                child: Icon(Icons.content_paste_rounded,
                                    size: 24, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: theme.dividerColor.withOpacity(0.55)),
            SizedBox(
              height: 58,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: switch (_toolbarCategory) {
                    ToolbarCategory.text => _buildTextToolbarActions(),
                    ToolbarCategory.paragraph =>
                      _buildParagraphToolbarActions(attrs),
                    ToolbarCategory.insert => _buildInsertToolbarActions(),
                    ToolbarCategory.document => _buildDocumentToolbarActions(),
                  },
                ),
              ),
            )
          ],
        ),
      ),
    );
  }

  Widget _modernCategoryChip(
    ToolbarCategory cat,
    String label,
    Widget? icon,
    List<Color> iconGradient,
  ) {
    final selected = _toolbarCategory == cat;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    Widget? iconWidget;
    if (icon != null) {
      final white = IconTheme(
        data: const IconThemeData(size: 19, color: Colors.white),
        child: icon,
      );
      iconWidget = selected
          ? white
          : _GradientMask(colors: iconGradient, child: white);
    }
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _toolbarCategory = cat),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(minHeight: 43),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: selected
                  ? const LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: _kGradPill,
                    )
                  : null,
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: _kGradPill.first.withOpacity(0.38),
                        blurRadius: 14,
                        offset: const Offset(0, 5),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (iconWidget != null) ...[
                  iconWidget,
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected
                          ? Colors.white
                          : onSurface.withOpacity(0.80),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolbarIconButton({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    bool selected = false,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 38, height: 38),
      style: IconButton.styleFrom(
        backgroundColor:
            selected ? primary.withOpacity(0.14) : Colors.transparent,
        foregroundColor: selected ? primary : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: _GradientMask(
        colors: _kGradBrand,
        child: Icon(icon, size: 21, color: Colors.white),
      ),
      onPressed: onPressed,
    );
  }

  Widget _buildTextQuickFormatRow() {
    final s = _activeTypingStyle;
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final muted = onSurface.withOpacity(0.74);

    Widget tool({
      required String tooltip,
      required Widget child,
      required VoidCallback onPressed,
      bool selected = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(left: 2),
        child: Material(
          color: selected ? primary.withOpacity(0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: Tooltip(
              message: tooltip,
              child: SizedBox(
                width: 40,
                height: 44,
                child: Center(child: child),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: Material(
            color: onSurface.withOpacity(_darkUi ? 0.10 : 0.06),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _openFontSheet,
              child: Container(
                height: 44,
                padding: const EdgeInsets.only(left: 14, right: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_kFontLabels[s.fontFamily] ?? s.fontFamily ?? 'Default'}'
                        ' \u2022 ${(s.fontSize ?? 12.5).round()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                    ),
                    Icon(Icons.arrow_drop_down_rounded, size: 24, color: muted),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        tool(
          tooltip: 'Decrease font size',
          child: _Glyph('A', size: 21, badge: '\u2212', color: muted),
          onPressed: () => _applyInlineFormat(
            (st) => st.copyWith(
              fontSize: ((s.fontSize ?? 12.5) - 1).clamp(8.0, 72.0),
            ),
          ),
        ),
        tool(
          tooltip: 'Increase font size',
          child: const _Glyph('A',
              size: 21, bold: true, badge: '+', gradient: _kGradBrand),
          onPressed: () => _applyInlineFormat(
            (st) => st.copyWith(
              fontSize: ((s.fontSize ?? 12.5) + 1).clamp(8.0, 72.0),
            ),
          ),
        ),
        tool(
          tooltip: 'Bold',
          selected: s.bold,
          child: const _Glyph('B', size: 22, bold: true, gradient: _kGradBrand),
          onPressed: () =>
              _applyInlineFormat((st) => st.copyWith(bold: !s.bold)),
        ),
        tool(
          tooltip: 'Italic',
          selected: s.italic,
          child: const _Glyph('I',
              size: 22,
              bold: true,
              italic: true,
              serif: true,
              gradient: _kGradItalic),
          onPressed: () =>
              _applyInlineFormat((st) => st.copyWith(italic: !s.italic)),
        ),
        tool(
          tooltip: 'Underline',
          selected: s.underline,
          child: const _Glyph('U',
              size: 22, bold: true, underline: true, gradient: _kGradUnderline),
          onPressed: () => _applyInlineFormat(
            (st) => st.copyWith(underline: !s.underline),
          ),
        ),
      ],
    );
  }

  Widget _buildToolbarSectionLabel(IconData icon, String label) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 17, color: theme.colorScheme.primary),
        const SizedBox(width: 7),
        Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: 0.1,
          ),
        ),
      ],
    );
  }

  Widget _buildTextColorSwatches() {
    const colors = <Color>[
      Color(0xFF17191F),
      Color(0xFF666A70),
      Color(0xFF9A9DA3),
      Color(0xFFFFFFFF),
      Color(0xFFE84B55),
      Color(0xFF2786E8),
      Color(0xFF39B96B),
      Color(0xFFF39A24),
      Color(0xFF9654D8),
    ];
    final current = _activeTypingStyle.colorValue;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final color in colors)
            _buildDigitalColorSwatch(
              color,
              selected: current != null &&
                  (current & 0xFFFFFF) == (color.value & 0xFFFFFF),
              onTap: () => _applyInlineFormat(
                (st) => st.copyWith(colorValue: color.value),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(left: 5),
            child: _toolbarIconButton(
              tooltip: 'More text colors',
              icon: Icons.colorize_rounded,
              onPressed: () => _openColorPickerSheet(isHighlight: false),
            ),
          ),
          if (current != null)
            _toolbarIconButton(
              tooltip: 'Automatic text color',
              icon: Icons.format_color_reset,
              onPressed: () =>
                  _applyInlineFormat((st) => st.copyWith(colorValue: null)),
            ),
        ],
      ),
    );
  }

  Widget _buildHighlightSwatches() {
    const colors = <Color>[
      Color(0xFFFFF176),
      Color(0xFFB9F2A8),
      Color(0xFFF5A9D0),
      Color(0xFFA9DDF4),
      Color(0xFFD5C2F7),
    ];
    final current = _activeTypingStyle.highlightColorValue;

    return Row(
      children: [
        for (final color in colors)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: _buildHighlightSwatch(
                color,
                selected: current != null &&
                    (current & 0xFFFFFF) == (color.value & 0xFFFFFF),
                onTap: () => _applyInlineFormat(
                  (st) => st.copyWith(highlightColorValue: color.value),
                ),
              ),
            ),
          ),
        const SizedBox(width: 3),
        _toolbarIconButton(
          tooltip: 'More highlight colors',
          icon: Icons.edit_rounded,
          onPressed: () => _openColorPickerSheet(isHighlight: true),
        ),
        if (current != null)
          _toolbarIconButton(
            tooltip: 'Remove highlight',
            icon: Icons.format_color_reset,
            onPressed: () => _applyInlineFormat(
              (st) => st.copyWith(highlightColorValue: null),
            ),
          ),
      ],
    );
  }

  Widget _buildDigitalColorSwatch(
    Color color, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    final light = color.computeLuminance() > 0.58;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: selected ? 37 : 33,
            height: selected ? 37 : 33,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected
                    ? primary
                    : Colors.grey.withOpacity(light ? 0.65 : 0.25),
                width: selected ? 2.5 : 1,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: primary.withOpacity(0.18),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
            child: selected
                ? Icon(
                    Icons.check_rounded,
                    size: 19,
                    color: light ? Colors.black87 : Colors.white,
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Widget _buildHighlightSwatch(
    Color color, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 37,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? primary : Colors.grey.withOpacity(0.18),
              width: selected ? 2.5 : 1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: primary.withOpacity(0.16),
                      blurRadius: 7,
                    ),
                  ]
                : null,
          ),
          child: selected
              ? const Icon(Icons.check_rounded,
                  color: Colors.black87, size: 19)
              : null,
        ),
      ),
    );
  }

  Widget _buildMoreTextOptions() {
    final s = _activeTypingStyle;
    return Row(
      children: [
        Expanded(
          child: _moreTextOption(
            glyph: const _Glyph('S', size: 19, strike: true),
            label: 'Strike',
            selected: s.strikethrough,
            onTap: () => _applyInlineFormat(
                (st) => st.copyWith(strikethrough: !s.strikethrough)),
          ),
        ),
        Expanded(
          child: _moreTextOption(
            glyph: const _Glyph('x', size: 20, badge: '2'),
            label: 'Superscript',
            selected: s.superscript,
            onTap: () => _applyInlineFormat((st) => st.copyWith(
                  superscript: !s.superscript,
                  subscript: false,
                )),
          ),
        ),
        Expanded(
          child: _moreTextOption(
            glyph: const _Glyph('x', size: 20, sub: '2'),
            label: 'Subscript',
            selected: s.subscript,
            onTap: () => _applyInlineFormat((st) => st.copyWith(
                  subscript: !s.subscript,
                  superscript: false,
                )),
          ),
        ),
        Expanded(
          child: _moreTextOption(
            glyph: const _Glyph('Aa', size: 19),
            label: 'Case',
            selected: s.allCaps || s.smallCaps,
            onTap: _openCaseOptionsSheet,
          ),
        ),
        Expanded(
          child: _moreTextOption(
            icon: Icons.space_bar_rounded,
            label: 'Spacing',
            selected: (s.letterSpacing ?? 0) != 0,
            onTap: () => _applyInlineFormat((st) {
              const steps = [0.0, 1.0, 2.0, 3.0, 5.0];
              final cur = st.letterSpacing ?? 0.0;
              final idx = steps.indexWhere((v) => (v - cur).abs() < 0.01);
              final next = steps[(idx + 1) % steps.length];
              return st.copyWith(letterSpacing: next == 0.0 ? null : next);
            }),
          ),
        ),
      ],
    );
  }

  Widget _moreTextOption({
    IconData? icon,
    Widget? glyph,
    required String label,
    required VoidCallback onTap,
    bool selected = false,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: selected ? primary.withOpacity(0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                glyph != null
                    ? IconTheme(
                        data: IconThemeData(
                          size: 23,
                          color: selected
                              ? primary
                              : Theme.of(context).iconTheme.color,
                        ),
                        child: SizedBox(height: 23, child: Center(child: glyph)),
                      )
                    : Icon(icon, size: 23, color: selected ? primary : null),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? primary : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openCaseOptionsSheet() {
    final s = _activeTypingStyle;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Change Case',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(Icons.text_fields_rounded),
                title: const Text('Normal case'),
                selected: !s.allCaps && !s.smallCaps,
                onTap: () {
                  _applyInlineFormat((st) =>
                      st.copyWith(allCaps: false, smallCaps: false));
                  Navigator.pop(sheetContext);
                },
              ),
              ListTile(
                leading: const Icon(Icons.keyboard_capslock_rounded),
                title: const Text('UPPERCASE'),
                selected: s.allCaps,
                onTap: () {
                  _applyInlineFormat((st) =>
                      st.copyWith(allCaps: true, smallCaps: false));
                  Navigator.pop(sheetContext);
                },
              ),
              ListTile(
                leading: const Icon(Icons.text_format_rounded),
                title: const Text('Small Caps'),
                selected: s.smallCaps,
                onTap: () {
                  _applyInlineFormat((st) =>
                      st.copyWith(smallCaps: true, allCaps: false));
                  Navigator.pop(sheetContext);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ribbonDivider() => Container(
        width: 1,
        height: 24,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        color: Theme.of(context).dividerColor.withOpacity(0.7),
      );

  /// Labelled ribbon button: tinted rounded pill with a primary-coloured icon.
  Widget _ribbonButton({
    required Widget icon,
    required String label,
    required VoidCallback onPressed,
    List<Color> gradient = _kGradBrand,
  }) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: Material(
        color: gradient.first.withOpacity(_darkUi ? 0.20 : 0.09),
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: onPressed,
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _GradientMask(
                    colors: gradient,
                    child: IconTheme(
                      data: const IconThemeData(size: 20, color: Colors.white),
                      child: icon,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: onSurface.withOpacity(0.88),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildColorRibbonButton({
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
    bool selected = false,
    bool highlight = false,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    final iconColor = highlight
        ? (selected ? color : const Color(0xFFB89BEA))
        : color;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: selected ? primary.withOpacity(0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onPressed,
          child: Tooltip(
            message: tooltip,
            child: SizedBox(
              width: 42,
              height: 46,
              child: Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Icon(icon, size: 22, color: iconColor),
                    Positioned(
                      bottom: -5,
                      left: 2,
                      right: 2,
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: Colors.black.withOpacity(0.10),
                            width: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTextToolbarActions() {
    final style = _activeTypingStyle;
    final textColor = style.colorValue != null
        ? Color(style.colorValue!)
        : const Color(0xFF252A32);
    final highlightColor = style.highlightColorValue != null
        ? Color(style.highlightColorValue!)
        : const Color(0xFFFFF176);

    return [
      _ribbonButton(
        icon: const _Glyph('Aa', size: 15),
        label: _kFontLabels[style.fontFamily] ?? style.fontFamily ?? 'Default',
        onPressed: _openFontSheet,
      ),
      _ribbonButton(
        icon: const Icon(Icons.text_decrease_rounded),
        label: 'A−',
        onPressed: () => _applyInlineFormat(
          (st) => st.copyWith(
            fontSize: ((style.fontSize ?? 12.5) - 1).clamp(8.0, 72.0),
          ),
        ),
      ),
      _ribbonButton(
        icon: const Icon(Icons.text_increase_rounded),
        label: 'A+',
        onPressed: () => _applyInlineFormat(
          (st) => st.copyWith(
            fontSize: ((style.fontSize ?? 12.5) + 1).clamp(8.0, 72.0),
          ),
        ),
      ),
      _toolbarIconButton(
        tooltip: 'Bold',
        icon: Icons.format_bold_rounded,
        selected: style.bold,
        onPressed: () =>
            _applyInlineFormat((st) => st.copyWith(bold: !style.bold)),
      ),
      _toolbarIconButton(
        tooltip: 'Italic',
        icon: Icons.format_italic_rounded,
        selected: style.italic,
        onPressed: () =>
            _applyInlineFormat((st) => st.copyWith(italic: !style.italic)),
      ),
      _toolbarIconButton(
        tooltip: 'Underline',
        icon: Icons.format_underlined_rounded,
        selected: style.underline,
        onPressed: () =>
            _applyInlineFormat((st) => st.copyWith(underline: !style.underline)),
      ),
      _toolbarIconButton(
        tooltip: 'Strikethrough',
        icon: Icons.format_strikethrough_rounded,
        selected: style.strikethrough,
        onPressed: () => _applyInlineFormat(
          (st) => st.copyWith(strikethrough: !style.strikethrough),
        ),
      ),
      _toolbarIconButton(
        tooltip: 'Double underline',
        icon: Icons.format_underlined_rounded,
        selected: style.underline && style.underlineStyle == 1,
        onPressed: () => _applyInlineFormat((st) => st.copyWith(
          underline: !(st.underline && st.underlineStyle == 1),
          underlineStyle: st.underline && st.underlineStyle == 1 ? 0 : 1,
        )),
      ),
      _toolbarIconButton(
        tooltip: 'Wavy underline',
        icon: Icons.waves_rounded,
        selected: style.underline && style.underlineStyle == 2,
        onPressed: () => _applyInlineFormat((st) => st.copyWith(
          underline: !(st.underline && st.underlineStyle == 2),
          underlineStyle: st.underline && st.underlineStyle == 2 ? 0 : 2,
        )),
      ),
      _toolbarIconButton(
        tooltip: 'Text shadow',
        icon: Icons.blur_on_rounded,
        selected: style.shadow,
        onPressed: () => _applyInlineFormat(
          (st) => st.copyWith(shadow: !st.shadow),
        ),
      ),
      _ribbonDivider(),
      _buildColorRibbonButton(
        tooltip: 'Text color',
        icon: Icons.format_color_text_rounded,
        color: textColor,
        selected: style.colorValue != null,
        onPressed: () => _openColorPickerSheet(isHighlight: false),
      ),
      _buildColorRibbonButton(
        tooltip: 'Highlight color',
        icon: Icons.border_color_rounded,
        color: highlightColor,
        selected: style.highlightColorValue != null,
        highlight: true,
        onPressed: () => _openColorPickerSheet(isHighlight: true),
      ),
      _ribbonDivider(),
      _ribbonButton(
        icon: const _Glyph('x', size: 17, badge: '2'),
        label: 'Superscript',
        onPressed: () => _applyInlineFormat((st) => st.copyWith(
              superscript: !style.superscript,
              subscript: false,
            )),
      ),
      _ribbonButton(
        icon: const _Glyph('x', size: 17, sub: '2'),
        label: 'Subscript',
        onPressed: () => _applyInlineFormat((st) => st.copyWith(
              subscript: !style.subscript,
              superscript: false,
            )),
      ),
      _ribbonButton(
        icon: const _Glyph('Aa', size: 15),
        label: 'Case',
        onPressed: _openCaseOptionsSheet,
      ),
      _toolbarIconButton(
        tooltip: 'Letter spacing',
        icon: Icons.space_bar_rounded,
        selected: (style.letterSpacing ?? 0) != 0,
        onPressed: () => _applyInlineFormat((st) {
          const steps = [0.0, 1.0, 2.0, 3.0, 5.0];
          final current = st.letterSpacing ?? 0.0;
          final index =
              steps.indexWhere((value) => (value - current).abs() < 0.01);
          final next = steps[(index + 1) % steps.length];
          return st.copyWith(letterSpacing: next == 0.0 ? null : next);
        }),
      ),
    ];
  }

  List<Widget> _buildParagraphToolbarActions(ParagraphAttributes attrs) {
    return [
      _ribbonButton(
        icon: const Icon(Icons.text_fields_rounded),
        label: 'Styles',
        onPressed: _openHeadingsSheet,
        gradient: _kGradBrand,
      ),
      _ribbonDivider(),
      _toolbarIconButton(
        tooltip: 'Align Left',
        icon: Icons.format_align_left_rounded,
        selected: attrs.alignment == TextAlignOption.left,
        onPressed: () => _applyParagraphTransform(
            (a) => a.copyWith(alignment: TextAlignOption.left)),
      ),
      _toolbarIconButton(
        tooltip: 'Align Center',
        icon: Icons.format_align_center_rounded,
        selected: attrs.alignment == TextAlignOption.center,
        onPressed: () => _applyParagraphTransform(
            (a) => a.copyWith(alignment: TextAlignOption.center)),
      ),
      _toolbarIconButton(
        tooltip: 'Align Right',
        icon: Icons.format_align_right_rounded,
        selected: attrs.alignment == TextAlignOption.right,
        onPressed: () => _applyParagraphTransform(
            (a) => a.copyWith(alignment: TextAlignOption.right)),
      ),
      _toolbarIconButton(
        tooltip: 'Justify',
        icon: Icons.format_align_justify_rounded,
        selected: attrs.alignment == TextAlignOption.justify,
        onPressed: () => _applyParagraphTransform(
            (a) => a.copyWith(alignment: TextAlignOption.justify)),
      ),
      _ribbonDivider(),
      _toolbarIconButton(
        tooltip: 'Bullets',
        icon: Icons.format_list_bulleted_rounded,
        selected: attrs.listType == ListType.bullet,
        onPressed: () => _openBulletsStyleSheet(attrs),
      ),
      _toolbarIconButton(
        tooltip: 'Numbering',
        icon: Icons.format_list_numbered_rounded,
        selected: attrs.listType == ListType.numbered,
        onPressed: () => _openNumberingStyleSheet(attrs),
      ),
      _toolbarIconButton(
        tooltip: 'Checklist',
        icon: Icons.checklist_rounded,
        selected: attrs.listType == ListType.checklist,
        onPressed: () => _toggleList(ListType.checklist),
      ),
      _ribbonDivider(),
      _toolbarIconButton(
        tooltip: 'Decrease Indent',
        icon: Icons.format_indent_decrease_rounded,
        onPressed: () => _changeIndentation(false),
      ),
      _toolbarIconButton(
        tooltip: 'Increase Indent',
        icon: Icons.format_indent_increase_rounded,
        onPressed: () => _changeIndentation(true),
      ),
      _toolbarIconButton(
        tooltip: 'Spacing & Indentation',
        icon: Icons.format_line_spacing_rounded,
        onPressed: () => _openParagraphSpacingSheet(attrs),
      ),
    ];
  }

  List<Widget> _buildInsertToolbarActions() {
    return [
      _ribbonButton(
        icon: const Icon(Icons.photo_library_rounded),
        label: 'Gallery',
        onPressed: () => _pickAndInsertImage(ImageSource.gallery),
        gradient: _kGradSunset,
      ),
      _ribbonButton(
        icon: const Icon(Icons.photo_camera_rounded),
        label: 'Camera',
        onPressed: () => _pickAndInsertImage(ImageSource.camera),
        gradient: _kGradPill,
      ),
      _ribbonButton(
        icon: const Icon(Icons.table_chart_rounded),
        label: 'Table',
        onPressed: _openInsertTableDialog,
        gradient: _kGradTeal,
      ),
      _ribbonButton(
        icon: const Icon(Icons.link_rounded),
        label: 'Link',
        onPressed: _openHyperlinkDialog,
        gradient: _kGradOcean,
      ),
      _ribbonButton(
        icon: const Icon(Icons.insert_page_break_rounded),
        label: 'Page Break',
        onPressed: _insertPageBreak,
        gradient: _kGradBrand,
      ),
    ];
  }

  List<Widget> _buildDocumentToolbarActions() {
    return [
      _ribbonButton(
        icon: const Icon(Icons.crop_portrait_rounded),
        label: 'Page Setup',
        onPressed: _openPageSettingsSheet,
        gradient: _kGradOcean,
      ),
      _ribbonButton(
        icon: const Icon(Icons.vertical_align_top_rounded),
        label: 'Header',
        onPressed: () => _openHeaderFooterDialog(isHeader: true),
        gradient: _kGradTeal,
      ),
      _ribbonButton(
        icon: const Icon(Icons.vertical_align_bottom_rounded),
        label: 'Footer',
        onPressed: () => _openHeaderFooterDialog(isHeader: false),
        gradient: _kGradSunset,
      ),
      _ribbonButton(
        icon: const Icon(Icons.analytics_rounded),
        label: '${_stats.wordCount} words',
        onPressed: _showWordCountDialog,
        gradient: _kGradBrand,
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // DIALOGS & BOTTOM SHEETS
  // ---------------------------------------------------------------------------

  void _openHeadingsOutlineSheet() {
    final allParas = _doc.blocks
        .whereType<ParagraphBlock>()
        .where((b) => b.plainText.trim().isNotEmpty)
        .toList();
    final headingsOnly = allParas.where((b) {
      final st = b.attributes.styleType;
      return st == ParagraphStyleType.title ||
          st == ParagraphStyleType.subtitle ||
          st == ParagraphStyleType.heading1 ||
          st == ParagraphStyleType.heading2 ||
          st == ParagraphStyleType.heading3 ||
          st == ParagraphStyleType.heading4;
    }).toList();

    bool showAllLines = headingsOnly.isEmpty;
    bool selectMode = headingsOnly.isEmpty;
    final selectedIds = <String>{};

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.78,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        showAllLines
                            ? 'All Lines (${allParas.length})'
                            : 'Headings (${headingsOnly.length})',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setSheet(() {
                        showAllLines = !showAllLines;
                        if (showAllLines) selectMode = true;
                      }),
                      child: Text(showAllLines ? 'Headings Only' : 'All Lines'),
                    ),
                    TextButton.icon(
                      icon: Icon(
                        selectMode ? Icons.close : Icons.checklist_rtl_rounded,
                        size: 18,
                      ),
                      label: Text(selectMode ? 'Done' : 'Select'),
                      onPressed: () {
                        setSheet(() {
                          selectMode = !selectMode;
                          if (!selectMode) selectedIds.clear();
                        });
                      },
                    ),
                  ],
                ),
                if (selectMode) ...[
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ActionChip(
                          label: const Text('All'),
                          onPressed: () => setSheet(() {
                            final items =
                                showAllLines ? allParas : headingsOnly;
                            selectedIds
                              ..clear()
                              ..addAll(items.map((h) => h.id));
                          }),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          label: const Text('None'),
                          onPressed: () =>
                              setSheet(() => selectedIds.clear()),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          label: const Text('Select Short Headings'),
                          onPressed: () => setSheet(() {
                            showAllLines = true;
                            selectedIds
                              ..clear()
                              ..addAll(allParas
                                  .where((p) {
                                    final t = p.plainText.trim();
                                    return t.length <= 75 &&
                                        !t.endsWith('.') &&
                                        !t.endsWith(',') &&
                                        !t.startsWith('- ');
                                  })
                                  .map((p) => p.id));
                          }),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                if ((showAllLines ? allParas : headingsOnly).isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No headings found. Tap "All Lines" to select & style any lines.'),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: (showAllLines ? allParas : headingsOnly).length,
                      itemBuilder: (_, i) {
                        final items = showAllLines ? allParas : headingsOnly;
                        final h = items[i];
                        final indent = switch (h.attributes.styleType) {
                          ParagraphStyleType.heading2 => 16.0,
                          ParagraphStyleType.heading3 => 28.0,
                          ParagraphStyleType.heading4 => 40.0,
                          _ => 0.0,
                        };
                        final isSelected = selectedIds.contains(h.id);
                        return ListTile(
                          dense: true,
                          contentPadding:
                              EdgeInsets.only(left: indent, right: 8),
                          leading: selectMode
                              ? Checkbox(
                                  value: isSelected,
                                  onChanged: (v) {
                                    setSheet(() {
                                      if (v == true) {
                                        selectedIds.add(h.id);
                                      } else {
                                        selectedIds.remove(h.id);
                                      }
                                    });
                                  },
                                )
                              : Text(
                                  h.attributes.styleType.name.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                          title: Text(
                            h.plainText.isEmpty
                                ? '(Empty Heading)'
                                : h.plainText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: selectMode
                              ? Text(
                                  h.attributes.styleType.name.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                )
                              : null,
                          onLongPress: () {
                            setSheet(() {
                              selectMode = true;
                              selectedIds.add(h.id);
                            });
                          },
                          onTap: () {
                            if (selectMode) {
                              setSheet(() {
                                if (isSelected) {
                                  selectedIds.remove(h.id);
                                } else {
                                  selectedIds.add(h.id);
                                }
                              });
                              return;
                            }
                            Navigator.pop(ctx);
                            if (_isReadOnlyMode) {
                              setState(() => _isReadOnlyMode = false);
                            }
                            setState(() => _activeBlockId = h.id);
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              _ensureBlockVisible(h.id);
                              _blockFocusNodes[h.id]?.requestFocus();
                            });
                          },
                        );
                      },
                    ),
                  ),
                if (selectMode) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.format_paint_rounded, size: 18),
                      label: Text('Style Selected (${selectedIds.length})'),
                      onPressed: selectedIds.isEmpty
                          ? null
                          : () {
                              final picked = allParas
                                  .where((h) => selectedIds.contains(h.id))
                                  .toList();
                              Navigator.pop(ctx);
                              _openBatchHeadingStyleSheet(picked);
                            },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openBatchHeadingStyleSheet(List<ParagraphBlock> targets) {
    double? newFontSize;
    int? newColorValue;
    bool clearColor = false;
    int? newHighlightValue;
    bool clearHighlight = false;
    bool? newBold;
    bool? newItalic;
    bool? newUnderline;
    TextAlignOption? newAlign;
    ParagraphStyleType? newStyleType;
    String? newBulletSymbol;
    bool clearList = false;

    final palette = <Color>[
      Colors.black,
      const Color(0xFF1B4F9C),
      const Color(0xFF0969DA),
      const Color(0xFF2E7D32),
      const Color(0xFFC62828),
      const Color(0xFF6A1B9A),
      const Color(0xFFEF6C00),
      const Color(0xFF424242),
    ];
    final hlPalette = <Color>[
      const Color(0xFFFFEB3B),
      const Color(0xFFA5D6A7),
      const Color(0xFF81D4FA),
      const Color(0xFFF48FB1),
      const Color(0xFFFFCC80),
    ];
    final sizes = [14.0, 16.0, 18.0, 20.0, 22.0, 24.0, 28.0];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Style ${targets.length} Selected Headings',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text('Font Size',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Keep'),
                      selected: newFontSize == null,
                      onSelected: (_) => setSheet(() => newFontSize = null),
                    ),
                    ...sizes.map((sz) => ChoiceChip(
                          label: Text('${sz.round()}'),
                          selected: newFontSize == sz,
                          onSelected: (_) => setSheet(() => newFontSize = sz),
                        )),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Text Color',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setSheet(() {
                        newColorValue = null;
                        clearColor = true;
                      }),
                      child: const Text('Auto'),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  children: palette.map((c) {
                    final selected = !clearColor && newColorValue == c.value;
                    return GestureDetector(
                      onTap: () => setSheet(() {
                        clearColor = false;
                        newColorValue = c.value;
                      }),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : Colors.grey,
                            width: selected ? 3 : 1,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Highlight',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setSheet(() {
                        newHighlightValue = null;
                        clearHighlight = true;
                      }),
                      child: const Text('Remove'),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  children: hlPalette.map((c) {
                    final selected =
                        !clearHighlight && newHighlightValue == c.value;
                    return GestureDetector(
                      onTap: () => setSheet(() {
                        clearHighlight = false;
                        newHighlightValue = c.value;
                      }),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : Colors.grey,
                            width: selected ? 3 : 1,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                const Text('Style & Alignment',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('Bold'),
                      selected: newBold == true,
                      onSelected: (v) =>
                          setSheet(() => newBold = v ? true : null),
                    ),
                    FilterChip(
                      label: const Text('Italic'),
                      selected: newItalic == true,
                      onSelected: (v) =>
                          setSheet(() => newItalic = v ? true : null),
                    ),
                    FilterChip(
                      label: const Text('Underline'),
                      selected: newUnderline == true,
                      onSelected: (v) =>
                          setSheet(() => newUnderline = v ? true : null),
                    ),
                    ChoiceChip(
                      label: const Text('Left'),
                      selected: newAlign == TextAlignOption.left,
                      onSelected: (v) => setSheet(
                          () => newAlign = v ? TextAlignOption.left : null),
                    ),
                    ChoiceChip(
                      label: const Text('Center'),
                      selected: newAlign == TextAlignOption.center,
                      onSelected: (v) => setSheet(
                          () => newAlign = v ? TextAlignOption.center : null),
                    ),
                    ChoiceChip(
                      label: const Text('Right'),
                      selected: newAlign == TextAlignOption.right,
                      onSelected: (v) => setSheet(
                          () => newAlign = v ? TextAlignOption.right : null),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Heading Level',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    ParagraphStyleType.title,
                    ParagraphStyleType.subtitle,
                    ParagraphStyleType.heading1,
                    ParagraphStyleType.heading2,
                    ParagraphStyleType.heading3,
                    ParagraphStyleType.heading4,
                  ].map((st) {
                    return ChoiceChip(
                      label: Text(st.name),
                      selected: newStyleType == st,
                      onSelected: (v) =>
                          setSheet(() => newStyleType = v ? st : null),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                const Text('Bullet Sign',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('None'),
                      selected: clearList,
                      onSelected: (v) => setSheet(() {
                        clearList = v;
                        if (v) newBulletSymbol = null;
                      }),
                    ),
                    ...['•', '◦', '▪', '❖', '➢', '✓'].map((sym) => ChoiceChip(
                          label: Text(sym),
                          selected: !clearList && newBulletSymbol == sym,
                          onSelected: (v) => setSheet(() {
                            clearList = false;
                            newBulletSymbol = v ? sym : null;
                          }),
                        )),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      _recordUndoSnapshot();
                      for (final block in targets) {
                        if (newAlign != null ||
                            newStyleType != null ||
                            newBulletSymbol != null ||
                            clearList) {
                          block.attributes = block.attributes.copyWith(
                            alignment: newAlign ?? block.attributes.alignment,
                            styleType:
                                newStyleType ?? block.attributes.styleType,
                            listType: clearList
                                ? ListType.none
                                : (newBulletSymbol != null
                                    ? ListType.bullet
                                    : block.attributes.listType),
                            bulletSymbol: clearList
                                ? null
                                : (newBulletSymbol ??
                                    block.attributes.bulletSymbol),
                          );
                        }
                        block.formatRange(0, block.plainText.length, (s) {
                          return s.copyWith(
                            fontSize: newFontSize ?? s.fontSize,
                            colorValue: clearColor
                                ? null
                                : (newColorValue ?? s.colorValue),
                            highlightColorValue: clearHighlight
                                ? null
                                : (newHighlightValue ?? s.highlightColorValue),
                            bold: newBold ?? s.bold,
                            italic: newItalic ?? s.italic,
                            underline: newUnderline ?? s.underline,
                          );
                        });
                      }
                      _syncControllersWithDoc();
                      _markDirty();
                      setState(() {});
                      Navigator.pop(ctx);
                      _showToast(
                          'Updated ${targets.length} headings');
                    },
                    child: Text('Apply to ${targets.length} Headings'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openPassportPhotoSourcePicker() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Passport Photo Maker',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Pick a portrait photo to change background color, save 1 photo for online apply, or make an A4 print sheet.',
                style: TextStyle(fontSize: 12.5, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Gallery'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _launchPassportPhotoStudio(ImageSource.gallery);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Camera'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _launchPassportPhotoStudio(ImageSource.camera);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _launchPassportPhotoStudio(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 92,
      );
      if (picked == null) return;
      final rawBytes = await picked.readAsBytes();
      if (rawBytes.isEmpty) {
        _showError('Selected photo is empty.');
        return;
      }

      final codec = await ui.instantiateImageCodec(rawBytes);
      final frame = await codec.getNextFrame();
      final srcImage = frame.image;
      final rgbaData =
          await srcImage.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgbaData == null) {
        _showError('Could not decode photo pixels.');
        return;
      }
      final srcRgba = rgbaData.buffer.asUint8List();

      final Float32List mask = _computePassportForegroundMask(
        srcRgba,
        srcImage.width,
        srcImage.height,
      );

      if (!mounted) return;
      await _showPassportStudioSheet(
        srcImage: srcImage,
        srcRgba: srcRgba,
        mask: mask,
      );
    } catch (e) {
      _showError('Passport photo failed: $e');
    }
  }

  /// Pure-Dart corner flood-fill + edge-feathered background mask (1.0 = person,
  /// 0.0 = background) so no external ML package is required in pubspec.yaml.
  Float32List _computePassportForegroundMask(
    Uint8List rgba,
    int w,
    int h, {
    double tolerance = 46.0,
  }) {
    final total = w * h;
    final mask = Float32List(total)..fillRange(0, total, 1.0);
    if (total == 0) return mask;

    // Sample average corner background colors (top-left & top-right)
    int sampleIdx(int x, int y) => (y * w + x) * 4;
    final seeds = <(int, int)>[
      (0, 0),
      (w - 1, 0),
      (0, math.min(h - 1, 4)),
      (w - 1, math.min(h - 1, 4)),
    ];

    final visited = Uint8List(total);
    final queue = <int>[];

    bool matchesSeed(int pIdx, int r0, int g0, int b0) {
      final i = pIdx * 4;
      final dr = rgba[i] - r0;
      final dg = rgba[i + 1] - g0;
      final db = rgba[i + 2] - b0;
      return math.sqrt(dr * dr + dg * dg + db * db) <= tolerance;
    }

    for (final s in seeds) {
      final p = s.$2 * w + s.$1;
      if (visited[p] == 1) continue;
      final si = sampleIdx(s.$1, s.$2);
      final r0 = rgba[si];
      final g0 = rgba[si + 1];
      final b0 = rgba[si + 2];

      visited[p] = 1;
      queue.add(p);
      while (queue.isNotEmpty) {
        final cur = queue.removeLast();
        mask[cur] = 0.0;
        final cx = cur % w;
        final cy = cur ~/ w;
        if (cx > 0) {
          final n = cur - 1;
          if (visited[n] == 0 && matchesSeed(n, r0, g0, b0)) {
            visited[n] = 1;
            queue.add(n);
          }
        }
        if (cx + 1 < w) {
          final n = cur + 1;
          if (visited[n] == 0 && matchesSeed(n, r0, g0, b0)) {
            visited[n] = 1;
            queue.add(n);
          }
        }
        if (cy > 0) {
          final n = cur - w;
          if (visited[n] == 0 && matchesSeed(n, r0, g0, b0)) {
            visited[n] = 1;
            queue.add(n);
          }
        }
        if (cy + 1 < h) {
          final n = cur + w;
          if (visited[n] == 0 && matchesSeed(n, r0, g0, b0)) {
            visited[n] = 1;
            queue.add(n);
          }
        }
      }
    }

    // 1-pass soft feathering on boundary pixels
    final smoothed = Float32List.fromList(mask);
    for (int y = 1; y < h - 1; y++) {
      for (int x = 1; x < w - 1; x++) {
        final p = y * w + x;
        if (mask[p] > 0.0 && mask[p] < 1.0) continue;
        final avg = (mask[p - 1] + mask[p + 1] + mask[p - w] + mask[p + w]) * 0.25;
        if (mask[p] == 1.0 && avg < 0.75) {
          smoothed[p] = 0.55;
        }
      }
    }
    return smoothed;
  }

  Future<Uint8List> _renderPassportSinglePng({
    required ui.Image srcImage,
    required Uint8List srcRgba,
    required Float32List mask,
    required Color? bgColor,
    required double aspectRatio,
    required double zoom,
    required double verticalShift,
    required bool drawBorder,
    int outHeight = 540,
  }) async {
    final int outW = (outHeight * aspectRatio).round();
    final int srcW = srcImage.width;
    final int srcH = srcImage.height;

    ui.Image fgOrComposite = srcImage;
    if (bgColor != null && mask.length == srcW * srcH) {
      final outRgba = Uint8List(srcRgba.length);
      final bgR = (bgColor.r * 255.0).round().clamp(0, 255);
      final bgG = (bgColor.g * 255.0).round().clamp(0, 255);
      final bgB = (bgColor.b * 255.0).round().clamp(0, 255);

      for (int p = 0; p < srcW * srcH; p++) {
        final double alpha = mask[p];
        final idx = p * 4;
        outRgba[idx] =
            (srcRgba[idx] * alpha + bgR * (1.0 - alpha)).round().clamp(0, 255);
        outRgba[idx + 1] = (srcRgba[idx + 1] * alpha + bgG * (1.0 - alpha))
            .round()
            .clamp(0, 255);
        outRgba[idx + 2] = (srcRgba[idx + 2] * alpha + bgB * (1.0 - alpha))
            .round()
            .clamp(0, 255);
        outRgba[idx + 3] = 255;
      }

      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        outRgba,
        srcW,
        srcH,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      fgOrComposite = await completer.future;
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, outW.toDouble(), outHeight.toDouble()),
    );

    if (bgColor != null) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, outW.toDouble(), outHeight.toDouble()),
        Paint()..color = bgColor,
      );
    }

    final srcRatio = srcW / srcH;
    double cropW, cropH;
    if (srcRatio > aspectRatio) {
      cropH = srcH / zoom;
      cropW = cropH * aspectRatio;
    } else {
      cropW = srcW / zoom;
      cropH = cropW / aspectRatio;
    }
    final cx = (srcW - cropW) / 2.0;
    final double cy = ((srcH - cropH) / 2.0 + verticalShift * srcH)
        .clamp(0.0, math.max(0.0, srcH - cropH))
        .toDouble();

    canvas.drawImageRect(
      fgOrComposite,
      Rect.fromLTWH(cx, cy, cropW, cropH),
      Rect.fromLTWH(0, 0, outW.toDouble(), outHeight.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );

    if (drawBorder) {
      canvas.drawRect(
        Rect.fromLTWH(1, 1, outW - 2.0, outHeight - 2.0),
        Paint()
          ..color = const Color(0xFF9E9E9E)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    final picture = recorder.endRecording();
    final rendered = await picture.toImage(outW, outHeight);
    final png = await rendered.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  }

  Future<Uint8List> _renderPassportSheetPng({
    required Uint8List singlePhotoPng,
    required int copies,
  }) async {
    final codec = await ui.instantiateImageCodec(singlePhotoPng);
    final frame = await codec.getNextFrame();
    final photoImg = frame.image;

    final int cols = copies == 4 ? 2 : (copies == 6 ? 3 : 4);
    final int rows = (copies / cols).ceil();
    const int gap = 24;
    const int pad = 28;
    final int cellW = photoImg.width;
    final int cellH = photoImg.height;
    final int sheetW = pad * 2 + cols * cellW + (cols - 1) * gap;
    final int sheetH = pad * 2 + rows * cellH + (rows - 1) * gap;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, sheetW.toDouble(), sheetH.toDouble()),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, sheetW.toDouble(), sheetH.toDouble()),
      Paint()..color = Colors.white,
    );

    int drawn = 0;
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        if (drawn >= copies) break;
        final dx = pad + c * (cellW + gap).toDouble();
        final dy = pad + r * (cellH + gap).toDouble();
        canvas.drawImage(photoImg, Offset(dx, dy), Paint());
        drawn++;
      }
    }

    final picture = recorder.endRecording();
    final sheetImg = await picture.toImage(sheetW, sheetH);
    final png = await sheetImg.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  }

  Future<File> _saveSinglePassportPhoto(Uint8List bytes) async {
    Directory? targetDir;
    try {
      final dl = Directory('/storage/emulated/0/Download');
      if (await dl.exists()) targetDir = dl;
    } catch (_) {}
    targetDir ??= await getApplicationDocumentsDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${targetDir.path}/passport_photo_$stamp.png');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<void> _showPassportStudioSheet({
    required ui.Image srcImage,
    required Uint8List srcRgba,
    required Float32List mask,
  }) async {
    final bgOptions = <(String, Color?)>[
      ('Original', null),
      ('White', Colors.white),
      ('Off-White', const Color(0xFFF5F5F5)),
      ('Sky Blue', const Color(0xFFCBE4F9)),
      ('Passport Blue', const Color(0xFF2B7DE9)),
      ('Light Gray', const Color(0xFFE5E7EB)),
      ('Red', const Color(0xFFC62828)),
    ];
    final sizePresets = <(String, double, double)>[
      ('35×45 mm', 35 / 45, 99.2),
      ('2×2 in', 1.0, 144.0),
      ('25×35 mm', 25 / 35, 70.9),
    ];
    final copyOptions = [1, 4, 6, 8, 12];

    int bgIdx = 0;
    int sizeIdx = 0;
    int copies = 6;
    double zoom = 1.05;
    double vShift = -0.05;
    bool drawBorder = true;
    bool isBusy = false;
    Uint8List? previewBytes = await _renderPassportSinglePng(
      srcImage: srcImage,
      srcRgba: srcRgba,
      mask: mask,
      bgColor: bgOptions[bgIdx].$2,
      aspectRatio: sizePresets[sizeIdx].$2,
      zoom: zoom,
      verticalShift: vShift,
      drawBorder: drawBorder,
      outHeight: 320,
    );
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          Future<void> refreshPreview() async {
            final png = await _renderPassportSinglePng(
              srcImage: srcImage,
              srcRgba: srcRgba,
              mask: mask,
              bgColor: bgOptions[bgIdx].$2,
              aspectRatio: sizePresets[sizeIdx].$2,
              zoom: zoom,
              verticalShift: vShift,
              drawBorder: drawBorder,
              outHeight: 320,
            );
            if (ctx.mounted) setSheet(() => previewBytes = png);
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'Passport Photo Studio',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      if (false)
                        const Text(
                          'Original BG only',
                          style: TextStyle(fontSize: 11, color: Colors.orange),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      height: 150,
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: previewBytes != null
                          ? Image.memory(previewBytes!, fit: BoxFit.contain)
                          : const CircularProgressIndicator(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Background Color',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: List.generate(bgOptions.length, (i) {
                        final item = bgOptions[i];
                        const disabled = false;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: item.$2 != null
                                ? Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: item.$2,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.grey),
                                    ),
                                  )
                                : const Icon(Icons.image, size: 15),
                            label: Text(item.$1),
                            selected: bgIdx == i,
                            onSelected: disabled
                                ? null
                                : (_) {
                                    setSheet(() => bgIdx = i);
                                    refreshPreview();
                                  },
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text('Passport Size',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: List.generate(sizePresets.length, (i) {
                      return ChoiceChip(
                        label: Text(sizePresets[i].$1),
                        selected: sizeIdx == i,
                        onSelected: (_) {
                          setSheet(() => sizeIdx = i);
                          refreshPreview();
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                  const Text('Copies on A4 Page',
                      style: TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: copyOptions.map((c) {
                      return ChoiceChip(
                        label: Text(c == 1 ? '1 Photo' : '$c Photos'),
                        selected: copies == c,
                        onSelected: (_) => setSheet(() => copies = c),
                      );
                    }).toList(),
                  ),
                  Row(
                    children: [
                      const SizedBox(
                          width: 64,
                          child: Text('Zoom:', style: TextStyle(fontSize: 12))),
                      Expanded(
                        child: Slider(
                          value: zoom,
                          min: 1.0,
                          max: 1.8,
                          onChanged: (v) => setSheet(() => zoom = v),
                          onChangeEnd: (_) => refreshPreview(),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const SizedBox(
                          width: 64,
                          child:
                              Text('Framing:', style: TextStyle(fontSize: 12))),
                      Expanded(
                        child: Slider(
                          value: vShift,
                          min: -0.35,
                          max: 0.35,
                          onChanged: (v) => setSheet(() => vShift = v),
                          onChangeEnd: (_) => refreshPreview(),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Cutting Border'),
                    value: drawBorder,
                    onChanged: (v) {
                      setSheet(() => drawBorder = v);
                      refreshPreview();
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Save 1 Photo'),
                          onPressed: isBusy
                              ? null
                              : () async {
                                  setSheet(() => isBusy = true);
                                  final preset = sizePresets[sizeIdx];
                                  final singlePng =
                                      await _renderPassportSinglePng(
                                    srcImage: srcImage,
                                    srcRgba: srcRgba,
                                    mask: mask,
                                    bgColor: bgOptions[bgIdx].$2,
                                    aspectRatio: preset.$2,
                                    zoom: zoom,
                                    verticalShift: vShift,
                                    drawBorder: drawBorder,
                                    outHeight: 600,
                                  );
                                  final saved =
                                      await _saveSinglePassportPhoto(singlePng);
                                  if (ctx.mounted) {
                                    setSheet(() => isBusy = false);
                                    _showToast('Saved: ${saved.path}');
                                  }
                                },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.share_outlined, size: 18),
                          label: const Text('Share 1 Photo'),
                          onPressed: isBusy
                              ? null
                              : () async {
                                  setSheet(() => isBusy = true);
                                  final preset = sizePresets[sizeIdx];
                                  final singlePng =
                                      await _renderPassportSinglePng(
                                    srcImage: srcImage,
                                    srcRgba: srcRgba,
                                    mask: mask,
                                    bgColor: bgOptions[bgIdx].$2,
                                    aspectRatio: preset.$2,
                                    zoom: zoom,
                                    verticalShift: vShift,
                                    drawBorder: drawBorder,
                                    outHeight: 600,
                                  );
                                  final saved =
                                      await _saveSinglePassportPhoto(singlePng);
                                  if (ctx.mounted) {
                                    setSheet(() => isBusy = false);
                                  }
                                  await Share.shareXFiles([XFile(saved.path)]);
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check),
                      label: Text(copies == 1
                          ? 'Insert 1 Photo in Word'
                          : 'Insert $copies-Photo A4 Sheet'),
                      onPressed: isBusy
                          ? null
                          : () async {
                              setSheet(() => isBusy = true);
                              final preset = sizePresets[sizeIdx];
                              final singleHiRes =
                                  await _renderPassportSinglePng(
                                srcImage: srcImage,
                                srcRgba: srcRgba,
                                mask: mask,
                                bgColor: bgOptions[bgIdx].$2,
                                aspectRatio: preset.$2,
                                zoom: zoom,
                                verticalShift: vShift,
                                drawBorder: drawBorder,
                                outHeight: 540,
                              );

                              Uint8List finalBytes = singleHiRes;
                              double insertW = preset.$3;
                              double ratio = preset.$2;

                              if (copies > 1) {
                                finalBytes = await _renderPassportSheetPng(
                                  singlePhotoPng: singleHiRes,
                                  copies: copies,
                                );
                                final codec =
                                    await ui.instantiateImageCodec(finalBytes);
                                final f = await codec.getNextFrame();
                                ratio = f.image.width / f.image.height;
                                insertW = math.min(
                                  460.0,
                                  _doc.pageSettings.logicalWidth -
                                      _doc.pageSettings.marginLeft -
                                      _doc.pageSettings.marginRight,
                                );
                              }

                              _recordUndoSnapshot();
                              final imageBlock = ImageBlock(
                                id: _generateId(),
                                base64Data: base64Encode(finalBytes),
                                width: insertW,
                                height: insertW / ratio,
                                aspectRatio: ratio,
                                alignment: ImageAlignment.center,
                              );
                              final insertIdx = _indexOfBlock(_activeBlockId);
                              final pos = insertIdx >= 0
                                  ? insertIdx + 1
                                  : _doc.blocks.length;
                              _doc.blocks.insert(pos, imageBlock);
                              if (pos + 1 >= _doc.blocks.length ||
                                  _doc.blocks[pos + 1] is! ParagraphBlock) {
                                _doc.blocks.insert(
                                    pos + 1, ParagraphBlock(id: _generateId()));
                              }
                              _syncControllersWithDoc();
                              _markDirty();
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                setState(() {
                                  _selectedImageBlockId = imageBlock.id;
                                  _activeBlockId = null;
                                });
                                _showToast(copies == 1
                                    ? 'Passport photo inserted'
                                    : '$copies-photo passport sheet inserted');
                              }
                            },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openPageNavigatorSheet() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pages ($_computedPageCount)',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: List.generate(_computedPageCount, (idx) {
                return ActionChip(
                  label: Text('Page ${idx + 1}'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    if (!_printLayout) {
                      // Continuous view: jump proportionally to that page.
                      if (_verticalScrollController.hasClients) {
                        final max =
                            _verticalScrollController.position.maxScrollExtent;
                        _verticalScrollController.animateTo(
                          (max * idx / math.max(1, _computedPageCount))
                              .clamp(0.0, max)
                              .toDouble(),
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOut,
                        );
                      }
                      return;
                    }
                    final keyCtx = _pageKeys[idx]?.currentContext;
                    if (keyCtx != null) {
                      Scrollable.ensureVisible(
                        keyCtx,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOut,
                      );
                    }
                  },
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Color _mixColors(Color a, Color b, double t) => Color.fromARGB(
        255,
        (a.red + (b.red - a.red) * t).round(),
        (a.green + (b.green - a.green) * t).round(),
        (a.blue + (b.blue - a.blue) * t).round(),
      );

  /// Word-style colour picker: Theme Colors (with shades), Standard Colors,
  /// Automatic and More Colors (full palette + hex + RGB). For highlighting it
  /// shows Word's highlight palette and "No Color".
  void _openColorPickerSheet({required bool isHighlight}) {
    // Font colours stay dark for readable document text.
    const fontColors = <int>[
      0xFF17191F, 0xFF42464D, 0xFF263238, 0xFF17324D, 0xFF123B73,
      0xFF174EA6, 0xFF006064, 0xFF14532D, 0xFF365314, 0xFF78350F,
      0xFF9A3412, 0xFF991B1B, 0xFF881337, 0xFF581C87, 0xFF3730A3,
    ];

    // Highlight colours are intentionally light/pastel so text remains legible.
    const highlights = <int>[
      0xFFFFF59D, 0xFFC8E6C9, 0xFFF8BBD0, 0xFFB3E5FC, 0xFFD1C4E9,
      0xFFFFE0B2, 0xFFFFCCBC, 0xFFE6EE9C, 0xFFB2DFDB, 0xFFD7CCC8,
      0xFFFFF9C4, 0xFFDCEDC8, 0xFFF3E5F5, 0xFFE1F5FE, 0xFFFCE4EC,
    ];

    final int? current =
        isHighlight ? _activeTypingStyle.highlightColorValue : _activeTypingStyle.colorValue;
    bool showMore = false;
    int r = 25, g = 118, b = 210;
    final hexCtrl = TextEditingController(text: '1976D2');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.86,
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          void apply(Color? c) {
            _applyInlineFormat((st) => isHighlight
                ? st.copyWith(highlightColorValue: c?.value)
                : st.copyWith(colorValue: c?.value));
            Navigator.pop(ctx);
          }

          // One round colour swatch.
          Widget swatch(Color c, {double size = 28}) {
            final bool selected = current != null && (current & 0xFFFFFF) == (c.value & 0xFFFFFF);
            final bool light = c.computeLuminance() > 0.6;
            return GestureDetector(
              onTap: () => apply(c),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? Theme.of(ctx).colorScheme.primary
                        : Colors.grey.withOpacity(0.55),
                    width: selected ? 2.5 : 1,
                  ),
                ),
                child: selected
                    ? Icon(Icons.check,
                        size: size * 0.6,
                        color: light ? Colors.black87 : Colors.white)
                    : null,
              ),
            );
          }

          // A row of equally spaced swatches that always fills the width.
          Widget swatchRow(List<Color> colors, {int columns = 10}) {
            return Row(
              children: [
                for (int i = 0; i < columns; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 3),
                      child: i < colors.length
                          ? LayoutBuilder(
                              builder: (_, c) => Center(
                                child: swatch(colors[i],
                                    size: math.min(30.0, c.maxWidth)),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
              ],
            );
          }

          Widget sectionTitle(String t) => Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.grey.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(t,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13.5)),
              );

          Widget optionRow({
            required Widget leading,
            required String label,
            required VoidCallback onTap,
            Widget? trailing,
          }) =>
              InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  child: Row(
                    children: [
                      leading,
                      const SizedBox(width: 14),
                      Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
                      if (trailing != null) trailing,
                    ],
                  ),
                ),
              );

          // ----------------------------------------------------- More Colors
          if (showMore) {
            final custom = Color.fromARGB(255, r, g, b);
            // Full palette: 12 hues x 7 lightness levels + a gray strip.
            final hueColors = <List<Color>>[
              for (final l in [0.93, 0.82, 0.70, 0.58, 0.46, 0.34, 0.22])
                [
                  for (int h = 0; h < 360; h += 30)
                    HSLColor.fromAHSL(1, h.toDouble(), 0.85, l).toColor(),
                ],
            ];
            final grays = <Color>[
              for (int i = 0; i < 12; i++)
                Color.fromARGB(255, (255 * (1 - i / 11)).round(),
                    (255 * (1 - i / 11)).round(), (255 * (1 - i / 11)).round()),
            ];
            void setFromRgb() {
              hexCtrl.text = custom.value
                  .toRadixString(16)
                  .padLeft(8, '0')
                  .substring(2)
                  .toUpperCase();
            }

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  16, 0, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => setSheetState(() => showMore = false),
                      ),
                      const Text('More Colors',
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  for (final row in hueColors) swatchRow(row, columns: 12),
                  const SizedBox(height: 4),
                  swatchRow(grays, columns: 12),
                  sectionTitle('Custom'),
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: custom,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.grey),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: TextField(
                          controller: hexCtrl,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 6,
                          decoration: const InputDecoration(
                            prefixText: '#',
                            labelText: 'Hex',
                            counterText: '',
                            isDense: true,
                          ),
                          onChanged: (v) {
                            if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(v)) {
                              final val = int.parse(v, radix: 16);
                              setSheetState(() {
                                r = (val >> 16) & 0xFF;
                                g = (val >> 8) & 0xFF;
                                b = val & 0xFF;
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  for (final ch in [
                    ('R', Colors.red, () => r, (int v) => r = v),
                    ('G', Colors.green, () => g, (int v) => g = v),
                    ('B', Colors.blue, () => b, (int v) => b = v),
                  ])
                    Row(
                      children: [
                        SizedBox(width: 18, child: Text(ch.$1)),
                        Expanded(
                          child: Slider(
                            value: ch.$3().toDouble(),
                            max: 255,
                            activeColor: ch.$2,
                            onChanged: (v) {
                              setSheetState(() {
                                ch.$4(v.round());
                                setFromRgb();
                              });
                            },
                          ),
                        ),
                        SizedBox(
                          width: 34,
                          child: Text('${ch.$3()}', textAlign: TextAlign.end),
                        ),
                      ],
                    ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => apply(custom),
                      child: const Text('Apply'),
                    ),
                  ),
                ],
              ),
            );
          }

          // ------------------------------------------------------ main sheet
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isHighlight ? 'Text Highlight Color' : 'Font Color',
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                ),
                if (isHighlight) ...[
                  sectionTitle('Light Highlight Colors'),
                  swatchRow([for (final h in highlights.take(5)) Color(h)], columns: 5),
                  swatchRow([for (final h in highlights.skip(5).take(5)) Color(h)], columns: 5),
                  swatchRow([for (final h in highlights.skip(10)) Color(h)], columns: 5),
                ] else ...[
                  sectionTitle('Dark Font Colors'),
                  swatchRow([for (final c in fontColors.take(5)) Color(c)], columns: 5),
                  swatchRow([for (final c in fontColors.skip(5).take(5)) Color(c)], columns: 5),
                  swatchRow([for (final c in fontColors.skip(10)) Color(c)], columns: 5),
                ],
                const SizedBox(height: 8),
                const Divider(height: 1),
                optionRow(
                  leading: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: isHighlight ? Colors.transparent : Colors.black,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.grey),
                    ),
                    child: isHighlight ? const Icon(Icons.block, size: 18) : null,
                  ),
                  label: isHighlight ? 'No Color' : 'Automatic',
                  onTap: () => apply(null),
                ),
                const Divider(height: 1),
                optionRow(
                  leading: const Icon(Icons.palette_outlined, size: 30),
                  label: 'More Colors',
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setSheetState(() => showMore = true),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFontFamilyRow(
    BuildContext sheetContext,
    List<String> items,
    Map<String, String> labels,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: items.map((f) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(
              labels[f] ?? f,
              style: TextStyle(fontFamily: f == 'Default' ? null : f),
            ),
            selected: (_activeTypingStyle.fontFamily ?? 'Default') == f,
            onSelected: (_) {
              _applyInlineFormat((s) => s.copyWith(
                    fontFamily: f == 'Default' ? null : f,
                  ));
              Navigator.pop(sheetContext);
            },
          ),
        )).toList(),
      ),
    );
  }

  void _openFontSheet() {
    // Keep generic families separate from the bundled Urdu and English fonts.
    const basicFamilies = ['Default', 'serif', 'sans-serif', 'monospace', 'cursive'];
    const urduFamilies = ['NotoNastaliqUrdu', 'Amiri', 'NotoNaskhArabic'];
    const englishFamilies = ['Tinos', 'Carlito', 'Caladea', 'Cousine'];
    const familyLabels = _kFontLabels;
    final sizes = [10.0, 11.0, 12.0, 12.5, 14.0, 16.0, 18.0, 20.0, 24.0, 28.0];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final maxSheetHeight = MediaQuery.of(ctx).size.height * 0.82;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxSheetHeight),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Font Family', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                // Each category remains on its own horizontally scrollable row.
                const Text('Basic Fonts', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                _buildFontFamilyRow(ctx, basicFamilies, familyLabels),
                const SizedBox(height: 10),
                const Text('Urdu Fonts', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                _buildFontFamilyRow(ctx, urduFamilies, familyLabels),
                const SizedBox(height: 10),
                const Text('English Fonts', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                _buildFontFamilyRow(ctx, englishFamilies, familyLabels),
                const SizedBox(height: 14),
                const Text('Font Size', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: sizes.map((sz) {
                    return ChoiceChip(
                      label: Text('$sz'),
                      selected: (_activeTypingStyle.fontSize ?? 12.5) == sz,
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
      },
    );
  }

  String _toRoman(int n) {
    final map = <int, String>{
      1000: 'M', 900: 'CM', 500: 'D', 400: 'CD',
      100: 'C', 90: 'XC', 50: 'L', 40: 'XL',
      10: 'X', 9: 'IX', 5: 'V', 4: 'IV', 1: 'I',
    };
    var rem = n.clamp(1, 3999);
    final buf = StringBuffer();
    for (final e in map.entries) {
      while (rem >= e.key) {
        buf.write(e.value);
        rem -= e.key;
      }
    }
    return buf.toString();
  }

  String _formatNumberingLabel(int count, String fmt) {
    final alphaLower = String.fromCharCode(96 + ((count - 1) % 26) + 1);
    final alphaUpper = String.fromCharCode(64 + ((count - 1) % 26) + 1);
    return switch (fmt) {
      '1)' => '$count)',
      'I.' => '${_toRoman(count)}.',
      'A.' => '$alphaUpper.',
      'a)' => '$alphaLower)',
      'a.' => '$alphaLower.',
      'i.' => '${_toRoman(count).toLowerCase()}.',
      _ => '$count.',
    };
  }

  void _openBulletsStyleSheet(ParagraphAttributes attrs) {
    final symbols = ['•', '◦', '▪', '❖', '➢', '✓'];
    final currentSym = attrs.listType == ListType.bullet
        ? (attrs.bulletSymbol ?? '•')
        : null;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Bullets',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                GestureDetector(
                  onTap: () {
                    _applyParagraphTransform((a) => a.copyWith(
                          listType: ListType.none,
                          listLevel: 0,
                          bulletSymbol: null,
                        ));
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    width: 62,
                    height: 62,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: currentSym == null
                            ? Theme.of(context).colorScheme.primary
                            : Colors.grey.shade400,
                        width: currentSym == null ? 2.5 : 1,
                      ),
                    ),
                    child: const Text('None',
                        style: TextStyle(
                            color: Colors.black87,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                  ),
                ),
                ...symbols.map((sym) {
                  final selected = currentSym == sym;
                  return GestureDetector(
                    onTap: () {
                      _applyParagraphTransform((a) => a.copyWith(
                            listType: ListType.bullet,
                            bulletSymbol: sym,
                            isChecked: false,
                          ));
                      Navigator.pop(ctx);
                    },
                    child: Container(
                      width: 62,
                      height: 62,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey.shade400,
                          width: selected ? 2.5 : 1,
                        ),
                      ),
                      child: Text(sym,
                          style: const TextStyle(
                              fontSize: 22, color: Colors.black87)),
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _openNumberingStyleSheet(ParagraphAttributes attrs) {
    final formats = [
      ('1.', ['1.', '2.', '3.']),
      ('1)', ['1)', '2)', '3)']),
      ('I.', ['I.', 'II.', 'III.']),
      ('A.', ['A.', 'B.', 'C.']),
      ('a)', ['a)', 'b)', 'c)']),
      ('a.', ['a.', 'b.', 'c.']),
      ('i.', ['i.', 'ii.', 'iii.']),
    ];
    final currentFmt = attrs.listType == ListType.numbered
        ? (attrs.numberingFormat ?? '1.')
        : null;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Numbering',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                GestureDetector(
                  onTap: () {
                    _applyParagraphTransform((a) => a.copyWith(
                          listType: ListType.none,
                          listLevel: 0,
                          numberingFormat: null,
                        ));
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    width: 68,
                    height: 68,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: currentFmt == null
                            ? Theme.of(context).colorScheme.primary
                            : Colors.grey.shade400,
                        width: currentFmt == null ? 2.5 : 1,
                      ),
                    ),
                    child: const Text('None',
                        style: TextStyle(
                            color: Colors.black87,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                  ),
                ),
                ...formats.map((item) {
                  final fmt = item.$1;
                  final preview = item.$2;
                  final selected = currentFmt == fmt;
                  return GestureDetector(
                    onTap: () {
                      _applyParagraphTransform((a) => a.copyWith(
                            listType: ListType.numbered,
                            numberingFormat: fmt,
                            isChecked: false,
                          ));
                      Navigator.pop(ctx);
                    },
                    child: Container(
                      width: 68,
                      height: 68,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey.shade400,
                          width: selected ? 2.5 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: preview
                            .map((line) => Row(
                                  children: [
                                    Text(line,
                                        style: const TextStyle(
                                            fontSize: 9.5,
                                            color: Colors.black87)),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Container(
                                        height: 1,
                                        color: Colors.grey.shade400,
                                      ),
                                    ),
                                  ],
                                ))
                            .toList(),
                      ),
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Paragraphs the current style action applies to (selection / caret).
  List<ParagraphBlock> _styleTargetBlocks() {
    if (_xActive) return _crossSlices().map((x) => x.block).toList();
    if (_allBlocksSelected) {
      return _doc.blocks.whereType<ParagraphBlock>().toList();
    }
    final b = _findParagraph(_activeBlockId);
    return b == null ? <ParagraphBlock>[] : <ParagraphBlock>[b];
  }

  void _applyStyleGalleryItem(String id) {
    switch (id) {
      // ---- paragraph styles ----
      case 'normal':
        _applyHeadingStyle(ParagraphStyleType.normal,
            lineSpacing: 1.25, spaceAfter: 6.0, spaceBefore: 0.0);
        break;
      case 'nospacing':
        _applyHeadingStyle(ParagraphStyleType.normal,
            lineSpacing: 1.0, spaceAfter: 0.0, spaceBefore: 0.0);
        break;
      case 'h1':
        _applyHeadingStyle(ParagraphStyleType.heading1);
        break;
      case 'h2':
        _applyHeadingStyle(ParagraphStyleType.heading2);
        break;
      case 'h3':
        _applyHeadingStyle(ParagraphStyleType.heading3);
        break;
      case 'h4':
        _applyHeadingStyle(ParagraphStyleType.heading4);
        break;
      case 'title':
        _applyHeadingStyle(ParagraphStyleType.title);
        break;
      case 'subtitle':
        _applyHeadingStyle(ParagraphStyleType.subtitle);
        break;
      case 'quote':
        _applyHeadingStyle(ParagraphStyleType.quote,
            alignment: TextAlignOption.center, spaceBefore: 8.0, spaceAfter: 10.0);
        break;
      case 'intensequote':
        _applyHeadingStyle(ParagraphStyleType.quote,
            intenseQuote: true,
            alignment: TextAlignOption.center,
            spaceBefore: 10.0,
            spaceAfter: 12.0);
        break;
      case 'listparagraph':
        _applyHeadingStyle(ParagraphStyleType.normal,
            indentLeft: 36.0, lineSpacing: 1.25, spaceAfter: 6.0, spaceBefore: 0.0);
        break;
      case 'comment':
        _applyHeadingStyle(ParagraphStyleType.normal,
            lineSpacing: 1.0, spaceAfter: 4.0, spaceBefore: 0.0);
        for (final b in _styleTargetBlocks()) {
          b.formatRange(0, b.plainText.length,
              (st) => st.copyWith(fontSize: 10.0));
        }
        _activeTypingStyle = _activeTypingStyle.copyWith(fontSize: 10.0);
        final c = _activeBlockId != null ? _blockControllers[_activeBlockId] : null;
        c?.activeTypingStyle = _activeTypingStyle;
        _syncControllersWithDoc();
        _markDirty();
        setState(() {});
        break;
      case 'code':
        _applyHeadingStyle(ParagraphStyleType.code);
        break;
      // ---- character styles (apply to the selected text / next typing) ----
      case 'subtleemphasis':
        _applyInlineFormat((st) =>
            st.copyWith(italic: true, colorValue: 0xFF595959));
        break;
      case 'emphasis':
        _applyInlineFormat((st) => st.copyWith(italic: true));
        break;
      case 'intenseemphasis':
        _applyInlineFormat((st) =>
            st.copyWith(italic: true, colorValue: 0xFF1F4E79));
        break;
      case 'strong':
        _applyInlineFormat((st) => st.copyWith(bold: true));
        break;
      case 'subtlereference':
        _applyInlineFormat((st) => st.copyWith(
            smallCaps: true, allCaps: false, colorValue: 0xFF5A5A5A));
        break;
      case 'intensereference':
        _applyInlineFormat((st) => st.copyWith(
            smallCaps: true,
            allCaps: false,
            bold: true,
            letterSpacing: 0.5,
            colorValue: 0xFF1F4E79));
        break;
      case 'booktitle':
        _applyInlineFormat((st) =>
            st.copyWith(bold: true, italic: true, letterSpacing: 0.5));
        break;
    }
  }

  void _openHeadingsSheet() {
    final cur = _findParagraph(_activeBlockId)?.attributes;
    final bool dark = _darkPaper;
    final Color ink = dark ? const Color(0xFFE6E8EC) : const Color(0xFF1A1D21);
    final Color paper = dark ? const Color(0xFF1E2128) : Colors.white;
    final Color deep = dark ? const Color(0xFF79B8FF) : const Color(0xFF1F4E79);
    final Color gray = dark ? const Color(0xFFA0A8B3) : const Color(0xFF595959);

    final items = <_StyleGalleryItem>[
      _StyleGalleryItem('normal', 'Normal', true, TextStyle(fontSize: 14, color: ink)),
      _StyleGalleryItem('nospacing', 'No Spacing', true, TextStyle(fontSize: 14, color: ink)),
      _StyleGalleryItem('h1', 'Heading 1', true,
          TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: dark ? const Color(0xFF79B8FF) : const Color(0xFF1B4F9C))),
      _StyleGalleryItem('h2', 'Heading 2', true,
          TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: dark ? const Color(0xFF9ECBFF) : const Color(0xFF245FB3))),
      _StyleGalleryItem('title', 'Title', true,
          TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: ink)),
      _StyleGalleryItem('subtitle', 'Subtitle', true,
          TextStyle(fontSize: 15, letterSpacing: 1.0, color: gray)),
      _StyleGalleryItem('subtleemphasis', 'Subtle Emphasis', false,
          TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: gray)),
      _StyleGalleryItem('emphasis', 'Emphasis', false,
          TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: ink)),
      _StyleGalleryItem('intenseemphasis', 'Intense Emphasis', false,
          TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: deep)),
      _StyleGalleryItem('strong', 'Strong', false,
          TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ink)),
      _StyleGalleryItem('quote', 'Quote', true,
          TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: gray),
          center: true),
      _StyleGalleryItem('intensequote', 'Intense Quote', true,
          TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: deep),
          center: true, lines: true),
      _StyleGalleryItem('subtlereference', 'Subtle Reference', false,
          TextStyle(fontSize: 14, color: gray), smallCaps: true),
      _StyleGalleryItem('intensereference', 'Intense Reference', false,
          TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5, color: deep),
          smallCaps: true),
      _StyleGalleryItem('booktitle', 'Book Title', false,
          TextStyle(fontSize: 14, fontWeight: FontWeight.w700, fontStyle: FontStyle.italic, letterSpacing: 0.5, color: ink)),
      _StyleGalleryItem('listparagraph', 'List Paragraph', true,
          TextStyle(fontSize: 14, color: ink), indent: true),
      _StyleGalleryItem('comment', 'Comment Text', true,
          TextStyle(fontSize: 11, color: ink)),
      _StyleGalleryItem('h3', 'Heading 3', true,
          TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: ink)),
      _StyleGalleryItem('h4', 'Heading 4', true,
          TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ink)),
      _StyleGalleryItem('code', 'Code / Preformatted', true,
          TextStyle(fontSize: 13, fontFamily: 'monospace', color: ink)),
    ].where((item) => item.paragraph).toList();

    bool isCurrent(String id) {
      if (cur == null) return false;
      switch (id) {
        case 'normal':
          return cur.styleType == ParagraphStyleType.normal;
        case 'h1':
          return cur.styleType == ParagraphStyleType.heading1;
        case 'h2':
          return cur.styleType == ParagraphStyleType.heading2;
        case 'h3':
          return cur.styleType == ParagraphStyleType.heading3;
        case 'h4':
          return cur.styleType == ParagraphStyleType.heading4;
        case 'title':
          return cur.styleType == ParagraphStyleType.title;
        case 'subtitle':
          return cur.styleType == ParagraphStyleType.subtitle;
        case 'quote':
          return cur.styleType == ParagraphStyleType.quote && !cur.intenseQuote;
        case 'intensequote':
          return cur.styleType == ParagraphStyleType.quote && cur.intenseQuote;
        case 'code':
          return cur.styleType == ParagraphStyleType.code;
      }
      return false;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final primary = Theme.of(ctx).colorScheme.primary;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Row(
                  children: [
                    Text('Styles',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    Spacer(),
                    Text('¶ paragraph  •  a text',
                        style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final it = items[i];
                    final Widget label = it.smallCaps
                        ? Text.rich(_smallCapsSpan(it.label, it.style))
                        : Text(it.label, style: it.style);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          Navigator.pop(ctx);
                          _applyStyleGalleryItem(it.id);
                        },
                        child: Container(
                          padding: EdgeInsets.fromLTRB(
                              it.indent ? 36 : 12, it.lines ? 8 : 10, 12, it.lines ? 8 : 10),
                          decoration: BoxDecoration(
                            color: paper,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isCurrent(it.id)
                                  ? primary
                                  : Colors.grey.withOpacity(0.35),
                              width: isCurrent(it.id) ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Container(
                                  alignment: it.center
                                      ? Alignment.center
                                      : Alignment.centerLeft,
                                  padding: EdgeInsets.symmetric(
                                      horizontal: it.center ? 24 : 0,
                                      vertical: it.lines ? 6 : 0),
                                  decoration: it.lines
                                      ? BoxDecoration(
                                          border: Border.symmetric(
                                            horizontal: BorderSide(color: deep, width: 1),
                                          ),
                                        )
                                      : null,
                                  child: label,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(it.paragraph ? '¶' : 'a',
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.grey)),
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
      },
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
                  SizedBox(width: 110, child: Text('1st Line: ${firstLine.round()}pt')),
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
    const int maxRows = 200;
    const int maxCols = 30;
    int rows = 3;
    int cols = 3;
    final rowsCtrl = TextEditingController(text: '$rows');
    final colsCtrl = TextEditingController(text: '$cols');

    int readValue(TextEditingController c, int fallback, int max) {
      final n = int.tryParse(c.text.trim());
      return (n ?? fallback).clamp(1, max).toInt();
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          Widget stepper(
            String label,
            TextEditingController c,
            int value,
            int max,
            void Function(int) onChanged,
          ) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove),
                      onPressed: value > 1
                          ? () => setDlg(() {
                                onChanged(value - 1);
                                c.text = '${value - 1}';
                              })
                          : null,
                    ),
                    SizedBox(
                      width: 62,
                      child: TextField(
                        controller: c,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: const InputDecoration(
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) {
                          final n = int.tryParse(v);
                          if (n != null) {
                            setDlg(() => onChanged(n.clamp(1, max).toInt()));
                          }
                        },
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: value < max
                          ? () => setDlg(() {
                                onChanged(value + 1);
                                c.text = '${value + 1}';
                              })
                          : null,
                    ),
                  ],
                ),
              ],
            );
          }

          return AlertDialog(
            title: const Text('Insert Table'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                stepper('Rows:', rowsCtrl, rows, maxRows, (v) => rows = v),
                stepper('Columns:', colsCtrl, cols, maxCols, (v) => cols = v),
                const SizedBox(height: 6),
                Text(
                  'Up to $maxRows rows x $maxCols columns',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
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
                  final r = readValue(rowsCtrl, rows, maxRows);
                  final c = readValue(colsCtrl, cols, maxCols);
                  Navigator.pop(ctx);
                  _insertTable(r, c);
                },
                child: const Text('Insert'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openTableFormattingSheet(TableBlock table, int r, int c) {
    final cell = table.cells[r][c];
    const fillPalette = <int>[
      0xFFFFF2CC, 0xFFFFE0B2, 0xFFFFCDD2, 0xFFF8BBD0,
      0xFFE1BEE7, 0xFFD1C4E9, 0xFFC5CAE9, 0xFFBBDEFB,
      0xFFB3E5FC, 0xFFB2EBF2, 0xFFB2DFDB, 0xFFC8E6C9,
      0xFFDCEDC8, 0xFFF0F4C3, 0xFFFFF9C4, 0xFFFFECB3,
      0xFFEFEBE9, 0xFFCFD8DC, 0xFFECEFF1, 0xFFF5F5F5,
      0xFF90CAF9, 0xFFA5D6A7, 0xFFFFAB91, 0xFFCE93D8,
    ];
    const borderPalette = <int>[
      0xFF000000, 0xFF424242, 0xFF757575, 0xFFBDBDBD,
      0xFF1B5E20, 0xFF2E7D32, 0xFF66BB6A, 0xFF00695C,
      0xFF00838F, 0xFF0277BD, 0xFF1565C0, 0xFF283593,
      0xFF4527A0, 0xFF6A1B9A, 0xFFAD1457, 0xFFC62828,
      0xFFD84315, 0xFFEF6C00, 0xFFF9A825, 0xFF827717,
      0xFF795548, 0xFF607D8B, 0xFF00ACC1, 0xFF5E35B1,
    ];

    void applyFill(int? color) {
      _recordUndoSnapshot();
      setState(() => cell.backgroundColorValue = color);
      _markDirty(scheduleStats: false);
    }

    void applyBorder(int color) {
      _recordUndoSnapshot();
      setState(() => table.borderColorValue = color);
      _markDirty(scheduleStats: false);
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36, height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.onSurface.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _buildTableColorSection(
                      context: ctx,
                      title: 'Cell Background',
                      colors: fillPalette.take(6).toList(),
                      selectedColor: cell.backgroundColorValue,
                      allowClear: true,
                      onColor: (color) => applyFill(color),
                      onMore: () => _showTableMoreColors(
                        title: 'Cell Background',
                        initialColor: cell.backgroundColorValue ?? fillPalette.first,
                        onColor: (color) => applyFill(color),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildTableColorSection(
                      context: ctx,
                      title: 'Border Color',
                      colors: borderPalette.take(6).toList(),
                      selectedColor: table.borderColorValue,
                      onColor: (color) {
                        if (color != null) applyBorder(color);
                      },
                      onMore: () => _showTableMoreColors(
                        title: 'Border Color',
                        initialColor: table.borderColorValue,
                        onColor: applyBorder,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Custom cell colouring',
                    style: Theme.of(ctx).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 7),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    var direction = 'Horizontal';
                    var mode = 'Range';
                    var count = 4;
                    var startRow = r + 1;
                    var startCol = c + 1;
                    var chosenColor = cell.backgroundColorValue ?? fillPalette.first;
                    final rowController = TextEditingController(text: '$startRow');
                    final colController = TextEditingController(text: '$startCol');
                    final countController = TextEditingController(text: '$count');
                    final coordinatesController = TextEditingController();
                    showDialog<void>(
                      context: ctx,
                      builder: (dialogContext) => StatefulBuilder(
                        builder: (dialogContext, setDialogState) => AlertDialog(
                          title: const Text('Custom cell colouring'),
                          content: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                DropdownButtonFormField<String>(
                                  value: mode,
                                  decoration: const InputDecoration(labelText: 'Selection mode'),
                                  items: const [
                                    DropdownMenuItem(value: 'Range', child: Text('Consecutive range')),
                                    DropdownMenuItem(value: 'Manual', child: Text('Manual cell positions')),
                                  ],
                                  onChanged: (value) {
                                    if (value != null) setDialogState(() => mode = value);
                                  },
                                ),
                                if (mode == 'Range') ...[
                                  const SizedBox(height: 10),
                                  DropdownButtonFormField<String>(
                                    value: direction,
                                    decoration: const InputDecoration(labelText: 'Direction'),
                                    items: const [
                                      DropdownMenuItem(value: 'Horizontal', child: Text('Horizontal (row)')),
                                      DropdownMenuItem(value: 'Vertical', child: Text('Vertical (column)')),
                                    ],
                                    onChanged: (value) {
                                      if (value != null) setDialogState(() => direction = value);
                                    },
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: rowController,
                                          keyboardType: TextInputType.number,
                                          decoration: const InputDecoration(labelText: 'Start row'),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: TextField(
                                          controller: colController,
                                          keyboardType: TextInputType.number,
                                          decoration: const InputDecoration(labelText: 'Start column'),
                                        ),
                                      ),
                                    ],
                                  ),
                                  TextField(
                                    controller: countController,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(labelText: 'Number of cells'),
                                  ),
                                ] else ...[
                                  const SizedBox(height: 8),
                                  const Text('Enter cell positions as row,column separated by semicolons. Example: 1,1; 1,3; 2,4'),
                                  TextField(
                                    controller: coordinatesController,
                                    maxLines: 2,
                                    decoration: const InputDecoration(
                                      labelText: 'Cell positions (1-based)',
                                      hintText: '1,1; 1,3; 2,4',
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 14),
                                const Text('Apply the same colour'),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: fillPalette.take(12).map((value) {
                                    final selected = chosenColor == value;
                                    return InkWell(
                                      onTap: () => setDialogState(() => chosenColor = value),
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: Color(value),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: selected ? Theme.of(dialogContext).colorScheme.primary : Theme.of(dialogContext).colorScheme.outlineVariant,
                                            width: selected ? 3 : 1,
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () => _showTableMoreColors(
                                      title: 'Choose range colour',
                                      initialColor: chosenColor,
                                      onColor: (value) => setDialogState(() => chosenColor = value),
                                    ),
                                    icon: const Icon(Icons.palette_outlined),
                                    label: const Text('More Colors'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () {
                                final targets = <List<int>>[];
                                if (mode == 'Range') {
                                  final sr = int.tryParse(rowController.text) ?? 0;
                                  final sc = int.tryParse(colController.text) ?? 0;
                                  final n = int.tryParse(countController.text) ?? 0;
                                  if (sr < 1 || sr > table.rows || sc < 1 || sc > table.cols || n < 1 || n > 100) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Enter a valid starting cell and count (table: ${table.rows} × ${table.cols}).')),
                                    );
                                    return;
                                  }
                                  for (var offset = 0; offset < n; offset++) {
                                    final rr = direction == 'Horizontal' ? sr - 1 : sr - 1 + offset;
                                    final cc = direction == 'Horizontal' ? sc - 1 + offset : sc - 1;
                                    if (rr >= table.rows || cc >= table.cols) break;
                                    targets.add([rr, cc]);
                                  }
                                } else {
                                  for (final part in coordinatesController.text.split(';')) {
                                    final pieces = part.trim().split(',');
                                    if (pieces.length != 2) continue;
                                    final rr = int.tryParse(pieces[0].trim());
                                    final cc = int.tryParse(pieces[1].trim());
                                    if (rr != null && cc != null && rr >= 1 && rr <= table.rows && cc >= 1 && cc <= table.cols) {
                                      targets.add([rr - 1, cc - 1]);
                                    }
                                  }
                                  if (targets.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('Enter at least one valid cell position.')),
                                    );
                                    return;
                                  }
                                }
                                if (targets.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('No cells fit in that direction from the starting position.')),
                                  );
                                  return;
                                }
                                _recordUndoSnapshot();
                                setState(() {
                                  for (final position in targets) {
                                    final target = table.cells[position[0]][position[1]];
                                    if (!target.isMergedPlaceholder) {
                                      target.backgroundColorValue = chosenColor;
                                    }
                                  }
                                });
                                _markDirty(scheduleStats: false);
                                Navigator.pop(dialogContext);
                                Navigator.pop(ctx);
                              },
                              child: const Text('Apply'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.grid_on),
                  label: const Text('Choose cells and apply same colour'),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Table Borders',
                    style: Theme.of(ctx).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 7,
                children: TableBorderStyle.values.map((bs) => ChoiceChip(
                  label: Text(bs.name),
                  selected: table.borderStyle == bs,
                  onSelected: (_) {
                    _recordUndoSnapshot();
                    setState(() => table.borderStyle = bs);
                    _markDirty(scheduleStats: false);
                    Navigator.pop(ctx);
                  },
                )).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTableColorSection({
    required BuildContext context,
    required String title,
    required List<int> colors,
    required int? selectedColor,
    required ValueChanged<int?> onColor,
    required VoidCallback onMore,
    bool allowClear = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 8,
          children: [
            if (allowClear)
              InkWell(
                onTap: () => onColor(null),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 30, height: 30,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.clear, size: 16),
                ),
              ),
            for (final color in colors)
              InkWell(
                onTap: () => onColor(color),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 30, height: 30,
                  decoration: BoxDecoration(
                    color: Color(color),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selectedColor == color
                          ? Theme.of(context).colorScheme.primary
                          : Colors.grey.shade400,
                      width: selectedColor == color ? 2.5 : 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            onPressed: onMore,
            icon: const Icon(Icons.palette_outlined, size: 17),
            label: const Text('More Colors'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              alignment: Alignment.centerLeft,
            ),
          ),
        ),
      ],
    );
  }

  void _showTableMoreColors({
    required String title,
    required int initialColor,
    required ValueChanged<int> onColor,
  }) {
    Color selected = Color(initialColor);
    const grayscale = <Color>[
      Color(0xFFFFFFFF), Color(0xFFF2F2F2), Color(0xFFE0E0E0),
      Color(0xFFD0D0D0), Color(0xFFBFBFBF), Color(0xFFA6A6A6),
      Color(0xFF999999), Color(0xFF808080), Color(0xFF737373),
      Color(0xFF666666), Color(0xFF595959), Color(0xFF404040),
      Color(0xFF333333), Color(0xFF262626), Color(0xFF1A1A1A),
      Color(0xFF0D0D0D), Color(0xFF000000),
    ];
    const hues = <Color>[
      Color(0xFFC00000), Color(0xFFFF0000), Color(0xFFFF6600),
      Color(0xFFFF9900), Color(0xFFFFCC00), Color(0xFFFFFF00),
      Color(0xFF92D050), Color(0xFF00B050), Color(0xFF00B0F0),
      Color(0xFF00B0F0), Color(0xFF0070C0), Color(0xFF002060),
      Color(0xFF7030A0), Color(0xFFCC00CC), Color(0xFFFF3399),
      Color(0xFFFF0066),
    ];
    const accents = <Color>[
      Color(0xFF4472C4), Color(0xFFED7D31), Color(0xFFA5A5A5),
      Color(0xFFFFC000), Color(0xFF5B9BD5), Color(0xFF70AD47),
      Color(0xFF264478), Color(0xFF9E480E), Color(0xFF636363),
      Color(0xFF997300), Color(0xFF255E91), Color(0xFF43682B),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setPickerState) {
          Widget swatch(Color color, {double width = 42, double height = 42}) {
            final isSelected = selected.value == color.value;
            return InkWell(
              onTap: () => setPickerState(() => selected = color),
              borderRadius: BorderRadius.circular(5),
              child: Container(
                width: width,
                height: height,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: isSelected
                        ? Theme.of(sheetContext).colorScheme.primary
                        : Theme.of(sheetContext).colorScheme.outlineVariant,
                    width: isSelected ? 2.5 : 1,
                  ),
                ),
              ),
            );
          }

          Widget paletteGrid(List<Color> colors, {int columns = 6}) {
            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 3,
              crossAxisSpacing: 3,
              childAspectRatio: 1.12,
              children: colors.map((color) => Center(child: swatch(color,
                width: double.infinity, height: 42))).toList(),
            );
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20, 14, 20, 18 + MediaQuery.of(sheetContext).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38, height: 4,
                      decoration: BoxDecoration(
                        color: Theme.of(sheetContext).colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(title, style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  )),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: Container(
                        height: 42,
                        decoration: BoxDecoration(
                          color: selected,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: Theme.of(sheetContext).colorScheme.outlineVariant),
                        ),
                      )),
                      const SizedBox(width: 12),
                      Text('#${selected.value.toRadixString(16).substring(2).toUpperCase()}',
                        style: Theme.of(sheetContext).textTheme.titleSmall),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Theme and grayscale colors',
                    style: Theme.of(sheetContext).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  paletteGrid(grayscale),
                  const SizedBox(height: 12),
                  Text('Standard colors',
                    style: Theme.of(sheetContext).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  paletteGrid(hues, columns: 8),
                  const SizedBox(height: 12),
                  Text('Accent colors',
                    style: Theme.of(sheetContext).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  paletteGrid(accents, columns: 6),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          onColor(selected.value);
                          Navigator.pop(sheetContext);
                        },
                        child: const Text('Apply'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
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

  /// Tapping on link text opens the link.
  void _maybeOpenLinkAtCaret(ParagraphBlock block, TextEditingController ctrl) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final sel = ctrl.selection;
      if (!sel.isValid || !sel.isCollapsed) return;
      final int off = sel.baseOffset;
      int pos = 0;
      for (final run in block.runs) {
        final int end = pos + run.text.length;
        final url = run.style.linkUrl;
        if (url != null && run.text.isNotEmpty && off > pos && off < end) {
          _launchExternalUrl(url);
          return;
        }
        pos = end;
      }
    });
  }

  Future<void> _launchExternalUrl(String rawUrl) async {
    var raw = rawUrl.trim();
    if (!raw.contains(':')) raw = 'https://$raw';
    final uri = Uri.tryParse(raw);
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

    bool isNormalMargins(PageSettings value) =>
        value.marginTop == 38 &&
        value.marginBottom == 38 &&
        value.marginLeft == 36 &&
        value.marginRight == 36;
    bool isNarrowMargins(PageSettings value) =>
        value.marginTop == 18 &&
        value.marginBottom == 18 &&
        value.marginLeft == 18 &&
        value.marginRight == 18;
    bool isWideMargins(PageSettings value) =>
        value.marginTop == 54 &&
        value.marginBottom == 54 &&
        value.marginLeft == 54 &&
        value.marginRight == 54;

    String positionLabel(PageNumberPosition position) {
      switch (position) {
        case PageNumberPosition.none:
          return 'No page number';
        case PageNumberPosition.headerLeft:
          return 'Header — Left';
        case PageNumberPosition.headerCenter:
          return 'Header — Center';
        case PageNumberPosition.headerRight:
          return 'Header — Right';
        case PageNumberPosition.footerLeft:
          return 'Footer — Left';
        case PageNumberPosition.footerCenter:
          return 'Footer — Center';
        case PageNumberPosition.footerRight:
          return 'Footer — Right';
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Page Layout',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                const Text('Paper size'),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('A4'),
                      selected: ps.pageSize == PageSizeOption.a4,
                      onSelected: (_) => setSheet(
                          () => ps = ps.copyWith(pageSize: PageSizeOption.a4)),
                    ),
                    ChoiceChip(
                      label: const Text('Letter'),
                      selected: ps.pageSize == PageSizeOption.letter,
                      onSelected: (_) => setSheet(
                          () => ps = ps.copyWith(pageSize: PageSizeOption.letter)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Orientation'),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Portrait'),
                      selected: ps.orientation == PageOrientation.portrait,
                      onSelected: (_) => setSheet(() => ps =
                          ps.copyWith(orientation: PageOrientation.portrait)),
                    ),
                    ChoiceChip(
                      label: const Text('Landscape'),
                      selected: ps.orientation == PageOrientation.landscape,
                      onSelected: (_) => setSheet(() => ps =
                          ps.copyWith(orientation: PageOrientation.landscape)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Page margins'),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Normal'),
                      selected: isNormalMargins(ps),
                      onSelected: (_) => setSheet(() => ps = ps.copyWith(
                            marginTop: 38,
                            marginBottom: 38,
                            marginLeft: 36,
                            marginRight: 36,
                          )),
                    ),
                    ChoiceChip(
                      label: const Text('Narrow'),
                      selected: isNarrowMargins(ps),
                      onSelected: (_) => setSheet(() => ps = ps.copyWith(
                            marginTop: 18,
                            marginBottom: 18,
                            marginLeft: 18,
                            marginRight: 18,
                          )),
                    ),
                    ChoiceChip(
                      label: const Text('Wide'),
                      selected: isWideMargins(ps),
                      onSelected: (_) => setSheet(() => ps = ps.copyWith(
                            marginTop: 54,
                            marginBottom: 54,
                            marginLeft: 54,
                            marginRight: 54,
                          )),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show Page Numbers'),
                  value: ps.showPageNumbers,
                  onChanged: (v) => setSheet(
                      () => ps = ps.copyWith(showPageNumbers: v)),
                ),
                if (ps.showPageNumbers) ...[
                  const Text('Page number position'),
                  DropdownButton<PageNumberPosition>(
                    value: ps.pageNumberPosition,
                    isExpanded: true,
                    items: PageNumberPosition.values
                        .where((p) => p != PageNumberPosition.none)
                        .map((p) => DropdownMenuItem(
                              value: p,
                              child: Text(positionLabel(p)),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setSheet(
                            () => ps = ps.copyWith(pageNumberPosition: v));
                      }
                    },
                  ),
                ],
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () {
                      _recordUndoSnapshot();
                      setState(() {
                        _doc.pageSettings = ps;
                        // Page Setup options describe the physical page, so
                        // show the matching page preview after applying them.
                        _printLayout = true;
                      });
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
      ),
    );
  }

  void _openHeaderFooterDialog({required bool isHeader}) {
    final current = isHeader ? _doc.pageSettings.header : _doc.pageSettings.footer;
    final ctrl = TextEditingController(text: current.text);
    var config = current;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(isHeader ? 'Edit Header' : 'Edit Footer'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    labelText: isHeader ? 'Header Text' : 'Footer Text',
                    hintText: isHeader
                        ? 'Text shown at the top of every page'
                        : 'Text shown at the bottom of every page',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.format_bold,
                          color: config.bold
                              ? Theme.of(context).colorScheme.primary
                              : null),
                      onPressed: () =>
                          setDlg(() => config = config.copyWith(bold: !config.bold)),
                    ),
                    IconButton(
                      icon: Icon(Icons.format_italic,
                          color: config.italic
                              ? Theme.of(context).colorScheme.primary
                              : null),
                      onPressed: () =>
                          setDlg(() => config = config.copyWith(italic: !config.italic)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.format_align_left),
                      onPressed: () => setDlg(() =>
                          config = config.copyWith(alignment: TextAlignOption.left)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.format_align_center),
                      onPressed: () => setDlg(() =>
                          config = config.copyWith(alignment: TextAlignOption.center)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.format_align_right),
                      onPressed: () => setDlg(() =>
                          config = config.copyWith(alignment: TextAlignOption.right)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final updated = config.copyWith(text: ctrl.text);
                _recordUndoSnapshot();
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
    ).whenComplete(ctrl.dispose);
  }

  void _showWordCountDialog() {
    final s = DocumentStats.compute(_doc, computedPages: _computedPageCount);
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

  Future<List<File>> _scanDeviceWordFiles() async {
    final found = <File>[];
    final seen = <String>{};
    final dirs = <Directory>[];
    try {
      dirs.add(await getApplicationDocumentsDirectory());
    } catch (_) {}
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) dirs.add(ext);
    } catch (_) {}
    dirs.add(Directory('/storage/emulated/0/Download'));
    dirs.add(Directory('/storage/emulated/0/Documents'));

    for (final dir in dirs) {
      try {
        if (!await dir.exists()) continue;
        for (final entity in dir.listSync(followLinks: false)) {
          if (entity is File) {
            final lower = entity.path.toLowerCase();
            if ((lower.endsWith('.docx') || lower.endsWith('.txt')) &&
                seen.add(entity.path)) {
              found.add(entity);
            }
          }
        }
      } catch (_) {}
    }
    return found;
  }

  void _openByPathDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Word File (.docx / .txt)'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'File Path',
            hintText: '/storage/emulated/0/Download/Assignment.docx',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final p = ctrl.text.trim();
              Navigator.pop(ctx);
              if (p.isNotEmpty) openExternalFile(p);
            },
            child: const Text('Open'),
          ),
        ],
      ),
    );
  }

  Future<void> _openDocumentMenuSheet() async {
    final savedDocs = await _DocumentStorageService.listDocuments();
    final deviceFiles = await _scanDeviceWordFiles();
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
            const Text('Darsnexa Word Documents',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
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
                  avatar: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('Open Path'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openByPathDialog();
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
            if (deviceFiles.isNotEmpty) ...[
              const Divider(height: 24),
              const Text('Device Word Files (.docx / .txt)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              ...deviceFiles.map((f) {
                final name = f.path.split(Platform.pathSeparator).last;
                return ListTile(
                  leading: const Icon(Icons.article_outlined),
                  title: Text(name),
                  subtitle: Text(f.path, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () {
                    Navigator.pop(ctx);
                    openExternalFile(f.path);
                  },
                );
              }),
            ],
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


/// Builds a real first-page preview for imported DOCX files using the same
/// DOCX importer and PDF exporter as the in-app Word editor. The temporary PDF
/// is removed after its first page has been rasterized into the cover cache.
class WordDocumentCoverGenerator {
  const WordDocumentCoverGenerator._();

  static Future<String?> generateCover({
    required String documentId,
    required String docxPath,
    required PdfCoverService coverService,
  }) async {
    if (!docxPath.toLowerCase().endsWith('.docx')) return null;
    File? temporaryPdf;
    try {
      final WordDocument document =
          await _DocumentImporter.fromFile(File(docxPath));
      // Keep temporary export names unique when two documents share a title.
      document.title = '${document.title}_$documentId';
      temporaryPdf = await _WordExportService.exportPdf(document);
      return await coverService.generateCover(
        documentId: documentId,
        pdfPath: temporaryPdf.path,
      );
    } on Object {
      // A thumbnail is an enhancement; it must never block opening/importing.
      return null;
    } finally {
      if (temporaryPdf != null) {
        try {
          if (await temporaryPdf.exists()) await temporaryPdf.delete();
        } on Object {
          // Ignore cache cleanup failures; the source document remains safe.
        }
      }
    }
  }
}
