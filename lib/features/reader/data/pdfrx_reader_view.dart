import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lexiora/core/models/normalized_rect.dart';
import 'package:lexiora/core/reader_engine/pdf_engine.dart';
import 'package:lexiora/core/reader_engine/reader_models.dart';
import 'package:lexiora/core/utils/logger.dart';
import 'package:lexiora/core/widgets/error_view.dart';
import 'package:lexiora/features/reader/data/pdfrx_reader_controller.dart';
import 'package:pdfrx/pdfrx.dart';

/// The concrete pdfrx viewer widget — the *only* widget in the app that imports
/// pdfrx directly.
///
/// It is stateful and keeps a single [PdfDocumentRefFile] for the document, so
/// rebuilds (highlight updates, page/selection/colour changes) never recreate
/// or reload the document — which was the root cause of the blank-reader bug.
/// It also surfaces pdfrx loading/error states in-place, so a failed load shows
/// an explained error with Retry instead of a blank screen.
class PdfrxReaderView extends StatefulWidget {
  const PdfrxReaderView({
    super.key,
    required this.controller,
    required this.config,
  });

  final PdfrxReaderController controller;
  final PdfViewConfig config;

  @override
  State<PdfrxReaderView> createState() => _PdfrxReaderViewState();
}

/// Simple Android-style solid blue circular selection handle.
/// Kept intentionally identical to the supplied reference: no stem, ring,
/// shadow, halo, or decorative effects.
/// Slim Android-style water-drop selection handle.
/// A narrow stem flows into a small rounded bulb, matching the supplied
/// Gboard reference instead of rendering an oversized solid circle.
class _ReferenceSelectionHandlePainter extends CustomPainter {
  const _ReferenceSelectionHandlePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final double centerX = size.width / 2;
    const double stemWidth = 2.4;
    const double bulbRadius = 8;
    const double bulbCenterY = 27;

    // One continuous water-drop silhouette: a slim stem flows into a
    // smaller rounded bulb. Keep it centred in the existing 40dp hit target.
    final Path drop = Path()
      ..moveTo(centerX - stemWidth / 2, 0)
      ..lineTo(centerX + stemWidth / 2, 0)
      ..lineTo(centerX + stemWidth / 2, bulbCenterY - 2)
      ..cubicTo(
        centerX + stemWidth / 2,
        bulbCenterY + 1,
        centerX + bulbRadius,
        bulbCenterY + 2,
        centerX + bulbRadius,
        bulbCenterY + bulbRadius,
      )
      ..cubicTo(
        centerX + bulbRadius,
        bulbCenterY + bulbRadius * 1.55,
        centerX - bulbRadius,
        bulbCenterY + bulbRadius * 1.55,
        centerX - bulbRadius,
        bulbCenterY + bulbRadius,
      )
      ..cubicTo(
        centerX - bulbRadius,
        bulbCenterY + 2,
        centerX - stemWidth / 2,
        bulbCenterY + 1,
        centerX - stemWidth / 2,
        bulbCenterY - 2,
      )
      ..close();
    canvas.drawPath(drop, paint);
  }

  @override
  bool shouldRepaint(
    covariant _ReferenceSelectionHandlePainter oldDelegate,
  ) => oldDelegate.color != color;
}

class _PdfrxReaderViewState extends State<PdfrxReaderView> {
  late PdfDocumentRefFile _docRef;

  static const ColorFilter _nightFilter = ColorFilter.matrix(<double>[
    -1, 0, 0, 0, 255, //
    0, -1, 0, 0, 255, //
    0, 0, -1, 0, 255, //
    0, 0, 0, 1, 0, //
  ]);

