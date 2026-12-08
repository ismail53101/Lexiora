import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lexiora/features/notes/domain/entities/notebook_entry.dart';
import 'package:lexiora/features/notes/presentation/providers/notes_providers.dart';
import 'package:lexiora/features/reader/presentation/pages/word_editor_page.dart';
import 'package:uuid/uuid.dart';

/// Notebook notes reuse the full rich Word editor but persist only in the
/// NotebookEntries table. They never enter the Word document file store.
class NotebookEditorPage extends ConsumerStatefulWidget {
  const NotebookEditorPage({super.key, this.entryId, this.folderName = ''});

  final String? entryId;
  final String folderName;

  @override
  ConsumerState<NotebookEditorPage> createState() => _NotebookEditorPageState();
}

class _NotebookEditorPageState extends ConsumerState<NotebookEditorPage> {
  static const Uuid _uuid = Uuid();

  NotebookEntry? _existing;
  WordDocument? _document;
  bool _loading = false;
  bool _saving = false;
  WordDocument? _queuedDocument;
  late final String _newEntryId;

  @override
  void initState() {
    super.initState();
    _newEntryId = _uuid.v4();
    _loading = widget.entryId != null;
    if (widget.entryId != null) {
      _loadEntry();
    } else {
      _document = WordDocument(title: 'New note');
    }
  }

  WordDocument _decodeDocument(NotebookEntry entry) {
    final String raw = entry.content.trim();
    if (raw.startsWith('{')) {
      try {
        final dynamic decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final dynamic wrapped = decoded['document'];
          final dynamic docJson = wrapped is Map<String, dynamic>
              ? wrapped
              : decoded;
          if (docJson is Map<String, dynamic> &&
              docJson['blocks'] is List<dynamic>) {
            return WordDocument.fromJson(docJson)..title = entry.title;
          }
        }
      } catch (_) {
        // Older plain-text notebook entries are migrated in memory below.
      }
    }
    final document = WordDocument(title: entry.title);
    final paragraph = document.blocks.whereType<ParagraphBlock>().first;
    paragraph.runs = [TextRun(text: entry.content)];
    return document;
  }

  Future<void> _loadEntry() async {
    try {
      final entry = await ref
          .read(notebookRepositoryProvider)
          .getById(widget.entryId!);
      if (!mounted) return;
      if (entry == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This note could not be found.')),
        );
        Navigator.of(context).pop();
        return;
      }
      _existing = entry;
      _document = _decodeDocument(entry);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open note: $error')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _readFolderName(String content) {
    try {
      final dynamic value = jsonDecode(content);
      if (value is Map<String, dynamic> && value['folderName'] is String) {
        return (value['folderName'] as String).trim();
      }
    } catch (_) {}
    return '';
  }

  Future<void> _persistDocument(WordDocument document) async {
    if (_saving) {
      _queuedDocument = document.deepCopy();
      return;
    }
    _saving = true;
    WordDocument? pending = document.deepCopy();
    try {
      while (pending != null) {
        final WordDocument current = pending;
        pending = null;
        final DateTime now = DateTime.now();
        current.updatedAt = now;
        final entry = NotebookEntry(
          id: _existing?.id ?? _newEntryId,
          title: document.title.trim().isEmpty
              ? 'Untitled note'
              : document.title.trim(),
          content: jsonEncode(<String, dynamic>{
            'notebookEntryVersion': 1,
            'folderName': _existing == null
                ? widget.folderName
                : _readFolderName(_existing!.content).isNotEmpty
                    ? _readFolderName(_existing!.content)
                    : widget.folderName,
            'document': current.toJson(),
          }),
          createdAt: _existing?.createdAt ?? now,
          updatedAt: now,
        );
        await ref.read(notebookRepositoryProvider).save(entry);
        _existing = entry;
        pending = _queuedDocument;
        _queuedDocument = null;
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save notebook note: $error')),
        );
      }
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _document == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return WordEditor(
      key: ValueKey(_existing?.id ?? 'new-notebook-entry'),
      initialDocument: _document,
      externalPersistence: true,
      startInReadMode: true,
      allowReadModeHighlight: true,
      onDocumentSaved: (document) {
        _document = document.deepCopy();
        _persistDocument(document);
      },
    );
  }
}
