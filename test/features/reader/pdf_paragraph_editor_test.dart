// Tests for the Acrobat-style paragraph-block "Edit PDF" layer
// (pdf_paragraph_editor.dart): block detection over the public element
// model, line-end offsets for cursor placement, engine paragraph reflow
// (insert / delete / cascade), the honest single-line fallback, the
// unsupported result, undo/redo and scanned-page detection.
//
// The fixtures are hand-assembled one-page PDFs (the same pattern the
// dart_pdf_editor package's own tests use), so the tests exercise the real
// content-stream rewriter end to end without any bundled assets.

import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lexiora/features/reader/presentation/widgets/pdf_paragraph_editor.dart';
import 'package:pdf_document/pdf_document.dart';

/// Assembles a one-page 612x792 PDF whose content stream is [content] and
/// whose font resource /F1 is Helvetica.
Uint8List _textPdf(String content) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n${content}\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  return _assemble(objects);
}

/// A one-page PDF that draws a 4x4 gray image and no text (a scan).
Uint8List _scanPdf() {
  final image = 'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF'; // 16 bytes, ASCIIHex
  final content = 'q 100 0 0 100 72 692 cm /Im1 Do Q';
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
        '/Resources << /XObject << /Im1 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n${content}\nendstream',
    '<< /Type /XObject /Subtype /Image /Width 4 /Height 4 '
        '/ColorSpace /DeviceGray /BitsPerComponent 8 '
        '/Filter /ASCIIHexDecode /Length ${image.length} >>\n'
        'stream\n${image}\nendstream',
  ];
  return _assemble(objects);
}

