import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:lexiora/features/home/domain/entities/current_affairs_feed.dart';
import 'package:lexiora/features/home/domain/entities/latest_update.dart';
import 'package:path_provider/path_provider.dart';

/// On-device storage for Current Affairs.
///
/// * A rolling cache keeps the newest [maxPerBucket] stories of every section
///   (National / International x Latest / Opinions). When newer stories arrive
///   the oldest ones fall out, so the screen opens instantly and also works
///   offline.
/// * Favourites are kept until the user removes them.
class CurrentAffairsStore {
  const CurrentAffairsStore();

  static const int maxPerBucket = 30;
  static const String _cacheFile = 'current_affairs_cache_v1.json';
  static const String _favoritesFile = 'current_affairs_favorites_v1.json';

  // ---- identity ----------------------------------------------------------

  /// Stable identity for one article.
  ///
  /// Prefer the article URL over provider IDs: some feeds reuse or omit IDs,
  /// which would make unrelated articles overwrite/remove one another.
  /// Tracking query parameters and fragments are ignored.
  static String identityOf(LatestUpdate story) {
    final String url = (story.articleUrl ?? '').trim();
    if (url.isNotEmpty) {
      final Uri? uri = Uri.tryParse(url);
      if (uri != null && uri.host.isNotEmpty) {
        final String path = uri.path.endsWith('/') && uri.path.length > 1
            ? uri.path.substring(0, uri.path.length - 1)
            : uri.path;
        return 'url:${uri.host.toLowerCase()}$path';
      }
      return 'url:${url.toLowerCase()}';
    }

    final String id = story.id.trim();
    if (id.isNotEmpty) {
      // Include headline/source as a guard against providers that recycle IDs.
      return 'id:$id|${story.source.trim().toLowerCase()}|${story.headline.trim().toLowerCase()}';
    }
    return 'story:${story.source.trim().toLowerCase()}|${story.category.trim().toLowerCase()}|${story.headline.trim().toLowerCase()}';
  }

  static String _section(LatestUpdate story) =>
      story.category.toLowerCase().contains('inter')
          ? 'International'
          : 'National';

  static String _bucketKey(LatestUpdate story) =>
      '${_section(story)}|${story.isOpinion ? 'Opinions' : 'Latest'}';

  static int _time(LatestUpdate story) =>
      story.publishedAt?.millisecondsSinceEpoch ?? 0;

  // ---- json --------------------------------------------------------------

  static Map<String, dynamic> storyToJson(LatestUpdate story) =>
      <String, dynamic>{
        'id': story.id,
        'title': story.headline,
        'source': story.source,
        'category': story.category,
        'feedType': story.feedType,
        'excerpt': story.excerpt,
        'imageUrl': story.imageUrl,
        'articleUrl': story.articleUrl,
        'publishedAt': story.publishedAt?.toUtc().toIso8601String(),
        'aiSummaryAvailable': story.aiSummaryAvailable,
      };

  static List<LatestUpdate> _storiesFromJson(Object? value) {
    if (value is! List) return <LatestUpdate>[];
    // Reuse the feed parser so cached stories look exactly like live ones
    // (including a freshly computed "x min ago" label).
    return CurrentAffairsFeed.fromJson(<String, dynamic>{'national': value})
        .national
        .toList();
  }

  Future<File> _file(String name) async {
    final Directory dir = await getApplicationSupportDirectory();
    // Some Android installs return the application-support path before the
    // directory has been materialized. Reads may still appear to work for an
    // older file, while the first write fails with a path/permission error.
    await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  Future<Object?> _readJson(String name) async {
    try {
      final File file = await _file(name);
      if (!await file.exists()) return null;
      return jsonDecode(await file.readAsString());
    } on Object {
      return null;
    }
  }

  Future<void> _writeJson(String name, Object value) async {
    try {
      final File file = await _file(name);
      final File temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(value), flush: true);
      await temp.rename(file.path);
    } on Object {
      // Feed cache is best effort. Favorites use _writeFavorites below and
      // must report failures rather than pretending a bookmark was persisted.
    }
  }

  /// In-memory copy of the favourites. It is the source of truth while the app
  /// runs, so a bookmark tap never depends on re-reading a file that may be
  /// unreadable/unwritable on a particular device.
  static List<LatestUpdate>? _memoryFavorites;

  Future<File> _fallbackFile() async {
    final Directory dir = await getApplicationDocumentsDirectory();
    await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$_favoritesFile');
  }

