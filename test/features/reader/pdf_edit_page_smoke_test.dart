// Compile-only smoke test: the rewritten Edit PDF page must compile with
// its new Acrobat-style paragraph-block editing layer
// (pdf_paragraph_editor.dart). Full behaviour lives in
// pdf_paragraph_editor_test.dart; on-device verification is manual.
//
// No widget pumping happens here on purpose: constructing the page kicks
// off file I/O, and the compile guarantee this test exists for does not
// need a frame.

import 'package:flutter_test/flutter_test.dart';
import 'package:lexiora/features/reader/presentation/pages/pdf_edit_page.dart';
import 'package:lexiora/features/reader/presentation/widgets/pdf_paragraph_editor.dart';

void main() {
  test('PdfEditPage and its paragraph editor compile', () {
    const PdfEditPage page = PdfEditPage(filePath: 'smoke.pdf', title: 'smoke');
    expect(page.filePath, 'smoke.pdf');
    expect(page.title, 'smoke');

    // The overlay builder's public surface stays importable and coherent.
    final List<int> ends = paragraphLineEndOffsets(const <String>[
      'smoke line',
    ]);
    expect(ends, const <int>[10]);
  });
}
