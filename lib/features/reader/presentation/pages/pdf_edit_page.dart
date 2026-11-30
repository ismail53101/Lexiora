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
  /// When the user finishes typing into a text box we fit the font to the box
  /// and drop back to the Select tool with that box still selected. A
  /// selected box is then re-editable at any time through the "Edit text"
  /// button of [_TextBoxActionBar] (or by tapping the selected box again,
  /// which the editor handles natively). We deliberately do NOT auto-open the
  /// editor whenever a box becomes selected: that made boxes impossible to
  /// move/resize and fought with the editor's own tap-to-edit.
  void _handlePdfEditingChanged(PdfEditingController editing) {
    if (!mounted) return;

    final bool editingText = editing.isEditingText;
    final bool justFinishedTyping = _wasEditingText && !editingText;
    _wasEditingText = editingText;

    if (justFinishedTyping && editing.selectedFreeTextStyle != null) {
      editing.autosizeSelectedTextFont();
      if (editing.tool == PdfEditTool.freeText) {
        // Switching to Select keeps the just-committed box selected.
        editing.tool = PdfEditTool.select;
      }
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
                ) => IconButton(
                  icon: const Icon(Icons.save_outlined),
                  tooltip: 'Overwrite original PDF',
                  onPressed: () => _requestOverwrite(editing.bytes),
                ),
              ],
              features: const PdfEditorFeatures(
                // content      -> tap existing PDF text and rewrite it in place
                //                 (the Acrobat "Edit PDF" behaviour).
                // freeText     -> add a new text box; stays editable via the
                //                 action bar / tapping the selected box.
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
