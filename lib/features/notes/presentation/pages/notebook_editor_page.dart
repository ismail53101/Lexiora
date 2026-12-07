import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lexiora/features/notes/domain/entities/notebook_entry.dart';
import 'package:lexiora/features/notes/presentation/providers/notes_providers.dart';
import 'package:uuid/uuid.dart';

/// Full-screen editor for a standalone, locally stored study note.
class NotebookEditorPage extends ConsumerStatefulWidget {
  const NotebookEditorPage({super.key, this.entryId});

  final String? entryId;

  @override
  ConsumerState<NotebookEditorPage> createState() => _NotebookEditorPageState();
}

class _NotebookEditorPageState extends ConsumerState<NotebookEditorPage> {
  static const Uuid _uuid = Uuid();

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _contentController = TextEditingController();

  NotebookEntry? _existing;
  bool _loading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loading = widget.entryId != null;
    if (widget.entryId != null) _loadEntry();
  }

  Future<void> _loadEntry() async {
    try {
      final NotebookEntry? entry = await ref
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
      _titleController.text = entry.title;
      _contentController.text = entry.content;
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open note: $error')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    final String content = _contentController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a title before saving.')),
      );
      return;
    }
    if (_saving) return;

    setState(() => _saving = true);
    try {
      final DateTime now = DateTime.now();
      final NotebookEntry entry = NotebookEntry(
        id: _existing?.id ?? _uuid.v4(),
        title: title,
        content: _contentController.text,
        createdAt: _existing?.createdAt ?? now,
        updatedAt: now,
      );
      await ref.read(notebookRepositoryProvider).save(entry);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save note: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final NotebookEntry? entry = _existing;
    if (entry == null) return;
    final bool confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: const Text('Delete note?'),
            content: const Text('This independent note will be permanently deleted.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    await ref.read(notebookRepositoryProvider).delete(entry.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_existing == null ? 'New note' : 'Edit note'),
        actions: [
          if (_existing != null)
            IconButton(
              tooltip: 'Delete note',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
          TextButton.icon(
            onPressed: _loading || _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            label: const Text('Save'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  TextField(
                    controller: _titleController,
                    textCapitalization: TextCapitalization.sentences,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Note title',
                      border: InputBorder.none,
                    ),
                    maxLines: 2,
                    minLines: 1,
                  ),
                  const Divider(height: 24),
                  TextField(
                    controller: _contentController,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    textAlignVertical: TextAlignVertical.top,
                    decoration: InputDecoration(
                      hintText: 'Start writing your study notes…',
                      border: InputBorder.none,
                      hintStyle: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    minLines: 18,
                    maxLines: null,
                  ),
                ],
              ),
            ),
    );
  }
}
