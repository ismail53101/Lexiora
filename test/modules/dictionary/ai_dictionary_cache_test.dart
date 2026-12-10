import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lexiora/core/database/app_database.dart';
import 'package:lexiora/modules/dictionary/data/services/ai_dictionary_cache.dart';
import 'package:lexiora/modules/dictionary/domain/entities/word_profile.dart';

void main() {
  late AppDatabase db;
  late AiDictionaryCache cache;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    cache = AiDictionaryCache(db);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'partial PDF translation cache does not overwrite full dictionary AI profile',
    () async {
      await cache.put(const AiWordProfile(
        word: 'polarization',
        englishDefinition: 'division into opposing groups',
        urduMeanings: <String>['قطبیت'],
        partOfSpeech: 'noun',
        synonyms: <String>['division', 'fragmentation'],
        antonyms: <String>['unity'],
        exampleSentence: 'Polarization weakened public debate.',
      ));

      // PDF translation currently saves a deliberately small Urdu-only profile.
      await cache.put(const AiWordProfile(
        word: 'POLARIZATION',
        source: 'ai',
        urduMeanings: <String>['تقسیم'],
      ));

      final AiWordProfile? saved = await cache.get('polarization');
      expect(saved, isNotNull);
      expect(saved!.englishDefinition, 'division into opposing groups');
      expect(saved.partOfSpeech, 'noun');
      expect(saved.synonyms, <String>['division', 'fragmentation']);
      expect(saved.antonyms, <String>['unity']);
      expect(saved.exampleSentence, 'Polarization weakened public debate.');
      expect(saved.urduMeanings, containsAll(<String>['قطبیت', 'تقسیم']));
    },
  );

  test(
    'later full dictionary enrichment fills fields after an earlier partial cache',
    () async {
      await cache.put(const AiWordProfile(
        word: 'sediment-flushing',
        urduMeanings: <String>['تلچھٹ صاف کرنا'],
      ));

      await cache.put(const AiWordProfile(
        word: 'sediment-flushing',
        englishDefinition: 'removing accumulated sediment with flowing water',
        partOfSpeech: 'noun',
        synonyms: <String>['sediment removal'],
      ));

      final AiWordProfile? saved = await cache.get('sediment-flushing');
      expect(saved, isNotNull);
      expect(saved!.urduMeanings, <String>['تلچھٹ صاف کرنا']);
      expect(saved.englishDefinition,
          'removing accumulated sediment with flowing water');
      expect(saved.partOfSpeech, 'noun');
      expect(saved.synonyms, <String>['sediment removal']);
    },
  );
}
