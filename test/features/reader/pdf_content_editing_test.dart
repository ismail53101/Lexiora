// Engine-level acceptance tests for the Acrobat-style "Edit PDF" layer
// (existing page-content text) in pdf_content_editing.dart.
//
// These verify the core promise of the feature against a real, minimal,
// text-based PDF built the same way dart_pdf_editor's own comparison tests
// build theirs:
//
// * tapping (hit-testing) an existing run selects the actual PDF text
//   element, not a new annotation;
// * a committed edit is written into the PDF's content stream, so re-opening
//   the saved bytes in a fresh controller still shows the edited text
//   (requirement: the change must survive save + close + reopen);
// * the rewrite is one revision: undo restores the original, redo reapplies;
// * formatting (size/bold/colour) commits the same way;
// * a scanned (image-only) page reports no editable text so the UI can show
//   the OCR-required notice instead of a fake editable surface.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lexiora/features/reader/presentation/widgets/pdf_content_editing.dart';
import 'package:pdf_document/pdf_document.dart';

/// Minimal one-page text PDF: 612x792 page, Helvetica 12, one show-text
/// operation per line. Same shape as the fixtures in the package's own
/// comparison tests.
Uint8List _textPdf(String content) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
        '/Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  return _assemble(objects);
}

/// A one-page PDF whose only page content is an image XObject - a scanned
/// page: pixels, no text layer.
Uint8List _scanPdf() {
  const content = 'q 468 0 0 585 72 150 cm /Im0 Do Q\n';
  const imageHex = 'FF000000FF000000FFFFFFFF>';
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R '
        '/Resources << /XObject << /Im0 5 0 R >> >> >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    '<< /Type /XObject /Subtype /Image /Width 2 /Height 2 '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /ASCIIHexDecode '
        '/Length ${imageHex.length} >>\nstream\n$imageHex\nendstream',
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
  return Uint8List.fromList(ascii.encode(buffer.toString()));
}

const kOriginal = "Pakistan's economy is improving.";
const kEdited = "Pakistan's economy is recovering.";

Uint8List _sentencePdf() =>
    _textPdf('BT /F1 12 Tf 14 TL 72 700 Td ($kOriginal) Tj ET\n');

/// Opens [bytes] with an in-memory preferences store so the test never
/// touches the platform's SharedPreferences.
PdfEditingController _open(Uint8List bytes) => PdfEditingController(
  bytes,
  preferences: PdfEditingPreferences(store: PdfMemoryPreferencesStore()),
);

/// Selects the page-content text element whose decoded text equals [text] by
/// hit-testing the centre of its bounds - the same hit test the content
/// tool performs when the user taps the text.
bool _selectElementByText(PdfEditingController editing, String text) {
  final element = editing
      .elementsOn(0)
      .elements
      .firstWhere((e) => e.kind == PdfElementKind.text && e.text == text);
  final b = element.bounds!;
  return editing.selectElementAt(
    0,
    (b.left + b.right) / 2,
    (b.bottom + b.top) / 2,
  );
}

