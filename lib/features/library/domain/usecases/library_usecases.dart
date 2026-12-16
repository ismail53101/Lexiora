import 'dart:io';

import 'package:lexiora/core/services/pdf_cover_service.dart';
import 'package:lexiora/core/services/pdf_discovery_service.dart';
import 'package:lexiora/core/services/pdf_import_service.dart';
import 'package:lexiora/core/usecase/usecase.dart';
import 'package:lexiora/core/utils/guard.dart';
import 'package:lexiora/core/utils/logger.dart';
import 'package:lexiora/core/utils/result.dart';
import 'package:lexiora/core/utils/typedefs.dart';
import 'package:lexiora/features/annotations/domain/repositories/annotations_repository.dart';
import 'package:lexiora/features/bookmarks/domain/repositories/bookmarks_repository.dart';
import 'package:lexiora/features/library/data/services/google_drive_service.dart';
import 'package:lexiora/features/library/domain/entities/library_document.dart';
import 'package:lexiora/features/library/domain/repositories/library_repository.dart';
import 'package:lexiora/features/reader/presentation/pages/word_editor_page.dart';
import 'package:lexiora/features/notes/domain/repositories/notes_repository.dart';
import 'package:lexiora/features/reading_progress/domain/repositories/reading_progress_repository.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

const Uuid _uuid = Uuid();

String _titleOf(String fileName) {
  final String base = p.basenameWithoutExtension(fileName).trim();
  return base.isEmpty ? 'Untitled document' : base;
}

/// Confirms duplicate candidates by bytes, not just filename and size.
/// This avoids hiding two different documents that happen to share metadata.
Future<bool> _sameFileContent(String firstPath, String secondPath) async {
  try {
    final File first = File(firstPath);
    final File second = File(secondPath);
    if (!await first.exists() || !await second.exists()) return false;
    if (await first.length() != await second.length()) return false;
    final Digest firstDigest = await sha256.bind(first.openRead()).first;
    final Digest secondDigest = await sha256.bind(second.openRead()).first;
    return firstDigest == secondDigest;
  } on Object {
    return false;
  }
}

Future<bool> _hasDuplicateContent(
  List<LibraryDocument> documents,
  DeviceFile file,
) async {
  for (final LibraryDocument document in documents) {
    if (document.fileSize != file.size) continue;
    if (await _sameFileContent(document.filePath, file.path)) return true;
  }
  return false;
}

/// The result of a discovery run.
class DiscoveryOutcome {
  const DiscoveryOutcome({
    required this.scanned,
    required this.added,
    this.removed = 0,
  });
  final int scanned;
  final int added;
  final int removed;
}

/// The result of a manual import run.
class ImportOutcome {
  const ImportOutcome({
    required this.picked,
    required this.added,
    required this.duplicates,
  });

  final int picked;
  final int added;
  final int duplicates;
}

/// Automatically scans the whole device for PDFs and reconciles the current
/// filesystem with the library, referencing files in place without copying.
/// Runs after Home opens, on Library open, and on pull-to-refresh. Existing
/// metadata is retained for matched documents; stale or duplicate rows are
/// removed through the existing metadata-safe delete use case.
class AutoDiscoverPdfs implements UseCase<DiscoveryOutcome, NoParams> {
  const AutoDiscoverPdfs(
    this._repo,
    this._discovery,
    this._cover,
    this._deleteDocument,
  );

  final LibraryRepository _repo;
  final PdfDiscoveryService _discovery;
  final PdfCoverService _cover;
  final DeleteDocument _deleteDocument;

