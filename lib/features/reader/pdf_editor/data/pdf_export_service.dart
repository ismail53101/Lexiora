import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../domain/editable_text_block.dart';

class PdfExportService {
  const PdfExportService();

  Future<Uint8List> export({
    required Uint8List inputBytes,
    required Iterable<EditableTextBlock> edits,
  }) async {
    final PdfDocument document = PdfDocument(inputBytes: inputBytes);
    try {
      for (final EditableTextBlock edit in edits) {
        if (edit.pageIndex < 0 || edit.pageIndex >= document.pages.count) {
          continue;
        }
        final PdfPage page = document.pages[edit.pageIndex];
        final PdfColor background = PdfColor(
          edit.backgroundColor.red,
          edit.backgroundColor.green,
          edit.backgroundColor.blue,
        );
        final PdfSolidBrush backgroundBrush = PdfSolidBrush(background);
        page.graphics.drawRectangle(
          brush: backgroundBrush,
          bounds: edit.pdfRect,
        );
        if (edit.deleted || edit.text.trim().isEmpty) continue;

        final PdfFontStyle fontStyle = edit.style.bold
            ? PdfFontStyle.bold
            : edit.style.italic
                ? PdfFontStyle.italic
                : edit.style.underline
                    ? PdfFontStyle.underline
                    : PdfFontStyle.regular;
        final PdfStandardFont font = PdfStandardFont(
          PdfFontFamily.helvetica,
          edit.style.fontSize,
          style: fontStyle,
        );
        final PdfSolidBrush textBrush = PdfSolidBrush(
          PdfColor(
            edit.style.color.red,
            edit.style.color.green,
            edit.style.color.blue,
          ),
        );
        page.graphics.drawString(
          edit.text,
          font,
          brush: textBrush,
          bounds: edit.pdfRect,
        );
      }
      return Uint8List.fromList(await document.save());
    } finally {
      document.dispose();
    }
  }
}