Uint8List _assemble(List<String> objects) {
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(buffer.length);
    buffer.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xrefOffset = buffer.length;
  buffer
    ..write('xref\n0 ${objects.length + 1}\n')
    ..write('0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer
    ..write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n')
    ..write('startxref\n$xrefOffset\n%%EOF\n');
  return Uint8List.fromList(buffer.toString().codeUnits);
}

/// A three-line paragraph (relative T* breaks, 14pt leading) followed by a
/// footer line in its own text object - the engine's reflowable shape.
const String kParagraphContent =
    'BT /F1 12 Tf 14 TL 72 700 Td (Alpha beta gamma) Tj T* '
    '(delta epsilon zeta) Tj T* (eta theta iota) Tj ET\n'
    'BT /F1 12 Tf 72 600 Td (Footer line) Tj ET\n';

/// Same paragraph, but the footer lives in the same text object, reached
/// by a relative 0 -60 Td break, so it must cascade when the paragraph
/// grows.
const String kCascadeContent =
    'BT /F1 12 Tf 14 TL 72 700 Td (Alpha beta gamma) Tj T* '
    '(delta epsilon zeta) Tj T* (eta theta iota) Tj '
    '0 -60 Td (Footer line) Tj ET\n';

/// A three-line paragraph whose lines are reached by relative T* breaks
/// but with a colour change between the shows - grouped as a paragraph,
/// yet NOT a reflowable shape (the engine's span-cleanliness check fails),
/// so same-length corrections must go through the single-line fallback.
const String kColoredContent =
    'BT /F1 12 Tf 14 TL 72 700 Td (Alpha beta gamma) Tj 1 0 0 rg T* '
    '(delta epsilon zeta) Tj 0 0 0 rg T* (eta theta iota) Tj ET\n';

/// One absolutely-positioned line in its own text object: editing it into
/// a two-line wrap has no relative break to cascade through, so the engine
/// cannot reflow it; the honest fallback corrects the line in place.
const String kAbsoluteLineContent =
    'BT /F1 12 Tf 72 700 Td (Absolute line one) Tj ET\n';

PdfEditingController _open(Uint8List bytes) {
  final controller = PdfEditingController(
    bytes,
    preferences: PdfEditingPreferences(store: PdfMemoryPreferencesStore()),
  );
  addTearDown(controller.dispose);
  return controller;
}

/// Page-space centre of the bounds of the text run whose text is [text].
(double, double) _centerOf(PdfEditingController controller, String text) {
  final element = controller
      .elementsOn(0)
      .elements
      .firstWhere((e) => e.kind == PdfElementKind.text && e.text == text);
  final b = element.bounds!;
  return ((b.left + b.right) / 2, (b.bottom + b.top) / 2);
}

/// Every text run on page 0 as (text, bottom) pairs.
List<({String text, double bottom})> _textRuns(
  PdfEditingController controller,
) => <({String text, double bottom})>[
  for (final e in controller.elementsOn(0).elements)
    if (e.kind == PdfElementKind.text && e.bounds != null)
      (text: e.text!, bottom: e.bounds!.bottom),
];

/// The page's text joined into one string (for across-line assertions).
String _joinedText(PdfEditingController controller) => _textRuns(
  controller,
).map((r) => r.text).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();

void main() {
  group('block detection', () {
    test('groups the tapped paragraph and excludes other blocks', () {
      final controller = _open(_textPdf(kParagraphContent));
      final (x, y) = _centerOf(controller, 'Alpha beta gamma');

      final block = pdfTextBlockAt(controller, 0, x, y);

      expect(block, isNotNull);
      expect(block!.lines.length, 3);
      expect(
        block.joined,
        'Alpha beta gamma delta epsilon zeta eta theta iota',
      );
      expect(block.firstLine.text, 'Alpha beta gamma');
      expect(block.fontSize, 12);
    });

    test('a block away from the paragraph is its own block', () {
      final controller = _open(_textPdf(kParagraphContent));
      final (x, y) = _centerOf(controller, 'Footer line');

      final block = pdfTextBlockAt(controller, 0, x, y);

      expect(block, isNotNull);
      expect(block!.lines.length, 1);
      expect(block.joined, 'Footer line');
    });

    test('a relative same-object footer is excluded from the paragraph', () {
      final controller = _open(_textPdf(kCascadeContent));
      final (x, y) = _centerOf(controller, 'Alpha beta gamma');

      final block = pdfTextBlockAt(controller, 0, x, y);

      expect(block, isNotNull);
      expect(block!.lines.length, 3);
      expect(
        block.joined,
        'Alpha beta gamma delta epsilon zeta eta theta iota',
      );
    });

    test('paragraphLineEndOffsets maps each line segment', () {
      expect(
        paragraphLineEndOffsets(<String>[
          'Alpha beta gamma',
          'delta epsilon zeta',
          'eta theta iota',
        ]),
        <int>[16, 35, 50],
      );
      // A soft hyphen at a line end is repaired, exactly like the engine.
      expect(paragraphLineEndOffsets(<String>['hyphen-', 'ated text']), <int>[
        7,
        15,
      ]);
      expect(
        joinParagraphText(<String>['hyphen-', 'ated text']),
        'hyphenated text',
      );
    });
  });

  group('commitBlockEdit (engine paragraph reflow)', () {
    test('inserts text like a document edit and survives a reopen', () {
      final controller = _open(_textPdf(kParagraphContent));
      final (x, y) = _centerOf(controller, 'Alpha beta gamma');
      final block = pdfTextBlockAt(controller, 0, x, y)!;
      final revisionBefore = controller.revisionId;
      final runsBefore = _textRuns(controller).length;

      final result = commitBlockEdit(
        controller: controller,
        block: block,
        newText: '${block.joined} Ismail Lashar Baloch',
      );

      expect(result, PdfBlockCommitResult.reflowed);
      expect(controller.isModified, isTrue);
      expect(controller.revisionId, greaterThan(revisionBefore));
      // The paragraph grew past its original three lines …
      expect(_textRuns(controller).length, greaterThan(runsBefore));
      // … and the written bytes really contain the typed text.
      final reopened = _open(controller.bytes);
      expect(_joinedText(reopened), contains('Ismail Lashar Baloch'));
      expect(_joinedText(reopened), startsWith('Alpha beta gamma'));
    });

    test('deleting text shrinks the paragraph', () {
      final controller = _open(_textPdf(kParagraphContent));
      final (x, y) = _centerOf(controller, 'Alpha beta gamma');
      final block = pdfTextBlockAt(controller, 0, x, y)!;
      final runsBefore = _textRuns(controller).length;

      final result = commitBlockEdit(
        controller: controller,
        block: block,
        newText: 'Alpha beta gamma',
      );

      expect(result, PdfBlockCommitResult.reflowed);
      expect(_textRuns(controller).length, lessThan(runsBefore));
      final reopened = _open(controller.bytes);
      expect(_joinedText(reopened), contains('Alpha beta gamma'));
      expect(_joinedText(reopened), isNot(contains('delta epsilon')));
    });

    test('undo restores the original and redo re-applies the edit', () {
      final controller = _open(_textPdf(kParagraphContent));
      final (x, y) = _centerOf(controller, 'eta theta iota');
      final block = pdfTextBlockAt(controller, 0, x, y)!;

      commitBlockEdit(
        controller: controller,
        block: block,
        newText: '${block.joined} Ismail Lashar Baloch',
      );
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.isModified, isFalse);
      expect(
        _joinedText(controller),
        'Alpha beta gamma delta epsilon zeta '
                'eta theta iota Footer line'
            .replaceAll('  ', ' '),
      );

      controller.redo();
      expect(controller.isModified, isTrue);
      expect(_joinedText(controller), contains('Ismail Lashar Baloch'));
    });

    test('identical text changes nothing and lands no revision', () {
      final controller = _open(_textPdf(kParagraphContent));
      final (x, y) = _centerOf(controller, 'Alpha beta gamma');
      final block = pdfTextBlockAt(controller, 0, x, y)!;
      final revisionBefore = controller.revisionId;

      final result = commitBlockEdit(
        controller: controller,
        block: block,
        newText: block.joined,
      );

      expect(result, PdfBlockCommitResult.unchanged);
      expect(controller.revisionId, revisionBefore);
      expect(controller.isModified, isFalse);
    });

    test('a growing paragraph cascades a same-object footer down', () {
      final controller = _open(_textPdf(kCascadeContent));
      final (x, y) = _centerOf(controller, 'Alpha beta gamma');
      final block = pdfTextBlockAt(controller, 0, x, y)!;
      final footerBefore = _textRuns(
        controller,
      ).firstWhere((r) => r.text == 'Footer line').bottom;

      final result = commitBlockEdit(
        controller: controller,
        block: block,
        newText:
            '${block.joined} plus a good many more words to wrap onto '
            'another line entirely',
      );

      expect(result, PdfBlockCommitResult.reflowed);
      final footerAfter = _textRuns(
        controller,
      ).firstWhere((r) => r.text == 'Footer line').bottom;
      final delta = footerBefore - footerAfter;
      // The footer moved down by whole line leads (the relative 14pt
      // break cascades), not by some arbitrary amount.
      expect(delta, greaterThan(10));
      expect(delta, closeTo((delta / 14).roundToDouble() * 14, 2));
    });
  });

  group('commitBlockEdit (fallback and honesty)', () {
    test(
      'an unclean-span paragraph falls back to a single-line correction',
      () {
        final controller = _open(_textPdf(kColoredContent));
        final (x, y) = _centerOf(controller, 'Alpha beta gamma');
        final block = pdfTextBlockAt(controller, 0, x, y)!;
        expect(block.lines.length, 3);
        expect(
          block.joined,
          'Alpha beta gamma delta epsilon zeta eta theta iota',
        );

        // Same-length correction inside one line: the engine refuses to
        // reflow (colour changes between the shows), the honest fallback
        // rewrites exactly that line.
        final result = commitBlockEdit(
          controller: controller,
          block: block,
          newText: 'Alpha beta gamma delta epsilon ZETA eta theta iota',
        );

        expect(result, PdfBlockCommitResult.lineReplaced);
        final reopened = _open(controller.bytes);
        expect(_joinedText(reopened), contains('epsilon ZETA eta'));
      },
    );

    test('an edit spanning lines of an unclean paragraph is refused', () {
      final controller = _open(_textPdf(kColoredContent));
      final (x, y) = _centerOf(controller, 'Alpha beta gamma');
      final block = pdfTextBlockAt(controller, 0, x, y)!;
      final revisionBefore = controller.revisionId;

      // ' zeta eta' spans the line boundary; no single-line rewrite can
      // express it, so nothing may be written.
      final result = commitBlockEdit(
        controller: controller,
        block: block,
        newText: 'Alpha beta gamma delta epsilon theta iota',
      );

      expect(result, PdfBlockCommitResult.unsupported);
      expect(controller.revisionId, revisionBefore);
      expect(controller.isModified, isFalse);
    });

    test('a growing absolute single line is corrected in place', () {
      final controller = _open(_textPdf(kAbsoluteLineContent));
      final (x, y) = _centerOf(controller, 'Absolute line one');
      final block = pdfTextBlockAt(controller, 0, x, y)!;
      expect(block.lines.length, 1);
      final revisionBefore = controller.revisionId;

      // The engine cannot reflow a lone absolute-positioned line (there is
      // no following line to cascade into), so the honest fallback applies
      // the edit as a single-line correction: the same line's text run is
      // rewritten in place and its position is held.
      final result = commitBlockEdit(
        controller: controller,
        block: block,
        newText: 'Absolute line one plus several more words that would wrap',
      );

      expect(result, PdfBlockCommitResult.lineReplaced);
      expect(controller.revisionId, greaterThan(revisionBefore));
      expect(controller.isModified, isTrue);
      final reopened = _open(controller.bytes);
      expect(
        _joinedText(reopened),
        'Absolute line one plus several more words that would wrap',
      );
    });
  });

  group('scanned pages', () {
    test('an image-only page has no editable block and is a scan', () {
      final controller = _open(_scanPdf());

      expect(textRunCountOnPage(controller, 0), 0);
      expect(pageIsScanned(controller, 0), isTrue);
      expect(pdfTextBlockAt(controller, 0, 122, 742), isNull);
    });

    test('a text page is not a scan', () {
      final controller = _open(_textPdf(kParagraphContent));

      expect(textRunCountOnPage(controller, 0), 4);
      expect(pageIsScanned(controller, 0), isFalse);
    });
  });
}