  /// Writes [payload] trying several strategies, because overwriting an
  /// existing file fails on some Android devices (the first save works, every
  /// later save/undo throws):
  ///   1. overwrite the file in place,
  ///   2. delete it and create it again,
  ///   3. write to the documents directory instead.
  /// Returns true when at least one strategy persisted the data.
  Future<bool> _writeRobust(String name, String payload) async {
    try {
      final File file = await _file(name);
      try {
        await file.writeAsString(payload, flush: true);
        return true;
      } on Object catch (e) {
        debugPrint('[store] overwrite failed ($name): $e');
      }
      try {
        if (await file.exists()) await file.delete();
        await file.writeAsString(payload, flush: true);
        return true;
      } on Object catch (e) {
        debugPrint('[store] delete+create failed ($name): $e');
      }
    } on Object catch (e) {
      debugPrint('[store] support dir unavailable: $e');
    }

    try {
      final Directory dir = await getApplicationDocumentsDirectory();
      await dir.create(recursive: true);
      final File alt = File('${dir.path}${Platform.pathSeparator}$name');
      await alt.writeAsString(payload, flush: true);
      return true;
    } on Object catch (e) {
      debugPrint('[store] fallback write failed ($name): $e');
    }
    return false;
  }

  Future<bool> _writeFavorites(List<LatestUpdate> favorites) => _writeRobust(
        _favoritesFile,
        jsonEncode(favorites.map(storyToJson).toList()),
      );

  // ---- reading state + saved time ---------------------------------------

  static const String _metaFile = 'current_affairs_meta_v1.json';
  static const int _maxReadIds = 600;
  static StoryMeta? _memoryMeta;

  Future<StoryMeta> loadMeta() async {
    final StoryMeta? inMemory = _memoryMeta;
    if (inMemory != null) return inMemory;
    StoryMeta meta = const StoryMeta();
    final Object? raw = await _readJson(_metaFile);
    if (raw is Map<String, dynamic>) {
      meta = StoryMeta.fromJson(raw);
    } else {
      try {
        final Directory dir = await getApplicationDocumentsDirectory();
        final File alt = File('${dir.path}${Platform.pathSeparator}$_metaFile');
        if (await alt.exists()) {
          final Object? decoded = jsonDecode(await alt.readAsString());
          if (decoded is Map<String, dynamic>) meta = StoryMeta.fromJson(decoded);
        }
      } on Object {
        // nothing stored in the fallback location
      }
    }
    _memoryMeta = meta;
    return meta;
  }

  Future<StoryMeta> saveMeta(StoryMeta meta) async {
    StoryMeta trimmed = meta;
    if (meta.read.length > _maxReadIds) {
      final List<String> keep =
          meta.read.toList().sublist(meta.read.length - _maxReadIds);
      trimmed = StoryMeta(read: keep.toSet(), savedAt: meta.savedAt);
    }
    _memoryMeta = trimmed;
    await _writeRobust(_metaFile, jsonEncode(trimmed.toJson()));
    return trimmed;
  }

  // Serialize favorite read-modify-write operations at the storage boundary,
  // not only in the UI notifier. This also protects any other caller of this
  // store from racing another bookmark tap.
  static Future<void> _favoriteWriteQueue = Future<void>.value();

  // ---- cache -------------------------------------------------------------

  Future<Map<String, List<LatestUpdate>>> _readBuckets() async {
    final Object? raw = await _readJson(_cacheFile);
    final Map<String, List<LatestUpdate>> buckets =
        <String, List<LatestUpdate>>{};
    if (raw is Map<String, dynamic>) {
      final Object? stored = raw['buckets'];
      if (stored is Map<String, dynamic>) {
        stored.forEach((String key, Object? value) {
          buckets[key] = _storiesFromJson(value);
        });
      }
    }
    return buckets;
  }

  CurrentAffairsFeed? _feedFrom(Map<String, List<LatestUpdate>> buckets) {
    List<LatestUpdate> merged(String a, String b) {
      final List<LatestUpdate> list = <LatestUpdate>[
        ...?buckets[a],
        ...?buckets[b],
      ]..sort((LatestUpdate x, LatestUpdate y) => _time(y).compareTo(_time(x)));
      return list;
    }

    final List<LatestUpdate> national =
        merged('National|Latest', 'National|Opinions');
    final List<LatestUpdate> international =
        merged('International|Latest', 'International|Opinions');
    if (national.isEmpty && international.isEmpty) return null;
    return CurrentAffairsFeed(
      national: national,
      international: international,
      opinions: <LatestUpdate>[
        ...national.where((LatestUpdate s) => s.isOpinion),
        ...international.where((LatestUpdate s) => s.isOpinion),
      ],
      fetchedAt: DateTime.now(),
    );
  }

