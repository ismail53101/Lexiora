import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lexiora/app/di/injector.dart';
import 'package:lexiora/features/home/data/current_affairs_repository.dart';
import 'package:lexiora/features/home/data/current_affairs_store.dart';
import 'package:lexiora/features/home/domain/entities/current_affairs_feed.dart';
import 'package:lexiora/features/home/domain/entities/latest_update.dart';

final currentAffairsRepositoryProvider = Provider<CurrentAffairsRepository>(
  (ref) => sl<CurrentAffairsRepository>(),
);

/// Stale-while-revalidate feed:
///  1. emits the stories saved on the device immediately (no loading spinner,
///     works offline), then
///  2. fetches fresh stories, merges them into the saved ones and emits again.
/// If the refresh fails the saved stories simply stay on screen.
final currentAffairsProvider = StreamProvider<CurrentAffairsFeed?>((ref) async* {
  final CurrentAffairsRepository repository =
      ref.read(currentAffairsRepositoryProvider);

  CurrentAffairsFeed? shown;
  try {
    shown = await repository.loadCached();
  } on Object {
    shown = null;
  }
  if (shown != null) yield shown;

  try {
    yield await repository.fetchLatest();
  } on Object {
    // Offline or endpoint down: keep what is already shown. With nothing saved
    // the Home card falls back to its local sample content.
    if (shown == null) yield null;
  }
});

final currentAffairsStoreProvider = Provider<CurrentAffairsStore>(
  (ref) => const CurrentAffairsStore(),
);

/// Articles the user bookmarked to study later. Stored on the device.
class FavoriteStoriesNotifier extends AsyncNotifier<List<LatestUpdate>> {
  // File-backed read/modify/write operations must run one at a time. Without
  // this queue, two quick taps can both read the same old favorites list and
  // the last write can overwrite the other article's bookmark.
  Future<void> _toggleQueue = Future<void>.value();

  @override
  Future<List<LatestUpdate>> build() {
    return ref.read(currentAffairsStoreProvider).loadFavorites();
  }

  Future<void> toggle(LatestUpdate story) {
    final Future<void> operation = _toggleQueue.then((_) async {
      final List<LatestUpdate> next =
          await ref.read(currentAffairsStoreProvider).toggleFavorite(story);
      state = AsyncData<List<LatestUpdate>>(next);

      // Remember when it was saved (shown on the Saved screen). Never let a
      // problem here turn a successful bookmark into an error.
      try {
        final String id = CurrentAffairsStore.identityOf(story);
        final bool nowSaved =
            next.any((LatestUpdate e) => CurrentAffairsStore.identityOf(e) == id);
        await ref.read(storyMetaProvider.notifier).noteSaved(story, nowSaved);
      } on Object {
        // ignore
      }
    });

    // Keep the queue usable after an individual storage failure, while still
    // returning that failure to the caller.
    _toggleQueue = operation.catchError((Object _) {});
    return operation;
  }
}

final favoriteStoriesProvider =
    AsyncNotifierProvider<FavoriteStoriesNotifier, List<LatestUpdate>>(
  FavoriteStoriesNotifier.new,
);


/// Read marks + "saved at" times. Stored on the device.
class StoryMetaNotifier extends AsyncNotifier<StoryMeta> {
  @override
  Future<StoryMeta> build() => ref.read(currentAffairsStoreProvider).loadMeta();

  Future<void> markRead(LatestUpdate story) async {
    final StoryMeta current = state.value ??
        await ref.read(currentAffairsStoreProvider).loadMeta();
    final String id = CurrentAffairsStore.identityOf(story);
    if (current.isRead(id)) return;
    state = AsyncData<StoryMeta>(current.markRead(id));
    await ref.read(currentAffairsStoreProvider).saveMeta(state.value!);
  }

  Future<void> noteSaved(LatestUpdate story, bool saved) async {
    final StoryMeta current = state.value ??
        await ref.read(currentAffairsStoreProvider).loadMeta();
    final String id = CurrentAffairsStore.identityOf(story);
    state = AsyncData<StoryMeta>(current.withSaved(id, saved));
    await ref.read(currentAffairsStoreProvider).saveMeta(state.value!);
  }
}

final storyMetaProvider =
    AsyncNotifierProvider<StoryMetaNotifier, StoryMeta>(StoryMetaNotifier.new);
