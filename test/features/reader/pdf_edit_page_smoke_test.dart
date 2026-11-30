// Compile smoke test for the rewritten Edit PDF page: it exists so that
// `flutter test` (and CI) type-checks pdf_edit_page.dart and everything it
// pulls in, including the Acrobat-style existing-text layer in
// pdf_content_editing.dart. The engine behaviour itself is covered by
// pdf_content_editing_test.dart; pumping the full editor view is left to
// real-device verification.

import 'package:flutter_test/flutter_test.dart';
import 'package:lexiora/features/reader/presentation/pages/pdf_edit_page.dart';

void main() {
  test('PdfEditPage compiles with the Acrobat-style Edit PDF layer', () {
    expect(PdfEditPage is Type, isTrue);
  });
}
