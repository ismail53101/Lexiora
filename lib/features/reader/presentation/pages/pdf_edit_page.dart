import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lexiora/app/di/injector.dart';
import 'package:lexiora/core/services/pdf_ocr_service.dart';
import 'package:lexiora/features/reader/data/pdf_edit_service.dart';
import 'package:lexiora/features/reader/presentation/widgets/pdf_paragraph_editor.dart';
import 'package:path/path.dart' as p;
import 'package:pdf_document/pdf_document.dart';

/// Full-screen PDF Edit Mode.
///
/// This page is intentionally separate from [ReaderPage]: the established
/// pdfrx viewer remains the Reader Mode implementation, while this editor owns
/// its own revision history and emits complete PDF bytes on save.
///
/// Acrobat-style "Edit PDF" (existing page-content text):
///
/// * The **Edit PDF** button enters an editing mode in which tapping any
///   paragraph of the page's real text detects the whole text block, outlines
///   it with the dashed blue "four sides" box, and opens a transparent
///   editor directly over the covered glyphs (see
///   [pdfTextBlockAt] / [buildBlockEditorOverlay]). Typing, deleting,
///   pasting and moving the cursor feel like editing a Word document; no
///   new text box or annotation is created.
/// * **Done** (or tapping away, or leaving the page) commits the edited
///   text through the engine's real paragraph rewriter: the text is
///   written back into the content stream, the paragraph re-wraps and the
///   following lines cascade, as one ordinary revision - so undo/redo and
///   Save PDF both operate on it and the saved bytes contain the modified
///   text. Paragraphs the engine cannot re-flow fall back to an honest
///   single-line correction, or report that nothing was applied.
/// * **Add Text** stays a separate tool that creates a brand-new text box.
/// * Pages without a text layer (scans) get the OCR-required notice instead
///   of a fake editable surface.
class PdfEditPage extends StatefulWidget {
  const PdfEditPage({super.key, required this.filePath, required this.title});

  final String filePath;
  final String title;

  @override
  State<PdfEditPage> createState() => _PdfEditPageState();
}

class _PdfEditPageState extends State<PdfEditPage> {
  final PdfEditService _saveService = const PdfEditService();

  /// The page supplies its own viewer controller so it can follow the live
  /// viewport (page changes, reveal requests) while a block is being edited.
  final PdfViewerController _viewer = PdfViewerController();

  Future<Uint8List>? _bytes;
  PdfEditingController? _editingController;
  bool _saving = false;
  bool _didOverwrite = false;
  bool _pdfListenerAttached = false;
  bool _wasEditingText = false;
  PdfEditTool? _lastTool;
  bool _freeTextStyleReset = false;
  (int, int)? _lastSelectedAnnotationSlot;
  bool _openingExistingText = false;

  /// Whether Acrobat-style Edit PDF mode (existing text) is active. While
  /// it is on, no package tool is armed, so the host page overlays receive
  /// the taps that detect paragraphs.
  bool _editMode = false;

  /// The paragraph block currently open in the in-place editor, plus the
  /// Flutter controllers backing the transparent on-page [TextField].
  PdfTextBlock? _activeBlock;
  TextEditingController? _blockController;
  FocusNode? _blockFocusNode;

  /// Reentrancy guard: tap-away, Done, page-change and mode-exit commits
  /// can all race; only the first may run, and the package's own listener
  /// must not discard the block while our commit is applying its revision.
  bool _committingBlock = false;

  /// Bumped whenever mode/banner-relevant state changes (block opened or
  /// closed, mode entered or exited) so listener-driven changes rebuild
  /// the banners and overlays without page-level setState from listeners.
  final ValueNotifier<int> _overlayTick = ValueNotifier<int>(0);

  /// Last revisionId observed from the editing controller; a change that
  /// arrives while no block commit is in flight is an external revision
  /// (undo/redo, annotation write) that makes the open block stale.
  int? _lastRevisionId;

  /// Memoized per-revision page text info so the scanned-page notice does
  /// not re-parse the content stream on every frame.
  final Map<String, ({bool hasText, bool hasImages})> _pageTextMemo =
      <String, ({bool hasText, bool hasImages})>{};

  bool _ocrRunning = false;

  @override
  void initState() {
    super.initState();
    _bytes = File(widget.filePath).readAsBytes();
    // Committing on page navigation keeps a mid-edit block consistent when
    // the user swipes/scrolls to another page (editing must keep working
    // correctly when changing pages).
    _viewer.addListener(_onViewerChanged);
  }

