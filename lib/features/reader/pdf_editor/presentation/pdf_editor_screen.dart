import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/pdf_coordinate_mapper.dart';
import '../data/pdf_export_service.dart';
import '../data/pdf_page_ocr_service.dart';
import '../domain/editable_text_block.dart';

class PdfEditorScreen extends StatefulWidget {
  const PdfEditorScreen({
    super.key,
    required this.pdfPath,
    required this.title,
    this.initialPage = 1,
  });

  final String pdfPath;
  final String title;
  final int initialPage;

  @override
  State<PdfEditorScreen> createState() => _PdfEditorScreenState();
}

class _PdfEditorScreenState extends State<PdfEditorScreen> {
  final PdfPageOcrService _ocr = const PdfPageOcrService();
  final PdfExportService _export = const PdfExportService();
  final Map<int, OcrPageResult> _pages = <int, OcrPageResult>{};
  final Map<String, EditableTextBlock> _edits = <String, EditableTextBlock>{};
  final TextEditingController _textController = TextEditingController();
  final FocusNode _textFocus = FocusNode();
  final List<String> _textHistory = <String>[];
  final List<String> _textRedo = <String>[];
  bool _settingText = false;

  int _page = 0;
  int _pageCount = 0;
  String? _selectedId;
  String? _editingId;
  bool _addText = false;
  bool _loading = true;
  bool _saving = false;
  Object? _error;

  OcrPageResult? get _current => _pages[_page];
  EditableTextBlock? get _selected =>
      _selectedId == null ? null : _edits[_selectedId!];

  @override
  void initState() {
    super.initState();
    _textController.addListener(_recordTextChange);
    _page = (widget.initialPage - 1).clamp(0, 1000000).toInt();
    unawaited(_loadPage(_page));
  }