/// All decoded text on page 0, joined - what the page would "read" as.
String _pageText(PdfEditingController editing) => editing
    .elementsOn(0)
    .elements
    .where((e) => e.kind == PdfElementKind.text)
    .map((e) => e.text ?? '')
    .join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('existing-text selection (TEST 1)', () {
    test('tapping an existing run selects the real PDF text element', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      expect(_selectElementByText(editing, kOriginal), isTrue);

      // The selection is the actual page-content text run - not a new
      // annotation, not a new text box.
      final element = selectedEditableTextElement(editing);
      expect(element, isNotNull);
      expect(element!.kind, PdfElementKind.text);
      expect(element.text, kOriginal);
      expect(element.bounds, isNotNull);
      expect(editing.canEditSelectedElementText, isTrue);
      expect(editing.selectedElementPage, 0);
      // No annotation was created by selecting existing content.
      expect(editing.selectedAnnotation, isNull);
    });

    test('selectedEditableTextElement is null without a text selection', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      expect(selectedEditableTextElement(editing), isNull);
    });
  });

  group('existing-text replacement (TEST 2)', () {
    test('a committed edit lands in the saved bytes and survives reopen', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      expect(_selectElementByText(editing, kOriginal), isTrue);
      final selected = selectedEditableTextElement(editing)!;
      final session = ContentTextEditSession(
        pageIndex: 0,
        initialText: selected.text!,
        fontPointSize: selected.textPlacement?.fontSize ?? 12,
        bounds: selected.bounds!,
      );

      final result = commitContentTextEditSync(
        controller: editing,
        session: session,
        newText: kEdited,
      );

      expect(result, ContentEditCommitResult.committed);
      expect(editing.isModified, isTrue);

      // Reopen the editor's actual PDF bytes in a FRESH controller - the
      // edited text must be part of the document, not just editor state.
      final saved = editing.bytes;
      final reopened = _open(saved);
      addTearDown(reopened.dispose);
      final reopenedText = _pageText(reopened);
      expect(reopenedText, contains(kEdited));
      expect(reopenedText, isNot(contains(kOriginal)));
    });

    test('identical text with no formatting is reported unchanged', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      expect(_selectElementByText(editing, kOriginal), isTrue);
      final selected = selectedEditableTextElement(editing)!;
      final session = ContentTextEditSession(
        pageIndex: 0,
        initialText: selected.text!,
        fontPointSize: 12,
        bounds: selected.bounds!,
      );

      expect(
        commitContentTextEditSync(
          controller: editing,
          session: session,
          newText: kOriginal,
        ),
        ContentEditCommitResult.unchanged,
      );
      expect(editing.isModified, isFalse);
    });

    test('a stale session never rewrites the document (lostSelection)', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      final session = ContentTextEditSession(
        pageIndex: 0,
        initialText: kOriginal,
        fontPointSize: 12,
        bounds: const PdfRect(72, 688, 200, 700),
      );

      // Nothing is selected: the commit must refuse rather than guess.
      expect(
        commitContentTextEditSync(
          controller: editing,
          session: session,
          newText: kEdited,
        ),
        ContentEditCommitResult.lostSelection,
      );
      expect(editing.isModified, isFalse);
    });
  });

  group('undo/redo around an existing-text edit (TEST 12)', () {
    test('undo restores the original sentence, redo reapplies the edit', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      expect(_selectElementByText(editing, kOriginal), isTrue);
      final selected = selectedEditableTextElement(editing)!;
      final session = ContentTextEditSession(
        pageIndex: 0,
        initialText: selected.text!,
        fontPointSize: selected.textPlacement?.fontSize ?? 12,
        bounds: selected.bounds!,
      );
      expect(
        commitContentTextEditSync(
          controller: editing,
          session: session,
          newText: kEdited,
        ),
        ContentEditCommitResult.committed,
      );

      // Undo: back to the original sentence.
      expect(editing.canUndo, isTrue);
      editing.undo();
      expect(_pageText(editing), contains(kOriginal));
      expect(_pageText(editing), isNot(contains(kEdited)));

      // Redo: the edit comes back.
      expect(editing.canRedo, isTrue);
      editing.redo();
      expect(_pageText(editing), contains(kEdited));
      expect(_pageText(editing), isNot(contains(kOriginal)));
    });
  });

  group('formatting an existing run (TEST 6)', () {
    test('a styled replacement commits size, bold and colour together', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      expect(_selectElementByText(editing, kOriginal), isTrue);
      final selected = selectedEditableTextElement(editing)!;
      final session =
          ContentTextEditSession(
            pageIndex: 0,
            initialText: selected.text!,
            fontPointSize: selected.textPlacement?.fontSize ?? 12,
            bounds: selected.bounds!,
          )..updateFormat(
            const ContentTextFormat(fontSize: 18, bold: true, color: 0xD32F2F),
          );

      expect(
        commitContentTextEditSync(
          controller: editing,
          session: session,
          newText: kEdited,
        ),
        ContentEditCommitResult.committed,
      );

      final saved = editing.bytes;
      final reopened = _open(saved);
      addTearDown(reopened.dispose);
      expect(_pageText(reopened), contains(kEdited));
      expect(_pageText(reopened), isNot(contains(kOriginal)));
    });

    test('applyContentTextFormatSync restyles a selected run in place', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      expect(_selectElementByText(editing, kOriginal), isTrue);
      final revisionBefore = editing.revisionId;

      final result = applyContentTextFormatSync(
        controller: editing,
        pageIndex: 0,
        style: const PdfTextStyle(fontSize: 20, bold: true, color: 0x1E88E5),
      );

      expect(result, ContentEditCommitResult.committed);
      expect(editing.revisionId, revisionBefore + 1);
      // The characters are untouched - only the style changed.
      expect(_pageText(editing), contains(kOriginal));
    });
  });

  group('scanned vs text pages (TEST 7)', () {
    test('a scanned (image-only) page has no editable text but has images', () {
      final editing = _open(_scanPdf());
      addTearDown(editing.dispose);

      expect(pageHasEditableText(editing, 0), isFalse);
      final info = pageEditability(editing, 0);
      expect(info.textRuns, 0);
      expect(info.hasImages, isTrue);
    });

    test('a normal text page reports editable text', () {
      final editing = _open(_sentencePdf());
      addTearDown(editing.dispose);

      expect(pageHasEditableText(editing, 0), isTrue);
      final info = pageEditability(editing, 0);
      expect(info.textRuns, greaterThanOrEqualTo(1));
      expect(info.hasImages, isFalse);
    });
  });
}
