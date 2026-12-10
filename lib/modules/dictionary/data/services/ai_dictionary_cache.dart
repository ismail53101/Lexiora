import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:lexiora/core/database/app_database.dart';
import 'package:lexiora/core/database/tables.dart';
import 'package:lexiora/modules/dictionary/domain/entities/word_profile.dart';

/// Persistent on-device cache for successful AI dictionary lookups.
///
/// Cached profiles use the existing Settings key/value table, so no schema
/// migration is required. The cache survives app restarts.
class AiDictionaryCache {
  AiDictionaryCache(this._db);

  final AppDatabase _db;

  static const String _prefix = 'ai_dictionary_cache_v2:';

  String _key(String wordLower) => '$_prefix$wordLower';

  Future<AiWordProfile?> get(String word) async {
    final String wordLower = word.trim().toLowerCase();
    if (wordLower.isEmpty) return null;

    final SettingRow? row = await (_db.select(_db.settings)
          ..where((Settings table) => table.key.equals(_key(wordLower))))
        .getSingleOrNull();

    if (row == null || row.value.trim().isEmpty) return null;

    try {
      final Object? decoded = jsonDecode(row.value);
      if (decoded is! Map<String, dynamic>) return null;

      final AiWordProfile profile = AiWordProfile.fromJson(decoded);
      if (profile.word.trim().toLowerCase() != wordLower ||
          !profile.hasContent) {
        return null;
      }
      return profile;
    } on Object {
      return null;
    }
  }

  /// Saves an AI result without discarding fields cached by another feature.
  ///
  /// Dictionary enrichment can cache a complete profile while PDF translation
  /// may later cache only Urdu meanings for the same word. Merge inside a
  /// database transaction so the partial write cannot replace the richer
  /// profile (or race another cache write).
  Future<void> put(AiWordProfile profile) async {
    final String wordLower = profile.word.trim().toLowerCase();
    if (wordLower.isEmpty || !profile.hasContent) return;

    await _db.transaction(() async {
      final String key = _key(wordLower);
      final SettingRow? existingRow = await (_db.select(_db.settings)
            ..where((Settings table) => table.key.equals(key)))
          .getSingleOrNull();

      AiWordProfile toStore = profile;
      if (existingRow != null && existingRow.value.trim().isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(existingRow.value);
          if (decoded is Map<String, dynamic>) {
            final AiWordProfile existing = AiWordProfile.fromJson(decoded);
            if (existing.word.trim().toLowerCase() == wordLower) {
              toStore = existing.mergeMissing(profile);
            }
          }
        } on Object {
          // A corrupt old cache entry should not prevent a fresh valid result
          // from being saved.
        }
      }

      final Map<String, dynamic> json = toStore.toJson();
      json['cacheVersion'] = 1;

      await _db.into(_db.settings).insert(
            SettingsCompanion.insert(
              key: key,
              value: jsonEncode(json),
            ),
            mode: InsertMode.insertOrReplace,
          );
    });
  }
}
