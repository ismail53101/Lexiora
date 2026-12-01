import 'dart:ui';

class PdfCoordinateMapper {
  const PdfCoordinateMapper({
    required this.imageSize,
    required this.pdfSize,
  });

  final Size imageSize;
  final Size pdfSize;

  Rect imageToPdf(Rect rect) => Rect.fromLTRB(
        rect.left * pdfSize.width / imageSize.width,
        rect.top * pdfSize.height / imageSize.height,
        rect.right * pdfSize.width / imageSize.width,
        rect.bottom * pdfSize.height / imageSize.height,
      );

  Rect pdfToImage(Rect rect) => Rect.fromLTRB(
        rect.left * imageSize.width / pdfSize.width,
        rect.top * imageSize.height / pdfSize.height,
        rect.right * imageSize.width / pdfSize.width,
        rect.bottom * imageSize.height / pdfSize.height,
      );

  Rect imageToDisplay(Rect rect, Size displaySize) {
    final Rect normalized = Rect.fromLTRB(
      rect.left / imageSize.width,
      rect.top / imageSize.height,
      rect.right / imageSize.width,
      rect.bottom / imageSize.height,
    );
    return Rect.fromLTRB(
      normalized.left * displaySize.width,
      normalized.top * displaySize.height,
      normalized.right * displaySize.width,
      normalized.bottom * displaySize.height,
    );
  }

  Offset displayToImage(Offset point, Size displaySize) => Offset(
        point.dx * imageSize.width / displaySize.width,
        point.dy * imageSize.height / displaySize.height,
      );
}