  @override
  ResultFuture<DiscoveryOutcome> call(NoParams params) => guard(() async {
        final List<DeviceFile> found = await _discovery.scanAll();
        final List<LibraryDocument> existing = await _repo.watchAll().first;
        AppLogger.i('AutoDiscover: scanned ${found.length} PDF(s)');

        final Map<String, List<LibraryDocument>> byPath =
            <String, List<LibraryDocument>>{};
        final Map<int, List<LibraryDocument>> bySize =
            <int, List<LibraryDocument>>{};
        for (final LibraryDocument document in existing) {
          byPath
              .putIfAbsent(_pathKey(document.filePath), () => <LibraryDocument>[])
              .add(document);
          bySize.putIfAbsent(document.fileSize, () => <LibraryDocument>[])
              .add(document);
        }

        final Set<String> matchedIds = <String>{};
        final Set<String> scannedPaths = <String>{};
        final Map<int, List<String>> scannedContentPaths =
            <int, List<String>>{};
        final DateTime now = DateTime.now();
        int added = 0;
        int removed = 0;

        for (final DeviceFile file in found) {
          final String pathKey = _pathKey(file.path);
          if (!scannedPaths.add(pathKey)) continue;
          final String title = _titleOf(file.name);
          // File size narrows the candidate bucket; SHA-256 confirms identical bytes
          // even when the same document has been renamed.
          final int contentSize = file.size;

          bool alreadyScannedSameContent = false;
          for (final String priorPath
              in scannedContentPaths[contentSize] ?? const <String>[]) {
            if (await _sameFileContent(priorPath, file.path)) {
              alreadyScannedSameContent = true;
              break;
            }
          }
          if (alreadyScannedSameContent) {
            // Preserve any pre-existing records for this exact content. They
            // may own notes, highlights, bookmarks or reading progress; never
            // silently delete that data as part of duplicate suppression.
            for (final LibraryDocument candidate
                in bySize[contentSize] ?? const <LibraryDocument>[]) {
              if (await _sameFileContent(candidate.filePath, file.path)) {
                matchedIds.add(candidate.id);
              }
            }
            continue;
          }

          LibraryDocument? match = _firstUnmatched(
            byPath[pathKey],
            matchedIds,
          );
          if (match == null) {
            for (final LibraryDocument candidate
                in bySize[contentSize] ?? const <LibraryDocument>[]) {
              if (matchedIds.contains(candidate.id)) continue;
              if (await _sameFileContent(candidate.filePath, file.path)) {
                // Prefer an app-managed copy when it is byte-identical to the
                // source file. This prevents a second row without repointing
                // the managed document to a temporary external path.
                match = candidate;
                break;
              }
            }
          }

          if (match != null) {
            matchedIds.add(match.id);
            if (!match.isManaged &&
                _pathKey(match.filePath) != pathKey &&
                !File(match.filePath).existsSync()) {
              await _repo.updateFilePath(match.id, file.path);
            }
            scannedContentPaths
                .putIfAbsent(contentSize, () => <String>[])
                .add(file.path);
            continue;
          }

          AppLogger.i('AutoDiscover: indexing ${file.path}');
          final String id = _uuid.v4();
          final LibraryDocument document = LibraryDocument(
            id: id,
            title: title,
            fileName: file.name,
            filePath: file.path,
            fileSize: file.size,
            pageCount: 0,
            isFavorite: false,
            importedAt: now,
          );
          await _repo.insert(document);
          bySize.putIfAbsent(contentSize, () => <LibraryDocument>[])
              .add(document);
          scannedContentPaths
              .putIfAbsent(contentSize, () => <String>[])
              .add(file.path);
          matchedIds.add(id);
          added++;
        }

        // Unmatched in-place rows are stale or duplicate records. Managed
        // imports remain if their private file still exists; missing managed
        // files are cleaned using the existing metadata-safe delete use case.
        for (final LibraryDocument document in existing) {
          if (matchedIds.contains(document.id)) continue;
          final bool managedFileStillExists =
              document.isManaged && File(document.filePath).existsSync();
          if (managedFileStillExists) continue;
          final Result<void> result = await _deleteDocument.call(document.id);
          result.fold(
            (failure) => AppLogger.w(
              'AutoDiscover: could not remove stale ${document.filePath}: '
              '${failure.message}',
            ),
            (_) => removed++,
          );
        }

        AppLogger.i(
          'AutoDiscover: added $added, removed $removed stale/duplicate PDF(s)',
        );
        return DiscoveryOutcome(
          scanned: scannedPaths.length,
          added: added,
          removed: removed,
        );
      });

