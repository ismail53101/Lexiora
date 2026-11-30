import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/material.dart';
import 'package:pdf_document/pdf_document.dart';

/// Acrobat-style "Edit PDF" support built on dart_pdf_editor's real
/// page-content editing engine.
///
/// The package's content tool ([PdfEditTool.content]) already selects actual
/// page-content elements (a text run in the page's content stream, not an
/// annotation) and its editor rewrites those runs through
/// [PdfEditingController.replaceSelectedElementText] /
/// [PdfEditingController.replaceStyledSelectedElementText]. This file adds
/// the DarsNexa interaction layer on top of that engine:
///
/// * [ContentTextEditSession] - one live inline edit of an existing run;
/// * [commitContentTextEdit] - writes the edit back into the PDF content
///   stream (a real revision, so undo/redo and Save work);
/// * [pageHasEditableText] - distinguishes a text page from a scanned one;
/// * [PdfContentFormatBar] - the contextual Acrobat-style formatting toolbar;
/// * [PdfContentInlineTextField] - the in-place editor the user types into.
///
/// Nothing here fakes an edit with an overlay: the commit path goes through
/// the package's content-stream run rewriter, so the saved PDF bytes really
/// contain the modified text.

/// Formatting overrides chosen in the contextual toolbar for an existing
/// text run, mapped onto [PdfTextStyle] at commit time.
///
/// Every field left null keeps the original run's value for that attribute
/// ("Keep original" in the UI). What the underlying PDF/font does not
/// support (composite /Type0 runs cannot be restyled; underline,
/// strikethrough, alignment and super/subscript are not expressible in a
/// content-stream run rewrite) is surfaced as disabled controls instead of
/// silently pretending to apply.
class ContentTextFormat {
  const ContentTextFormat({
    this.family,
    this.fontSize,
    this.bold,
    this.italic,
    this.color,
  });

  /// Substitute a base-14 family (Helvetica/Times/Courier), or null to keep
  /// the run's own face.
  final PdfStandardFontFamily? family;

  /// Absolute font size in points, or null to keep the run's size.
  final double? fontSize;

  final bool? bold;
  final bool? italic;

  /// Fill colour as 0xRRGGBB, or null to keep the run's colour.
  final int? color;

  bool get isEmpty =>
      family == null &&
      fontSize == null &&
      bold == null &&
      italic == null &&
      color == null;

  PdfTextStyle toTextStyle() => PdfTextStyle(
    color: color,
    fontSize: fontSize,
    family: family,
    bold: bold,
    italic: italic,
  );

  ContentTextFormat copyWith({
    PdfStandardFontFamily? family,
    double? fontSize,
    bool? bold,
    bool? italic,
    int? color,
  }) {
    return ContentTextFormat(
      family: family ?? this.family,
      fontSize: fontSize ?? this.fontSize,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      color: color ?? this.color,
    );
  }

  /// Like [copyWith] but able to clear a field back to "keep original".
  ContentTextFormat withCleared({
    bool clearFamily = false,
    bool clearFontSize = false,
    bool clearBold = false,
    bool clearItalic = false,
    bool clearColor = false,
  }) {
    return ContentTextFormat(
      family: clearFamily ? null : family,
      fontSize: clearFontSize ? null : fontSize,
      bold: clearBold ? null : bold,
      italic: clearItalic ? null : italic,
      color: clearColor ? null : color,
    );
  }
}

/// One live inline editing session over an existing page-content text run.
///
/// [pageIndex]/[initialText]/[bounds] snapshot the element at the moment
/// editing started; the commit verifies the selection still points at that
/// exact run before touching the document, so a page change, an undo or a
/// tool switch in between can never rewrite the wrong text.
class ContentTextEditSession {
  ContentTextEditSession({
    required this.pageIndex,
    required this.initialText,
    required this.fontPointSize,
    required this.bounds,
    this.format = const ContentTextFormat(),
  });

  /// Zero-based page index the edited run lives on.
  final int pageIndex;

  /// The run's decoded text when editing started.
  final String initialText;

