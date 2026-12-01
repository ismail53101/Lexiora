import 'dart:ui';

class TextBlockStyle {
  const TextBlockStyle({
    this.fontSize = 12,
    this.color = const Color(0xFF111111),
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });

  final double fontSize;
  final Color color;
  final bool bold;
  final bool italic;
  final bool underline;

  TextBlockStyle copyWith({
    double? fontSize,
    Color? color,
    bool? bold,
    bool? italic,
    bool? underline,
  }) =>
      TextBlockStyle(
        fontSize: fontSize ?? this.fontSize,
        color: color ?? this.color,
        bold: bold ?? this.bold,
        italic: italic ?? this.italic,
        underline: underline ?? this.underline,
      );
}

class EditableTextBlock {
  EditableTextBlock({
    required this.id,
    required this.pageIndex,
    required this.text,
    required this.imageRect,
    required this.pdfRect,
    required this.backgroundColor,
    this.style = const TextBlockStyle(),
    this.isNew = false,
    this.deleted = false,
  });

  final String id;
  final int pageIndex;
  String text;
  Rect imageRect;
  Rect pdfRect;
  Color backgroundColor;
  TextBlockStyle style;
  bool isNew;
  bool deleted;

  EditableTextBlock copy() => EditableTextBlock(
        id: id,
        pageIndex: pageIndex,
        text: text,
        imageRect: imageRect,
        pdfRect: pdfRect,
        backgroundColor: backgroundColor,
        style: style,
        isNew: isNew,
        deleted: deleted,
      );
}
