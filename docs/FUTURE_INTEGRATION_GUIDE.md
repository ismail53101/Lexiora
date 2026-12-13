# Sapiora — Future Integration Guide

How to turn a placeholder module in `lib/modules/` into a real feature — or add
a brand-new one — **without editing any existing code**. This is the payoff of
the `FeatureModule` architecture.

> **Worked example, now in the codebase:** the **Dictionary** module
> (`lib/modules/dictionary/`, Phase 2.1) followed exactly the steps below — a
> new table + v2 migration, a domain/data/presentation stack, a `FeatureModule`
> that adds DI + routes + a Home tile, and a `WordAction` registered with the
> core `WordActionRegistry` for reader integration. The only changes to
> pre-existing files were the additive ones this guide prescribes (register the
> table, list the module, declare the asset). Read it as the reference
> implementation for everything below.

---

## The golden path (5 steps)

Suppose we are implementing the **Dictionary** module.

### 1. (If you need storage) add a table + migration

In `core/database/tables.dart` add your table, register it in
`@DriftDatabase(tables: [...])` in `app_database.dart`, bump
`DbConstants.schemaVersion` and add an `onUpgrade` step. Existing tables are
untouched.

```dart
@DataClassName('DictionaryEntryRow')
class DictionaryEntries extends Table {
  TextColumn get id => text()();
  TextColumn get term => text()();
  TextColumn get definition => text()();
  @override Set<Column<Object>> get primaryKey => {id};
}
```

```dart
// app_database.dart
@override int get schemaVersion => 2; // was 1
@override MigrationStrategy get migration => MigrationStrategy(
  onCreate: (m) => m.createAll(),
  onUpgrade: (m, from, to) async {
    if (from < 2) await m.createTable(dictionaryEntries);
  },
);
```

### 2. Domain (pure Dart)

`lib/modules/dictionary/domain/`:

```dart
// entities/dictionary_entry.dart
class DictionaryEntry extends Equatable { /* ... */ }

// repositories/dictionary_repository.dart
abstract interface class DictionaryRepository {
  Future<DictionaryEntry?> lookup(String term);
}

// usecases/lookup_word.dart
class LookupWord implements UseCase<DictionaryEntry?, String> {
  const LookupWord(this._repo);
  final DictionaryRepository _repo;
  @override ResultFuture<DictionaryEntry?> call(String term) =>
      guard(() => _repo.lookup(term));
}
```

### 3. Data (implementation)

`lib/modules/dictionary/data/repositories/dictionary_repository_impl.dart` —
implement `DictionaryRepository` using `AppDatabase` (or a bundled asset, or an
API skill). Only this layer imports infrastructure.

### 4. Presentation

`lib/modules/dictionary/presentation/` — Riverpod providers (resolving the repo
from `sl`), a `DictionaryPage`, and any widgets. Same shape as every feature.

### 5. Wire it up in the module — then register it

This is the shape the shipped `DictionaryModule`
(`lib/modules/dictionary/dictionary_module.dart`) already has — trimmed here to
the parts a new module needs (the real one also wraps the page in
`AdReturnNavigationScope` and sets an `imageAsset` on the tile):

```dart
class DictionaryModule extends FeatureModule {
  @override String get id => 'dictionary';
  @override String get name => 'Dictionary';

  @override
  void registerDependencies(GetIt getIt) {
    getIt.registerLazySingleton<DictionaryRepository>(
      () => DictionaryRepositoryImpl(getIt<DictionaryLocalDataSource>()),
    );
    // Optional: contribute a tap-on-word action (see below).
    getIt<WordActionRegistry>().register(const DefineWordAction());
  }

  @override
  List<RouteBase> routes(GetIt getIt) => <RouteBase>[
        GoRoute(
          path: AppRoutes.dictionary,
          builder: (_, _) => const DictionaryPage(),
        ),
        GoRoute(
          name: AppRoutes.dictionaryWordName,
          path: AppRoutes.dictionaryWordPattern,
          builder: (context, state) => WordDetailsPage(
            wordLower:
                Uri.decodeComponent(state.pathParameters['word'] ?? ''),
          ),
        ),
      ];

  @override
  List<HomeDestination> homeDestinations(GetIt getIt) =>
      const <HomeDestination>[
        HomeDestination(
          id: 'dictionary',
          label: 'Dictionary',
          subtitle: 'Look up words offline',
          icon: Icons.menu_book_outlined,
          routePath: AppRoutes.dictionary,
          order: 10,
        ),
      ];
}
```

Route paths are constants in `lib/app/router/app_routes.dart` (`AppRoutes.*`),
declared by the module that owns them — never inline strings. `DictionaryModule`
is already in `appModules`, so **there is nothing else to change** — DI, routing
and the Home tile activate automatically. If you are adding a *brand-new* module,
the only edit to an existing file is appending your module to the `appModules`
list in `lib/app/di/module_registry.dart`.

---

## Adding a tap-on-word action

The reader exposes a prepared extension point. Implement `WordAction` and
register it (step 5 above):

```dart
class DefineWordAction implements WordAction {
  DefineWordAction(this._lookup);
  final LookupWord _lookup;

  @override String get id => 'dictionary.define';
  @override String get label => 'Define';
  @override IconData get icon => Icons.menu_book_outlined;
  @override int get priority => 10;

  @override
  Future<void> invoke(BuildContext context, WordActionContext ctx) async {
    final result = await _lookup(ctx.word);
    // show a bottom sheet with the definition …
  }
}
```

Because the reader renders its word popup from `WordActionRegistry.actions`,
your action appears automatically. The same pattern serves Translation,
Grammar, Synonyms, Pronunciation and Save-to-Vocabulary.

---

## Checklist

- [ ] Table + migration (only if persisting data)
- [ ] `domain/` entities, repository interface, use cases
- [ ] `data/` repository implementation
- [ ] `presentation/` providers, page(s), widgets
- [ ] Fill in the module's `FeatureModule` (DI + routes + Home tile)
- [ ] New module only: append it to `appModules`
- [ ] `dart run build_runner build` (if you changed Drift), `flutter analyze`, `flutter test`

You never modify another feature to add yours. That is the whole point.