  /// The run's font size in PDF points (from [PdfTextPlacement.fontSize]),
  /// used to size the inline editor and the size stepper's baseline.
  final double fontPointSize;

  /// The run's approximate user-space bounding box, used to position the
  /// inline editor over the page through
  /// [PdfViewerController.globalRectOf] so it tracks scroll and zoom.
  final PdfRect bounds;

  /// The pending formatting overrides; applied together with the new text
  /// when the session commits.
  ContentTextFormat format;

  /// Bumped whenever [format] changes so dependents rebuild.
  int formatRevision = 0;

  void updateFormat(ContentTextFormat next) {
    format = next;
    formatRevision++;
  }
}

/// Why a [commitContentTextEdit] call ended the way it did.
enum ContentEditCommitResult {
  /// A new revision landed; the content stream now holds the edited text.
  committed,

  /// Nothing to do (same text, no formatting changes).
  unchanged,

  /// The selection no longer points at the session's run (page changed,
  /// undone, tool switched). Nothing was written.
  lostSelection,

  /// The engine could not rewrite the run (for example a font that cannot
  /// restyle or re-type this text).
  failed,
}

/// Writes the session's edit into the PDF's actual content stream.
///
/// This is the opposite of faking an edit: the text the user typed replaces
/// the selected run in the page content itself through the package's run
/// rewriter, which re-measures the line so whatever follows keeps its
/// position. The rewrite is one undoable revision, so the editor's existing
/// undo/redo works on it, and [PdfEditingController.bytes] (what Save PDF
/// writes) contains the modified text.
Future<ContentEditCommitResult> commitContentTextEdit({
  required PdfEditingController controller,
  required ContentTextEditSession session,
  required String newText,
  List<PdfEmbeddedFont> fallbackFonts = const <PdfEmbeddedFont>[],
}) async {
  return commitContentTextEditSync(
    controller: controller,
    session: session,
    newText: newText,
    fallbackFonts: fallbackFonts,
  );
}

/// Synchronous core of [commitContentTextEdit].
///
/// The run rewriter itself is synchronous; the async wrapper exists so hosts
/// can pre-load fallback fonts. Splitting the core out lets a host commit a
/// pending edit synchronously (for example while tearing the page down).
ContentEditCommitResult commitContentTextEditSync({
  required PdfEditingController controller,
  required ContentTextEditSession session,
  required String newText,
  List<PdfEmbeddedFont> fallbackFonts = const <PdfEmbeddedFont>[],
}) {
  // The commit must land on exactly the run the session started from. Any
  // intervening change (page navigation, undo/redo, a different selection)
  // invalidates the snapshot, so bail out instead of rewriting the wrong
  // occurrence of the same text.
  final PdfContentElement? element = controller.selectedElement;
  final int? page = controller.selectedElementPage;
  if (element == null ||
      page != session.pageIndex ||
      element.text != session.initialText) {
    return ContentEditCommitResult.lostSelection;
  }

  // A content-stream text run is one line of text (a single Tj/TJ show-text
  // operation); a line break cannot be encoded inside it, so inline edits
  // stay single-line.
  final String single = newText.replaceAll('\n', ' ');
  final bool textChanged = single != session.initialText;
  final ContentTextFormat format = session.format;

  if (!textChanged && format.isEmpty) {
    return ContentEditCommitResult.unchanged;
  }

  final int revisionBefore = controller.revisionId;
  int runs;
  if (format.isEmpty) {
    // Plain retype: rewrites the run in place with the document's own font
    // (fallback fonts cover characters that font cannot draw).
    runs = controller.replaceSelectedElementText(
      single,
      fallbackFonts: fallbackFonts,
    );
  } else {
    // Styled retype: base-14 substitution for family/bold/italic plus fill
    // colour and size overrides. A composite (/Type0) run is still re-typed
    // but keeps its original appearance - "where the underlying PDF/font
    // permits".
    runs = controller.replaceStyledSelectedElementText(
      single,
      format.toTextStyle(),
      fallbackFonts: fallbackFonts,
    );
  }

  if (runs == 0 || controller.revisionId == revisionBefore) {
    return ContentEditCommitResult.failed;
  }
  return ContentEditCommitResult.committed;
}

