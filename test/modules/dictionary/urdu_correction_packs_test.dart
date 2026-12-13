import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the hand-curated packs that correct wrong Urdu glosses in the
/// generated dictionary data. Each pack must be complete (Urdu script only,
/// definition and synonyms present) and must keep the corrected sense.
void main() {
  const List<String> packs = <String>[
    'assets/dictionary/zzz_vocabulary_core_urdu.json',
    'assets/dictionary/zzzz_wrong_urdu_fixes.json',
    'assets/dictionary/zzzz_wrong_urdu_fixes_batch2.json',
    'assets/dictionary/zzzz_wrong_urdu_fixes_batch3.json',
    'assets/dictionary/zzzz_wrong_urdu_fixes_batch4.json',
    'assets/dictionary/zzzz_wrong_urdu_fixes_batch5.json',
    'assets/dictionary/zzzz_wrong_urdu_fixes_batch6.json',
  ];

  final RegExp urduScript = RegExp(r'[\u0600-\u06FF]');
  final RegExp latin = RegExp('[A-Za-z]');

  for (final String path in packs) {
    test('$path carries complete Urdu-script entries', () {
      expect(File(path).existsSync(), isTrue, reason: '$path is missing');
      final List<dynamic> entries =
          jsonDecode(File(path).readAsStringSync()) as List<dynamic>;
      expect(entries, isNotEmpty);

      final Set<String> seen = <String>{};
      for (final dynamic raw in entries) {
        final Map<String, dynamic> e = raw as Map<String, dynamic>;
        final String word = (e['word'] as String).trim().toLowerCase();
        expect(word, isNotEmpty);
        expect(seen.add(word), isTrue, reason: 'duplicate "$word"');
        expect(word.endsWith('.'), isFalse, reason: '"$word" has a trailing dot');
        expect((e['englishDefinition'] as String? ?? '').trim(), isNotEmpty,
            reason: '"$word" has no English definition');
        expect((e['synonyms'] as List<dynamic>?) ?? const <dynamic>[],
            isNotEmpty,
            reason: '"$word" has no synonyms');

        final Object? usage = e['usage'];
        if (usage != null) {
          expect(usage, isA<Map<String, dynamic>>(),
              reason: '"$word" usage is not an object');
          final Object? english = (usage as Map<String, dynamic>)['english'];
          expect((english as String? ?? '').trim(), isNotEmpty,
              reason: '"$word" usage has no English sentence');
        }

        final List<dynamic> meanings =
            (e['urduMeanings'] as List<dynamic>?) ?? const <dynamic>[];
        expect(meanings, isNotEmpty, reason: '"$word" has no Urdu meaning');
        for (final dynamic m in meanings) {
          expect(urduScript.hasMatch(m as String), isTrue,
              reason: '"$word" Urdu is not Urdu script: $m');
          expect(latin.hasMatch(m), isFalse,
              reason: '"$word" Urdu contains Latin text: $m');
        }
      }
    });
  }

  test('wrong Urdu glosses stay corrected', () {    final Map<String, String> expected = <String, String>{
      'clue': 'سراغ',
      'colon': 'بڑی آنت',
      'presidency': 'صدارت',
      'management': 'انتظام',
      'punctuality': 'وقت کی پابندی',
      'marble': 'سنگِ مرمر',
      'attacking': 'حملہ آور',
      'humorist': 'مزاح نگار',
      'kidnap': 'اغوا',
      'spear': 'نیزہ',
      'trachea': 'سانس کی نالی',
      'port': 'بندرگاہ',
      'rumour': 'افواہ',
      'stroke': 'فالج',
    };
    final Map<String, String> found = <String, String>{};
    for (final String path in packs) {
      for (final dynamic raw
          in jsonDecode(File(path).readAsStringSync()) as List<dynamic>) {
        final Map<String, dynamic> e = raw as Map<String, dynamic>;
        found[(e['word'] as String).trim().toLowerCase()] =
            (e['urduMeanings'] as List<dynamic>).join(' ');
      }
    }
    expected.forEach((String word, String fragment) {
      expect(found[word], isNotNull, reason: '"$word" is missing from the pack');
      expect(found[word], contains(fragment),
          reason: '"$word" lost its corrected Urdu meaning');
    });
  });

  test('later packs win the merge for corrected headwords', () {
    // The dictionary seeder merges every asset/dictionary/*.json in
    // alphabetical order, so a correction pack must sort last.
    final List<String> files = Directory('assets/dictionary')
        .listSync()
        .whereType<File>()
        .map((File f) => f.path.split('/').last)
        .where((String name) => name.endsWith('.json'))
        .toList()
      ..sort();
    expect(files.last, startsWith('zzzz_'));
  });
}
