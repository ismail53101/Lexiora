import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lexiora/app/router/app_routes.dart';
import 'package:lexiora/core/widgets/app_bottom_nav.dart';
import 'package:lexiora/core/widgets/empty_state.dart';
import 'package:lexiora/features/library/domain/entities/library_document.dart';
import 'package:lexiora/features/library/presentation/providers/library_providers.dart';
import 'package:lexiora/features/notes/domain/entities/note.dart';
import 'package:lexiora/features/notes/domain/entities/notebook_entry.dart';
import 'package:lexiora/features/notes/presentation/providers/notes_providers.dart';

/// Central study-notes workspace: existing PDF-anchored notes plus a separate
/// independent notebook. The original PDF Notes flow remains unchanged.
class AllNotesPage extends ConsumerWidget {
  const AllNotesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<Note>> notesAsync = ref.watch(allNotesProvider);
    final AsyncValue<List<LibraryDocument>> docsAsync =
        ref.watch(allDocumentsProvider);
    final AsyncValue<List<NotebookEntry>> notebookAsync =
        ref.watch(notebookEntriesProvider);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        bottomNavigationBar: const AppBottomNav(currentIndex: 3),
        appBar: AppBar(
          title: const Text('Notes'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.picture_as_pdf_outlined), text: 'PDF Notes'),
              Tab(icon: Icon(Icons.menu_book_outlined), text: 'My Notebook'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => context.push(AppRoutes.notebookEditor('new')),
          icon: const Icon(Icons.add),
          label: const Text('New note'),
        ),
        body: TabBarView(
          children: [
            _buildPdfNotes(context, theme, notesAsync, docsAsync),
            _buildNotebook(context, theme, notebookAsync, ref),
          ],
        ),
      ),
    );
  }

  Widget _buildPdfNotes(
    BuildContext context,
    ThemeData theme,
    AsyncValue<List<Note>> notesAsync,
    AsyncValue<List<LibraryDocument>> docsAsync,
  ) {
    return notesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, StackTrace _) =>
          Center(child: Text('Could not load PDF notes: $e')),
      data: (List<Note> notes) {
        if (notes.isEmpty) {
          return const EmptyState(
            icon: Icons.sticky_note_2_outlined,
            title: 'No PDF notes yet',
            message: 'Open a document in your Library and add a note to a '
                'page or a text selection. Your saved PDF notes will appear here.',
          );
        }
        final Map<String, String> titleById = <String, String>{
          for (final LibraryDocument document
              in docsAsync.valueOrDefault(const <LibraryDocument>[]))
            document.id: document.title,
        };
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          itemCount: notes.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (BuildContext context, int index) {
            final Note note = notes[index];
            final String documentTitle =
                titleById[note.documentId] ?? 'Untitled document';
            return Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: theme.colorScheme.primaryContainer,
                  foregroundColor: theme.colorScheme.onPrimaryContainer,
                  child: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                ),
                title: Text(
                  note.content,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '$documentTitle · Page ${note.pageNumber}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.reader(note.documentId)),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildNotebook(
    BuildContext context,
    ThemeData theme,
    AsyncValue<List<NotebookEntry>> notebookAsync,
    WidgetRef ref,
  ) {
    return notebookAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, StackTrace _) =>
          Center(child: Text('Could not load notebook: $e')),
      data: (List<NotebookEntry> entries) {
        final Map<String, List<NotebookEntry>> grouped = <String, List<NotebookEntry>>{};
        final Set<String> seenDocumentIds = <String>{};
        for (final entry in entries) {
          final String folder = _folderName(entry.content);
          grouped.putIfAbsent(folder, () => <NotebookEntry>[]);
          if (_isFolderMarker(entry.content)) continue;
          final String? documentId = _documentId(entry.content);
          if (documentId != null && !seenDocumentIds.add(documentId)) continue;
          grouped[folder]!.add(entry);
        }
        final folders = grouped.keys.toList()..sort((a, b) {
          if (a.isEmpty) return -1;
          if (b.isEmpty) return 1;
          return a.toLowerCase().compareTo(b.toLowerCase());
        });
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(child: Text('Subject folders', style: theme.textTheme.titleMedium)),
                  TextButton.icon(
                    onPressed: () => _createFolder(context, ref),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('New folder'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: folders.isEmpty
                  ? EmptyState(
                      icon: Icons.menu_book_outlined,
                      title: 'Your notebook is empty',
                      message: 'Create a subject folder, then add rich notes inside it.',
                      action: FilledButton.icon(
                        onPressed: () => _createFolder(context, ref),
                        icon: const Icon(Icons.create_new_folder_outlined),
                        label: const Text('Create subject folder'),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                      children: [
                        for (final folder in folders)
                          Card(
                            clipBehavior: Clip.antiAlias,
                            child: ExpansionTile(
                              leading: Icon(folder.isEmpty ? Icons.folder_open_outlined : Icons.folder_outlined),
                              title: Text(folder.isEmpty ? 'Unfiled notes' : folder),
                              subtitle: Text('${grouped[folder]!.length} notes'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Add note to this folder',
                                    icon: const Icon(Icons.add_circle_outline),
                                    onPressed: () => context.push(
                                      '${AppRoutes.notebookEditor('new')}?folder=${Uri.encodeQueryComponent(folder)}',
                                    ),
                                  ),
                                  if (folder.isNotEmpty)
                                    PopupMenuButton<String>(
                                      tooltip: 'Folder options',
                                      onSelected: (value) {
                                        if (value == 'delete') _deleteFolder(context, ref, entries, folder);
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Row(children: [
                                            Icon(Icons.delete_outline, color: Colors.red),
                                            SizedBox(width: 10),
                                            Text('Remove folder'),
                                          ]),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                              children: [
                                for (final entry in grouped[folder]!)
                                  ListTile(
                                    leading: const Icon(Icons.edit_note_outlined),
                                    title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    subtitle: Text(_notebookPreview(entry.content), maxLines: 2, overflow: TextOverflow.ellipsis),
                                    trailing: PopupMenuButton<String>(
                                      tooltip: 'Note options',
                                      onSelected: (value) {
                                        if (value == 'rename') _renameNote(context, ref, entry);
                                        if (value == 'delete') _deleteNote(context, ref, entry);
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: 'rename',
                                          child: Row(children: [
                                            Icon(Icons.drive_file_rename_outline),
                                            SizedBox(width: 10),
                                            Text('Rename note'),
                                          ]),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Row(children: [
                                            Icon(Icons.delete_outline, color: Colors.red),
                                            SizedBox(width: 10),
                                            Text('Delete note'),
                                          ]),
                                        ),
                                      ],
                                    ),
                                    onTap: () => context.push(AppRoutes.notebookEditor(entry.id)),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _createFolder(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create subject folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Subject name', hintText: 'e.g. Pakistan Affairs'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Create')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    final String folderName = name.trim();
    final existing = await ref.read(notebookRepositoryProvider).watchAll().first;
    if (existing.any((entry) => _folderName(entry.content).toLowerCase() == folderName.toLowerCase())) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A folder with this name already exists.')));
      return;
    }
    final now = DateTime.now();
    await ref.read(notebookRepositoryProvider).save(NotebookEntry(
      id: 'folder-${now.microsecondsSinceEpoch}',
      title: folderName,
      content: jsonEncode(<String, dynamic>{'notebookFolderMarker': true, 'folderName': folderName}),
      createdAt: now,
      updatedAt: now,
    ));
  }

  String? _documentId(String content) {
    try {
      final dynamic value = jsonDecode(content);
      if (value is Map<String, dynamic>) {
        final dynamic document = value['document'];
        if (document is Map<String, dynamic> && document['id'] is String) return document['id'] as String;
        if (value['blocks'] is List && value['id'] is String) return value['id'] as String;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _renameNote(BuildContext context, WidgetRef ref, NotebookEntry entry) async {
    final controller = TextEditingController(text: entry.title);
    final String? newName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename note'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Note name'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (newName == null || newName.isEmpty) return;
    String updatedContent = entry.content;
    try {
      final dynamic decoded = jsonDecode(entry.content);
      if (decoded is Map<String, dynamic>) {
        final updated = Map<String, dynamic>.from(decoded);
        final dynamic wrapped = updated['document'];
        if (wrapped is Map<String, dynamic>) {
          updated['document'] = Map<String, dynamic>.from(wrapped)..['title'] = newName;
        } else if (updated['blocks'] is List) {
          updated['title'] = newName;
        }
        updatedContent = jsonEncode(updated);
      }
    } catch (_) {}
    await ref.read(notebookRepositoryProvider).save(NotebookEntry(
      id: entry.id,
      title: newName,
      content: updatedContent,
      createdAt: entry.createdAt,
      updatedAt: DateTime.now(),
    ));
  }

  Future<void> _deleteNote(BuildContext context, WidgetRef ref, NotebookEntry entry) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('"\${entry.title}" will be permanently deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) await ref.read(notebookRepositoryProvider).delete(entry.id);
  }

  Future<void> _deleteFolder(BuildContext context, WidgetRef ref, List<NotebookEntry> allEntries, String folderName) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove subject folder?'),
        content: Text('Remove "$folderName"? Its notes will be kept and moved to Unfiled notes.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove folder'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repository = ref.read(notebookRepositoryProvider);
    for (final entry in allEntries) {
      if (_isFolderMarker(entry.content)) {
        if (_folderName(entry.content).toLowerCase() == folderName.toLowerCase()) await repository.delete(entry.id);
        continue;
      }
      if (_folderName(entry.content).toLowerCase() != folderName.toLowerCase()) continue;
      try {
        final dynamic decoded = jsonDecode(entry.content);
        if (decoded is Map<String, dynamic>) {
          final updated = Map<String, dynamic>.from(decoded)..['folderName'] = '';
          await repository.save(NotebookEntry(
            id: entry.id,
            title: entry.title,
            content: jsonEncode(updated),
            createdAt: entry.createdAt,
            updatedAt: DateTime.now(),
          ));
        }
      } catch (_) {}
    }
  }

  bool _isFolderMarker(String content) {
    try {
      final dynamic value = jsonDecode(content);
      return value is Map<String, dynamic> && value['notebookFolderMarker'] == true;
    } catch (_) { return false; }
  }

  String _folderName(String content) {
    try {
      final dynamic value = jsonDecode(content);
      if (value is Map<String, dynamic> && value['folderName'] is String) {
        return (value['folderName'] as String).trim();
      }
    } catch (_) {}
    return '';
  }

  String _dateLabel(DateTime value) {
    final DateTime local = value.toLocal();
    final String month = local.month.toString().padLeft(2, '0');
    final String day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$month-$day';
  }
}

final StreamProvider<List<Note>> allNotesProvider = StreamProvider<List<Note>>(
  (Ref ref) => ref.watch(notesRepositoryProvider).watchAll(),
);

extension on AsyncValue<List<LibraryDocument>> {
  List<LibraryDocument> valueOrDefault(List<LibraryDocument> fallback) =>
      when(
        data: (List<LibraryDocument> documents) => documents,
        loading: () => fallback,
        error: (Object _, StackTrace _) => fallback,
      );
}


/// Rich notebook entries are stored as WordDocument JSON. Keep list previews
/// human-readable while retaining compatibility with older plain-text notes.
String _notebookPreview(String content) {
  final String raw = content.trim();
  if (!raw.startsWith('{')) return raw;
  try {
    final dynamic value = jsonDecode(raw);
    final dynamic document = value is Map<String, dynamic> && value['document'] is Map<String, dynamic>
          ? value['document']
          : value;
    if (document is Map<String, dynamic> && document['blocks'] is List) {
      final List<String> parts = <String>[];
      for (final dynamic block in document['blocks'] as List) {
        if (block is! Map<String, dynamic>) continue;
        final dynamic runs = block['runs'];
        if (runs is List) {
          for (final dynamic run in runs) {
            if (run is Map<String, dynamic> && run['text'] is String) {
              parts.add(run['text'] as String);
            }
          }
        }
      }
      return parts.join().trim();
    }
  } catch (_) {
    // Preserve legacy content even if it resembles malformed JSON.
  }
  return raw;
}