/// Applies [style] to the currently selected text run without changing its
/// characters - the "format the selection in place" path used when the
/// toolbar is visible but no inline editor is open.
///
/// Returns [ContentEditCommitResult.failed] when the run's font cannot be
/// restyled; [ContentEditCommitResult.lostSelection] when the selection
/// already moved on.
ContentEditCommitResult applyContentTextFormatSync({
  required PdfEditingController controller,
  required int pageIndex,
  required PdfTextStyle style,
  List<PdfEmbeddedFont> fallbackFonts = const <PdfEmbeddedFont>[],
}) {
  final PdfContentElement? element = selectedEditableTextElement(controller);
  final int? page = controller.selectedElementPage;
  if (element == null || page != pageIndex) {
    return ContentEditCommitResult.lostSelection;
  }
  final int revisionBefore = controller.revisionId;
  final int runs = controller.replaceStyledSelectedElementText(
    element.text!,
    style,
    fallbackFonts: fallbackFonts,
  );
  if (runs == 0 || controller.revisionId == revisionBefore) {
    return ContentEditCommitResult.failed;
  }
  return ContentEditCommitResult.committed;
}

/// The selected page-content element when it is a text run the editor can
/// re-type, else null. This is what the contextual toolbar binds to.
PdfContentElement? selectedEditableTextElement(
  PdfEditingController controller,
) {
  final PdfContentElement? element = controller.selectedElement;
  if (element == null || element.kind != PdfElementKind.text) {
    return null;
  }
  if ((element.text ?? '').isEmpty) {
    return null;
  }
  return element;
}

/// Whether [pageIndex] carries any tappable, editable text run.
///
/// A page without text elements is either a scan (an image drawing without
/// a text layer) or an empty page; the Edit PDF UI must not pretend either
/// one supports normal existing-text editing (requirement: show the
/// OCR-required message instead).
bool pageHasEditableText(PdfEditingController controller, int pageIndex) {
  return selectedTextElementCount(controller, pageIndex) > 0;
}

/// Number of editable text runs on the page, and whether the page also
/// draws images - together these distinguish a scanned page (images, no
/// text) from a blank one (neither).
({int textRuns, bool hasImages}) pageEditability(
  PdfEditingController controller,
  int pageIndex,
) {
  int text = 0;
  bool images = false;
  for (final PdfContentElement element
      in controller.elementsOn(pageIndex).elements) {
    switch (element.kind) {
      case PdfElementKind.text:
        if ((element.text ?? '').trim().isNotEmpty) text++;
      case PdfElementKind.image:
      case PdfElementKind.inlineImage:
        images = true;
      case PdfElementKind.path:
      case PdfElementKind.form:
      case PdfElementKind.shading:
        break;
    }
  }
  return (textRuns: text, hasImages: images);
}

int selectedTextElementCount(PdfEditingController controller, int pageIndex) {
  int count = 0;
  for (final PdfContentElement element
      in controller.elementsOn(pageIndex).elements) {
    if (element.kind == PdfElementKind.text &&
        (element.text ?? '').trim().isNotEmpty) {
      count++;
    }
  }
  return count;
}

/// The swatch palette offered for existing-text fill colour.
const List<({String label, int value})> kContentTextColorSwatches =
    <({String label, int value})>[
      (label: 'Black', value: 0x000000),
      (label: 'White', value: 0xFFFFFF),
      (label: 'Red', value: 0xD32F2F),
      (label: 'Orange', value: 0xF57C00),
      (label: 'Yellow', value: 0xF9A825),
      (label: 'Green', value: 0x2E7D32),
      (label: 'Blue', value: 0x1565C0),
      (label: 'Purple', value: 0x6A1B9A),
    ];

/// Acrobat-blue used for the inline editing box and toolbar accents.
const Color kContentEditBlue = Color(0xFF1473E6);