  /// The last saved stories, or null when nothing has been saved yet.
  Future<CurrentAffairsFeed?> load() async => _feedFrom(await _readBuckets());

  /// Adds [incoming] stories to the cache (newest first, de-duplicated, capped
  /// at [maxPerBucket] per section) and returns the resulting feed.
  Future<CurrentAffairsFeed?> merge(Iterable<LatestUpdate> incoming) async {
    final Map<String, List<LatestUpdate>> buckets = await _readBuckets();
    for (final LatestUpdate story in incoming) {
      if (story.headline.trim().isEmpty) continue;
      final List<LatestUpdate> list =
          buckets.putIfAbsent(_bucketKey(story), () => <LatestUpdate>[]);
      final String id = identityOf(story);

      // A refresh can return the same article without an image (for example
      // when an RSS/GNews source temporarily omits its media field). Never
      // let that overwrite an image that was already cached for the article.
      final int existingIndex =
          list.indexWhere((LatestUpdate e) => identityOf(e) == id);
      if (existingIndex >= 0) {
        final LatestUpdate existing = list[existingIndex];
        if (story.imageUrl == null && existing.imageUrl != null) {
          final LatestUpdate preserved = LatestUpdate(
            id: story.id.isNotEmpty ? story.id : existing.id,
            headline: story.headline,
            source: story.source,
            category: story.category,
            relativeTime: story.relativeTime,
            feedType: story.feedType,
            excerpt: story.excerpt,
            imageUrl: existing.imageUrl,
            articleUrl: story.articleUrl ?? existing.articleUrl,
            publishedAt: story.publishedAt ?? existing.publishedAt,
            aiSummaryAvailable:
                story.aiSummaryAvailable || existing.aiSummaryAvailable,
          );
          list.removeAt(existingIndex);
          list.add(preserved);
          continue;
        }
        list.removeAt(existingIndex);
      }
      list.add(story);
    }
    for (final List<LatestUpdate> list in buckets.values) {
      list.sort((LatestUpdate x, LatestUpdate y) => _time(y).compareTo(_time(x)));
      if (list.length > maxPerBucket) {
        list.removeRange(maxPerBucket, list.length);
      }
    }
    await _writeJson(_cacheFile, <String, dynamic>{
      'buckets': buckets.map(
        (String key, List<LatestUpdate> value) => MapEntry<String, dynamic>(
          key,
          value.map(storyToJson).toList(),
        ),
      ),
    });
    return _feedFrom(await _readBuckets());
  }

  // ---- favourites --------------------------------------------------------

  Future<List<LatestUpdate>> loadFavorites() async {
    final List<LatestUpdate>? inMemory = _memoryFavorites;
    if (inMemory != null) return List<LatestUpdate>.of(inMemory);

    List<LatestUpdate> favorites =
        _storiesFromJson(await _readJson(_favoritesFile));
    if (favorites.isEmpty) {
      try {
        final File alt = await _fallbackFile();
        if (await alt.exists()) {
          favorites = _storiesFromJson(jsonDecode(await alt.readAsString()));
        }
      } on Object {
        // ignore: nothing saved in the fallback location
      }
    }
    if (favorites.isEmpty) {
      _memoryFavorites = <LatestUpdate>[];
      return favorites;
    }

    // Backfill an image from the article cache if an older favorite was saved
    // while its live feed temporarily had no image URL.
    final Map<String, List<LatestUpdate>> buckets = await _readBuckets();
    final Map<String, LatestUpdate> cachedById = <String, LatestUpdate>{
      for (final List<LatestUpdate> list in buckets.values)
        for (final LatestUpdate cached in list) identityOf(cached): cached,
    };

    final List<LatestUpdate> filled = favorites.map((LatestUpdate favorite) {
      if (favorite.imageUrl != null) return favorite;
      final LatestUpdate? cached = cachedById[identityOf(favorite)];
      if (cached?.imageUrl == null) return favorite;
      return LatestUpdate(
        id: favorite.id,
        headline: favorite.headline,
        source: favorite.source,
        category: favorite.category,
        relativeTime: favorite.relativeTime,
        feedType: favorite.feedType,
        excerpt: favorite.excerpt,
        imageUrl: cached!.imageUrl,
        articleUrl: favorite.articleUrl ?? cached.articleUrl,
        publishedAt: favorite.publishedAt ?? cached.publishedAt,
        aiSummaryAvailable:
            favorite.aiSummaryAvailable || cached.aiSummaryAvailable,
      );
    }).toList(growable: true);
    _memoryFavorites = List<LatestUpdate>.of(filled);
    return filled;
  }

