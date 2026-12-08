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
  const NotebookEditorPage({super.key, this.entryId});

  final String? entryId;

  @override
  ConsumerState<NotebookEditorPage> createState() => _NotebookEditorPageState();
}

class _NotebookEditorPageState extends ConsumerState<NotebookEditorPage> {
  static const Uuid _uuid = Uuid();

  NotebookEntry? _existing;
  WordDocument? _document;
  bool _loading = false;
  bool _saving = false;
  bool _saveQueued = false;

  @override
  void initState() {
    super.initState();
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
        if (decoded is Map<String, dynamic> &&
            decoded['blocks'] is List<dynamic>) {
          return WordDocument.fromJson(decoded)..title = entry.title;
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

  Future<void> _persistDocument(WordDocument document) async {
    if (_saving) {
      _saveQueued = true;
      return;
    }
    _saving = true;
    try {
      do {
        _saveQueued = false;
        final DateTime now = DateTime.now();
        document.updatedAt = now;
        final entry = NotebookEntry(
          id: _existing?.id ?? _uuid.v4(),
          title: document.title.trim().isEmpty
              ? 'Untitled note'
              : document.title.trim(),
          content: jsonEncode(document.toJson()),
          createdAt: _existing?.createdAt ?? now,
          updatedAt: now,
        );
        await ref.read(notebookRepositoryProvider).save(entry);
        _existing = entry;
      } while (_saveQueued);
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
      onDocumentSaved: (document) {
        _document = document.deepCopy();
        _persistDocument(document);
      },
    );
  }
}