/// The contextual, Acrobat-style toolbar shown while an existing text run
/// is selected or being edited in Edit PDF mode.
///
/// Appears only while relevant (contextual, not permanent) and offers:
/// font family, font size, bold, italic, and text colour where the
/// underlying font permits; underline, strikethrough and alignment are
/// shown disabled because a content-stream run rewrite cannot express them.
///
/// The whole bar is wrapped in a [Focus] with `descendantsAreFocusable:
/// false` so tapping its buttons does not steal keyboard focus from the
/// inline editor (a lost focus would commit/close the session before the
/// button's action runs).
class PdfContentFormatBar extends StatelessWidget {
  const PdfContentFormatBar({
    super.key,
    required this.session,
    required this.element,
    required this.styleable,
    required this.onStartEditing,
    required this.onDone,
    required this.onCancel,
    required this.onFormatChanged,
    required this.onFormatApplyRequested,
    required this.onDelete,
    required this.onDeselect,
    required this.holdKeyboardFocus,
    required this.releaseKeyboardFocus,
  });

  /// The open inline editing session, or null while the run is only
  /// selected (formatting then applies immediately on tap).
  final ContentTextEditSession? session;

  /// The currently selected editable text element, or null.
  final PdfContentElement? element;

  /// Whether the run's font accepts style overrides
  /// ([PdfEditingController.canStyleContentText]); false for composite
  /// /Type0 runs, which can be re-typed but not restyled.
  final bool styleable;

  /// Opens the inline editor for the selected run.
  final VoidCallback onStartEditing;

  /// Commits the open inline editor ("Done").
  final VoidCallback onDone;

  /// Discards the open inline editor.
  final VoidCallback onCancel;

  /// A pending format changed while the inline editor is open (applied at
  /// commit) - or, with no session open, [onFormatApplyRequested] fires
  /// instead and this is not used.
  final ValueChanged<ContentTextFormat> onFormatChanged;

  /// Applies [ContentTextFormat] immediately to the selected run (no
  /// inline editor open).
  final ValueChanged<ContentTextFormat> onFormatApplyRequested;

  final VoidCallback onDelete;
  final VoidCallback onDeselect;

  /// Called while a popup (font family, colour) is open so the host can
  /// hold the inline editor's keyboard focus across the menu.
  final VoidCallback holdKeyboardFocus;
  final VoidCallback releaseKeyboardFocus;

  ContentTextFormat get _format => session?.format ?? const ContentTextFormat();

  double get _baseSize => element?.textPlacement?.fontSize ?? 12;

  double get _displayedSize =>
      _format.fontSize ?? session?.fontPointSize ?? _baseSize;