  /// Saves or removes [story] and returns the updated favourites list.
  ///
  /// The queue lives here as well as in the notifier so every caller gets an
  /// atomic read -> toggle -> write, even if two screens tap at nearly once.
  Future<List<LatestUpdate>> toggleFavorite(LatestUpdate story) {
    final Future<List<LatestUpdate>> operation =
        _favoriteWriteQueue.then((_) async {
      final List<LatestUpdate> favorites = await loadFavorites();
      final String id = identityOf(story);
      final int before = favorites.length;
      favorites.removeWhere((LatestUpdate e) => identityOf(e) == id);

      if (favorites.length == before) {
        LatestUpdate toSave = story;

        // Keep the cached thumbnail when the live feed temporarily omits it.
        if (toSave.imageUrl == null) {
          final Map<String, List<LatestUpdate>> buckets = await _readBuckets();
          for (final List<LatestUpdate> list in buckets.values) {
            for (final LatestUpdate cached in list) {
              if (identityOf(cached) == id && cached.imageUrl != null) {
                toSave = LatestUpdate(
                  id: toSave.id.isNotEmpty ? toSave.id : cached.id,
                  headline: toSave.headline,
                  source: toSave.source,
                  category: toSave.category,
                  relativeTime: toSave.relativeTime,
                  feedType: toSave.feedType,
                  excerpt: toSave.excerpt,
                  imageUrl: cached.imageUrl,
                  articleUrl: toSave.articleUrl ?? cached.articleUrl,
                  publishedAt: toSave.publishedAt ?? cached.publishedAt,
                  aiSummaryAvailable:
                      toSave.aiSummaryAvailable || cached.aiSummaryAvailable,
                );
                break;
              }
            }
          }
        }
        favorites.insert(0, toSave);
      }

      // The in-memory list is updated first so the UI always reflects the tap
      // (multiple saves + undo work in this session). If every disk strategy
      // failed we still report it through debugPrint; the next successful
      // write persists the full list again.
      _memoryFavorites = List<LatestUpdate>.of(favorites);
      final bool persisted = await _writeFavorites(favorites);
      if (!persisted) {
        debugPrint('[favorites] could not persist favourites to disk');
      }
      return favorites;
    });

    // A failed operation must not poison the queue; the caller still receives
    // its own error and can show an error state.
    _favoriteWriteQueue = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }
}


/// Which stories the user opened, and when each favourite was saved.
/// Keys are [CurrentAffairsStore.identityOf] values.
class StoryMeta {
  const StoryMeta({
    this.read = const <String>{},
    this.savedAt = const <String, int>{},
  });

  /// Insertion-ordered (oldest first) so the oldest ids can be trimmed.
  final Set<String> read;

  /// identity -> milliseconds since epoch.
  final Map<String, int> savedAt;

  bool isRead(String id) => read.contains(id);

  DateTime? savedTime(String id) {
    final int? ms = savedAt[id];
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  StoryMeta markRead(String id) => StoryMeta(
        read: <String>{...read.where((String e) => e != id), id},
        savedAt: savedAt,
      );

  StoryMeta withSaved(String id, bool saved) {
    final Map<String, int> next = Map<String, int>.of(savedAt);
    if (saved) {
      next[id] = DateTime.now().millisecondsSinceEpoch;
    } else {
      next.remove(id);
    }
    return StoryMeta(read: read, savedAt: next);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'read': read.toList(),
        'savedAt': savedAt,
      };

  factory StoryMeta.fromJson(Map<String, dynamic> json) {
    final Object? r = json['read'];
    final Object? s = json['savedAt'];
    return StoryMeta(
      read: r is List
          ? <String>{for (final Object? e in r) e.toString()}
          : <String>{},
      savedAt: s is Map
          ? <String, int>{
              for (final MapEntry<dynamic, dynamic> e in s.entries)
                if (e.value is num) e.key.toString(): (e.value as num).toInt(),
            }
          : <String, int>{},
    );
  }
}
