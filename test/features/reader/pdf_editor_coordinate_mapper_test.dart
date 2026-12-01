import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lexiora/features/reader/pdf_editor/data/pdf_coordinate_mapper.dart';

void main() {
  test('maps OCR image rectangles to PDF and display coordinates', () {
    const PdfCoordinateMapper mapper = PdfCoordinateMapper(
      imageSize: Size(1800, 2400),
      pdfSize: Size(612, 792),
    );

    final Rect pdfRect = mapper.imageToPdf(
      const Rect.fromLTWH(180, 240, 900, 480),
    );
    expect(pdfRect.left, closeTo(61.2, 0.0001));
    expect(pdfRect.top, closeTo(79.2, 0.0001));
    expect(pdfRect.width, closeTo(306, 0.0001));
    expect(pdfRect.height, closeTo(158.4, 0.0001));
    expect(
      mapper.imageToDisplay(
        const Rect.fromLTWH(180, 240, 900, 480),
        const Size(360, 480),
      ),
      const Rect.fromLTWH(36, 48, 180, 96),
    );
  });
}