  static LibraryDocument? _firstUnmatched(
    List<LibraryDocument>? candidates,
    Set<String> matchedIds, {
    bool inPlaceOnly = false,
  }) {
    if (candidates == null) return null;
    for (final LibraryDocument candidate in candidates) {
      if (matchedIds.contains(candidate.id)) continue;
      if (inPlaceOnly && candidate.isManaged) continue;
      return candidate;
    }
    return null;
  }

  static String _pathKey(String path) => p.normalize(path).trim();
}

/// Opens the system file picker (multi-select) and imports the chosen PDFs.
///
/// Each file is copied into the app's private storage (so it opens reliably
/// regardless of the source provider) and indexed as a managed document —
/// deleting such a document removes the copy. Files already in the library
/// (by content key) are skipped and their just-made copies discarded, so manual
/// import and automatic discovery never produce duplicates.
class ImportPdfs implements UseCase<ImportOutcome, NoParams> {
  const ImportPdfs(this._repo, this._import, this._cover);

  final LibraryRepository _repo;
  final PdfImportService _import;
  final PdfCoverService _cover;

  @override
  ResultFuture<ImportOutcome> call(NoParams params) => guard(() async {
        final List<DeviceFile> picked = await _import.pickAndImport();
        if (picked.isEmpty) {
          return const ImportOutcome(picked: 0, added: 0, duplicates: 0);
        }
        final List<LibraryDocument> known =
            await _repo.watchAll().first;
        final DateTime now = DateTime.now();
        int added = 0;
        int duplicates = 0;
        for (final DeviceFile f in picked) {
          final String title = _titleOf(f.name);
          if (await _hasDuplicateContent(known, f)) {
            duplicates++;
            _discardCopy(f.path);
            continue;
          }
          final String id = _uuid.v4();
          final String? cover =
              await _cover.generateCover(documentId: id, pdfPath: f.path);
          final LibraryDocument document = LibraryDocument(
            id: id,
            title: title,
            fileName: f.name,
            filePath: f.path,
            fileSize: f.size,
            pageCount: 0,
            isFavorite: false,
            importedAt: now,
            coverPath: cover,
            isManaged: true,
          );
          await _repo.insert(document);
          known.add(document);
          added++;
        }
        AppLogger.i(
          'Import: picked ${picked.length}, added $added, duplicates $duplicates',
        );
        return ImportOutcome(
          picked: picked.length,
          added: added,
          duplicates: duplicates,
        );
      });

  void _discardCopy(String path) {
    try {
      final File file = File(path);
      if (file.existsSync()) file.deleteSync();
    } on Object catch (e) {
      AppLogger.w('Import: could not discard duplicate copy $path: $e');
    }
  }
}

/// Manually imports Word documents selected from the system file picker.
/// DOCX files are kept as editable documents; legacy DOC files are stored as-is
/// and are opened externally because the in-app editor only supports DOCX.
class ImportWordDocuments implements UseCase<ImportOutcome, NoParams> {
  const ImportWordDocuments(this._repo, this._import, this._cover);

  final LibraryRepository _repo;
  final PdfImportService _import;
  final PdfCoverService _cover;