  @override
  void dispose() {
    _textController.removeListener(_recordTextChange);
    _textController.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  Future<void> _loadPage(int page) async {
    if (page < 0) return;
    setState(() {
      _page = page;
      _loading = true;
      _error = null;
      _selectedId = null;
      _editingId = null;
    });
    try {
      final OcrPageResult result = _pages[page] ?? await _ocr.loadPage(
        path: widget.pdfPath,
        pageIndex: page,
      );
      if (!mounted) return;
      _pages[page] = result;
      _pageCount = result.pageCount;
      setState(() => _loading = false);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _select(EditableTextBlock block) {
    if (_addText) return;
    _edits[block.id] = block;
    setState(() {
      _selectedId = block.id;
      _editingId = null;
    });
  }

  void _startEditing(EditableTextBlock block) {
    _settingText = true;
    _textController.text = block.text;
    _textController.selection = TextSelection.collapsed(
      offset: block.text.length,
    );
    _settingText = false;
    _textHistory
      ..clear()
      ..add(block.text);
    _textRedo.clear();
    setState(() {
      _selectedId = block.id;
      _editingId = block.id;
      _addText = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _textFocus.requestFocus();
    });
  }

  void _finishEditing() {
    final String? id = _editingId;
    if (id == null) return;
    final EditableTextBlock? block = _edits[id];
    if (block != null) block.text = _textController.text;
    setState(() => _editingId = null);
    _textFocus.unfocus();
  }

  void _recordTextChange() {
    if (_settingText || _editingId == null) return;
    final String value = _textController.text;
    if (_textHistory.isEmpty || _textHistory.last == value) return;
    _textHistory.add(value);
    _textRedo.clear();
  }

  void _setText(String value) {
    _settingText = true;
    _textController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _settingText = false;
  }

  void _undoText() {
    if (_textHistory.length < 2) return;
    _textRedo.add(_textHistory.removeLast());
    _setText(_textHistory.last);
  }

  void _redoText() {
    if (_textRedo.isEmpty) return;
    final String value = _textRedo.removeLast();
    _textHistory.add(value);
    _setText(value);
  }

  void _toggleStyle(TextBlockStyle Function(TextBlockStyle) update) {
    final EditableTextBlock? block = _selected;
    if (block == null) return;
    setState(() => block.style = update(block.style));
  }

  void _deleteSelected() {
    final EditableTextBlock? block = _selected;
    if (block == null) return;
    setState(() {
      block.deleted = true;
      _editingId = null;
      _selectedId = null;
    });
  }

  void _createTextBox(Offset localPosition, Size displaySize) {
    final OcrPageResult? page = _current;
    if (page == null) return;
    final PdfCoordinateMapper mapper = PdfCoordinateMapper(
      imageSize: page.imageSize,
      pdfSize: page.pdfSize,
    );
    final Offset imagePoint = mapper.displayToImage(localPosition, displaySize);
    final Rect imageRect = Rect.fromLTWH(
      imagePoint.dx,
      imagePoint.dy,
      page.imageSize.width * .28,
      page.imageSize.height * .08,
    ).intersect(Offset.zero & page.imageSize);
    final EditableTextBlock block = EditableTextBlock(
      id: 'new-${DateTime.now().microsecondsSinceEpoch}',
      pageIndex: _page,
      text: '',
      imageRect: imageRect,
      pdfRect: mapper.imageToPdf(imageRect),
      backgroundColor: Colors.white,
      isNew: true,
    );
    _edits[block.id] = block;
    _startEditing(block);
  }

  void _moveBlock(EditableTextBlock block, Offset delta, Size displaySize) {
    final OcrPageResult? page = _current;
    if (page == null) return;
    final double sx = page.imageSize.width / displaySize.width;
    final double sy = page.imageSize.height / displaySize.height;
    final Offset imageDelta = Offset(delta.dx * sx, delta.dy * sy);
    final Rect bounds = Offset.zero & page.imageSize;
    final Rect moved = block.imageRect.shift(imageDelta);
    final double dx = moved.left < 0
        ? -moved.left
        : moved.right > bounds.right
            ? bounds.right - moved.right
            : 0;
    final double dy = moved.top < 0
        ? -moved.top
        : moved.bottom > bounds.bottom
            ? bounds.bottom - moved.bottom
            : 0;
    block.imageRect = moved.shift(Offset(dx, dy));
    block.pdfRect = PdfCoordinateMapper(
      imageSize: page.imageSize,
      pdfSize: page.pdfSize,
    ).imageToPdf(block.imageRect);
    setState(() {});
  }

  void _resizeBlock(EditableTextBlock block, Offset delta, Size displaySize) {
    final OcrPageResult? page = _current;
    if (page == null) return;
    final double sx = page.imageSize.width / displaySize.width;
    final double sy = page.imageSize.height / displaySize.height;
    final Rect next = Rect.fromLTRB(
      block.imageRect.left,
      block.imageRect.top,
      (block.imageRect.right + delta.dx * sx)
          .clamp(block.imageRect.left + 24, page.imageSize.width)
          .toDouble(),
      (block.imageRect.bottom + delta.dy * sy)
          .clamp(block.imageRect.top + 18, page.imageSize.height)
          .toDouble(),
    );
    block.imageRect = next;
    block.pdfRect = PdfCoordinateMapper(
      imageSize: page.imageSize,
      pdfSize: page.pdfSize,
    ).imageToPdf(next);
    setState(() {});
  }

  Future<void> _done() async {
    if (_saving) return;
    _finishEditing();
    if (_edits.isEmpty) {
      Navigator.of(context).pop<String>(widget.pdfPath);
      return;
    }
    final bool? overwrite = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Save edited PDF'),
        content: const Text('Keep the original PDF or overwrite it?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Save as Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Overwrite Original'),
          ),
        ],
      ),
    );
    if (overwrite == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final Uint8List input = await File(widget.pdfPath).readAsBytes();
      final Uint8List output = await _export.export(
        inputBytes: input,
        edits: _edits.values,
      );
      final String path = overwrite
          ? widget.pdfPath
          : await _copyPath(widget.pdfPath);
      await File(path).writeAsBytes(output, flush: true);
      if (mounted) Navigator.of(context).pop<String>(path);
    } on Object catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save PDF: $error')),
        );
      }
    }
  }

  Future<String> _copyPath(String source) async {
    final Directory directory = await getApplicationDocumentsDirectory();
    final String base = p.basenameWithoutExtension(source);
    return p.join(directory.path, '${base}_edited.pdf');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            onPressed: _saving ? null : () => setState(() => _addText = !_addText),
            tooltip: 'Add Text',
            icon: Icon(_addText ? Icons.close : Icons.text_fields),
          ),
          TextButton(
            onPressed: _saving ? null : _done,
            child: const Text('Done'),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              _toolbar(),
              Expanded(child: _body()),
              if (_editingId != null) _formattingToolbar(),
              _pageBar(),
            ],
          ),
          if (_saving)
            const ColoredBox(
              color: Color(0x66000000),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }

  Widget _toolbar() => Material(
        color: _addText
            ? Theme.of(context).colorScheme.secondaryContainer
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: <Widget>[
              Icon(_addText ? Icons.add_box_outlined : Icons.edit_document),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _addText
                      ? 'Add Text: tap an empty page area.'
                      : 'Edit PDF: tap text to select and edit.',
                ),
              ),
              if (_selected != null && !_addText) ...<Widget>[
                IconButton(
                  tooltip: 'Edit text',
                  onPressed: () => _startEditing(_selected!),
                  icon: const Icon(Icons.edit),
                ),
                IconButton(
                  tooltip: 'Select all',
                  onPressed: () {
                    _startEditing(_selected!);
                    _textController.selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: _textController.text.length,
                    );
                  },
                  icon: const Icon(Icons.select_all),
                ),
                IconButton(
                  tooltip: 'Delete',
                  onPressed: _deleteSelected,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ],
          ),
        ),
      );

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Text('Could not read this PDF page: $_error'));
    }
    final OcrPageResult? page = _current;
    if (page == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double displayWidth = constraints.maxWidth;
        final double displayHeight = displayWidth *
            page.imageSize.height /
            page.imageSize.width;
        final Size displaySize = Size(displayWidth, displayHeight);
        return InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: SizedBox(
            width: displayWidth,
            height: displayHeight,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: _addText
                  ? (TapUpDetails details) =>
                      _createTextBox(details.localPosition, displaySize)
                  : _editingId != null ? (_) => _finishEditing() : null,
              child: Stack(
                children: <Widget>[
                  Positioned.fill(child: Image.memory(page.imageBytes, fit: BoxFit.fill)),
                  for (final EditableTextBlock block in <EditableTextBlock>[
                    ...page.blocks,
                    ..._edits.values.where(
                      (EditableTextBlock b) => b.pageIndex == _page && b.isNew,
                    ),
                  ])
                    _blockWidget(block, displaySize),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _blockWidget(EditableTextBlock block, Size displaySize) {
    if (block.deleted) return const SizedBox.shrink();
    final OcrPageResult page = _current!;
    final Rect rect = PdfCoordinateMapper(
      imageSize: page.imageSize,
      pdfSize: page.pdfSize,
    ).imageToDisplay(block.imageRect, displaySize);
    final bool selected = _selectedId == block.id;
    final bool editing = _editingId == block.id;
    if (!_edits.containsKey(block.id) && block.isNew) _edits[block.id] = block;
    return Positioned.fromRect(
      rect: rect,
      child: GestureDetector(
        onTap: () => _select(block),
        onPanUpdate: selected
            ? (DragUpdateDetails details) =>
                _moveBlock(block, details.delta, displaySize)
            : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            if (editing)
              TextField(
                controller: _textController,
                focusNode: _textFocus,
                autofocus: true,
                maxLines: null,
                expands: true,
                style: TextStyle(
                  fontSize: block.style.fontSize * displaySize.width / page.pdfSize.width,
                  color: block.style.color,
                  fontWeight: block.style.bold ? FontWeight.bold : FontWeight.normal,
                  fontStyle: block.style.italic ? FontStyle.italic : FontStyle.normal,
                ),
                decoration: const InputDecoration(
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.all(2),
                ),
                onSubmitted: (_) => _finishEditing(),
              )
            else if (selected)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFF1A73E8), width: 2),
                  color: Colors.white.withAlpha(35),
                ),
              ),
            if (selected && !editing)
              Positioned(
                right: -12,
                bottom: -12,
                child: GestureDetector(
                  onPanUpdate: (DragUpdateDetails details) =>
                      _resizeBlock(block, details.delta, displaySize),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: Color(0xFF1A73E8),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pageBar() => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          IconButton(
            onPressed: _page > 0 ? () => _loadPage(_page - 1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Text('Page ${_page + 1} / ${_pageCount == 0 ? '?' : _pageCount}'),
          IconButton(
            onPressed: _page + 1 < _pageCount
                ? () => _loadPage(_page + 1)
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      );

  Widget _formattingToolbar() {
    final EditableTextBlock? block = _selected;
    if (block == null) return const SizedBox.shrink();
    return Material(
      elevation: 2,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: 'Bold',
              onPressed: () => _toggleStyle(
                (TextBlockStyle style) => style.copyWith(bold: !style.bold),
              ),
              icon: Icon(Icons.format_bold,
                  color: block.style.bold ? Colors.blue : null),
            ),
            IconButton(
              tooltip: 'Italic',
              onPressed: () => _toggleStyle(
                (TextBlockStyle style) =>
                    style.copyWith(italic: !style.italic),
              ),
              icon: Icon(Icons.format_italic,
                  color: block.style.italic ? Colors.blue : null),
            ),
            IconButton(
              tooltip: 'Underline',
              onPressed: () => _toggleStyle(
                (TextBlockStyle style) =>
                    style.copyWith(underline: !style.underline),
              ),
              icon: Icon(Icons.format_underline,
                  color: block.style.underline ? Colors.blue : null),
            ),
            IconButton(
              tooltip: 'Smaller text',
              onPressed: () => _toggleStyle(
                (TextBlockStyle style) => style.copyWith(
                  fontSize: (style.fontSize - 1).clamp(8, 72).toDouble(),
                ),
              ),
              icon: const Icon(Icons.remove),
            ),
            IconButton(
              tooltip: 'Larger text',
              onPressed: () => _toggleStyle(
                (TextBlockStyle style) => style.copyWith(
                  fontSize: (style.fontSize + 1).clamp(8, 72).toDouble(),
                ),
              ),
              icon: const Icon(Icons.add),
            ),
            IconButton(
              tooltip: 'Text color',
              onPressed: () => _showColorPicker(block),
              icon: Icon(Icons.palette, color: block.style.color),
            ),
            IconButton(
              tooltip: 'Undo',
              onPressed: _textHistory.length > 1 ? _undoText : null,
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              tooltip: 'Redo',
              onPressed: _textRedo.isNotEmpty ? _redoText : null,
              icon: const Icon(Icons.redo),
            ),
            IconButton(
              tooltip: 'Delete block',
              onPressed: _deleteSelected,
              icon: const Icon(Icons.delete_outline),
            ),
            TextButton(onPressed: _finishEditing, child: const Text('Done')),
          ],
        ),
      ),
    );
  }

  Future<void> _showColorPicker(EditableTextBlock block) async {
    const List<Color> colors = <Color>[
      Colors.black,
      Color(0xFF444444),
      Colors.blue,
      Colors.red,
      Colors.green,
      Colors.white,
    ];
    final Color? color = await showDialog<Color>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Text color'),
        content: Wrap(
          spacing: 12,
          children: <Widget>[
            for (final Color option in colors)
              IconButton(
                onPressed: () => Navigator.pop(context, option),
                icon: Icon(Icons.circle, color: option),
              ),
          ],
        ),
      ),
    );
    if (color != null && mounted) {
      setState(() => block.style = block.style.copyWith(color: color));
    }
  }
}
