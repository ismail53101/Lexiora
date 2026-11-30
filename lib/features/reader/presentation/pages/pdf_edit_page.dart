import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lexiora/features/reader/data/pdf_edit_service.dart';
import 'package:path/path.dart' as p;


/// Full-screen PDF Edit Mode.
///
/// This page is intentionally separate from [ReaderPage]: the established
/// pdfrx viewer remains the Reader Mode implementation, while this editor owns
/// its own revision history and emits complete PDF bytes on save.
class PdfEditPage extends StatefulWidget {
  const PdfEditPage({
    super.key,
    required this.filePath,
    required this.title,
  });

  final String filePath;
  final String title;

  @override
  State<PdfEditPage> createState() => _PdfEditPageState();
}

class _PdfEditPageState extends State<PdfEditPage> {
  final PdfEditService _saveService = const PdfEditService();
  late final Future<Uint8List> _bytes;
  PdfEditingController? _editingController;
  bool _saving = false;
  bool _didOverwrite = false;
  bool _pdfListenerAttached = false;
  bool _wasEditingText = false;
  PdfEditTool? _lastTool;
  bool _freeTextStyleReset = false;

  @override
  void initState() {
    super.initState();
    _bytes = File(widget.filePath).readAsBytes();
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

  /// Text-box lifecycle (Acrobat-style).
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
    _wasEditingText = editingText;
    _lastTool = tool;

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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Edited PDF saved to $outputUri')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save PDF: $error')),
      );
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

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (_saving) return false;
        Navigator.of(context).pop(_didOverwrite);
        return false;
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
          actions: [
            IconButton(
              icon: const Icon(Icons.text_fields),
              tooltip: 'Edit existing PDF text',
              onPressed: () {
                final PdfEditingController? controller = _editingController;
                if (controller != null) {
                  controller.tool = PdfEditTool.content;
                }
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
            if (bytes == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final PdfEditingController editing;
            if (_editingController == null) {
              editing = PdfEditingController(bytes);
              // Keep Draw usable for stylus drawing while allowing a finger to
              // pan/scroll the document. The toolbar can still toggle finger
              // drawing back on when finger-only drawing is needed.
              editing.preferences.fingerDrawsInk = false;
              _editingController = editing;
            } else {
              editing = _editingController!;
            }
            _attachPdfEditingListener(editing);

            final Widget editor = PdfEditorView(
              controller: editing,
              onSave: _saveAs,
              imagePicker: _pickPdfImage,
              saveButtonLabel: 'Save PDF',
              toolbarTrailing: <PdfEditingToolbarWidgetBuilder>[
                (
                  BuildContext context,
                  PdfEditingController editing,
                  PdfViewerController viewer,
                ) => Tooltip(
                  message: 'Edit existing PDF text',
                  child: FilledButton.icon(
                    icon: const Icon(Icons.edit_document),
                    label: const Text('Edit PDF'),
                    onPressed: () => editing.tool = PdfEditTool.content,
                  ),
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
                // The text-fields button in the AppBar activates this mode.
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
                _TextBoxActionBar(controller: editing),
                Expanded(child: editor),
              ],
            );
          },
        ),
      ),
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
                  icon: Icon(Icons.delete_outline, size: 18, color: scheme.error),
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