  @override
  ResultFuture<ImportOutcome> call(NoParams params) => guard(() async {
        final List<DeviceFile> picked = await _import.pickWordDocs();
        if (picked.isEmpty) {
          return const ImportOutcome(picked: 0, added: 0, duplicates: 0);
        }
        final List<LibraryDocument> known =
            await _repo.watchAll().first;
        final DateTime now = DateTime.now();
        int added = 0;
        int duplicates = 0;
        for (final DeviceFile f in picked) {
          final String title = _titleOf(f.name);
          if (await _hasDuplicateContent(known, f)) {
            duplicates++;
            _discardCopy(f.path);
            continue;
          }
          final String id = _uuid.v4();
          final String? cover = await WordDocumentCoverGenerator.generateCover(
            documentId: id,
            docxPath: f.path,
            coverService: _cover,
          );
          final LibraryDocument document = LibraryDocument(
            id: id,
            title: title,
            fileName: f.name,
            filePath: f.path,
            fileSize: f.size,
            pageCount: 0,
            isFavorite: false,
            importedAt: now,
            coverPath: cover,
            isManaged: true,
          );
          await _repo.insert(document);
          known.add(document);
          added++;
        }
        return ImportOutcome(
          picked: picked.length,
          added: added,
          duplicates: duplicates,
        );
      });

  void _discardCopy(String path) {
    try {
      final File file = File(path);
      if (file.existsSync()) file.deleteSync();
    } on Object catch (e) {
      AppLogger.w('Import Word: could not discard duplicate copy $path: $e');
    }
  }
}

/// Imports one PDF delivered by Android's ACTION_VIEW/ACTION_SEND flow into
/// the same private managed-file pipeline used by the system picker. Existing
/// documents are reused so opening a PDF never creates a duplicate library row.
class ImportIncomingPdf {
  const ImportIncomingPdf(this._repo, this._cover);
  final LibraryRepository _repo;
  final PdfCoverService _cover;
  ResultFuture<LibraryDocument?> call(DeviceFile file) =>
      ImportIncomingDocument(_repo, _cover).call(file, createCover: true);
}
/// Imports an incoming PDF or Word file into the existing Documents table.
class ImportIncomingDocument {
  const ImportIncomingDocument(this._repo, this._cover);
  final LibraryRepository _repo;
  final PdfCoverService _cover;
  ResultFuture<LibraryDocument?> call(DeviceFile file, {bool createCover = false}) => guard(() async {
    final String title = _titleOf(file.name);
    final List<LibraryDocument> known = await _repo.watchAll().first;
    for (final LibraryDocument document in known) {
      if (libraryDedupKey(document.fileName, document.fileSize) !=
          libraryDedupKey(file.name, file.size)) {
        continue;
      }
      if (await _sameFileContent(document.filePath, file.path)) {
        if (document.filePath != file.path) {
          try {
            final File copy = File(file.path);
            if (copy.existsSync()) copy.deleteSync();
          } on Object catch (e) {
            AppLogger.w('Incoming duplicate cleanup failed: $e');
          }
        }
        return document;
      }
    }
    final String id = _uuid.v4();
    final String? cover = createCover ? await _cover.generateCover(documentId: id, pdfPath: file.path) : null;
    final LibraryDocument document = LibraryDocument(id: id, title: title, fileName: title, filePath: file.path, fileSize: file.size, pageCount: 0, isFavorite: false, importedAt: DateTime.now(), coverPath: cover, isManaged: true);
    await _repo.insert(document);
    return document;
  });
}
class ImportIncomingWord {
  const ImportIncomingWord(this._repo, this._cover);
  final LibraryRepository _repo;
  final PdfCoverService _cover;
  ResultFuture<LibraryDocument?> call(DeviceFile file) => ImportIncomingDocument(_repo, _cover).call(file);
}
/// Downloads one selected Drive PDF into app-private cache and indexes it in
/// the same managed-file pipeline as a system-picker import.
class ImportDrivePdf {
  const ImportDrivePdf(this._repo, this._drive, this._cover);

  final LibraryRepository _repo;
  final GoogleDriveService _drive;
  final PdfCoverService _cover;