  @override
  void dispose() {
    _teardownActiveBlock();
    _editingController?.dispose();
    _viewer.removeListener(_onViewerChanged);
    _viewer.dispose();
    _overlayTick.dispose();
    super.dispose();
  }

  Future<Uint8List?> _pickPdfImage(BuildContext context) async {
    final List<PlatformFile> files = await FilePicker.pickFiles(
      type: FileType.image,
    );
    if (files.isEmpty) return null;
    final String? path = files.first.path;
    if (path == null || path.isEmpty) return null;
    return File(path).readAsBytes();
  }

  void _attachPdfEditingListener(PdfEditingController editing) {
    if (_pdfListenerAttached) return;
    _pdfListenerAttached = true;
    editing.addListener(() => _handlePdfEditingChanged(editing));
  }

  /// Text-box lifecycle (Acrobat-style) + paragraph-block lifecycle.
  ///
  /// IMPORTANT (verified in dart_pdf_editor 6.0.0 source): after a NEW
  /// free-text box is committed the editor does NOT select it, and the Add
  /// text tool stays armed. So tapping the box again just dropped another
  /// box on top of it, and the box could never be re-opened. Fix: as soon as
  /// typing ends we leave the Add text tool and go back to Select. The box is
  /// then an ordinary object: tap it -> selected (handles + action bar),
  /// tap "Edit text" (or tap it again) -> editable again, any number of times.
  void _handlePdfEditingChanged(PdfEditingController editing) {
    if (!mounted) return;

    final PdfEditTool? tool = editing.tool;
    final bool editingText = editing.isEditingText;
    final bool justFinishedTyping = _wasEditingText && !editingText;
    final bool justArmedFreeText =
        tool == PdfEditTool.freeText && _lastTool != PdfEditTool.freeText;
    final (int, int)? selectedSlot = editing.selectedAnnotationSlot;
    _wasEditingText = editingText;
    _lastTool = tool;

    // Paragraph-block lifecycle. Deferred where noted: the package can fire
    // this notification during its own build, and teardown notifies
    // listeners of its own.
    final PdfTextBlock? block = _activeBlock;
    final int revision = editing.revisionId;
    if (block != null && !_committingBlock) {
      if (tool != null) {
        // A tool was armed (Add Text, image, ink, or the package's own
        // toolbar): Edit PDF mode is over. Commit the open paragraph so
        // nothing typed is lost, then drop the mode (the tick rebuilds the
        // banners; no setState from listeners).
        _editMode = false;
        _overlayTick.value++;
        unawaited(_commitActiveBlock());
      } else if (_lastRevisionId != null && revision != _lastRevisionId) {
        // A revision landed that we did not make (undo/redo, an annotation
        // write): the block's snapshot is stale, so drop it without
        // writing rather than corrupting the paragraph.
        final PdfTextBlock stale = block;
        scheduleMicrotask(() {
          if (!mounted || _editingController != editing) return;
          if (_activeBlock != stale || _committingBlock) return;
          _discardActiveBlock();
        });
      }
    }
    _lastRevisionId = revision;

    if (justArmedFreeText && !_freeTextStyleReset) {
      _freeTextStyleReset = true;
      // The remembered style can be a faint red (seen on device). Start with
      // solid black text like Acrobat; the user can still change it after.
      scheduleMicrotask(() {
        if (!mounted) return;
        editing.color = Colors.black;
        editing.preferences.opacity = 1.0;
      });
    }

    if (justFinishedTyping) {
      // Deferred: the editor closes its session BEFORE it writes the box into
      // the PDF, so fitting and switching tools right now could race the
      // commit. Once the package has finished writing, the box becomes an
      // ordinary Select object rather than leaving Add Text armed.
      scheduleMicrotask(() {
        if (!mounted) return;
        if (editing.tool != PdfEditTool.freeText) {
          return;
        }
        if (editing.selectedFreeTextStyle != null) {
          editing.autosizeSelectedTextFont();
        }
        editing.tool = PdfEditTool.select;
        _lastSelectedAnnotationSlot = editing.selectedAnnotationSlot;
      });
      return;
    }

    if (_openingExistingText || editingText || tool != PdfEditTool.select) {
      if (selectedSlot == null) _lastSelectedAnnotationSlot = null;
      return;
    }

    // A selected existing FreeText annotation must reopen in place instead of
    // arming Add Text or requiring a second, unrelated editing path. The slot
    // guard prevents the controller notification emitted by opening the
    // inline editor from recursively reopening it.
    if (selectedSlot == null) {
      _lastSelectedAnnotationSlot = null;
      return;
    }
    if (selectedSlot == _lastSelectedAnnotationSlot ||
        !editing.canRestyleSelectedText) {
      return;
    }
    _lastSelectedAnnotationSlot = selectedSlot;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _openingExistingText ||
          editing.isEditingText ||
          editing.tool != PdfEditTool.select ||
          editing.selectedAnnotationSlot != selectedSlot ||
          !editing.canRestyleSelectedText) {
        return;
      }
      _openingExistingText = true;
      try {
        editing.requestEditSelectedTextInline();
      } finally {
        _openingExistingText = false;
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Acrobat-style paragraph-block editing of existing page text
  // ---------------------------------------------------------------------------

  /// When the top page moves off the page being edited, commit the typed
  /// text (the commit's own guards drop it if the block is gone) so the edit
  /// is never silently lost to navigation.
  void _onViewerChanged() {
    final PdfTextBlock? block = _activeBlock;
    if (block == null || _committingBlock) return;
    if (_viewer.currentPage != block.pageIndex) {
      unawaited(_commitActiveBlock());
    }
  }

  /// Host page-overlay tap handler while Edit PDF mode is on: detects the
  /// tapped paragraph block and opens the in-place editor over it. A tap
  /// outside any text first commits the open block (Acrobat's tap-away).
  Future<void> _handleEditTap(
    int pageIndex,
    PdfPageGeometry geometry,
    TapUpDetails details,
  ) async {
    final PdfEditingController? editing = _editingController;
    if (editing == null || !_editMode || editing.tool != null) return;

    if (_activeBlock != null && !_committingBlock) {
      await _commitActiveBlock();
      if (!mounted) return;
    }

    // PDF user-space point under the finger (zoom/scroll/rotation handled
    // by the geometry), then the engine-mirroring block detection.
    final (double px, double py) = geometry.toPagePoint(details.localPosition);
    final PdfTextBlock? block = pdfTextBlockAt(editing, pageIndex, px, py);
    if (block == null) return;
    _openBlockEditor(block);
  }

  /// Opens the transparent in-place editor over [block], cursor placed at
  /// the end of the tapped line.
  void _openBlockEditor(PdfTextBlock block) {
    _discardActiveBlock();

    final int cursor = _cursorOffsetFor(block);
    _activeBlock = block;
    _blockController = TextEditingController(text: block.joined)
      ..selection = TextSelection.collapsed(offset: cursor);
    _blockFocusNode = FocusNode(debugLabel: 'pdf-paragraph-block-edit');

    // Make sure the block is on screen before the keyboard slides over it.
    unawaited(_viewer.revealRect(block.pageIndex, block.bounds));
    _overlayTick.value++;

    // Focus after the overlay is rebuilt so the keyboard opens (Acrobat:
    // tap the paragraph -> cursor in the text -> keyboard opens).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _blockFocusNode == null) return;
      _blockFocusNode!.requestFocus();
    });
  }

  /// Cursor offset inside the joined text for the end of the tapped line.
  int _cursorOffsetFor(PdfTextBlock block) {
    final List<String> lineTexts = <String>[
      for (final PdfTextBlockLine line in block.lines) line.text,
    ];
    final List<int> ends = paragraphLineEndOffsets(lineTexts);
    int tapped = -1;
    for (int i = 0; i < block.lines.length; i++) {
      if (block.lines[i].element.id == block.firstLine.element.id) {
        tapped = i;
        break;
      }
    }
    if (tapped < 0 || tapped >= ends.length) {
      return block.joined.length;
    }
    return ends[tapped];
  }

  /// Disposes the block's Flutter controllers. Never writes to the PDF.
  void _teardownActiveBlock() {
    final FocusNode? node = _blockFocusNode;
    if (node != null) {
      if (node.hasFocus) {
        node.unfocus();
      }
      node.dispose();
    }
    _blockFocusNode = null;
    _blockController?.dispose();
    _blockController = null;
    _activeBlock = null;
  }

  /// Drops the open block without committing (Acrobat's Cancel).
  void _discardActiveBlock() {
    if (_activeBlock == null) return;
    _teardownActiveBlock();
    _overlayTick.value++;
  }

  /// Writes the typed text over the block's paragraph through the engine's
  /// real rewriter, then closes the block editor. Nothing is faked: when
  /// the layout cannot be re-flowed the result says so.
  Future<void> _commitActiveBlock() async {
    if (_committingBlock) return;
    final PdfTextBlock? block = _activeBlock;
    final TextEditingController? textController = _blockController;
    final PdfEditingController? editing = _editingController;
    if (block == null || textController == null || editing == null) {
      return;
    }
    _committingBlock = true;
    try {
      final List<PdfEmbeddedFont> fallbackFonts = await loadFallbackFonts();
      if (!mounted || _editingController != editing || _activeBlock != block) {
        return; // Page/document changed mid-commit; nothing to write.
      }
      final PdfBlockCommitResult result = commitBlockEdit(
        controller: editing,
        block: block,
        newText: textController.text,
        fallbackFonts: fallbackFonts,
      );
      if (!mounted) return;
      if (result == PdfBlockCommitResult.unsupported) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "This paragraph's layout cannot be re-flowed and the edit did "
              'not fit on one line, so it was not applied.',
            ),
          ),
        );
      }
    } finally {
      _committingBlock = false;
      if (mounted && _activeBlock == block) {
        _teardownActiveBlock();
        _overlayTick.value++;
      }
    }
  }

  /// Toggles Edit PDF (existing-text) mode on/off.
  ///
  /// Exiting while a block editor is open commits the typed text first
  /// (like tapping away in Acrobat) - the commit must land before the mode
  /// goes away.
  Future<void> _toggleEditMode(PdfEditingController editing) async {
    if (_editMode) {
      if (_activeBlock != null && !_committingBlock) {
        await _commitActiveBlock();
        if (!mounted) return;
      }
      _discardActiveBlock();
      _editMode = false;
      editing.tool = PdfEditTool.select;
      _overlayTick.value++;
    } else {
      // Disarm every tool so the package's editing layer stands down and
      // the host page overlays receive the paragraph taps.
      editing.tool = null;
      editing.clearAnnotationSelection();
      _editMode = true;
      _overlayTick.value++;
    }
  }

  // ---------------------------------------------------------------------------
  // Scanned-page detection + OCR
  // ---------------------------------------------------------------------------

  ({bool hasText, bool hasImages}) _pageTextCached(
    PdfEditingController editing,
    int pageIndex,
  ) {
    final String key = '${editing.revisionId}:$pageIndex';
    if (_pageTextMemo.length > 400) {
      _pageTextMemo.clear();
    }
    return _pageTextMemo.putIfAbsent(key, () {
      if (textRunCountOnPage(editing, pageIndex) > 0) {
        return (hasText: true, hasImages: false);
      }
      return (hasText: false, hasImages: pageIsScanned(editing, pageIndex));
    });
  }

  String _ocrDocumentId() {
    final String base = p.basenameWithoutExtension(widget.filePath);
    return base.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  }

  /// Runs the project's existing OCR pipeline over pages that lack a text
  /// layer, then reloads the editor from the OCR'd copy so the recognized
  /// text becomes genuinely editable.
  Future<void> _runOcr() async {
    final PdfEditingController? editing = _editingController;
    if (editing == null || _ocrRunning) return;
    if (editing.isModified) {
      // OCR reads the file on disk; unsaved revisions would be lost.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Save your edits first (Save PDF or Overwrite), then run OCR.',
          ),
        ),
      );
      return;
    }
    setState(() => _ocrRunning = true);
    try {
      final PdfOcrService ocr = sl<PdfOcrService>();
      final String output = await ocr.makeSearchable(
        documentId: _ocrDocumentId(),
        sourcePath: widget.filePath,
      );
      if (!mounted) return;
      if (output == widget.filePath) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'OCR found no new text on this document; it may be too faint '
              'or skewed to recognize.',
            ),
          ),
        );
        return;
      }
      await _reloadFromPath(output);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'OCR complete. Recognized text is now editable in Edit PDF mode.',
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('OCR failed: $error')));
    } finally {
      if (mounted) setState(() => _ocrRunning = false);
    }
  }

  /// Swaps the edited document for the file at [path] by rebuilding the
  /// editing controller from its (OCR'd) bytes.
  Future<void> _reloadFromPath(String path) async {
    final PdfEditingController? old = _editingController;
    _teardownActiveBlock();
    _pageTextMemo.clear();
    _pdfListenerAttached = false;
    _wasEditingText = false;
    _lastTool = null;
    _lastRevisionId = null;
    _editMode = false;
    _overlayTick.value++;
    setState(() {
      _editingController = null;
      _bytes = File(path).readAsBytes();
    });
    old?.dispose();
  }

  // ---------------------------------------------------------------------------
  // Save / overwrite (unchanged pipeline: real editor bytes -> file)
  // ---------------------------------------------------------------------------

  void _saveAs(Uint8List bytes) {
    if (_saving) return;
    setState(() => _saving = true);
    unawaited(_saveAsAndReport(bytes));
  }

  Future<void> _saveAsAndReport(Uint8List bytes) async {
    try {
      final Uri? outputUri = await FilePicker.saveFile(
        dialogTitle: 'Save edited PDF',
        fileName: p.basename(widget.filePath),
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      if (outputUri == null) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Edited PDF saved to $outputUri')));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save PDF: $error')));
    }
  }

  void _requestOverwrite(Uint8List bytes) {
    if (_saving) return;
    unawaited(
      showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('Overwrite original PDF?'),
          content: const Text(
            'This replaces the current library file. Use Save PDF to keep '
            'the original and create a separate edited copy.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _overwrite(bytes);
              },
              child: const Text('Overwrite'),
            ),
          ],
        ),
      ),
    );
  }

  void _overwrite(Uint8List bytes) {
    if (_saving) return;
    setState(() => _saving = true);
    unawaited(_overwriteAndReport(bytes));
  }

  Future<void> _overwriteAndReport(Uint8List bytes) async {
    try {
      await _saveService.overwrite(filePath: widget.filePath, bytes: bytes);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _didOverwrite = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Original PDF overwritten and saved')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not overwrite PDF: $error')),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final PdfEditingController? editing = _editingController;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        if (_saving) return;
        // Leaving without saving discards the editor's sandbox, consistent
        // with how this page always worked; a pending block edit goes with
        // it.
        Navigator.of(context).pop(_didOverwrite);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'Edit PDF: ${widget.title}',
            overflow: TextOverflow.ellipsis,
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Close PDF editor',
            onPressed: _saving
                ? null
                : () => Navigator.of(context).pop(_didOverwrite),
          ),
          actions: <Widget>[
            if (editing != null)
              ValueListenableBuilder<int>(
                valueListenable: _overlayTick,
                builder: (BuildContext context, int tick, Widget? _) {
                  final bool active = _editMode;
                  return IconButton(
                    icon: Icon(
                      Icons.edit_document,
                      color: active
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    tooltip: active
                        ? 'Exit Edit PDF mode'
                        : 'Edit PDF (existing text)',
                    onPressed: _saving
                        ? null
                        : () => unawaited(_toggleEditMode(editing)),
                  );
                },
              ),
            if (_saving)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
          ],
        ),
        body: FutureBuilder<Uint8List>(
          future: _bytes,
          builder: (BuildContext context, AsyncSnapshot<Uint8List> snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Could not load this PDF for editing: ${snapshot.error}',
                  ),
                ),
              );
            }
            final Uint8List? bytes = snapshot.data;
            if (bytes == null ||
                snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final PdfEditingController editor;
            if (_editingController == null) {
              editor = PdfEditingController(bytes);
              // Keep Draw usable for stylus drawing while allowing a finger to
              // pan/scroll the document. The toolbar can still toggle finger
              // drawing back on when finger-only drawing is needed.
              editor.preferences.fingerDrawsInk = false;
              _editingController = editor;
            } else {
              editor = _editingController!;
            }
            _attachPdfEditingListener(editor);

            final Widget editorView = PdfEditorView(
              controller: editor,
              viewerController: _viewer,
              onSave: _saveAs,
              imagePicker: _pickPdfImage,
              saveButtonLabel: 'Save PDF',
              // Host page overlays: while Edit PDF mode is on (no tool
              // armed) these receive the taps that detect paragraphs, and
              // they also host the transparent in-place editor, positioned
              // in page space so zoom/scroll/rotation stay correct with no
              // manual transform math.
              pageOverlayBuilder: _buildPageOverlay,
              toolbarTrailing: <PdfEditingToolbarWidgetBuilder>[
                (
                  BuildContext context,
                  PdfEditingController editing,
                  PdfViewerController viewer,
                ) => ValueListenableBuilder<int>(
                  valueListenable: _overlayTick,
                  builder: (BuildContext context, int tick, Widget? _) {
                    final bool active = _editMode;
                    return Tooltip(
                      message: active
                          ? 'Exit Edit PDF mode'
                          : 'Edit existing PDF text',
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: active
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        icon: const Icon(Icons.edit_document),
                        label: Text(active ? 'Editing PDF' : 'Edit PDF'),
                        onPressed: () => unawaited(_toggleEditMode(editing)),
                      ),
                    );
                  },
                ),
                (
                  BuildContext context,
                  PdfEditingController editing,
                  PdfViewerController viewer,
                ) => ListenableBuilder(
                  listenable: editing,
                  builder: (BuildContext context, Widget? _) {
                    final bool active = editing.tool == PdfEditTool.freeText;
                    return Tooltip(
                      message: 'Add a new text box',
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: active
                              ? Theme.of(context).colorScheme.primaryContainer
                              : null,
                        ),
                        icon: const Icon(Icons.post_add),
                        label: const Text('Add Text'),
                        onPressed: () {
                          if (_activeBlock != null && !_committingBlock) {
                            unawaited(_commitActiveBlock());
                          }
                          editing.tool = PdfEditTool.freeText;
                        },
                      ),
                    );
                  },
                ),
                (
                  BuildContext context,
                  PdfEditingController editing,
                  PdfViewerController viewer,
                ) => IconButton(
                  icon: const Icon(Icons.save_outlined),
                  tooltip: 'Overwrite original PDF',
                  onPressed: () => _requestOverwrite(editing.bytes),
                ),
              ],
              features: const PdfEditorFeatures(
                // freeText -> add a new text box; stays separately editable.
                // ink      -> drawing. image -> insert images.
                // The content/contentDelete tools are intentionally NOT
                // enabled: existing-text editing is the Acrobat-style
                // paragraph flow above, not a per-run selection tool.
                tools: <PdfEditTool>{
                  PdfEditTool.select,
                  PdfEditTool.freeText,
                  PdfEditTool.image,
                  PdfEditTool.ink,
                },
                thumbnails: false,
                bookmarks: false,
                pageEditing: false,
                annotationSidebar: false,
                annotationLibrary: false,
                propertiesPanel: true,
                flatten: false,
                colorProcessing: false,
                reflowView: false,
              ),
            );

            return Column(
              children: <Widget>[
                ValueListenableBuilder<int>(
                  valueListenable: _overlayTick,
                  builder: (BuildContext context, int tick, Widget? _) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _EditModeBanner(
                          controller: editor,
                          editMode: _editMode,
                          blockOpen: _activeBlock != null,
                          onExit: () => unawaited(_toggleEditMode(editor)),
                          onCommit: () => unawaited(_commitActiveBlock()),
                          onDiscard: _discardActiveBlock,
                        ),
                        _ScannedPageNotice(
                          controller: editor,
                          viewer: _viewer,
                          editMode: _editMode,
                          textInfo: _pageTextCached,
                          onRunOcr: _ocrRunning ? null : _runOcr,
                        ),
                        _TextBoxActionBar(controller: editor),
                      ],
                    );
                  },
                ),
                Expanded(child: editorView),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Host page overlay for one page: while Edit PDF mode is on (and no
  /// package tool is armed) a transparent tap layer detects paragraphs; a
  /// block open on this page additionally shows the dashed outline and the
  /// transparent editor over the covered glyphs.
  List<Widget> _buildPageOverlay(
    BuildContext context,
    int pageIndex,
    PdfPageGeometry geometry,
  ) {
    return <Widget>[
      Positioned.fill(
        child: ValueListenableBuilder<int>(
          valueListenable: _overlayTick,
          builder: (BuildContext context, int tick, Widget? _) {
            final PdfEditingController? editing = _editingController;
            if (editing == null || !_editMode || editing.tool != null) {
              return const SizedBox.shrink();
            }
            final PdfTextBlock? block = _activeBlock;
            if (block != null && block.pageIndex == pageIndex) {
              return Stack(
                children: <Widget>[
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapUp: (TapUpDetails details) =>
                        unawaited(_handleEditTap(pageIndex, geometry, details)),
                  ),
                  ...buildBlockEditorOverlay(
                    block: block,
                    geometry: geometry,
                    textController: _blockController!,
                    focusNode: _blockFocusNode!,
                  ),
                ],
              );
            }
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: (TapUpDetails details) =>
                  unawaited(_handleEditTap(pageIndex, geometry, details)),
              child: const SizedBox.expand(),
            );
          },
        ),
      ),
    ];
  }
}