  void _updateFormat(ContentTextFormat Function(ContentTextFormat) f) {
    final next = f(_format);
    if (session != null) {
      onFormatChanged(next);
    } else {
      // No inline editor open: apply immediately so the change is visible
      // on the page (and undoable) right away.
      if (next.isEmpty) return;
      onFormatApplyRequested(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool editing = session != null;
    final bool hasElement = element != null || editing;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      descendantsAreFocusable: false,
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 1,
        child: SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: <Widget>[
              if (editing)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Done'),
                    onPressed: onDone,
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit text'),
                    onPressed: hasElement ? onStartEditing : null,
                  ),
                ),
              _FamilyMenu(
                enabled: styleable && hasElement,
                value: _format.family,
                holdKeyboardFocus: holdKeyboardFocus,
                releaseKeyboardFocus: releaseKeyboardFocus,
                onSelected: (family) => _updateFormat(
                  (f) => f
                      .withCleared(clearFamily: family == null)
                      .copyWith(family: family),
                ),
              ),
              _SizeStepper(
                enabled: styleable && hasElement,
                size: _displayedSize,
                onChanged: (size) =>
                    _updateFormat((f) => f.copyWith(fontSize: size)),
              ),
              _ToggleIconButton(
                tooltip: 'Bold',
                icon: Icons.format_bold,
                selected: _format.bold == true,
                enabled: styleable && hasElement,
                onPressed: () => _updateFormat(
                  (f) => f
                      .withCleared(clearBold: _format.bold == true)
                      .copyWith(bold: _format.bold == true ? null : true),
                ),
              ),
              _ToggleIconButton(
                tooltip: 'Italic',
                icon: Icons.format_italic,
                selected: _format.italic == true,
                enabled: styleable && hasElement,
                onPressed: () => _updateFormat(
                  (f) => f
                      .withCleared(clearItalic: _format.italic == true)
                      .copyWith(italic: _format.italic == true ? null : true),
                ),
              ),
              _ColorMenu(
                enabled: styleable && hasElement,
                value: _format.color,
                holdKeyboardFocus: holdKeyboardFocus,
                releaseKeyboardFocus: releaseKeyboardFocus,
                onSelected: (color) => _updateFormat(
                  (f) => f
                      .withCleared(clearColor: color == null)
                      .copyWith(color: color),
                ),
              ),
              _UnsupportedButton(
                tooltip:
                    'Underline is not supported for existing PDF text runs',
                icon: Icons.format_underline,
              ),
              _UnsupportedButton(
                tooltip:
                    'Strikethrough is not supported for existing PDF text '
                    'runs',
                icon: Icons.format_strikethrough,
              ),
              _UnsupportedButton(
                tooltip:
                    'Alignment is not supported for existing PDF text runs',
                icon: Icons.format_align_left,
              ),
              if (!editing) ...<Widget>[
                IconButton(
                  icon: Icon(Icons.delete_outline, color: scheme.error),
                  tooltip: 'Delete this text',
                  onPressed: hasElement ? onDelete : null,
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4),
                  child: TextButton.icon(
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text('Done'),
                    onPressed: onDeselect,
                  ),
                ),
              ] else
                TextButton.icon(
                  icon: const Icon(Icons.close, size: 18),
                  label: const Text('Cancel'),
                  onPressed: onCancel,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToggleIconButton extends StatelessWidget {
  const _ToggleIconButton({
    required this.tooltip,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: enabled ? tooltip : '$tooltip (not available for this font)',
      icon: Icon(icon, color: selected ? kContentEditBlue : null),
      isSelected: selected,
      onPressed: enabled ? onPressed : null,
    );
  }
}

/// A disabled control for formatting the content-stream engine cannot
/// express. Shown (rather than hidden) so the toolbar's limits are clear.
class _UnsupportedButton extends StatelessWidget {
  const _UnsupportedButton({required this.tooltip, required this.icon});

  final String tooltip;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, color: Theme.of(context).disabledColor),
      onPressed: null,
    );
  }
}

class _FamilyMenu extends StatelessWidget {
  const _FamilyMenu({
    required this.enabled,
    required this.value,
    required this.onSelected,
    required this.holdKeyboardFocus,
    required this.releaseKeyboardFocus,
  });

  final bool enabled;
  final PdfStandardFontFamily? value;
  final ValueChanged<PdfStandardFontFamily?> onSelected;
  final VoidCallback holdKeyboardFocus;
  final VoidCallback releaseKeyboardFocus;

  static const List<({String label, PdfStandardFontFamily? family})> _entries =
      <({String label, PdfStandardFontFamily? family})>[
        (label: 'Keep font', family: null),
        (label: 'Sans (Helvetica)', family: PdfStandardFontFamily.sans),
        (label: 'Serif (Times)', family: PdfStandardFontFamily.serif),
        (label: 'Mono (Courier)', family: PdfStandardFontFamily.mono),
      ];