  ResultFuture<ImportOutcome> call(GoogleDrivePdf pdf) => guard(() async {
        final String title = _titleOf(pdf.name);
        final File cached = await _drive.downloadPdf(pdf);
        final List<LibraryDocument> known =
            await _repo.watchAll().first;
        final DeviceFile candidate = DeviceFile(
          path: cached.path,
          name: pdf.name,
          size: pdf.size > 0 ? pdf.size : await cached.length(),
        );
        if (await _hasDuplicateContent(known, candidate)) {
          try {
            if (await cached.exists()) await cached.delete();
          } on Object catch (e) {
            AppLogger.w('Drive duplicate cleanup failed: $e');
          }
          return const ImportOutcome(picked: 1, added: 0, duplicates: 1);
        }
        final String id = _uuid.v4();
        final String? cover =
            await _cover.generateCover(documentId: id, pdfPath: cached.path);
        await _repo.insert(
          LibraryDocument(
            id: id,
            title: title,
            fileName: pdf.name,
            filePath: cached.path,
            fileSize: pdf.size > 0 ? pdf.size : await cached.length(),
            pageCount: 0,
            isFavorite: false,
            importedAt: DateTime.now(),
            coverPath: cover,
            isManaged: true,
          ),
        );
        return const ImportOutcome(picked: 1, added: 1, duplicates: 0);
      });
}

/// Same import flow as [ImportPdfs], but assigns every newly-imported
/// document to [categoryId] — used by the Admin Panel to build a curated
/// PDF collection (stored as an ordinary library category, so it reuses the
/// existing, already-working document storage/rendering/reader pipeline
/// rather than needing any separate content system).
class AdminImportPdfs {
  const AdminImportPdfs(this._repo, this._import, this._cover);

  final LibraryRepository _repo;
  final PdfImportService _import;
  final PdfCoverService _cover;

  ResultFuture<ImportOutcome> call(String categoryId) => guard(() async {
        final List<DeviceFile> picked = await _import.pickAndImport();
        if (picked.isEmpty) {
          return const ImportOutcome(picked: 0, added: 0, duplicates: 0);
        }
        final List<LibraryDocument> known =
            await _repo.watchAll().first;
        final DateTime now = DateTime.now();
        int added = 0;
        int duplicates = 0;
        for (final DeviceFile f in picked) {
          final String title = _titleOf(f.name);
          if (await _hasDuplicateContent(known, f)) {
            duplicates++;
            _discardCopy(f.path);
            continue;
          }
          final String id = _uuid.v4();
          final String? cover =
              await _cover.generateCover(documentId: id, pdfPath: f.path);
          final LibraryDocument document = LibraryDocument(
            id: id,
            title: title,
            fileName: f.name,
            filePath: f.path,
            fileSize: f.size,
            pageCount: 0,
            isFavorite: false,
            importedAt: now,
            coverPath: cover,
            categoryId: categoryId,
            isManaged: true,
          );
          await _repo.insert(document);
          known.add(document);
          added++;
        }
        return ImportOutcome(
          picked: picked.length,
          added: added,
          duplicates: duplicates,
        );
      });

  void _discardCopy(String path) {
    try {
      final File file = File(path);
      if (file.existsSync()) file.deleteSync();
    } on Object catch (e) {
      AppLogger.w('AdminImport: could not discard duplicate copy $path: $e');
    }
  }
}

/// Deletes a document and all of its associated data (annotations, notes,
/// bookmarks, reading progress). The underlying file is left untouched — it is
/// the user's own file, referenced in place.
class DeleteDocument implements UseCase<void, String> {
  const DeleteDocument(
    this._library,
    this._annotations,
    this._notes,
    this._bookmarks,
    this._progress,
    this._cover,
  );

  final LibraryRepository _library;
  final AnnotationsRepository _annotations;
  final NotesRepository _notes;
  final BookmarksRepository _bookmarks;
  final ReadingProgressRepository _progress;
  final PdfCoverService _cover;

