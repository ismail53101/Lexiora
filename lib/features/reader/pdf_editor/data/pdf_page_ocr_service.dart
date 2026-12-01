import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'pdf_coordinate_mapper.dart';
import '../domain/editable_text_block.dart';

class OcrPageResult {
  const OcrPageResult({
    required this.pageIndex,
    required this.pageCount,
    required this.pdfSize,
    required this.imageBytes,
    required this.imageSize,
    required this.blocks,
  });

  final int pageIndex;
  final int pageCount;
  final ui.Size pdfSize;
  final Uint8List imageBytes;
  final ui.Size imageSize;
  final List<EditableTextBlock> blocks;
}

class PdfPageOcrService {
  const PdfPageOcrService();

  Future<OcrPageResult> loadPage({
    required String path,
    required int pageIndex,
  }) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openFile(path);
      final PdfPage page = document.pages[pageIndex];
      final double aspect = page.width <= 0 ? 1.4 : page.height / page.width;
      const int width = 1800;
      final int height = (width * aspect).round().clamp(1, 7000);
      final dynamic rendered = await page.render(
        width: width,
        height: height,
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
      );
      if (rendered == null) {
        throw StateError('PDF page could not be rendered');
      }
      try {
        final Uint8List imageBytes = await _toPng(
          rendered.pixels as Uint8List,
          rendered.width as int,
          rendered.height as int,
        );
        final ui.Size imageSize = ui.Size(
          (rendered.width as int).toDouble(),
          (rendered.height as int).toDouble(),
        );
        final List<EditableTextBlock> blocks = await _recognize(
          imageBytes,
          imageSize,
          ui.Size(page.width, page.height),
          pageIndex,
        );
        return OcrPageResult(
          pageIndex: pageIndex,
          pageCount: document.pages.length,
          pdfSize: ui.Size(page.width, page.height),
          imageBytes: imageBytes,
          imageSize: imageSize,
          blocks: blocks,
        );
      } finally {
        rendered.dispose();
      }
    } finally {
      await document?.dispose();
    }
  }

  Future<List<EditableTextBlock>> _recognize(
    Uint8List bytes,
    ui.Size imageSize,
    ui.Size pdfSize,
    int pageIndex,
  ) async {
    final TextRecognizer recognizer = TextRecognizer(
      script: TextRecognitionScript.latin,
    );
    final Directory tempDirectory = await getTemporaryDirectory();
    final File imageFile = File(
      '${tempDirectory.path}/lexiora_pdf_ocr_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    try {
      await imageFile.writeAsBytes(bytes, flush: true);
      final InputImage image = InputImage.fromFilePath(imageFile.path);
      final RecognizedText result = await recognizer.processImage(image);
      final PdfCoordinateMapper mapper = PdfCoordinateMapper(
        imageSize: imageSize,
        pdfSize: pdfSize,
      );
      final ui.Image decoded = await _decode(bytes);
      try {
        final List<EditableTextBlock> blocks = <EditableTextBlock>[];
        int index = 0;
        for (final TextBlock block in result.blocks) {
          final String text = block.text.trim();
          if (text.isEmpty) continue;
          final ui.Rect imageRect = block.boundingBox;
          blocks.add(
            EditableTextBlock(
              id: 'ocr-$pageIndex-${index++}',
              pageIndex: pageIndex,
              text: text,
              imageRect: imageRect,
              pdfRect: mapper.imageToPdf(imageRect),
              backgroundColor: await _sampleBackground(
                decoded,
                imageRect,
                imageSize,
              ),
              style: TextBlockStyle(
                fontSize:
                    (imageRect.height * pdfSize.height / imageSize.height)
                        .clamp(8, 72)
                        .toDouble(),
              ),
            ),
          );
        }
        return blocks;
      } finally {
        decoded.dispose();
      }
    } finally {
      await recognizer.close();
      try {
        if (await imageFile.exists()) await imageFile.delete();
      } on Object {
        // Temporary OCR files are best-effort cleanup only.
      }
    }
  }

  Future<Uint8List> _toPng(Uint8List rgba, int width, int height) async {
    final Completer<ui.Image> completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final ui.Image image = await completer.future;
    try {
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (data == null) throw StateError('PNG conversion failed');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<ui.Image> _decode(Uint8List bytes) async {
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.FrameInfo frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  Future<ui.Color> _sampleBackground(
    ui.Image image,
    ui.Rect rect,
    ui.Size imageSize,
  ) async {
    final ByteData? data = await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    if (data == null) return const ui.Color(0xFFFFFFFF);
    final List<ui.Offset> points = <ui.Offset>[
      ui.Offset(rect.left - 3, rect.top - 3),
      ui.Offset(rect.right + 3, rect.top - 3),
      ui.Offset(rect.left - 3, rect.bottom + 3),
      ui.Offset(rect.right + 3, rect.bottom + 3),
    ];
    int red = 0;
    int green = 0;
    int blue = 0;
    for (final ui.Offset point in points) {
      final int x = point.dx.round().clamp(0, imageSize.width.toInt() - 1);
      final int y = point.dy.round().clamp(0, imageSize.height.toInt() - 1);
      final int offset = (y * image.width + x) * 4;
      red += data.getUint8(offset);
      green += data.getUint8(offset + 1);
      blue += data.getUint8(offset + 2);
    }
    return ui.Color.fromARGB(255, red ~/ points.length, green ~/ points.length,
        blue ~/ points.length);
  }
}