  @override
  Widget build(BuildContext context) {
    final String current = _entries
        .firstWhere(
          (entry) => entry.family == value,
          orElse: () => _entries.first,
        )
        .label;
    return PopupMenuButton<String>(
      tooltip: 'Font family',
      enabled: enabled,
      onOpened: enabled ? holdKeyboardFocus : null,
      onCanceled: enabled ? releaseKeyboardFocus : null,
      onSelected: (String label) {
        releaseKeyboardFocus();
        onSelected(_entries.firstWhere((e) => e.label == label).family);
      },
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        for (final entry in _entries)
          PopupMenuItem<String>(
            value: entry.label,
            child: Text(entry.label, style: const TextStyle(fontSize: 14)),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              current,
              style: TextStyle(
                fontSize: 13,
                color: enabled
                    ? Theme.of(context).colorScheme.onSurface
                    : Theme.of(context).disabledColor,
              ),
            ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}

class _SizeStepper extends StatelessWidget {
  const _SizeStepper({
    required this.enabled,
    required this.size,
    required this.onChanged,
  });

  final bool enabled;
  final double size;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final String label = size == size.roundToDouble()
        ? '${size.round()}'
        : size.toStringAsFixed(1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          tooltip: 'Smaller text',
          icon: const Icon(Icons.text_decrease),
          iconSize: 20,
          onPressed: enabled
              ? () => onChanged((size - 1).clamp(4.0, 144.0))
              : null,
        ),
        SizedBox(
          width: 34,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: enabled
                  ? Theme.of(context).colorScheme.onSurface
                  : Theme.of(context).disabledColor,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Larger text',
          icon: const Icon(Icons.text_increase),
          iconSize: 20,
          onPressed: enabled
              ? () => onChanged((size + 1).clamp(4.0, 144.0))
              : null,
        ),
      ],
    );
  }
}

class _ColorMenu extends StatelessWidget {
  const _ColorMenu({
    required this.enabled,
    required this.value,
    required this.onSelected,
    required this.holdKeyboardFocus,
    required this.releaseKeyboardFocus,
  });

  final bool enabled;
  final int? value;
  final ValueChanged<int?> onSelected;
  final VoidCallback holdKeyboardFocus;
  final VoidCallback releaseKeyboardFocus;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Text colour',
      enabled: enabled,
      onOpened: enabled ? holdKeyboardFocus : null,
      onCanceled: enabled ? releaseKeyboardFocus : null,
      onSelected: (String label) {
        releaseKeyboardFocus();
        if (label == 'Keep colour') {
          onSelected(null);
        } else {
          final swatch = kContentTextColorSwatches.firstWhere(
            (s) => s.label == label,
          );
          onSelected(swatch.value);
        }
      },
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(
          value: 'Keep colour',
          child: Text('Keep colour', style: TextStyle(fontSize: 14)),
        ),
        for (final swatch in kContentTextColorSwatches)
          PopupMenuItem<String>(
            value: swatch.label,
            child: Row(
              children: <Widget>[
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Color(0xFF000000 | swatch.value),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.black26),
                  ),
                ),
                const SizedBox(width: 8),
                Text(swatch.label, style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
      ],
      icon: Icon(
        Icons.format_color_text,
        color: enabled && value != null ? Color(0xFF000000 | value!) : null,
      ),
    );
  }
}

/// The single-line in-place editor the user types into over the selected
/// existing text run.
///
/// It is positioned by the host (in screen space, from
/// [PdfViewerController.globalRectOf] of the run's bounds) and sized at the
/// run's own font size scaled by the viewer's current zoom, so it sits
/// exactly on top of the original glyphs and follows scroll and zoom. The
/// field gives the full editing vocabulary for free: cursor placement,
/// character/word selection, backspace/delete, insertion, paste and
/// keyboard movement. On commit the host writes the text back into the
/// PDF's content stream - the field itself is only the input surface.
class PdfContentInlineTextField extends StatelessWidget {
  const PdfContentInlineTextField({
    super.key,
    required this.textController,
    required this.focusNode,
    required this.fontSizePx,
    required this.onSubmitted,
  });

  final TextEditingController textController;
  final FocusNode focusNode;
  final double fontSizePx;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: textController,
      focusNode: focusNode,
      autofocus: true,
      maxLines: 1,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => onSubmitted(),
      style: TextStyle(
        fontSize: fontSizePx,
        height: 1.0,
        color: const Color(0xFF000000),
      ),
      cursorColor: kContentEditBlue,
      decoration: InputDecoration(
        filled: true,
        fillColor: const Color(0xFFFFFFFF),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: (fontSizePx * 0.2).clamp(2.0, 10.0),
          vertical: (fontSizePx * 0.12).clamp(1.0, 8.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3),
          borderSide: const BorderSide(color: kContentEditBlue, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3),
          borderSide: const BorderSide(color: kContentEditBlue, width: 2),
        ),
      ),
    );
  }
}