  @override
  ResultFuture<void> call(String documentId) => guard(() async {
        final LibraryDocument? doc = await _library.getById(documentId);
        await _annotations.deleteForDocument(documentId);
        await _notes.deleteForDocument(documentId);
        await _bookmarks.deleteForDocument(documentId);
        await _progress.deleteForDocument(documentId);
        await _library.delete(documentId);
        await _cover.deleteCover(doc?.coverPath);
      });
}

class ToggleFavorite implements UseCase<void, String> {
  const ToggleFavorite(this._repo);
  final LibraryRepository _repo;

  @override
  ResultFuture<void> call(String id) => guard(() => _repo.toggleFavorite(id));
}

class MarkDocumentOpened implements UseCase<void, String> {
  const MarkDocumentOpened(this._repo);
  final LibraryRepository _repo;

  @override
  ResultFuture<void> call(String id) => guard(() => _repo.markOpened(id));
}

class RenameDocumentParams {
  const RenameDocumentParams(this.id, this.title);
  final String id;
  final String title;
}

class RenameDocument implements UseCase<void, RenameDocumentParams> {
  const RenameDocument(this._repo);
  final LibraryRepository _repo;

  @override
  ResultFuture<void> call(RenameDocumentParams params) =>
      guard(() => _repo.rename(params.id, params.title));
}

class AssignCategoryParams {
  const AssignCategoryParams(this.documentId, this.categoryId);
  final String documentId;
  final String? categoryId;
}

class AssignCategory implements UseCase<void, AssignCategoryParams> {
  const AssignCategory(this._repo);
  final LibraryRepository _repo;

  @override
  ResultFuture<void> call(AssignCategoryParams params) =>
      guard(() => _repo.assignCategory(params.documentId, params.categoryId));
}

class CreateCategoryParams {
  const CreateCategoryParams(this.name, this.colorValue);
  final String name;
  final int colorValue;
}

class CreateCategory implements UseCase<void, CreateCategoryParams> {
  const CreateCategory(this._repo);
  final LibraryRepository _repo;

  @override
  ResultFuture<void> call(CreateCategoryParams params) =>
      guard(() => _repo.createCategory(params.name, params.colorValue));
}

class DeleteCategory implements UseCase<void, String> {
  const DeleteCategory(this._repo);
  final LibraryRepository _repo;

  @override
  ResultFuture<void> call(String id) => guard(() => _repo.deleteCategory(id));
}

/// Generates a first-page thumbnail for every PDF library document that doesn't
/// have one yet — specifically, documents imported/discovered *before* the
/// cover-thumbnail feature existed, which otherwise show the gradient+
/// initials placeholder forever. New documents already get a cover at
/// import/discovery time; this only ever needs to touch each older document
/// once, since [LibraryRepository.updateCoverPath] persists the result.
///
/// One failed cover (corrupt file, moved/missing PDF, ...) is skipped and
/// never stops the rest of the backfill.
class BackfillCovers implements UseCase<int, NoParams> {
  const BackfillCovers(this._repo, this._cover);

  final LibraryRepository _repo;
  final PdfCoverService _cover;

  @override
  ResultFuture<int> call(NoParams params) => guard(() async {
        final List<LibraryDocument> all = await _repo.watchAll().first;
        int updated = 0;
        for (final LibraryDocument doc in all) {
          final String? existing = doc.coverPath;
          if (existing != null && existing.isNotEmpty) continue;
          final String? cover = doc.isWord
              ? await WordDocumentCoverGenerator.generateCover(
                  documentId: doc.id,
                  docxPath: doc.filePath,
                  coverService: _cover,
                )
              : await _cover.generateCover(
                  documentId: doc.id,
                  pdfPath: doc.filePath,
                );
          if (cover == null) continue;
          await _repo.updateCoverPath(doc.id, cover);
          updated++;
        }
        if (updated > 0) {
          AppLogger.i('BackfillCovers: generated $updated cover(s)');
        }
        return updated;
      });
}
