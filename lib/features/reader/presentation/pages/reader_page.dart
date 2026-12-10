import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lexiora/app/di/injector.dart';
import 'package:lexiora/app/router/app_routes.dart';
import 'package:lexiora/core/models/normalized_rect.dart';
import 'package:lexiora/core/reader_engine/pdf_engine.dart';
import 'package:lexiora/core/reader_engine/pdf_reader_controller.dart';
import 'package:lexiora/core/reader_engine/reader_models.dart';
import 'package:lexiora/core/reader_engine/word_action.dart';
import 'package:lexiora/core/services/pdf_import_service.dart';
import 'package:lexiora/core/services/screen_wake_service.dart';
import 'package:lexiora/core/utils/logger.dart';
import 'package:lexiora/core/widgets/error_view.dart';
import 'package:lexiora/features/annotations/domain/entities/highlight.dart';
import 'package:lexiora/features/annotations/domain/usecases/annotations_usecases.dart';
import 'package:lexiora/features/annotations/presentation/providers/annotations_providers.dart';
import 'package:lexiora/features/bookmarks/domain/usecases/bookmarks_usecases.dart';
import 'package:lexiora/features/bookmarks/presentation/providers/bookmarks_providers.dart';
import 'package:lexiora/features/library/domain/entities/library_document.dart';
import 'package:lexiora/features/library/presentation/providers/library_providers.dart';
import 'package:lexiora/features/notes/domain/entities/note.dart';
import 'package:lexiora/features/notes/domain/usecases/notes_usecases.dart';
import 'package:lexiora/features/notes/presentation/providers/notes_providers.dart';
import 'package:lexiora/features/reader/presentation/widgets/reader_bottom_bar.dart';
import 'package:lexiora/features/reader/presentation/widgets/reader_panels.dart';
import 'package:lexiora/features/reader/presentation/widgets/reader_selection_toolbar.dart';
import 'package:lexiora/features/reading_progress/domain/usecases/reading_progress_usecases.dart';
import 'package:lexiora/features/reading_progress/presentation/providers/reading_progress_providers.dart';
import 'package:lexiora/features/settings/presentation/providers/settings_providers.dart';

/// Sleek iOS / Apple Books style selection handle (thin vertical bar + dot)
/// replacing the bulky Material teardrop/lollypop handle.
class ModernTextSelectionControls extends MaterialTextSelectionControls {
  ModernTextSelectionControls({required this.handleColor});

  final Color handleColor;

  static const double _dotRadius = 5.5;
  static const double _stemWidth = 2.2;
  static const double _hitWidth = 24.0;

  @override
  Size getHandleSize(double textLineHeight) {
    return Size(_hitWidth, textLineHeight + _dotRadius * 2 + 4);
  }

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) {
    final Size size = getHandleSize(textLineHeight);
    switch (type) {
      case TextSelectionHandleType.left:
        return Offset(size.width / 2, size.height - 2);
      case TextSelectionHandleType.right:
        return Offset(size.width / 2, _dotRadius * 2 + 2);
      case TextSelectionHandleType.collapsed:
        return Offset(size.width / 2, _dotRadius * 2 + 2);
    }
  }

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    final Size size = getHandleSize(textLineHeight);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.translucent,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: CustomPaint(
          painter: _ModernHandlePainter(
            color: handleColor,
            type: type,
            dotRadius: _dotRadius,
            stemWidth: _stemWidth,
          ),
        ),
      ),
    );
  }
}

class _ModernHandlePainter extends CustomPainter {
  const _ModernHandlePainter({
    required this.color,
    required this.type,
    required this.dotRadius,
    required this.stemWidth,
  });

  final Color color;
  final TextSelectionHandleType type;
  final double dotRadius;
  final double stemWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final double centerX = size.width / 2;
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..isAntiAlias = true;

    if (type == TextSelectionHandleType.collapsed) {
      final Offset center = Offset(centerX, dotRadius + 2);
      canvas.drawCircle(center, dotRadius, paint);
      canvas.drawCircle(center, dotRadius, borderPaint);
      return;
    }

    final bool isLeft = type == TextSelectionHandleType.left;
    final double circleY = isLeft ? dotRadius + 2 : size.height - dotRadius - 2;
    final double stemTop = isLeft ? dotRadius * 2 : 2;
    final double stemBottom = isLeft ? size.height - 2 : size.height - dotRadius * 2;

