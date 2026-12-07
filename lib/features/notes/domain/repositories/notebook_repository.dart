import 'package:lexiora/features/notes/domain/entities/notebook_entry.dart';

/// Local persistence contract for independent notebook entries.
abstract interface class NotebookRepository {
  Stream<List<NotebookEntry>> watchAll();
  Future<NotebookEntry?> getById(String id);
  Future<void> save(NotebookEntry entry);
  Future<void> delete(String id);
}
