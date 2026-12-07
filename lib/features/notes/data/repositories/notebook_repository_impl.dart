import 'package:drift/drift.dart';
import 'package:lexiora/core/database/app_database.dart';
import 'package:lexiora/features/notes/domain/entities/notebook_entry.dart';
import 'package:lexiora/features/notes/domain/repositories/notebook_repository.dart';

class NotebookRepositoryImpl implements NotebookRepository {
  NotebookRepositoryImpl(this._db);

  final AppDatabase _db;

  @override
  Stream<List<NotebookEntry>> watchAll() {
    final query = _db.select(_db.notebookEntries)
      ..orderBy([
        (t) => OrderingTerm(expression: t.updatedAt, mode: OrderingMode.desc),
      ]);
    return query.watch().map(
          (rows) => rows.map(_mapRow).toList(growable: false),
        );
  }

  @override
  Future<NotebookEntry?> getById(String id) async {
    final row = await (_db.select(_db.notebookEntries)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapRow(row);
  }

  @override
  Future<void> save(NotebookEntry entry) async {
    await _db.into(_db.notebookEntries).insertOnConflictUpdate(
          NotebookEntriesCompanion.insert(
            id: entry.id,
            title: entry.title,
            content: entry.content,
            createdAt: entry.createdAt,
            updatedAt: entry.updatedAt,
          ),
        );
  }

  @override
  Future<void> delete(String id) async {
    await (_db.delete(_db.notebookEntries)..where((t) => t.id.equals(id))).go();
  }

  NotebookEntry _mapRow(NotebookEntryRow row) => NotebookEntry(
        id: row.id,
        title: row.title,
        content: row.content,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );
}