/// Blue "Edit PDF mode" / "Editing text" / "Add Text" banner.
class _EditModeBanner extends StatelessWidget {
  const _EditModeBanner({
    required this.controller,
    required this.editMode,
    required this.blockOpen,
    required this.onExit,
    required this.onCommit,
    required this.onDiscard,
  });

  final PdfEditingController controller;
  final bool editMode;
  final bool blockOpen;
  final VoidCallback onExit;
  final VoidCallback onCommit;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        if (controller.tool == PdfEditTool.freeText) {
          return Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  Icon(Icons.post_add, size: 16),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Add Text - tap the page to place a new text box. '
                      'Existing PDF text is not affected.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (!editMode || controller.tool != null) {
          return const SizedBox.shrink();
        }
        if (blockOpen) {
          return Material(
            color: const Color(0xFF1473E6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.edit_note, size: 16, color: Colors.white),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Editing text - type like a document.',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onCommit,
                    child: const Text('Done'),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onDiscard,
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          );
        }
        return Material(
          color: const Color(0xFF1473E6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: <Widget>[
                const Icon(Icons.edit_document, size: 16, color: Colors.white),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Edit PDF mode - tap any paragraph to edit its text.',
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onExit,
                  child: const Text('Exit'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Notice for pages without a text layer (scans / blank pages) while Edit
/// PDF mode is active. Never pretends scanned text is editable; offers the
/// project's existing OCR pipeline instead.
class _ScannedPageNotice extends StatelessWidget {
  const _ScannedPageNotice({
    required this.controller,
    required this.viewer,
    required this.editMode,
    required this.textInfo,
    required this.onRunOcr,
  });

  final PdfEditingController controller;
  final PdfViewerController viewer;
  final bool editMode;

  /// Memoized (hasText, hasImages) lookup supplied by the page.
  final ({bool hasText, bool hasImages}) Function(PdfEditingController, int)
  textInfo;

  final VoidCallback? onRunOcr;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, viewer]),
      builder: (BuildContext context, Widget? _) {
        if (!editMode || controller.tool != null) {
          return const SizedBox.shrink();
        }
        final int page = viewer.currentPage;
        if (page < 0) return const SizedBox.shrink();
        final ({bool hasText, bool hasImages}) info = textInfo(
          controller,
          page,
        );
        if (info.hasText) return const SizedBox.shrink();
        final ColorScheme scheme = Theme.of(context).colorScheme;
        return Material(
          color: scheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.document_scanner,
                  size: 16,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    info.hasImages
                        ? 'This page does not contain editable text. OCR is '
                              'required to edit scanned text.'
                        : 'This page does not contain editable text.',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
                if (info.hasImages)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onErrorContainer,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.auto_fix_high, size: 14),
                    label: const Text('Run OCR'),
                    onPressed: onRunOcr,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Acrobat-style contextual actions for a selected text box:
/// **Edit text** / **Delete** / **Done**.
///
/// Shown only while the Select tool has exactly one free-text box selected
/// and no text is being typed, so it never competes with the keyboard.
class _TextBoxActionBar extends StatelessWidget {
  const _TextBoxActionBar({required this.controller});

  final PdfEditingController controller;

  bool _visible() {
    if (controller.tool != PdfEditTool.select) return false;
    if (controller.isEditingText) return false;
    final selected = controller.selectedAnnotation;
    return selected != null && selected.subtype == 'FreeText';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        if (!_visible()) return const SizedBox.shrink();
        final ColorScheme scheme = Theme.of(context).colorScheme;
        return Material(
          color: scheme.surfaceContainerHigh,
          elevation: 1,
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit text'),
                  onPressed: controller.requestEditSelectedTextInline,
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: scheme.error,
                  ),
                  label: Text('Delete', style: TextStyle(color: scheme.error)),
                  onPressed: controller.deleteSelected,
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Done'),
                  onPressed: controller.clearAnnotationSelection,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