  static const ColorFilter _sepiaFilter = ColorFilter.matrix(<double>[
    0.393, 0.769, 0.189, 0, 0, //
    0.349, 0.686, 0.168, 0, 0, //
    0.272, 0.534, 0.131, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  void initState() {
    super.initState();
    _docRef = PdfDocumentRefFile(widget.config.filePath);
    AppLogger.i('Reader opening file: ${widget.config.filePath}');
  }

  @override
  void didUpdateWidget(covariant PdfrxReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.filePath != widget.config.filePath) {
      _docRef = PdfDocumentRefFile(widget.config.filePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild once the document is ready so the searcher's match-highlight
    // paint callback (only available post-ready) gets wired in.
    return ValueListenableBuilder<bool>(
      valueListenable: widget.controller.isReady,
      builder: (BuildContext context, bool ready, _) {
        final Widget viewer = PdfViewer(
          _docRef,
          controller: widget.controller.pdf,
          initialPageNumber: widget.config.initialPage,
          params: _buildParams(),
        );
        return switch (widget.config.colorMode) {
          ReaderColorMode.day => viewer,
          ReaderColorMode.night =>
            ColorFiltered(colorFilter: _nightFilter, child: viewer),
          ReaderColorMode.sepia =>
            ColorFiltered(colorFilter: _sepiaFilter, child: viewer),
        };
      },
    );
  }

  PdfViewerParams _buildParams() {
    final PdfTextSearcher? searcher = widget.controller.searcherOrNull;
    return PdfViewerParams(
      backgroundColor: const Color(0xFFEDEDED),
      layoutPages: widget.config.scrollAxis == ReaderScrollAxis.horizontal
          ? _horizontalLayout
          : null,
      onViewerReady: (PdfDocument document, PdfViewerController c) {
        AppLogger.i('Reader ready — ${c.pageCount} pages');
        widget.controller.handleReady();
        widget.config.onDocumentLoaded?.call(c.pageCount);
      },
      onPageChanged: (int? page) {
        widget.controller.handlePageChanged(page);
        if (page != null) widget.config.onPageChanged?.call(page);
      },
      loadingBannerBuilder:
          (BuildContext context, int bytesDownloaded, int? totalBytes) =>
              const Center(child: CircularProgressIndicator()),
      errorBannerBuilder: (
        BuildContext context,
        Object error,
        StackTrace? stackTrace,
        PdfDocumentRef documentRef,
      ) {
        AppLogger.e(
          'pdfrx failed to open document',
          error: error,
          stackTrace: stackTrace,
        );
        return ErrorView(
          title: 'Could not open this PDF',
          message: 'The document failed to load. It may be corrupted, '
              'password-protected, or in an unsupported format.',
          details: error.toString(),
          onRetry: () => setState(
            () => _docRef = PdfDocumentRefFile(widget.config.filePath),
          ),
        );
      },
      pagePaintCallbacks: <PdfViewerPagePaintCallback>[
        _paintOverlays,
        if (searcher != null) searcher.pageTextMatchPaintCallback,
      ],
      textSelectionParams: PdfTextSelectionParams(
        enableSelectionHandles: true,
        showContextMenuAutomatically: false,
        buildSelectionHandle: _buildSelectionHandle,
        calcSelectionHandleOffset: _selectionHandleOffset,
        onTextSelectionChange: _onSelectionChange,
      ),
      viewerOverlayBuilder: (
        BuildContext context,
        Size size,
        PdfViewerHandleLinkTap handleLinkTap,
      ) =>
          <Widget>[
            PdfOverlayInteractionRegion(
              onDoubleTap: (PdfOverlayInteractionDetails details) {
                widget.controller.toggleDoubleTapZoom(
                  globalPosition: details.globalPosition,
                  localPosition: details.localPosition,
                  viewSize: size,
                );
                return true;
              },
              child: SizedBox(width: size.width, height: size.height),
            ),
          ],
    );
  }

  Widget _buildSelectionHandle(
    BuildContext context,
    PdfTextSelectionAnchor anchor,
    PdfViewerTextSelectionAnchorHandleState state,
  ) {
    return SizedBox(
      // The full 40dp area is both the drag target and painter canvas.
      // The visible teardrop stays slim inside this touch target.
      width: 40,
      height: 40,
      child: CustomPaint(
        painter: const _ReferenceSelectionHandlePainter(
          color: Color(0xFF4285F4),
        ),
      ),
    );
  }

  Offset _selectionHandleOffset(
    BuildContext context,
    PdfTextSelectionAnchor anchor,
    PdfViewerTextSelectionAnchorHandleState state,
  ) {
    const double halfHandle = 20;
    final bool start = anchor.type == PdfTextSelectionAnchorType.a;
    final bool rtl = anchor.direction == PdfTextDirection.rtl ||
        anchor.direction == PdfTextDirection.vrtl;

    // Convert the selected character's document rectangle through the
    // viewer transform so the lower grip position follows PDF zoom.
    final Offset? globalTop = widget.controller.pdf.documentToGlobal(
      anchor.rect.topLeft,
    );
    final Offset? globalBottom = widget.controller.pdf.documentToGlobal(
      anchor.rect.bottomRight,
    );
    final double glyphHeight = globalTop != null && globalBottom != null
        ? (globalBottom.dy - globalTop.dy).abs()
        : 24.0;

    // pdfrx positions A using rect.top and B using rect.bottom. The 40dp
    // handle widget has its 24dp blue circle centred at +20dp.
    // Put BOTH circle centres 14dp below the glyph's lower edge:
    // A centre = rect.top + dy - 20; B centre = rect.bottom + dy + 20.
    // This avoids placing the grips over the selected letters.
    final double dx = rtl
        ? (start ? -halfHandle : halfHandle)
        : (start ? halfHandle : -halfHandle);
    // A is positioned from rect.top and B from rect.bottom in pdfrx.
    // Start the slim stem at the selected text's lower edge; the rounded
    // bulb then hangs below it like the native Android/Gboard handle.
    final double dy = start ? glyphHeight + 40 : 0;
    return Offset(dx, dy);
  }

  /// Lays pages out left-to-right for horizontal reading.
  PdfPageLayout _horizontalLayout(List<PdfPage> pages, PdfViewerParams params) {
    final List<Rect> layouts = <Rect>[];
    double maxHeight = 0;
    for (final PdfPage p in pages) {
      maxHeight = math.max(maxHeight, p.height);
    }
    final double docHeight = maxHeight + params.margin * 2;
    double x = params.margin;
    for (final PdfPage p in pages) {
      layouts.add(Rect.fromLTWH(x, (docHeight - p.height) / 2, p.width, p.height));
      x += p.width + params.margin;
    }
    return PdfPageLayout(pageLayouts: layouts, documentSize: Size(x, docHeight));
  }

  /// Paints the persisted highlights/underlines for [page].
  void _paintOverlays(Canvas canvas, Rect pageRect, PdfPage page) {
    for (final ReaderOverlayRect overlay in widget.config.overlays) {
      if (overlay.pageNumber != page.pageNumber) continue;
      final Paint paint = Paint()..isAntiAlias = true;
      for (final NormalizedRect r in overlay.rects) {
        final Rect rect = Rect.fromLTWH(
          pageRect.left + r.left * pageRect.width,
          pageRect.top + r.top * pageRect.height,
          r.width * pageRect.width,
          r.height * pageRect.height,
        );
        switch (overlay.style) {
          case ReaderOverlayStyle.highlight:
            final Rect padded = rect.inflate(1.0);
            paint
              ..style = PaintingStyle.fill
              ..color = Color(overlay.colorValue).withValues(alpha: 0.36);
            canvas.drawRRect(RRect.fromRectXY(padded, 4, 4), paint);
          case ReaderOverlayStyle.underline:
            paint
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2
              ..strokeCap = StrokeCap.round
              ..color = Color(overlay.colorValue);
            canvas.drawLine(
              Offset(rect.left, rect.bottom + 1),
              Offset(rect.right, rect.bottom + 1),
              paint,
            );
        }
      }
    }
  }

  /// Merges word-level fragment boxes on the same horizontal line into a
  /// single continuous [NormalizedRect] so highlights never look fragmented.
  List<NormalizedRect> _mergeLineRects(List<NormalizedRect> rawRects) {
    if (rawRects.isEmpty) return const <NormalizedRect>[];
    if (rawRects.length == 1) return List<NormalizedRect>.unmodifiable(rawRects);

    final List<NormalizedRect> sorted = List<NormalizedRect>.from(rawRects)
      ..sort((NormalizedRect a, NormalizedRect b) {
        final int topCmp = a.top.compareTo(b.top);
        return topCmp != 0 ? topCmp : a.left.compareTo(b.left);
      });

    final List<List<NormalizedRect>> lines = <List<NormalizedRect>>[];
    double currentLineTop = sorted.first.top;
    double currentLineBottom = sorted.first.bottom;
    lines.add(<NormalizedRect>[sorted.first]);

    for (int i = 1; i < sorted.length; i++) {
      final NormalizedRect rect = sorted[i];
      final double overlapY = math.min(currentLineBottom, rect.bottom) -
          math.max(currentLineTop, rect.top);
      final double lineHeight = currentLineBottom - currentLineTop;
      final double rectHeight = rect.bottom - rect.top;
      final double minHeight = math.min(lineHeight, rectHeight);

      final bool sameLine = minHeight > 0
          ? overlapY > minHeight * 0.4
          : ((currentLineTop + currentLineBottom) / 2 -
                      (rect.top + rect.bottom) / 2)
                  .abs() <=
              0.005;

      if (sameLine) {
        lines.last.add(rect);
        currentLineTop = math.min(currentLineTop, rect.top);
        currentLineBottom = math.max(currentLineBottom, rect.bottom);
      } else {
        lines.add(<NormalizedRect>[rect]);
        currentLineTop = rect.top;
        currentLineBottom = rect.bottom;
      }
    }

    final List<NormalizedRect> merged = <NormalizedRect>[];
    for (final List<NormalizedRect> line in lines) {
      line.sort((NormalizedRect a, NormalizedRect b) => a.left.compareTo(b.left));

      NormalizedRect current = line.first;
      for (int i = 1; i < line.length; i++) {
        final NormalizedRect next = line[i];
        final double avgHeight =
            ((current.bottom - current.top) + (next.bottom - next.top)) / 2;
        final double maxHorizontalGap = math.max(avgHeight * 1.8, 0.015);

        if (next.left <= current.right + maxHorizontalGap) {
          final double newLeft = math.min(current.left, next.left);
          final double newTop = math.min(current.top, next.top);
          final double newRight = math.max(current.right, next.right);
          final double newBottom = math.max(current.bottom, next.bottom);

          current = NormalizedRect(
            left: newLeft,
            top: newTop,
            width: newRight - newLeft,
            height: newBottom - newTop,
          );
        } else {
          merged.add(current);
          current = next;
        }
      }
      merged.add(current);
    }

    return List<NormalizedRect>.unmodifiable(merged);
  }

  void _onSelectionChange(PdfTextSelection selection) {
    final ValueChanged<PdfTextSelectionData>? cb =
        widget.config.onSelectionChanged;
    if (cb == null) return;
    if (!selection.hasSelectedText) {
      cb(const PdfTextSelectionData(text: '', pages: <PdfPageSelection>[]));
      return;
    }
    _resolveSelection(selection).then(cb);
  }

  Future<PdfTextSelectionData> _resolveSelection(
    PdfTextSelection selection,
  ) async {
    final List<PdfPageTextRange> ranges =
        await selection.getSelectedTextRanges();
    final String text = await selection.getSelectedText();
    final List<PdfPage> pages = widget.controller.pdf.pages;
    final List<PdfPageSelection> result = <PdfPageSelection>[];

    for (final PdfPageTextRange range in ranges) {
      final int pageNo = range.pageNumber;
      if (pageNo < 1 || pageNo > pages.length) continue;
      final PdfPage page = pages[pageNo - 1];
      final double w = page.width;
      final double h = page.height;
      final List<NormalizedRect> rawRects = <NormalizedRect>[];
      for (final PdfTextFragmentBoundingRect fr
          in range.enumerateFragmentBoundingRects()) {
        final PdfRect b = fr.bounds;
        if (b.isEmpty) continue;
        rawRects.add(
          NormalizedRect(
            left: b.left / w,
            top: (h - b.top) / h,
            width: b.width / w,
            height: b.height / h,
          ),
        );
      }
      result.add(
        PdfPageSelection(
          pageNumber: pageNo,
          text: range.text,
          rects: _mergeLineRects(rawRects),
        ),
      );
    }
    return PdfTextSelectionData(text: text, pages: result);
  }
}
