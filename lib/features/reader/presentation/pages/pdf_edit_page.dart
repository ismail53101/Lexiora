import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lexiora/app/di/injector.dart';
import 'package:lexiora/core/services/pdf_ocr_service.dart';
import 'package:lexiora/features/reader/data/pdf_edit_service.dart';
import 'package:lexiora/features/reader/presentation/widgets/pdf_content_editing.dart';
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
/// * The **Edit PDF** button arms the package's content tool, which taps
///   into the page's actual content stream and draws the Acrobat-style blue
///   selection chrome around the run that was hit (no new text box, no
///   annotation - the real PDF text object).
/// * With a run selected, the contextual format bar offers **Edit text**,
///   which opens a single-line editor positioned exactly over the run's
///   bounding box (see [_inlineEditorRect] for the PDF -> screen transform).
/// * On Done / keyboard Done / tapping away, the typed text is written back
///   into the content stream through the engine's run rewriter - one real
///   revision, so undo/redo and Save PDF both operate on it, and the saved
///   bytes contain the modified text.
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

  /// The page supplies its own viewer controller so it can read the live
  /// viewport (zoom/scroll/page) needed to keep the inline editor glued to
  /// the selected text.
  final PdfViewerController _viewer = PdfViewerController();

  Future<Uint8List>? _bytes;
  PdfEditingController? _editingController;
  bool _saving = false;
  bool _didOverwrite = false;
  bool _pdfListenerAttached = false;
  bool _wasEditingText = false;
  PdfEditTool? _lastTool;
  bool _freeTextStyleReset = false;

  /// The live inline edit of an existing page-content text run, plus the
  /// Flutter-side controllers backing the on-page [TextField].
  ContentTextEditSession? _contentSession;
  TextEditingController? _inlineTextController;
  FocusNode? _inlineFocusNode;

  /// Bumped whenever the inline session changes (opened, reformatted,
  /// closed) so session-driven widgets rebuild without page-level setState.
  final ValueNotifier<int> _sessionRevision = ValueNotifier<int>(0);

  /// > 0 while a toolbar popup (font family / colour menu) is open; the
  /// inline editor's focus must be held (not treated as "tap away") across
  /// it, exactly like the package's own popup handling.
  int _inlineFocusHold = 0;

  /// Reentrancy guard: focus loss, Done and page-change commits can all
  /// race; only the first may run, and the package's own listener must not
  /// discard the session while our commit is applying its revision.
  bool _committingInline = false;

  /// Key of the Stack that hosts the viewer + inline editor, used to turn
  /// the viewer's global logical-pixel rect into Stack-local coordinates.
  final GlobalKey _editorStackKey = GlobalKey();

  /// Memoized per-revision page editability (text runs / images) so the
  /// scanned-page notice does not re-parse the content stream every frame.
  final Map<String, ({int textRuns, bool hasImages})> _pageEditabilityMemo =
      <String, ({int textRuns, bool hasImages})>{};

  bool _ocrRunning = false;

  @override
  void initState() {
    super.initState();
    _bytes = File(widget.filePath).readAsBytes();
    // Committing on page navigation keeps a mid-edit session consistent
    // when the user swipes/scrolls to another page (requirement: editing
    // must keep working correctly when changing pages).
    _viewer.addListener(_onViewerChanged);
  }

  @override
  void dispose() {
    _teardownInlineEditor();
    _editingController?.dispose();
    _viewer.dispose();
    _sessionRevision.dispose();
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

  /// Text-box lifecycle (Acrobat-style) + inline existing-text session
  /// lifecycle.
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
    final bool justLeftContentTool =
        tool != PdfEditTool.content &&
        _lastTool == PdfEditTool.content &&
        _contentSession != null;
    _wasEditingText = editingText;
    _lastTool = tool;

    // Leaving Edit PDF mode (or switching to another tool) clears the
    // element selection in the package; any open inline session must go
    // with it - without committing, so "Edit PDF -> Add Text" cannot leak a
    // text change the user never confirmed. Deferred like the free-text fix
    // below: the package can fire this notification during its own build,
    // and the session teardown notifies listeners of its own.
    if (justLeftContentTool && !_committingInline) {
      scheduleMicrotask(() {
        if (!mounted || _contentSession == null) return;
        _teardownInlineEditor();
        _sessionRevision.value++;
      });
    }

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
      // the PDF, so switching tools right now could race the commit.
      scheduleMicrotask(() {
        if (!mounted) return;
        if (editing.tool == PdfEditTool.freeText) {
          editing.tool = PdfEditTool.select;
        }
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Inline editing of existing page-content text (Acrobat "Edit PDF")
  // ---------------------------------------------------------------------------

  /// When the top page moves off the page being edited, commit the typed
  /// text (the commit's own guards drop it if the selection is gone) so the
  /// edit is never silently lost to navigation.
  void _onViewerChanged() {
    final ContentTextEditSession? session = _contentSession;
    if (session == null || _committingInline) return;
    if (_viewer.currentPage != session.pageIndex) {
      unawaited(_commitInlineEditor());
    }
  }

  /// Opens the on-page editor over the currently selected existing text run.
  void _openContentTextEditor() {
    final PdfEditingController? editing = _editingController;
    if (editing == null) return;
    final PdfContentElement? element = selectedEditableTextElement(editing);
    final int? page = editing.selectedElementPage;
    if (element == null || page == null) return;
    final String? text = element.text;
    final PdfRect? bounds = element.bounds;
    if (text == null || text.isEmpty || bounds == null) return;

    // Make sure the run is on screen before the keyboard slides over it.
    unawaited(_viewer.revealRect(page, bounds));

    _teardownInlineEditor();
    _contentSession = ContentTextEditSession(
      pageIndex: page,
      initialText: text,
      fontPointSize: element.textPlacement?.fontSize ?? 12,
      bounds: bounds,
    );
    _inlineTextController = TextEditingController(text: text);
    _inlineFocusNode = FocusNode(debugLabel: 'pdf-content-inline-edit')
      ..addListener(_onInlineFocusChanged);
    _sessionRevision.value++;

    // Focus after the field is on screen so the keyboard opens (Acrobat:
    // tap Edit text -> cursor in the existing text -> keyboard opens).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _inlineFocusNode?.requestFocus();
    });
  }

  /// Disposes the session's Flutter controllers. Never writes to the PDF.
  void _teardownInlineEditor() {
    final FocusNode? node = _inlineFocusNode;
    if (node != null) {
      node.removeListener(_onInlineFocusChanged);
      // Quietly drop focus without committing (the listener is already
      // gone) so the keyboard closes cleanly instead of the node dying
      // while focused.
      if (node.hasFocus) {
        node.unfocus();
      }
      node.dispose();
    }
    _inlineFocusNode = null;
    _inlineTextController?.dispose();
    _inlineTextController = null;
    _contentSession = null;
  }

  void _discardInlineEditor() {
    if (_contentSession == null) return;
    _teardownInlineEditor();
    _sessionRevision.value++;
  }

  /// "Tap away" behaviour: losing keyboard focus commits the typed text
  /// into the content stream (like clicking away in Acrobat), unless a
  /// toolbar popup is holding the focus.
  void _onInlineFocusChanged() {
    final FocusNode? node = _inlineFocusNode;
    if (node == null || node.hasFocus) return;
    if (_inlineFocusHold > 0 || _committingInline) return;
    unawaited(_commitInlineEditor());
  }

  /// Popup focus-hold, mirroring the package's own pattern: while a font or
  /// colour menu is open the inline field must not treat focus loss as a
  /// tap-away commit.
  void _holdInlineFocus() {
    _inlineFocusHold++;
  }

  void _releaseInlineFocus() {
    if (_inlineFocusHold > 0) _inlineFocusHold--;
    if (_inlineFocusHold == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _inlineFocusNode == null) return;
        _inlineFocusNode!.requestFocus();
      });
    }
  }

  /// Writes the typed text (and pending formatting) into the PDF's content
  /// stream, then closes the session.
  Future<void> _commitInlineEditor() async {
    if (_committingInline) return;
    final ContentTextEditSession? session = _contentSession;
    final TextEditingController? textController = _inlineTextController;
    final PdfEditingController? editing = _editingController;
    if (session == null || textController == null || editing == null) {
      return;
    }
    _committingInline = true;
    try {
      final List<PdfEmbeddedFont> fallbackFonts = await loadFallbackFonts();
      if (!mounted ||
          _editingController != editing ||
          _contentSession != session) {
        return; // Page/document changed mid-commit; nothing to write.
      }
      final ContentEditCommitResult result = commitContentTextEditSync(
        controller: editing,
        session: session,
        newText: textController.text,
        fallbackFonts: fallbackFonts,
      );
      if (!mounted) return;
      if (result == ContentEditCommitResult.failed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'This text could not be rewritten with its font; the PDF was '
              'not changed.',
            ),
          ),
        );
      } else if (result == ContentEditCommitResult.lostSelection &&
          textController.text != session.initialText) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The selected text changed while editing; your edit was not '
              'applied.',
            ),
          ),
        );
      }
    } finally {
      _committingInline = false;
      if (mounted && _contentSession == session) {
        _teardownInlineEditor();
        _sessionRevision.value++;
      }
    }
  }

  /// Screen rect for the inline editor, derived from the run's PDF-space
  /// bounds through the viewer's live transformation:
  ///
  /// PDF points -> page layout -> viewer global logical pixels
  /// ([PdfViewerController.globalRectOf]) -> this Stack's local pixels.
  ///
  /// Because every step reads the viewer's current zoom/scroll/page state,
  /// the editor stays glued to the run while zooming, scrolling and (through
  /// [ContentTextEditSession.pageIndex] checks) paging. No hard-coded
  /// coordinates anywhere.
  Rect? _inlineEditorRect() {
    final ContentTextEditSession? session = _contentSession;
    if (session == null) return null;
    final Rect? global = _viewer.globalRectOf(
      session.pageIndex,
      session.bounds,
    );
    if (global == null) return null; // Page not visible (scrolled away).
    final RenderBox? stack =
        _editorStackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stack == null || !stack.attached) return null;
    return Rect.fromPoints(
      stack.globalToLocal(global.topLeft),
      stack.globalToLocal(global.bottomRight),
    );
  }

  /// Applies formatting immediately to the selected run while no inline
  /// editor is open (tap Bold with a blue-selected run, Acrobat-style).
  void _applyFormatToSelectedRun(ContentTextFormat format) {
    final PdfEditingController? editing = _editingController;
    final int? page = editing?.selectedElementPage;
    if (editing == null || page == null || format.isEmpty) return;
    final ContentEditCommitResult result = applyContentTextFormatSync(
      controller: editing,
      pageIndex: page,
      style: format.toTextStyle(),
    );
    if (!mounted) return;
    if (result == ContentEditCommitResult.failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This font cannot be restyled; the text was not '
            'changed.',
          ),
        ),
      );
    }
  }

  void _deleteSelectedRun() {
    final PdfEditingController? editing = _editingController;
    if (editing == null) return;
    if (_contentSession != null) _discardInlineEditor();
    editing.deleteSelectedElement();
  }

  /// Toggles Edit PDF (existing-text) mode on/off.
  ///
  /// Exiting while an inline editor is open commits the typed text first
  /// (like tapping away in Acrobat) - the commit must land BEFORE the tool
  /// change, because dropping the content tool clears the element selection
  /// the commit needs.
  Future<void> _toggleEditMode(PdfEditingController editing) async {
    if (editing.tool == PdfEditTool.content) {
      if (_contentSession != null && !_committingInline) {
        await _commitInlineEditor();
      }
      if (!mounted) return;
      // Exit: dropping the content tool clears the element selection (the
      // package does this); any session still open (e.g. a failed commit)
      // goes away uncommitted, like Acrobat's Cancel.
      _discardInlineEditor();
      editing.tool = PdfEditTool.select;
    } else {
      editing.tool = PdfEditTool.content;
    }
  }

  // ---------------------------------------------------------------------------
  // Scanned-page detection + OCR
  // ---------------------------------------------------------------------------

  ({int textRuns, bool hasImages}) _pageEditabilityCached(
    PdfEditingController editing,
    int pageIndex,
  ) {
    final String key = '${editing.revisionId}:$pageIndex';
    if (_pageEditabilityMemo.length > 400) {
      _pageEditabilityMemo.clear();
    }
    return _pageEditabilityMemo.putIfAbsent(
      key,
      () => pageEditability(editing, pageIndex),
    );
  }

  String _ocrDocumentId() {
    final String base = p.basenameWithoutExtension(widget.filePath);
    return base.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  }

  /// Runs the project's existing OCR pipeline over pages that lack a text
  /// layer, then reloads the editor from the OCR'd copy so the recognized
  /// text becomes genuinely selectable and editable.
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
            'OCR complete. Recognized text is now selectable and editable '
            'in Edit PDF mode.',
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
    _teardownInlineEditor();
    _sessionRevision.value++;
    _pageEditabilityMemo.clear();
    _pdfListenerAttached = false;
    _wasEditingText = false;
    _lastTool = null;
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
        // with how this page always worked; a pending inline edit goes with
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
              ListenableBuilder(
                listenable: editing,
                builder: (BuildContext context, Widget? _) {
                  final bool active = editing.tool == PdfEditTool.content;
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
              // Acrobat-style blue chrome for the element selection box
              // (default element chrome is orange).
              viewerTheme: const PdfViewerThemeData(
                elementChromeColor: Color(0xFF1E88E5),
              ),
              onSave: _saveAs,
              imagePicker: _pickPdfImage,
              saveButtonLabel: 'Save PDF',
              toolbarTrailing: <PdfEditingToolbarWidgetBuilder>[
                (
                  BuildContext context,
                  PdfEditingController editing,
                  PdfViewerController viewer,
                ) => ListenableBuilder(
                  listenable: editing,
                  builder: (BuildContext context, Widget? _) {
                    final bool active = editing.tool == PdfEditTool.content;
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
                          _discardInlineEditor();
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
                // Existing PDF text editing is enabled, Acrobat-style.
                // "Edit PDF" arms the content tool: tapping selects the real
                // page-content text run (blue box), not a new annotation.
                // freeText     -> add a new text box; stays separately editable.
                tools: <PdfEditTool>{
                  PdfEditTool.select,
                  PdfEditTool.content,
                  PdfEditTool.contentDelete,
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
                _EditModeBanner(
                  controller: editor,
                  viewer: _viewer,
                  onExit: () => unawaited(_toggleEditMode(editor)),
                ),
                _ScannedPageNotice(
                  controller: editor,
                  viewer: _viewer,
                  editability: (PdfEditingController c, int page) =>
                      _pageEditabilityCached(c, page),
                  onRunOcr: _ocrRunning ? null : _runOcr,
                ),
                _ContentFormatBarHost(
                  controller: editor,
                  sessionRevision: _sessionRevision,
                  sessionOf: () => _contentSession,
                  onStartEditing: _openContentTextEditor,
                  onCommit: () => unawaited(_commitInlineEditor()),
                  onDiscard: _discardInlineEditor,
                  onFormatChanged: (ContentTextFormat format) {
                    _contentSession?.updateFormat(format);
                    _sessionRevision.value++;
                  },
                  onFormatApplyRequested: _applyFormatToSelectedRun,
                  onDelete: _deleteSelectedRun,
                  onDeselect: () => editor.clearElementSelection(),
                  holdKeyboardFocus: _holdInlineFocus,
                  releaseKeyboardFocus: _releaseInlineFocus,
                ),
                _TextBoxActionBar(controller: editor),
                Expanded(
                  child: Stack(
                    key: _editorStackKey,
                    children: <Widget>[
                      editorView,
                      // Screen-space inline editor for the selected
                      // existing text run. It must live here, above the
                      // package's editing layer (which is opaque to pointer
                      // events while a tool is armed), positioned from the
                      // viewer's live PDF->screen transform each frame.
                      ListenableBuilder(
                        listenable: Listenable.merge(<Listenable>[
                          _viewer,
                          _viewer.viewportChanges,
                          _sessionRevision,
                        ]),
                        builder: (BuildContext context, Widget? _) {
                          final ContentTextEditSession? session =
                              _contentSession;
                          if (session == null) {
                            return const SizedBox.shrink();
                          }
                          final Rect? rect = _inlineEditorRect();
                          if (rect == null) return const SizedBox.shrink();
                          // The field is sized at the run's own font size in
                          // PDF points, scaled by the viewer's current
                          // logical-pixels-per-point zoom, so it visually
                          // matches the original glyphs at any zoom level.
                          final double fontSizePx =
                              (session.fontPointSize * _viewer.zoom).clamp(
                                8.0,
                                96.0,
                              );
                          return Positioned.fromRect(
                            rect: rect,
                            child: PdfContentInlineTextField(
                              textController: _inlineTextController!,
                              focusNode: _inlineFocusNode!,
                              fontSizePx: fontSizePx,
                              onSubmitted: () =>
                                  unawaited(_commitInlineEditor()),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Blue "Edit PDF mode" / "Add Text" banner showing which mode is active.
class _EditModeBanner extends StatelessWidget {
  const _EditModeBanner({
    required this.controller,
    required this.viewer,
    required this.onExit,
  });

  final PdfEditingController controller;
  final PdfViewerController viewer;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, viewer]),
      builder: (BuildContext context, Widget? _) {
        final PdfEditTool? tool = controller.tool;
        if (tool == PdfEditTool.content) {
          return Material(
            color: const Color(0xFF1473E6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.edit_document,
                    size: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Edit PDF mode - tap existing text to select it, then '
                      '"Edit text" to type.',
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
        }
        if (tool == PdfEditTool.freeText) {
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
        return const SizedBox.shrink();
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
    required this.editability,
    required this.onRunOcr,
  });

  final PdfEditingController controller;
  final PdfViewerController viewer;

  /// Memoized (textRuns, hasImages) lookup supplied by the page.
  final ({int textRuns, bool hasImages}) Function(PdfEditingController, int)
  editability;

  final VoidCallback? onRunOcr;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, viewer]),
      builder: (BuildContext context, Widget? _) {
        if (controller.tool != PdfEditTool.content) {
          return const SizedBox.shrink();
        }
        final int page = viewer.currentPage;
        if (page < 0) return const SizedBox.shrink();
        final ({int textRuns, bool hasImages}) info = editability(
          controller,
          page,
        );
        if (info.textRuns > 0) return const SizedBox.shrink();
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

/// Contextual Acrobat-style format bar: visible only in Edit PDF mode while
/// an existing text run is selected (or an inline session is open).
class _ContentFormatBarHost extends StatelessWidget {
  const _ContentFormatBarHost({
    required this.controller,
    required this.sessionRevision,
    required this.sessionOf,
    required this.onStartEditing,
    required this.onCommit,
    required this.onDiscard,
    required this.onFormatChanged,
    required this.onFormatApplyRequested,
    required this.onDelete,
    required this.onDeselect,
    required this.holdKeyboardFocus,
    required this.releaseKeyboardFocus,
  });

  final PdfEditingController controller;
  final ValueNotifier<int> sessionRevision;
  final ContentTextEditSession? Function() sessionOf;
  final VoidCallback onStartEditing;
  final VoidCallback onCommit;
  final VoidCallback onDiscard;
  final ValueChanged<ContentTextFormat> onFormatChanged;
  final ValueChanged<ContentTextFormat> onFormatApplyRequested;
  final VoidCallback onDelete;
  final VoidCallback onDeselect;
  final VoidCallback holdKeyboardFocus;
  final VoidCallback releaseKeyboardFocus;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, sessionRevision]),
      builder: (BuildContext context, Widget? _) {
        if (controller.tool != PdfEditTool.content) {
          return const SizedBox.shrink();
        }
        final ContentTextEditSession? session = sessionOf();
        final PdfContentElement? element = selectedEditableTextElement(
          controller,
        );
        final bool editing = session != null;
        if (!editing && element == null) return const SizedBox.shrink();
        final int? page = controller.selectedElementPage;
        final bool styleable =
            element != null &&
            page != null &&
            controller.canStyleContentText(page, element);
        return PdfContentFormatBar(
          session: session,
          element: element,
          styleable: styleable,
          onStartEditing: onStartEditing,
          onDone: onCommit,
          onCancel: onDiscard,
          onFormatChanged: onFormatChanged,
          onFormatApplyRequested: onFormatApplyRequested,
          onDelete: onDelete,
          onDeselect: onDeselect,
          holdKeyboardFocus: holdKeyboardFocus,
          releaseKeyboardFocus: releaseKeyboardFocus,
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
    // (PdfAnnotation is not exported by dart_pdf_editor, so rely on inference.)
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
