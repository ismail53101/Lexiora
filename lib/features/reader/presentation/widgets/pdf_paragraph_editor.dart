// Acrobat-style paragraph-block editing for existing PDF text.
//
// This is the "Edit PDF" engine layer for text that already lives in the
// page's content stream. The flow mirrors Acrobat's own Edit PDF:
//
//   tap a paragraph  ->  the whole text block is detected and outlined
//   (dashed "four sides" box), and its text opens in a transparent,
//   in-place editor that covers the original run glyphs, so typing looks
//   and feels like editing a Word document: cursor, insert, delete, paste,
//   text flows across lines. No new text box or annotation is created.
//
//   commit  ->  [PdfEditingController.apply] drives the engine's real
//   paragraph rewriter ([PdfParagraphReflow.reflowText]): the edited text
//   is written back into the content stream, the paragraph re-wraps at its
//   column width, following lines cascade up or down, and the change lands
//   as one ordinary revision - undo/redo and Save PDF both operate on it
//   and the saved bytes contain the modified text.
//
//   Paragraphs whose layout the engine cannot re-flow (multi-column,
//   justified, mid-paragraph font changes, absolutely-positioned follow-up
//   content) fall back to a targeted single-line correction
//   ([PdfContentEditing.replaceElementText]) when the edit fits inside one
//   line; anything that cannot be applied honestly is reported as
//   [PdfBlockCommitResult.unsupported] so the UI can say so instead of
//   faking an edit.

import 'dart:math' as math;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/material.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';

/// One visual line of a [PdfTextBlock]: the page-content text element that
/// draws it, with the geometry the engine's paragraph grouping uses.
class PdfTextBlockLine {
  const PdfTextBlockLine({
    required this.element,
    required this.text,
    required this.originX,
    required this.baselineY,
    required this.fontSize,
    required this.fontName,
  });

  final PdfContentElement element;

  /// The decoded text of the run, exactly as the engine reads it.
  final String text;

  /// Line-matrix origin x (text space), like the engine's reflow line.
  final double originX;

  /// Line-matrix baseline y (text space).
  final double baselineY;

  /// The `Tf` size in effect.
  final double fontSize;

  /// The active /Font resource name.
  final String? fontName;
}

/// A paragraph-shaped block of existing page-content text: the lines the
/// engine's reflow would group together, plus the geometry the in-place
/// editor needs.
class PdfTextBlock {
  const PdfTextBlock({
    required this.pageIndex,
    required this.lines,
    required this.bounds,
    required this.fontSize,
    required this.firstLine,
  });

  final int pageIndex;

  /// Lines in reading order (top to bottom).
  final List<PdfTextBlockLine> lines;

  /// Union of the line bounds in page (user) space - the dashed outline and
  /// the editor cover rect.
  final PdfRect bounds;

  /// The block's dominant font size in PDF points.
  final double fontSize;

  /// The line the user tapped, before any expansion.
  final PdfTextBlockLine firstLine;

  /// The paragraph as one logical string, joined exactly the way the
  /// engine's reflow layer joins a paragraph group, so it can be used as
  /// `reflowText(find:)` and as the editor's initial text.
  String get joined => joinParagraphText(<String>[
    for (final PdfTextBlockLine line in lines) line.text,
  ]);
}

