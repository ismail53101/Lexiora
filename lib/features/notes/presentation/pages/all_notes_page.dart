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
            _buildNotebook(context, theme, notebookAsync),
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
  ) {
    return notebookAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, StackTrace _) =>
          Center(child: Text('Could not load notebook: $e')),
      data: (List<NotebookEntry> entries) {
        if (entries.isEmpty) {
          return EmptyState(
            icon: Icons.menu_book_outlined,
            title: 'Your notebook is empty',
            message: 'Create independent study notes without opening a PDF. '
                'Your notes are saved on this device.',
            action: FilledButton.icon(
              onPressed: () => context.push(AppRoutes.notebookEditor('new')),
              icon: const Icon(Icons.add),
              label: const Text('Create first note'),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (BuildContext context, int index) {
            final NotebookEntry entry = entries[index];
            return Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: CircleAvatar(
                  backgroundColor: theme.colorScheme.secondaryContainer,
                  foregroundColor: theme.colorScheme.onSecondaryContainer,
                  child: const Icon(Icons.edit_note_outlined),
                ),
                title: Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (entry.content.trim().isNotEmpty)
                        Text(
                          _notebookPreview(entry.content),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: 4),
                      Text(
                        'Updated ${_dateLabel(entry.updatedAt)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    context.push(AppRoutes.notebookEditor(entry.id)),
              ),
            );
          },
        );
      },
    );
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
    if (value is Map<String, dynamic> && value['blocks'] is List) {
      final List<String> parts = <String>[];
      for (final dynamic block in value['blocks'] as List) {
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
