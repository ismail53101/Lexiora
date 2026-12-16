import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:lexiora/app/router/app_routes.dart';
import 'package:lexiora/core/services/permission_service.dart';
import 'package:lexiora/core/usecase/usecase.dart';
import 'package:lexiora/core/utils/result.dart';
import 'package:lexiora/core/widgets/empty_state.dart';
import 'package:lexiora/features/library/domain/entities/category.dart';
import 'package:lexiora/features/library/domain/entities/library_document.dart';
import 'package:lexiora/features/library/domain/usecases/library_usecases.dart';
import 'package:lexiora/features/library/presentation/providers/library_providers.dart';
import 'package:lexiora/features/library/presentation/widgets/document_card.dart';
import 'package:lexiora/features/library/presentation/widgets/file_type_icon.dart';

/// Ways to order the library.
enum LibrarySort { name, importDate, lastOpened, fileSize }

extension on LibrarySort {
  String get label => switch (this) {
        LibrarySort.name => 'Name (A–Z)',
        LibrarySort.importDate => 'Date added',
        LibrarySort.lastOpened => 'Last opened',
        LibrarySort.fileSize => 'File size',
      };
}

/// The Library screen: an adaptive grid of every PDF on the device, with
/// search, sort and category filtering.
///
/// Discovery is fully automatic — there is no import or "find files" button.
/// On open (and on pull-to-refresh) Lexiora scans the device and lists every supported PDF and Word document, referencing each file in place. The one prerequisite on Android 11+ is
/// the one-time "All files access" grant, surfaced as a permission state.
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> with WidgetsBindingObserver {
  String? _categoryId;
  bool _scanning = false;
  bool _importing = false;
  bool _accessDenied = true;
  bool _permissionChecking = true;
  bool _searching = false;
  String _query = '';
  LibrarySort _sort = LibrarySort.importDate;
  bool _showDocx = false;
  bool _showFavorites = false;
  Timer? _libraryNoticeTimer;
  String? _libraryNotice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeLibrary();
      // Fire-and-forget: fills in thumbnails for documents imported before
      // the cover feature existed. Silent by design — it's a one-time
      // catch-up, not something the user needs to see happen.
      unawaited(ref.read(backfillCoversProvider).call(const NoParams()));
    });
  }

  @override
  void dispose() {
    _libraryNoticeTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Shows a compact, non-layout-shifting success notice at the top of the
  /// Library content. Routine scans never call this; only newly added files do.
  void _showLibraryNotice(String message) {
    _libraryNoticeTimer?.cancel();
    setState(() => _libraryNotice = message);
    _libraryNoticeTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _libraryNotice = null);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // Android 11+ returns from the All Files Access Settings screen here.
      // Re-check native permission state and scan immediately after the grant.
      unawaited(_autoDiscover());
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<LibraryDocument>> documents = _showFavorites
        ? ref.watch(favoriteDocumentsProvider)
        : _categoryId == null
            ? ref.watch(allDocumentsProvider)
            : ref.watch(documentsByCategoryProvider(_categoryId!));
    final AsyncValue<List<Category>> categories = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search library',
                  border: InputBorder.none,
                ),
                onChanged: (String v) => setState(() => _query = v),
              )
            : Text(_showFavorites ? 'Saved documents' : 'Library'),
        actions: [
          IconButton(
            icon: Icon(_showFavorites ? Icons.bookmarks : Icons.bookmarks_outlined),
            tooltip: _showFavorites ? 'Show all documents' : 'Saved documents',
            onPressed: () => setState(() {
              _showFavorites = !_showFavorites;
              _categoryId = null;
              _query = '';
              _searching = false;
            }),
          ),
          IconButton(
            icon: Icon(_searching ? Icons.close : Icons.search),
            tooltip: _searching ? 'Close search' : 'Search',
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) _query = '';
            }),
          ),
          PopupMenuButton<LibrarySort>(
            icon: const Icon(Icons.sort),
            tooltip: 'Sort',
            initialValue: _sort,
            onSelected: (LibrarySort s) => setState(() => _sort = s),
            itemBuilder: (BuildContext context) => LibrarySort.values
                .map((LibrarySort s) => PopupMenuItem<LibrarySort>(
                      value: s,
                      child: Text(s.label),
                    ))
                .toList(),
          ),
          if (_scanning)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
              onPressed: () => _autoDiscover(),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => context.push(AppRoutes.settings),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importing ? null : (_showDocx ? _importWord : _import),
        icon: _importing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.file_upload_outlined),
        label: Text(_importing ? 'Importing…' : (_showDocx ? 'Add Word' : 'Add PDF')),
      ),
      body: Stack(
        children: [
          Column(
            children: [
          if (!_showFavorites) categories.maybeWhen(
            data: (List<Category> cats) => _CategoryBar(
              categories: cats,
              selectedId: _categoryId,
              onSelected: (String? id) => setState(() => _categoryId = id),
            ),
            orElse: () => const SizedBox.shrink(),
          ),
          documents.maybeWhen(
            data: (List<LibraryDocument> docs) {
              final List<LibraryDocument> visible = _applyView(docs);
              final int pdfCount = visible.where((LibraryDocument d) => !d.isWord).length;
              final int wordCount = visible.where((LibraryDocument d) => d.isWord).length;
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: _libraryTypeTabs(context, pdfCount, wordCount),
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
          Expanded(
            child: _permissionChecking
                ? const Center(child: CircularProgressIndicator())
                : _accessDenied
                    ? _accessState()
                    : documents.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (Object e, _) =>
                        Center(child: Text('Error: $e')),
                    data: (List<LibraryDocument> docs) {
                      final List<LibraryDocument> visible = _applyView(docs);
                      final List<LibraryDocument> pdfs = visible.where((LibraryDocument d) => !d.isWord).toList();
                      final List<LibraryDocument> wordDocs = visible.where((LibraryDocument d) => d.isWord).toList();
                      final List<LibraryDocument> selected = _showDocx ? wordDocs : pdfs;
                      return RefreshIndicator(
                        onRefresh: _autoDiscover,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                          children: [
                            const SizedBox(height: 8),
                            if (selected.isEmpty)
                              _emptyScrollable(_emptyContent())
                            else
                              _documentSection(
                                context,
                                _showDocx ? 'Word files' : 'PDF files',
                                _showDocx,
                                selected,
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
            ],
          ),
          if (_libraryNotice != null)
            Positioned(
              top: 8,
              left: 16,
              right: 16,
              child: IgnorePointer(
                child: AnimatedSlide(
                  offset: Offset.zero,
                  duration: const Duration(milliseconds: 180),
                  child: AnimatedOpacity(
                    opacity: 1,
                    duration: const Duration(milliseconds: 180),
                    child: Material(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      elevation: 2,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle_outline, size: 17,
                                color: Theme.of(context).colorScheme.onSecondaryContainer),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _libraryNotice!,
                                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.onSecondaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _libraryTypeTabs(BuildContext context, int pdfCount, int docxCount) {
    return SegmentedButton<bool>(
      segments: <ButtonSegment<bool>>[
        ButtonSegment<bool>(
          value: false,
          icon: const FileTypeIcon(isWord: false, size: 23),
          label: Text('PDF files  ($pdfCount)'),
        ),
        ButtonSegment<bool>(
          value: true,
          icon: const FileTypeIcon(isWord: true, size: 23),
          label: Text('Word  ($docxCount)'),
        ),
      ],
      selected: <bool>{_showDocx},
      onSelectionChanged: (Set<bool> value) {
        setState(() => _showDocx = value.first);
      },
      showSelectedIcon: false,
    );
  }

  Widget _documentSection(BuildContext context, String title, bool isWord, List<LibraryDocument> documents) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 10),
        child: Row(
          children: [
            FileTypeIcon(isWord: isWord, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (_showDocx)
              OutlinedButton.icon(
                onPressed: _importing ? null : _createBlankAssignment,
                icon: const Icon(Icons.note_add_outlined, size: 18),
                label: const Text('New Assignment'),
              ),
          ],
        ),
      ),
      GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 200, childAspectRatio: 0.60, crossAxisSpacing: 16, mainAxisSpacing: 16), itemCount: documents.length, itemBuilder: (BuildContext context, int i) { final LibraryDocument doc = documents[i]; return DocumentCard(document: doc, onOpen: () => doc.isWord ? context.push(AppRoutes.wordEditorFor(doc.id)) : context.push(AppRoutes.reader(doc.id)), onAction: (DocumentCardAction a) => _onAction(a, doc)); }),
    ]);
  }
  List<LibraryDocument> _applyView(List<LibraryDocument> docs) {
    final String q = _query.trim().toLowerCase();
    final List<LibraryDocument> filtered = q.isEmpty
        ? List<LibraryDocument>.of(docs)
        : docs
            .where((LibraryDocument d) => d.title.toLowerCase().contains(q))
            .toList();
    filtered.sort((LibraryDocument a, LibraryDocument b) {
      switch (_sort) {
        case LibrarySort.name:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case LibrarySort.importDate:
          return b.importedAt.compareTo(a.importedAt);
        case LibrarySort.fileSize:
          return b.fileSize.compareTo(a.fileSize);
        case LibrarySort.lastOpened:
          final DateTime a0 =
              a.lastOpenedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final DateTime b0 =
              b.lastOpenedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return b0.compareTo(a0);
      }
    });
    return filtered;
  }

  /// Wraps empty-state content so pull-to-refresh still works when the grid has
  /// no items.
  Widget _emptyScrollable(Widget child) => LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) =>
            ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: child,
            ),
          ],
        ),
      );

  Widget _emptyContent() {
    if (_showFavorites) {
      return const EmptyState(
        icon: Icons.bookmarks_outlined,
        title: 'No saved documents',
        message: 'Use the three-dot menu on any PDF or Word card and choose Favorite to save it here.',
      );
    }
    if (_query.isNotEmpty) {
      return EmptyState(
        icon: Icons.search_off,
        title: 'No matches',
        message: 'No documents match "$_query".',
      );
    }
    if (_categoryId != null) {
      return const EmptyState(
        icon: Icons.folder_outlined,
        title: 'Nothing in this category yet',
        message: 'Assign documents to this category to see them here.',
      );
    }
    return EmptyState(
      icon: Icons.menu_book_outlined,
      title: 'No documents found',
      message: 'DarsNexa didn’t find any supported files on this device yet. Add PDFs or DOCX files '
          '(for example to Downloads or Documents) and pull down to refresh, or '
          'use the file picker to add files yourself.',
      action: Wrap(
        spacing: 12,
        alignment: WrapAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: _scanning ? null : () => _autoDiscover(),
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh'),
          ),
          FilledButton.icon(
            onPressed: _importing ? null : _import,
            icon: const Icon(Icons.file_upload_outlined),
            label: const Text('Import PDF'),
          ),
        ],
      ),
    );
  }

  Widget _accessState() {
    return EmptyState(
      icon: Icons.folder_off_outlined,
      title: 'Allow access to your files',
      message: 'DarsNexa lists PDFs from your device only after you grant '
          'the one-time PDF/storage access. Nothing is uploaded and your files '
          'stay on your phone. Grant access once and your PDFs can appear here '
          'automatically or be added with the PDF picker.',
      action: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.icon(
            onPressed: _scanning ? null : () => _autoDiscover(),
            icon: const Icon(Icons.verified_user_outlined),
            label: const Text('Grant access'),
          ),
          TextButton(
            onPressed: () =>
                ref.read(permissionServiceProvider).openSystemSettings(),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
  }

  /// Ensures storage access, then scans the device and indexes any PDFs not yet
  /// in the library. Runs automatically on open and on pull-to-refresh.
  Future<void> _initializeLibrary() async {
    final PermissionService perm = ref.read(permissionServiceProvider);
    final bool granted = await perm.isGrantedForDiscovery();
    if (!mounted) return;

    if (granted) {
      // Keep the permission gate hidden while the existing grant is being
      // verified. This prevents the "Allow access" screen from flashing
      // every time the Library is opened.
      setState(() {
        _permissionChecking = false;
        _accessDenied = false;
      });
      await _autoDiscover(initial: true);
      return;
    }

    setState(() {
      _permissionChecking = false;
      _accessDenied = true;
    });
    await _autoDiscover(initial: true);
  }

  Future<void> _autoDiscover({bool initial = false}) async {
    if (_scanning) return;
    final PermissionService perm = ref.read(permissionServiceProvider);
    setState(() => _scanning = true);

    // The one-time grant is requested by the startup/access flow. When the
    // Library opens afterward, inspect the existing state instead of invoking
    // Android's permission screen a second time.
    final bool alreadyGranted = await perm.isGrantedForDiscovery();
    final StorageAccessStatus status = alreadyGranted
        ? StorageAccessStatus.granted
        : await perm.requestForDiscovery();
    if (!mounted) return;

    if (status != StorageAccessStatus.granted) {
      setState(() {
        _scanning = false;
        _accessDenied = true;
      });
      if (!initial && status == StorageAccessStatus.permanentlyDenied) {
        _showLibraryNotice('Enable “All files access” in Settings to see your PDFs.');
      }
      return;
    }

    final Result<DiscoveryOutcome> result =
        await ref.read(autoDiscoverProvider).call(const NoParams());
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _accessDenied = false;
    });
    result.fold(
      (failure) => _showLibraryNotice('Scan failed: ${failure.message}'),
      (DiscoveryOutcome o) {
        // Auto-discovery indexes files before rendering covers so scanning
        // stays responsive. Run the cover backfill after every successful scan
        // so PDFs saved outside the app (for example Word Editor > Save As PDF)
        // receive a real first-page thumbnail without requiring a Library reopen.
        unawaited(_backfillMissingCovers());
        // Keep routine scans silent. Only notify when discovery actually
        // adds files; this avoids a persistent-looking "up to date" toast
        // interrupting the Library screen during resume or manual refresh.
        if (initial || o.added == 0) return;
        _showLibraryNotice(
          'Added ${o.added} new file${o.added == 1 ? '' : 's'}',
        );
      },
    );
  }

  /// Generates first-page covers for any documents added by discovery.
  /// The repository emits an update when each cover path is persisted, so
  /// visible cards replace their placeholder automatically.
  Future<void> _backfillMissingCovers() async {
    await ref.read(backfillCoversProvider).call(const NoParams());
  }

  /// Manual import via the system file picker (one or several PDFs). Imported
  /// files appear in the library immediately (the list is stream-backed);
  /// duplicates of already-known files are skipped.
  Future<void> _import() async {

    // The Library is intentionally permission-gated. Even the manual picker
    // must not add a PDF before the user has granted PDF/storage access.
    final PermissionService perm = ref.read(permissionServiceProvider);
    final bool granted = await perm.isGrantedForDiscovery();
    if (!granted) {
      await _autoDiscover();
      return;
    }

    setState(() => _importing = true);
    final Result<ImportOutcome> result =
        await ref.read(importPdfsProvider).call(const NoParams());
    if (!mounted) return;
    setState(() => _importing = false);
    result.fold(
      (failure) => _showLibraryNotice('Import failed: ${failure.message}'),
      (ImportOutcome o) {
        if (o.picked == 0) return; // user cancelled the picker
        final String msg;
        if (o.added > 0 && o.duplicates > 0) {
          msg = 'Imported ${o.added} PDF${o.added == 1 ? '' : 's'} '
              '· skipped ${o.duplicates} already in your library';
        } else if (o.added > 0) {
          msg = 'Imported ${o.added} PDF${o.added == 1 ? '' : 's'}';
        } else {
          msg = o.duplicates == 1
              ? 'That PDF is already in your library'
              : 'Those PDFs are already in your library';
        }
        if (o.added > 0) _showLibraryNotice(msg);
      },
    );
  }

  Future<void> _createBlankAssignment() async {
    final TextEditingController nameController =
        TextEditingController(text: 'New Assignment');
    final String? title = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('New Word assignment'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Assignment name',
            hintText: 'e.g. English Pedagogy Assignment',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final String value = nameController.text.trim();
              if (value.isNotEmpty) {
                Navigator.of(dialogContext).pop(value);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (title == null || title.trim().isEmpty || !mounted) return;

    try {
      setState(() => _importing = true);
      final Directory directory = await getApplicationDocumentsDirectory();
      final String safeBase = title.trim().replaceAll(
        RegExp(r'[\\/:*?"<>|]'),
        '_',
      );
      final String filePath =
          directory.path + '/' + safeBase + '-' +
          DateTime.now().millisecondsSinceEpoch.toString() + '.docx';

      final String documentXml =
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:body><w:p><w:r><w:rPr><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr><w:t></w:t></w:r></w:p>'
          '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
          '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/>'
          '</w:sectPr></w:body></w:document>';
      const String contentTypes =
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
          '</Types>';
      const String rootRels =
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
          '</Relationships>';

      final Archive archive = Archive()
        ..addFile(ArchiveFile(
          '[Content_Types].xml',
          contentTypes.length,
          Uint8List.fromList(utf8.encode(contentTypes)),
        ))
        ..addFile(ArchiveFile(
          '_rels/.rels',
          rootRels.length,
          Uint8List.fromList(utf8.encode(rootRels)),
        ))
        ..addFile(ArchiveFile(
          'word/document.xml',
          documentXml.length,
          Uint8List.fromList(utf8.encode(documentXml)),
        ));

      await File(filePath).writeAsBytes(ZipEncoder().encode(archive));
      final File file = File(filePath);
      final LibraryDocument document = LibraryDocument(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: safeBase,
        fileName: safeBase + '.docx',
        filePath: filePath,
        fileSize: await file.length(),
        pageCount: 1,
        isFavorite: false,
        importedAt: DateTime.now(),
        isManaged: true,
      );
      await ref.read(libraryRepositoryProvider).insert(document);
      // Generate the same real first-page preview used for imported DOCX files.
      await ref.read(backfillCoversProvider).call(const NoParams());
      if (!mounted) return;
      setState(() => _importing = false);
      await context.push(AppRoutes.wordEditorFor(document.id));
    } on Object catch (error) {
      if (mounted) {
        setState(() => _importing = false);
        _showLibraryNotice('Could not create assignment: $error');
      }
    }
  }

  Future<void> _importWord() async {
    final PermissionService perm = ref.read(permissionServiceProvider);
    final bool granted = await perm.isGrantedForDiscovery();
    if (!granted) {
      await _autoDiscover();
      return;
    }
    setState(() => _importing = true);
    final Result<ImportOutcome> result =
        await ref.read(importWordDocumentsProvider).call(const NoParams());
    if (!mounted) return;
    setState(() => _importing = false);
    result.fold(
      (failure) => _showLibraryNotice('Word import failed: ${failure.message}'),
      (ImportOutcome o) {
        if (o.picked == 0) return;
        final String message = o.added > 0
            ? 'Added ${o.added} Word file${o.added == 1 ? '' : 's'}'
                '${o.duplicates > 0 ? ' · skipped ${o.duplicates} duplicate${o.duplicates == 1 ? '' : 's'}' : ''}'
            : 'Those Word files are already in your library';
        if (o.added > 0) _showLibraryNotice(message);
      },
    );
  }

  Future<void> _onAction(DocumentCardAction action, LibraryDocument doc) async {
    switch (action) {
      case DocumentCardAction.favorite:
        await ref.read(toggleFavoriteProvider).call(doc.id);
      case DocumentCardAction.rename:
        await _rename(doc);
      case DocumentCardAction.delete:
        await _confirmDelete(doc);
    }
  }

  Future<void> _rename(LibraryDocument doc) async {
    final TextEditingController controller =
        TextEditingController(text: doc.title);
    final String? newTitle = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Rename document'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Title'),
          onSubmitted: (String v) => Navigator.of(context).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newTitle == null || newTitle.isEmpty || !mounted) return;
    await ref
        .read(renameDocumentProvider)
        .call(RenameDocumentParams(doc.id, newTitle));
  }

  Future<void> _confirmDelete(LibraryDocument doc) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Remove from library?'),
        content: Text(
          '"${doc.title}" will be removed from your library along with its '
          'highlights, notes and bookmarks. The original PDF file on your '
          'device is not deleted, so it may reappear on the next scan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final Result<void> result =
        await ref.read(deleteDocumentProvider).call(doc.id);
    result.fold(
      (failure) => _showLibraryNotice('Remove failed: ${failure.message}'),
      (_) => _showLibraryNotice('Removed from library'),
    );
  }
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.categories,
    required this.selectedId,
    required this.onSelected,
  });

  final List<Category> categories;
  final String? selectedId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: const Text('All'),
              selected: selectedId == null,
              onSelected: (_) => onSelected(null),
            ),
          ),
          ...categories.map(
            (Category c) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(c.name),
                selected: selectedId == c.id,
                avatar: CircleAvatar(
                  backgroundColor: Color(c.colorValue),
                  radius: 8,
                ),
                onSelected: (_) => onSelected(c.id),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