/// Joins paragraph lines into one logical string, replicating the engine's
/// join exactly: each line is trimmed, soft hyphens at line ends are
/// repaired, other line breaks become a single space, and all runs of
/// whitespace collapse to one space.
String joinParagraphText(List<String> lineTexts) {
  final StringBuffer buffer = StringBuffer();
  for (final String raw in lineTexts) {
    final String piece = raw.trim();
    if (buffer.isEmpty) {
      buffer.write(piece);
      continue;
    }
    final String soFar = buffer.toString();
    if (soFar.endsWith('-') && piece.isNotEmpty) {
      buffer
        ..clear()
        ..write(soFar.substring(0, soFar.length - 1))
        ..write(piece);
    } else {
      buffer
        ..write(' ')
        ..write(piece);
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// The end offset of each line's segment inside the joined text, so a tap
/// can place the cursor inside the right line of the in-place editor.
List<int> paragraphLineEndOffsets(List<String> lineTexts) {
  final List<int> ends = <int>[];
  final StringBuffer buffer = StringBuffer();
  for (final String raw in lineTexts) {
    final String piece = raw.trim();
    if (buffer.isEmpty) {
      buffer.write(piece);
    } else {
      final String soFar = buffer.toString();
      if (soFar.endsWith('-') && piece.isNotEmpty) {
        buffer
          ..clear()
          ..write(soFar.substring(0, soFar.length - 1))
          ..write(piece);
      } else {
        buffer
          ..write(' ')
          ..write(piece);
      }
    }
    ends.add(buffer.length);
  }
  return ends;
}

/// Whether [placement]'s text matrix is a pure translation (`a == d == 1`,
/// `b == c == 0`) - the horizontal, unrotated runs the engine's reflow and
/// this detector consider.
bool _matrixIsPlainText(PdfTextPlacement placement) {
  final PdfMatrix m = placement.matrix;
  return (m.a - 1).abs() < 1e-6 &&
      m.b.abs() < 1e-6 &&
      m.c.abs() < 1e-6 &&
      (m.d - 1).abs() < 1e-6;
}

bool _sameCtm(PdfContentElement a, PdfContentElement b) {
  final PdfMatrix x = a.ctm;
  final PdfMatrix y = b.ctm;
  return (x.a - y.a).abs() < 1e-9 &&
      (x.b - y.b).abs() < 1e-9 &&
      (x.c - y.c).abs() < 1e-9 &&
      (x.d - y.d).abs() < 1e-9 &&
      (x.e - y.e).abs() < 1e-9 &&
      (x.f - y.f).abs() < 1e-9;
}

/// Whether [element] is a horizontal, unrotated text run the paragraph
/// detector will consider - the geometric counterpart of the engine's
/// reflow eligibility.
bool _eligibleLine(PdfContentElement element) {
  if (element.kind != PdfElementKind.text) return false;
  final PdfTextPlacement? placement = element.textPlacement;
  if (placement == null || element.resourceName == null) return false;
  if (placement.fontSize <= 0) return false;
  if ((element.text ?? '').trim().isEmpty) return false;
  if (!_matrixIsPlainText(placement)) return false;
  return true;
}

PdfTextBlockLine _asLine(PdfContentElement element) => PdfTextBlockLine(
  element: element,
  text: element.text ?? '',
  originX: element.textPlacement!.matrix.e,
  baselineY: element.textPlacement!.matrix.f,
  fontSize: element.textPlacement!.fontSize,
  fontName: element.resourceName,
);

/// Detects the paragraph block containing the run at page point ([x], [y])
/// on page [pageIndex], or null when there is no text there (a scanned or
/// blank page).
///
/// The grouping mirrors the engine's paragraph scan
/// (`PdfParagraphReflow._reflowGroups` in dart_pdf_editor's engine)
/// rule-for-rule, implemented over the public element model:
///
/// * a sequential scan in content-stream order (not a nearest-neighbour
///   walk), so the detected block is exactly the block `reflowText` will
///   rewrite;
/// * consecutive lines of the SAME text object, reached by a relative
///   downward break (`T*` or a `0 -y Td/TD`) - no absolute repositioning,
///   no new `BT`;
/// * same /Font resource and size, left-aligned on the group's first line
///   x, with a regular leading seeded from the group's first pair.
PdfTextBlock? pdfTextBlockAt(
  PdfEditingController controller,
  int pageIndex,
  double x,
  double y,
) {
  final PdfPageElements elements = controller.elementsOn(pageIndex);

  PdfContentElement? tapped;
  for (final PdfContentElement hit in elements.elementsAt(x, y)) {
    if (_eligibleLine(hit) && hit.bounds != null) {
      tapped = hit;
      break;
    }
  }
  if (tapped == null) return null;

  final PdfTextBlockLine tappedLine = _asLine(tapped);

  // Candidate lines: eligible text runs of the same text space (identical
  // ctm), in content-stream order like the engine's scan.
  final List<PdfTextBlockLine> candidates = <PdfTextBlockLine>[];
  for (final PdfContentElement element in elements.elements) {
    if (!_eligibleLine(element) || element.bounds == null) continue;
    if (!_sameCtm(element, tapped)) continue;
    candidates.add(_asLine(element));
  }

  // The engine's grouping scan, mirrored exactly: groups grow only while
  // each next line was reached from the previous one by a relative
  // downward break inside the same text object, shares the group's first
  // line x, font and size, and keeps the leading regular.
  final List<List<PdfTextBlockLine>> groups = <List<PdfTextBlockLine>>[];
  List<PdfTextBlockLine>? current;
  double? groupX;
  double? groupLeading;

  void closeGroup() {
    // `current` is captured and reassigned in the loop, so the closure
    // cannot rely on flow-analysis promotion - hence the explicit `!`
    // (the engine's own grouping closure does the same).
    if (current != null && current!.isNotEmpty) {
      groups.add(current!);
    }
    current = null;
    groupX = null;
    groupLeading = null;
  }

  for (final PdfTextBlockLine line in candidates) {
    if (current == null) {
      current = <PdfTextBlockLine>[line];
      groupX = line.originX;
      continue;
    }
    final PdfTextBlockLine previous = current!.last;
    final double pitch = previous.baselineY - line.baselineY;
    final double xtol = math.max(1.0, line.fontSize * 0.1);
    final bool sameColumn = (line.originX - groupX!).abs() <= xtol;
    final bool sameFont =
        line.fontName == previous.fontName &&
        (line.fontSize - previous.fontSize).abs() < 0.01;
    final bool relative =
        _relativeDownBetween(elements, previous, line) && pitch > 0;
    bool consistentLeading = relative;
    if (relative && groupLeading != null) {
      final double ltol = math.max(0.5, groupLeading! * 0.08);
      consistentLeading = (pitch - groupLeading!).abs() <= ltol;
    }
    if (sameColumn && sameFont && relative && consistentLeading) {
      groupLeading ??= pitch;
      current!.add(line);
    } else {
      closeGroup();
      current = <PdfTextBlockLine>[line];
      groupX = line.originX;
    }
  }
  closeGroup();

  List<PdfTextBlockLine> lines = const <PdfTextBlockLine>[];
  for (final List<PdfTextBlockLine> group in groups) {
    for (final PdfTextBlockLine line in group) {
      if (line.element.id == tapped.id) {
        lines = group;
        break;
      }
    }
    if (lines.isNotEmpty) break;
  }
  if (lines.isEmpty) {
    // The tapped line never groups (e.g. a continuation show); editing it
    // as a one-line block is still the honest fallback target.
    lines = <PdfTextBlockLine>[tappedLine];
  }

  // Union bounds of the block in page space (includes the ctm, so the
  // outline is correct even for text inside form XObjects).
  PdfRect bounds = tapped.bounds!;
  for (final PdfTextBlockLine line in lines) {
    final PdfRect b = line.element.bounds!;
    bounds = PdfRect(
      bounds.left < b.left ? bounds.left : b.left,
      bounds.bottom < b.bottom ? bounds.bottom : b.bottom,
      bounds.right > b.right ? bounds.right : b.right,
      bounds.top > b.top ? bounds.top : b.top,
    );
  }

  return PdfTextBlock(
    pageIndex: pageIndex,
    lines: lines,
    bounds: bounds,
    fontSize: tappedLine.fontSize,
    firstLine: tappedLine,
  );
}

/// Whether [line] was reached from [previous] by a relative downward break
/// inside the same text object - the only way the engine lets a line join
/// a paragraph. Scans the content operations between the two shows:
///
/// * a `BT`/`ET` in between means a different text object - never joins;
/// * the last positioning operator before [line]'s show must be `T*`, or a
///   `Td`/`TD` that only moves down (`tx == 0`, `ty < 0`);
/// * no positioning operator at all means [line] continues [previous]'s
///   line (`cont`) - not a paragraph line.
bool _relativeDownBetween(
  PdfPageElements elements,
  PdfTextBlockLine previous,
  PdfTextBlockLine line,
) {
  // No other show may sit between the two lines - the engine scans every
  // line of the object, and an intervening one (even an ineligible run)
  // breaks the paragraph chain.
  for (final PdfContentElement between in elements.elements) {
    if (between.kind == PdfElementKind.text &&
        between.start > previous.element.start &&
        between.start < line.element.start) {
      return false;
    }
  }
  ContentOperation? move;
  for (int i = previous.element.start + 1; i < line.element.start; i++) {
    final ContentOperation op = elements.operations[i];
    switch (op.operator) {
      case 'BT':
      case 'ET':
        return false;
      case 'Td':
      case 'TD':
      case 'Tm':
      case 'T*':
        move = op;
    }
  }
  if (move == null) return false;
  switch (move.operator) {
    case 'T*':
      return true;
    case 'Td':
    case 'TD':
      if (move.operands.length < 2) return false;
      final double tx = _numOf(move.operands[0]);
      final double ty = _numOf(move.operands[1]);
      return tx.abs() < 1e-6 && ty < 0;
    default:
      return false; // absolute Tm positioning
  }
}

double _numOf(CosObject o) => switch (o) {
  CosInteger(:final int value) => value.toDouble(),
  CosReal(:final double value) => value,
  _ => 0,
};

/// How many text runs page [pageIndex] holds (0 for scanned/blank pages).
int textRunCountOnPage(PdfEditingController controller, int pageIndex) {
  int count = 0;
  for (final PdfContentElement element
      in controller.elementsOn(pageIndex).elements) {
    if (element.kind == PdfElementKind.text &&
        (element.text ?? '').trim().isNotEmpty) {
      count++;
    }
  }
  return count;
}

/// Whether page [pageIndex] draws images but no text - a scanned page.
bool pageIsScanned(PdfEditingController controller, int pageIndex) {
  bool hasImages = false;
  for (final PdfContentElement element
      in controller.elementsOn(pageIndex).elements) {
    if (element.kind == PdfElementKind.text &&
        (element.text ?? '').trim().isNotEmpty) {
      return false;
    }
    if (element.kind == PdfElementKind.image ||
        element.kind == PdfElementKind.inlineImage) {
      hasImages = true;
    }
  }
  return hasImages;
}

/// What a [commitBlockEdit] did.
enum PdfBlockCommitResult {
  /// The paragraph re-flowed through the engine: text rewritten into the
  /// content stream, lines re-wrapped, following lines cascaded.
  reflowed,

  /// Reflow was not possible, but the edit fit inside a single line, which
  /// was rewritten in place (positions held, like a plain correction).
  lineReplaced,

  /// The text did not change.
  unchanged,

  /// The layout can't be re-flowed and the edit doesn't map onto one line,
  /// so nothing was written. The UI must say so honestly.
  unsupported,
}

/// Writes [newText] over [block]'s paragraph. Never fakes: either real
/// content-stream text changes (and one revision lands), or the result
/// says why not.
PdfBlockCommitResult commitBlockEdit({
  required PdfEditingController controller,
  required PdfTextBlock block,
  required String newText,
  List<PdfEmbeddedFont> fallbackFonts = const [],
}) {
  final String oldText = block.joined;
  final String trimmedNew = newText.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (trimmedNew == oldText || (trimmedNew.isEmpty && oldText.isEmpty)) {
    return PdfBlockCommitResult.unchanged;
  }

  // Primary: engine paragraph reflow - the Word-like path.
  bool reflowed = false;
  controller.apply((PdfEditor editor) {
    reflowed = editor.reflowText(block.pageIndex, oldText, trimmedNew);
  });
  if (reflowed) {
    return PdfBlockCommitResult.reflowed;
  }

  // Fallback: a targeted single-line correction. Locate what changed by
  // common prefix/suffix on the joined text.
  if (trimmedNew == oldText) return PdfBlockCommitResult.unchanged;
  int prefix = 0;
  int suffix = 0;
  final int shorter = oldText.length < trimmedNew.length
      ? oldText.length
      : trimmedNew.length;
  while (prefix < shorter && oldText[prefix] == trimmedNew[prefix]) {
    prefix++;
  }
  while (suffix < shorter - prefix &&
      oldText.codeUnitAt(oldText.length - 1 - suffix) ==
          trimmedNew.codeUnitAt(trimmedNew.length - 1 - suffix)) {
    suffix++;
  }
  String oldMiddle = oldText.substring(prefix, oldText.length - suffix);
  String newMiddle = trimmedNew.substring(prefix, trimmedNew.length - suffix);
  if (oldMiddle.isEmpty && newMiddle.isEmpty) {
    return PdfBlockCommitResult.unchanged;
  }

  final List<String> lineTexts = <String>[
    for (final PdfTextBlockLine l in block.lines) l.text,
  ];

  if (oldMiddle.isEmpty && newMiddle.isNotEmpty) {
    // Pure insertion: re-anchor the diff to the characters before (or, at
    // the very start, after) so the engine's find is never empty,
    // extending the anchor until it is unambiguous inside some line.
    if (prefix > 0) {
      while (prefix > 0 && !_uniqueInSomeLine(oldMiddle, lineTexts)) {
        prefix--;
        oldMiddle = oldText.substring(prefix, oldText.length - suffix);
        newMiddle = trimmedNew.substring(prefix, trimmedNew.length - suffix);
      }
    } else if (suffix > 0) {
      while (suffix > 0 && !_uniqueInSomeLine(oldMiddle, lineTexts)) {
        suffix--;
        oldMiddle = oldText.substring(prefix, oldText.length - suffix);
        newMiddle = trimmedNew.substring(prefix, trimmedNew.length - suffix);
      }
    }
  }

  // The changed part must be expressible as a rewrite of ONE line whose
  // re-joined paragraph reproduces exactly what the user typed - anything
  // else (the edit spans lines) is refused rather than written wrong. The
  // anchor must also be unambiguous within that line (the engine's replace
  // applies to every match in the element).
  final List<int> ends = paragraphLineEndOffsets(lineTexts);
  int start = 0;
  for (int i = 0; i < ends.length; i++) {
    final int end = ends[i];
    final bool segmentHoldsChange =
        prefix < end && oldText.length - suffix <= end && prefix >= start - 1;
    start = end;
    if (!segmentHoldsChange) continue;
    final String raw = lineTexts[i];
    final bool unique =
        oldMiddle.isNotEmpty &&
        raw.indexOf(oldMiddle) >= 0 &&
        raw.indexOf(oldMiddle) == raw.lastIndexOf(oldMiddle);
    if (!unique) continue;
    final String rebuiltLine = raw.replaceAll(oldMiddle, newMiddle);
    final List<String> rebuiltLines = <String>[
      for (int j = 0; j < lineTexts.length; j++)
        j == i ? rebuiltLine : lineTexts[j],
    ];
    if (joinParagraphText(rebuiltLines) != trimmedNew) {
      continue; // spans the line boundary; not expressible on one line
    }
    return _replaceLine(
      controller: controller,
      block: block,
      line: block.lines[i],
      oldMiddle: oldMiddle,
      newMiddle: newMiddle,
      fallbackFonts: fallbackFonts,
    );
  }
  return PdfBlockCommitResult.unsupported;
}

/// Whether [middle] occurs exactly once in at least one of [lineTexts] -
/// a usable anchor for the targeted single-line rewrite.
bool _uniqueInSomeLine(String middle, List<String> lineTexts) {
  if (middle.isEmpty) return false;
  for (final String raw in lineTexts) {
    final int first = raw.indexOf(middle);
    if (first >= 0 && first == raw.lastIndexOf(middle)) return true;
  }
  return false;
}

PdfBlockCommitResult _replaceLine({
  required PdfEditingController controller,
  required PdfTextBlock block,
  required PdfTextBlockLine line,
  required String oldMiddle,
  required String newMiddle,
  required List<PdfEmbeddedFont> fallbackFonts,
}) {
  // The reflow attempt left no revision, so the page's element snapshot is
  // still current; re-resolve the element handle by id.
  final PdfPageElements elements = controller.elementsOn(block.pageIndex);
  PdfContentElement? handle;
  for (final PdfContentElement element in elements.elements) {
    if (element.id == line.element.id) {
      handle = element;
      break;
    }
  }
  if (handle == null) return PdfBlockCommitResult.unsupported;

  int replaced = 0;
  controller.apply((PdfEditor editor) {
    replaced = editor.replaceElementText(
      elements,
      handle!,
      oldMiddle,
      newMiddle,
      fallbackFonts: fallbackFonts,
    );
  });
  return replaced > 0
      ? PdfBlockCommitResult.lineReplaced
      : PdfBlockCommitResult.unsupported;
}

// ---------------------------------------------------------------------------
// In-place editor chrome (page-overlay widgets)
// ---------------------------------------------------------------------------

/// Builds the page-overlay widgets for the in-place editor of [block]:
///
/// * a page-colored cover hiding the block's original glyphs (purely
///   visual - commit rewrites them in the content stream),
/// * the dashed Acrobat-style "four sides" outline,
/// * a transparent, borderless multi-line [TextField] at the block's own
///   font size whose text flows like a Word paragraph.
///
/// The returned widgets are already [Positioned] for the page-overlay
/// Stack: they live in page space, so zoom, scroll and page rotation keep
/// the editor glued to the text with no manual transform math.
List<Widget> buildBlockEditorOverlay({
  required PdfTextBlock block,
  required PdfPageGeometry geometry,
  required TextEditingController textController,
  required FocusNode focusNode,
}) {
  final Rect viewRect = geometry.toViewRect(block.bounds);
  final double fontSizePx = (block.fontSize * geometry.scale)
      .clamp(8.0, 96.0)
      .toDouble();

  return <Widget>[
    Positioned.fromRect(
      rect: viewRect.inflate(math.max(1.0, geometry.scale)),
      child: IgnorePointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: _BlockEditorBackdropPainter(
            dashScale: math.max(1.0, geometry.scale),
            pageColor: Colors.white,
            outlineColor: const Color(0xFF1473E6),
          ),
        ),
      ),
    ),
    Positioned.fromRect(
      rect: viewRect.inflate(math.max(3.0, 3.0 * geometry.scale)),
      child: TextField(
        controller: textController,
        focusNode: focusNode,
        autofocus: true,
        maxLines: null,
        minLines: 1,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        style: TextStyle(
          fontSize: fontSizePx,
          height: 1.2,
          color: Colors.black87,
        ),
        cursorColor: const Color(0xFF1473E6),
        decoration: const InputDecoration(
          isDense: true,
          border: InputBorder.none,
          focusedBorder: InputBorder.none,
          enabledBorder: InputBorder.none,
          filled: false,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ),
  ];
}

class _BlockEditorBackdropPainter extends CustomPainter {
  const _BlockEditorBackdropPainter({
    required this.dashScale,
    required this.pageColor,
    required this.outlineColor,
  });

  final double dashScale;
  final Color pageColor;
  final Color outlineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;

    // Hide the original glyphs while typing; the commit rewrites them in
    // the content stream, so this cover is presentational only.
    final Paint cover = Paint()..color = pageColor;
    canvas.drawRect(rect, cover);

    // The dashed Acrobat-style outline ("chaar lakeer").
    final Paint dash = Paint()
      ..color = outlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * dashScale;
    final Path dashed = _dashedRectPath(
      rect.deflate(dash.strokeWidth / 2),
      4.0 * dashScale,
      3.0 * dashScale,
    );
    canvas.drawPath(dashed, dash);
  }

  @override
  bool shouldRepaint(_BlockEditorBackdropPainter oldDelegate) =>
      oldDelegate.dashScale != dashScale ||
      oldDelegate.pageColor != pageColor ||
      oldDelegate.outlineColor != outlineColor;
}

/// A rectangle's outline drawn in dashes (the framework has no stroke-dash
/// helper).
Path _dashedRectPath(Rect rect, double dashOn, double dashOff) {
  final Path source = Path()..addRect(rect);
  final Path dashed = Path();
  for (final metric in source.computeMetrics()) {
    double distance = 0;
    bool draw = true;
    while (distance < metric.length) {
      final double next = math.min(
        distance + (draw ? dashOn : dashOff),
        metric.length,
      );
      if (draw) {
        dashed.addPath(metric.extractPath(distance, next), Offset.zero);
      }
      distance = next;
      draw = !draw;
    }
  }
  return dashed;
}