    // Vertical stem
    final RRect stemRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        centerX - stemWidth / 2,
        stemTop,
        centerX + stemWidth / 2,
        stemBottom,
      ),
      const Radius.circular(2),
    );
    canvas.drawRRect(stemRect, paint);

    // Sleek circular knob
    final Offset circleCenter = Offset(centerX, circleY);
    canvas.drawCircle(circleCenter, dotRadius, paint);
    canvas.drawCircle(circleCenter, dotRadius, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _ModernHandlePainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.type != type;
  }
}

class ReaderPage extends ConsumerStatefulWidget {
  const ReaderPage({
    super.key,
    required this.documentId,
    this.temporaryDocument,
    this.externalLaunch = false,
  });

  final String documentId;
  final LibraryDocument? temporaryDocument;
  final bool externalLaunch;

  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends ConsumerState<ReaderPage> {
  static const double _maxDimmerOpacity = 0.65;
  static const double _maxWarmthOpacity = 0.28;

  late final PdfReaderController _controller;
  final TextEditingController _searchField = TextEditingController();

  LibraryDocument? _document;
  String? _error;
  String? _errorDetails;
  String? _temporarySourcePath;
  int _initialPage = 1;
  int _pageCount = 0;
  PdfTextSelectionData? _selection;

  // Reading Comfort & View States
  bool _searching = false;
  bool _isImmersive = false;
  // In quarter-turned reading mode, a tap reveals/hides the page counter
  // and the Portrait shortcut without changing the PDF orientation.
  bool _landscapeChromeVisible = true;
  bool _keepScreenAwake = false;
  double _dimmerOpacity = 0.0;
  double _warmthOpacity = 0.0;
  int _quarterTurns = 0;
  ReaderScrollAxis _scrollAxis = ReaderScrollAxis.vertical;
  ReaderColorMode _colorMode = ReaderColorMode.day;
  List<int> _highlightColors = const <int>[0xFFFFF176];

  // Raw pointer tracking so single-tap toggles fullscreen even when the
  // underlying PDF engine absorbs GestureDetector taps.
  Offset? _pointerDownPosition;
  DateTime? _pointerDownTime;
  DateTime? _lastTapTime;
  Timer? _singleTapTimer;
  int _activePointers = 0;

  String get _id => widget.documentId;
  bool get _isTemporary => widget.temporaryDocument != null;

  void _leaveReader() {
    if (widget.externalLaunch) {
      unawaited(PdfImportService.finishExternalPdf());
      return;
    }

    final GoRouter router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(AppRoutes.library);
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = sl<PdfEngine>().createController();
    _load();
  }

  Future<void> _load() async {
    AppLogger.i('Reader._load documentId=$_id');
    try {
      final LibraryDocument? doc = widget.temporaryDocument ??
          await ref.read(libraryRepositoryProvider).getById(_id);
      if (doc == null) {
        AppLogger.w('Reader: document not found ($_id)');
        if (mounted) {
          setState(() {
            _error = 'This document is no longer in your library.';
          });
        }
        return;
      }
      if (mounted) setState(() => _document = doc);

      final settings = await ref.read(settingsRepositoryProvider).getSettings();

      final File file = File(doc.filePath);
      final String sourcePath = doc.filePath;
      final bool exists = await file.exists();
      final int size = exists ? await file.length() : 0;
      AppLogger.i('Reader: file=${doc.filePath} exists=$exists size=$size');
      if (!exists || size == 0) {
        if (mounted) {
          setState(() {
            _document = doc;
            _error = 'The file for "${doc.title}" is missing or empty. '
                'It may have been moved or deleted — try re-importing it.';
            _errorDetails = 'path=${doc.filePath}\nexists=$exists  size=$size';
          });
        }
        return;
      }

      if (_isTemporary) _temporarySourcePath = sourcePath;
      final LibraryDocument openedDocument = doc;
      final progress = _isTemporary
          ? null
          : await ref.read(readingProgressRepositoryProvider).getProgress(_id);
      if (!mounted) return;
      final int maxPage = doc.pageCount > 0 ? doc.pageCount : 1000000;
      setState(() {
        _scrollAxis = settings.readingScrollAxis;
        _colorMode = settings.readerColorMode;
        _highlightColors = settings.highlightColors;
        _document = openedDocument;
        _pageCount = openedDocument.pageCount;
        _initialPage = settings.autoResume
            ? (progress?.lastPage ?? 1).clamp(1, maxPage)
            : 1;
      });

      if (!_isTemporary) {
        await ref.read(markDocumentOpenedProvider).call(_id);
        await ref.read(logReadingSessionProvider).call(
              LogSessionParams(documentId: _id, pageNumber: _initialPage),
            );
      }
    } on Object catch (e, s) {
      AppLogger.e('Reader._load failed', error: e, stackTrace: s);
      if (mounted) {
        setState(() {
          _error = 'Failed to open this document.';
          _errorDetails = '$e';
        });
      }
    }
  }

  void _retry() {
    setState(() {
      _error = null;
      _errorDetails = null;
    });
    _load();
  }

  @override
  void dispose() {
    _singleTapTimer?.cancel();
    unawaited(SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(sl<ScreenWakeService>().setKeepScreenOn(false));
    if (_isTemporary) {
      final String? temporaryPath = _temporarySourcePath ?? _document?.filePath;
      final bool persistentDriveCache =
          temporaryPath?.replaceAll('\\', '/').contains('/drive_cache/') ??
              false;
      if (!persistentDriveCache && temporaryPath != null) {
        unawaited(
          File(temporaryPath)
              .delete()
              .catchError((Object _) => File(temporaryPath)),
        );
      }
    }
    _controller.dispose();
    _searchField.dispose();
    super.dispose();
  }

  /// Merges word-level bounding boxes on the same line into smooth continuous
  /// highlight bars.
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

  List<ReaderOverlayRect> _overlays(List<Highlight> highlights) => highlights
      .map(
        (Highlight h) => ReaderOverlayRect(
          id: h.id,
          pageNumber: h.pageNumber,
          rects: _mergeLineRects(h.rects),
          colorValue: h.colorValue,
          style: h.type == AnnotationType.underline
              ? ReaderOverlayStyle.underline
              : ReaderOverlayStyle.highlight,
        ),
      )
      .toList();

  void _setImmersive(bool immersive) {
    // Rotated reading mode always keeps the app chrome hidden and leaves only
    // Android's bottom navigation gesture strip visible.
    if (_quarterTurns != 0) {
      if (!_isImmersive && mounted) setState(() => _isImmersive = true);
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: const <SystemUiOverlay>[SystemUiOverlay.bottom],
        ),
      );
      return;
    }
    if (_isImmersive == immersive) return;
    setState(() => _isImmersive = immersive);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  void _toggleImmersive() {
    if (_quarterTurns != 0) return;
    if (_selection != null || _searching) {
      if (_isImmersive) _setImmersive(false);
      return;
    }
    _setImmersive(!_isImmersive);
  }

  void _handlePointerDown(PointerDownEvent event) {
    _activePointers++;
    if (_activePointers == 1) {
      _pointerDownPosition = event.position;
      _pointerDownTime = DateTime.now();
    } else {
      _pointerDownPosition = null;
      _pointerDownTime = null;
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    _activePointers = math.max(0, _activePointers - 1);
    if (_activePointers != 0 ||
        _pointerDownPosition == null ||
        _pointerDownTime == null) {
      return;
    }

    final double distance = (event.position - _pointerDownPosition!).distance;
    final int elapsedMs =
        DateTime.now().difference(_pointerDownTime!).inMilliseconds;

    _pointerDownPosition = null;
    _pointerDownTime = null;

    if (distance < 12.0 && elapsedMs < 260) {
      final DateTime now = DateTime.now();
      if (_lastTapTime != null &&
          now.difference(_lastTapTime!).inMilliseconds < 280) {
        _singleTapTimer?.cancel();
        _lastTapTime = null;
        return;
      }

      _lastTapTime = now;
      _singleTapTimer?.cancel();
      _singleTapTimer = Timer(const Duration(milliseconds: 260), () {
        if (!mounted || _selection != null || _searching) return;
        if (_quarterTurns != 0) {
          setState(() {
            _landscapeChromeVisible = !_landscapeChromeVisible;
          });
        } else {
          _toggleImmersive();
        }
      });
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    _activePointers = math.max(0, _activePointers - 1);
    _pointerDownPosition = null;
    _pointerDownTime = null;
  }

  void _onPageChanged(int page) {
    if (_isTemporary) return;
    ref.read(saveReadingProgressProvider).call(
          SaveProgressParams(
            documentId: _id,
            lastPage: page,
            totalPages: _pageCount,
          ),
        );
  }

  void _onDocLoaded(int count) {
    if (count != _pageCount && mounted) setState(() => _pageCount = count);
  }

  void _onSelectionChanged(PdfTextSelectionData sel) {
    if (!mounted) return;
    _singleTapTimer?.cancel();
    final PdfTextSelectionData? nextSelection = sel.isEmpty ? null : sel;
    // Selecting text must never exit rotated immersive reading mode. Keep the
    // device orientation, viewport dimensions and system navigation strip as-is.
    setState(() => _selection = nextSelection);
  }

  Future<void> _addHighlight(int color, AnnotationType type) async {
    final PdfTextSelectionData? sel = _selection;
    if (sel == null) return;
    await ref.read(addHighlightProvider).call(
          AddHighlightParams(
            documentId: _id,
            selection: sel,
            colorValue: color,
            type: type,
          ),
        );
    await _clearSelection();
  }

  Future<void> _bookmarkSelection() async {
    final PdfTextSelectionData? sel = _selection;
    if (sel == null) return;
    await ref.read(addBookmarkFromSelectionProvider).call(
          BookmarkSelectionParams(documentId: _id, selection: sel),
        );
    await _clearSelection();
  }

  Future<void> _copySelection() async {
    await _controller.copySelection();
    await _clearSelection();
  }

  Future<void> _noteSelection() async {
    final PdfTextSelectionData? sel = _selection;
    if (sel == null) return;
    final int page = sel.primaryPage ?? _controller.currentPage.value;
    final List<NormalizedRect> rects = sel.pages.isNotEmpty
        ? _mergeLineRects(sel.pages.first.rects)
        : const <NormalizedRect>[];
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String? text = await _promptText(title: 'Add note', hint: 'Your note');
    if (text == null || text.isEmpty) return;
    await ref.read(addNoteProvider).call(
          AddNoteParams(
            documentId: _id,
            pageNumber: page,
            content: text,
            anchor: NoteAnchor.selection,
            selectedText: sel.text,
            rects: rects,
          ),
        );
    await _clearSelection();
    messenger.showSnackBar(const SnackBar(content: Text('Note added')));
  }

  Future<void> _clearSelection() async {
    await _controller.clearSelection();
    if (mounted) setState(() => _selection = null);
  }

  String _cleanSelectedText(String raw) {
    String text = raw.trim();
    text = text.replaceFirst(RegExp(r'^[^A-Za-z0-9]+'), '');
    text = text.replaceFirst(RegExp(r'[^A-Za-z0-9]+$'), '');
    return text;
  }

  String? _selectionSingleWord() {
    final PdfTextSelectionData? sel = _selection;
    if (sel == null) return null;
    final String text = _cleanSelectedText(sel.text.trim());
    if (text.isEmpty || text.length > 64) return null;
    if (!RegExp(r"^[A-Za-z][A-Za-z'’\-]*$").hasMatch(text)) return null;
    return text;
  }

  String? _selectionActionText() {
    final PdfTextSelectionData? sel = _selection;
    if (sel == null) return null;
    final String raw = sel.text.trim();
    if (raw.isEmpty || raw.length > 300) return null;
    return _selectionSingleWord() ?? raw;
  }

  Future<void> _invokeWordAction(WordAction action, String word) async {
    final PdfTextSelectionData? sel = _selection;
    final WordActionContext ctx = WordActionContext(
      documentId: _id,
      pageNumber: sel?.primaryPage ?? _controller.currentPage.value,
      word: word,
      selection: sel,
      selectionAnchorGlobal:
          sel == null ? null : _controller.selectionAnchorGlobal(sel),
      onReturnToPortrait: _returnToPortrait,
    );
    await action.invoke(context, ctx);
    await _clearSelection();
  }

  Future<void> _setKeepScreenAwake(bool enabled) async {
    if (mounted) {
      setState(() => _keepScreenAwake = enabled);
    }
    await sl<ScreenWakeService>().setKeepScreenOn(enabled);
  }

  void _cycleColorMode() {
    setState(() {
      _colorMode = ReaderColorMode
          .values[(_colorMode.index + 1) % ReaderColorMode.values.length];
    });
  }

  Future<void> _returnToPortrait() async {
    // Explicitly restore portrait rather than cycling to the opposite
    // landscape/portrait-down quarter turn.
    await SystemChrome.setPreferredOrientations(
      const <DeviceOrientation>[DeviceOrientation.portraitUp],
    );
    if (!mounted) return;
    setState(() {
      _quarterTurns = 0;
      _isImmersive = false;
      _landscapeChromeVisible = true;
      _searching = false;
    });
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _rotateView() async {
    final int nextQuarterTurns = (_quarterTurns + 1) % 4;
    final List<DeviceOrientation> orientations;
    switch (nextQuarterTurns) {
      case 1:
        orientations = const <DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
        ];
        break;
      case 2:
        orientations = const <DeviceOrientation>[
          DeviceOrientation.portraitDown,
        ];
        break;
      case 3:
        orientations = const <DeviceOrientation>[
          DeviceOrientation.landscapeRight,
        ];
        break;
      default:
        // An empty list restores the platform's normal orientation policy.
        orientations = const <DeviceOrientation>[];
    }

    // Rotate the actual device layout, not just the PDF canvas. Flutter then
    // reflows the reader and all controls into the new available dimensions.
    await SystemChrome.setPreferredOrientations(orientations);
    if (!mounted) return;
    setState(() {
      _quarterTurns = nextQuarterTurns;
      _isImmersive = nextQuarterTurns != 0;
      // Start each landscape session with navigation controls visible.
      _landscapeChromeVisible = true;
      if (nextQuarterTurns == 0) _searching = false;
    });

    if (nextQuarterTurns == 0) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else {
      // Keep only the small bottom system navigation strip; hide the top
      // status bar and all reader app bars while rotated.
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: const <SystemUiOverlay>[SystemUiOverlay.bottom],
      );
    }
  }

  void _toggleSearch() {
    final bool nextSearching = !_searching;
    if (nextSearching && _isImmersive) {
      _setImmersive(false);
    }
    setState(() {
      _searching = nextSearching;
      if (!_searching) {
        _searchField.clear();
        _controller.clearSearch();
      }
    });
  }

  Future<void> _goToPageDialog() async {
    final String? value = await _promptText(
      title: 'Go to page',
      hint: 'Page number (1–${_pageCount > 0 ? _pageCount : '?'})',
      keyboardType: TextInputType.number,
    );
    final int? page = value == null ? null : int.tryParse(value.trim());
    if (page != null) await _controller.goToPage(page);
  }

  Future<void> _showDisplaySettingsSheet() {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            final ThemeData theme = Theme.of(context);
            final int dimPercent =
                ((_dimmerOpacity / _maxDimmerOpacity) * 100).round();
            final int warmthPercent =
                ((_warmthOpacity / _maxWarmthOpacity) * 100).round();

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Display & comfort',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            await _rotateView();
                            if (sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            }
                          },
                          icon: const Icon(Icons.rotate_right, size: 18),
                          label: Text('Rotate (${_quarterTurns * 90}°)'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Icon(Icons.brightness_6_outlined, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Screen dimmer',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          '$dimPercent%',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _dimmerOpacity,
                      min: 0.0,
                      max: _maxDimmerOpacity,
                      divisions: 13,
                      label: '$dimPercent%',
                      onChanged: (double value) {
                        setState(() => _dimmerOpacity = value);
                        setSheetState(() {});
                      },
                    ),
                    Row(
                      children: [
                        const Icon(Icons.wb_sunny_outlined, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Warm eye-care tint',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          '$warmthPercent%',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _warmthOpacity,
                      min: 0.0,
                      max: _maxWarmthOpacity,
                      divisions: 14,
                      label: '$warmthPercent%',
                      onChanged: (double value) {
                        setState(() => _warmthOpacity = value);
                        setSheetState(() {});
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Scroll direction',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ReaderScrollAxis>(
                        segments: const <ButtonSegment<ReaderScrollAxis>>[
                          ButtonSegment<ReaderScrollAxis>(
                            value: ReaderScrollAxis.vertical,
                            icon: Icon(Icons.swap_vert),
                            label: Text('Vertical'),
                          ),
                          ButtonSegment<ReaderScrollAxis>(
                            value: ReaderScrollAxis.horizontal,
                            icon: Icon(Icons.swap_horiz),
                            label: Text('Horizontal'),
                          ),
                        ],
                        selected: <ReaderScrollAxis>{_scrollAxis},
                        onSelectionChanged: (Set<ReaderScrollAxis> selection) {
                          final ReaderScrollAxis nextAxis = selection.first;
                          setState(() => _scrollAxis = nextAxis);
                          setSheetState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        _keepScreenAwake
                            ? Icons.screen_lock_portrait
                            : Icons.screen_lock_portrait_outlined,
                      ),
                      title: const Text('Keep screen awake'),
                      subtitle: const Text(
                        'Prevent the display from sleeping while reading',
                      ),
                      value: _keepScreenAwake,
                      onChanged: (bool enabled) async {
                        await _setKeepScreenAwake(enabled);
                        if (sheetContext.mounted) {
                          setSheetState(() {});
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<String?> _promptText({
    required String title,
    required String hint,
    TextInputType keyboardType = TextInputType.multiline,
  }) {
    final TextEditingController controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: keyboardType,
          minLines: 1,
          maxLines: keyboardType == TextInputType.number ? 1 : 5,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  @override
  Widget build(BuildContext context) {
    if (_document == null && _error == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Opening PDF…')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: Text(_document?.title ?? 'Reader')),
        body: ErrorView(
          title: 'Cannot open document',
          message: _error ?? 'The document could not be opened.',
          details: _errorDetails,
          onRetry: _retry,
          onBack: _leaveReader,
        ),
      );
    }

    final AsyncValue<List<Highlight>> highlightsAsync =
        ref.watch(highlightsForDocumentProvider(_id));
    final List<ReaderOverlayRect> overlays = highlightsAsync.maybeWhen(
      data: _overlays,
      orElse: () => const <ReaderOverlayRect>[],
    );

    final PdfViewConfig config = PdfViewConfig(
      filePath: _document!.filePath,
      initialPage: _initialPage,
      scrollAxis: _scrollAxis,
      colorMode: _colorMode,
      overlays: overlays,
      onPageChanged: _onPageChanged,
      onDocumentLoaded: _onDocLoaded,
      onSelectionChanged: _onSelectionChanged,
    );

    final ThemeData theme = Theme.of(context);
    final double appBarHeight = _isImmersive
        ? 0
        : (_searching ? kToolbarHeight + 60 : kToolbarHeight);

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(appBarHeight),
        child: IgnorePointer(
          ignoring: _isImmersive,
          child: AnimatedOpacity(
            opacity: _isImmersive ? 0.0 : 1.0,
            duration: const Duration(milliseconds: 200),
            child: _isImmersive
                ? const SizedBox.shrink()
                : AppBar(
                    leading: IconButton(
                      icon: const Icon(Icons.arrow_back),
                      tooltip: 'Back',
                      onPressed: _leaveReader,
                    ),
                    title: Text(
                      _document!.title,
                      overflow: TextOverflow.ellipsis,
                    ),
                    actions: [
                      IconButton(
                        icon: Icon(_searching ? Icons.search_off : Icons.search),
                        tooltip: 'Search in document',
                        onPressed: _toggleSearch,
                      ),
                      _BookmarkToggle(
                        documentId: _id,
                        controller: _controller,
                      ),
                      IconButton(
                        icon: const Icon(Icons.tune),
                        tooltip: 'Display & comfort settings',
                        onPressed: _showDisplaySettingsSheet,
                      ),
                    ],
                    bottom: _searching
                        ? _SearchBar(
                            field: _searchField,
                            controller: _controller,
                          )
                        : null,
                  ),
          ),
        ),
      ),
      bottomNavigationBar: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        child: _isImmersive
            ? const SizedBox.shrink()
            : ReaderBottomBar(
                controller: _controller,
                pageCount: _pageCount,
                onGoToPage: _goToPageDialog,
                onCycleColorMode: _cycleColorMode,
                onOpenPanels: () => showReaderPanels(
                  context,
                  documentId: _id,
                  controller: _controller,
                ),
              ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _handlePointerDown,
              onPointerUp: _handlePointerUp,
              onPointerCancel: _handlePointerCancel,
              child: Theme(
                data: theme.copyWith(
                  textSelectionTheme: TextSelectionThemeData(
                    selectionColor:
                        theme.colorScheme.primary.withValues(alpha: 0.25),
                    selectionHandleColor: theme.colorScheme.primary,
                  ),
                ),
                child: sl<PdfEngine>().buildViewer(
                  controller: _controller,
                  config: config,
                ),
              ),
            ),
          ),
          if (_warmthOpacity > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: const Color(0xFFFFA726).withValues(alpha: _warmthOpacity),
                ),
              ),
            ),
          if (_dimmerOpacity > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: _dimmerOpacity),
                ),
              ),
            ),
          Positioned(
            right: 16,
            bottom: 16,
            child: SafeArea(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity:
                      _isImmersive && _landscapeChromeVisible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: ValueListenableBuilder<int>(
                    valueListenable: _controller.currentPage,
                    builder: (BuildContext context, int page, _) {
                      final String label =
                          _pageCount > 0 ? '$page / $_pageCount' : '$page';
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          label,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          if (_isImmersive && _landscapeChromeVisible)
            Positioned(
              top: 12,
              right: 16,
              child: SafeArea(
                child: Material(
                  color: Colors.black.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(24),
                  elevation: 5,
                  child: InkWell(
                    onTap: _returnToPortrait,
                    borderRadius: BorderRadius.circular(24),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.stay_current_portrait,
                            color: Colors.white,
                            size: 19,
                          ),
                          SizedBox(width: 7),
                          Text(
                            'Portrait',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_selection != null)
            Positioned(
              left: 12,
              right: 12,
              top: _quarterTurns != 0 ? 12 : null,
              bottom: _quarterTurns == 0 ? 16 : null,
              child: Center(
                child: Builder(
                  builder: (BuildContext context) {
                    final WordActionRegistry registry =
                        sl<WordActionRegistry>();
                    final String? text =
                        registry.hasActions ? _selectionActionText() : null;
                    final bool isSingleWord =
                        text != null && _selectionSingleWord() == text;
                    final List<WordAction> actions = text == null
                        ? const <WordAction>[]
                        : registry.actions
                            .where(
                              (WordAction a) =>
                                  isSingleWord || a.supportsPhrase,
                            )
                            .toList(growable: false);
                    return ReaderSelectionToolbar(
                      compact: _quarterTurns != 0,
                      colors: _highlightColors,
                      onHighlight: (int c) =>
                          _addHighlight(c, AnnotationType.highlight),
                      onUnderline: (int c) =>
                          _addHighlight(c, AnnotationType.underline),
                      onNote: _noteSelection,
                      onBookmark: _bookmarkSelection,
                      onCopy: _copySelection,
                      onDismiss: _clearSelection,
                      selectedWord: actions.isEmpty ? null : text,
                      wordActions: actions,
                      onWordAction: actions.isEmpty
                          ? null
                          : (WordAction a) => _invokeWordAction(a, text!),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BookmarkToggle extends StatelessWidget {
  const _BookmarkToggle({required this.documentId, required this.controller});

  final String documentId;
  final PdfReaderController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: controller.currentPage,
      builder: (BuildContext context, int page, _) {
        return Consumer(
          builder: (BuildContext context, WidgetRef ref, _) {
            final bool bookmarked = ref
                .watch(
                  isPageBookmarkedProvider(
                    (documentId: documentId, page: page),
                  ),
                )
                .maybeWhen(data: (bool v) => v, orElse: () => false);
            return IconButton(
              icon: Icon(bookmarked ? Icons.bookmark : Icons.bookmark_border),
              tooltip: bookmarked ? 'Remove bookmark' : 'Bookmark page',
              onPressed: () => ref
                  .read(togglePageBookmarkProvider)
                  .call(ToggleBookmarkParams(documentId, page)),
            );
          },
        );
      },
    );
  }
}

class _SearchBar extends StatelessWidget implements PreferredSizeWidget {
  const _SearchBar({required this.field, required this.controller});

  final TextEditingController field;
  final PdfReaderController controller;

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: field,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Search in document',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: controller.search,
            ),
          ),
          ValueListenableBuilder<PdfSearchState>(
            valueListenable: controller.searchState,
            builder: (BuildContext context, PdfSearchState s, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                s.isSearching
                    ? '…'
                    : (s.hasMatches
                        ? '${s.currentMatch}/${s.totalMatches}'
                        : '0/0'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_up),
            tooltip: 'Previous match',
            onPressed: controller.previousMatch,
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down),
            tooltip: 'Next match',
            onPressed: controller.nextMatch,
          ),
        ],
      ),
    );
  }
}
