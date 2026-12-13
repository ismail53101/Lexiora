import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the link between the bundled vocabulary lists and the curated
/// dictionary packs: a vocabulary card must always find a real Urdu meaning
/// in the dictionary, and that meaning must never fall back to a wrong
/// machine translation.
void main() {
  String normalize(String? word) {
    String w = (word ?? '').trim();
    while (w.endsWith('.')) {
      w = w.substring(0, w.length - 1).trim();
    }
    return w.toLowerCase();
  }

  List<dynamic> readWords(String path) {
    final Object? decoded = jsonDecode(File(path).readAsStringSync());
    if (decoded is Map<String, dynamic>) {
      return decoded['words'] as List<dynamic>;
    }
    return decoded! as List<dynamic>;
  }

  List<String> vocabularyPacks() => Directory('assets/vocabulary')
      .listSync()
      .whereType<File>()
      .map((File f) => f.path)
      .where((String p) => p.toLowerCase().endsWith('.json'))
      .toList()
    ..sort();

  List<String> dictionaryPacks() => Directory('assets/dictionary')
      .listSync()
      .whereType<File>()
      .map((File f) => f.path)
      .where((String p) => p.toLowerCase().endsWith('.json'))
      .toList()
    ..sort();

  test('every single-word vocabulary headword has a curated Urdu meaning',
      () {
    final Set<String> withUrdu = <String>{};
    for (final String pack in dictionaryPacks()) {
      for (final dynamic raw in jsonDecode(File(pack).readAsStringSync())
          as List<dynamic>) {
        if (raw is! Map<String, dynamic>) continue;
        final List<dynamic> meanings =
            (raw['urduMeanings'] as List<dynamic>?) ?? <dynamic>[];
        final bool hasUrdu = meanings.any(
            (dynamic m) => m is String && m.trim().isNotEmpty);
        if (hasUrdu) withUrdu.add(normalize(raw['word'] as String?));
      }
    }

    final List<String> missing = <String>[];
    for (final String pack in vocabularyPacks()) {
      for (final dynamic raw in readWords(pack)) {
        if (raw is! Map<String, dynamic>) continue;
        final String word = normalize(raw['word'] as String?);
        if (word.isEmpty || word.contains(' ')) continue;
        if (!withUrdu.contains(word)) missing.add('$word (${pack.split('/').last})');
      }
    }

    expect(missing, isEmpty,
        reason: 'vocabulary words without a curated Urdu meaning: $missing');
  });

  test('the vocabulary correction pack carries complete, Urdu-script content',
      () {
    const String path = 'assets/dictionary/zzz_vocabulary_core_urdu.json';
    final List<dynamic> entries =
        jsonDecode(File(path).readAsStringSync()) as List<dynamic>;
    expect(entries.length, greaterThanOrEqualTo(40));

    final RegExp urduScript = RegExp(r'[\u0600-\u06FF]');
    final RegExp latin = RegExp('[A-Za-z]');
    final Set<String> seen = <String>{};

    for (final dynamic raw in entries) {
      final Map<String, dynamic> e = raw as Map<String, dynamic>;
      final String word = normalize(e['word'] as String?);
      expect(word, isNotEmpty, reason: 'entry without a headword');
      expect(seen.add(word), isTrue, reason: 'duplicate headword "$word"');
      expect(word, equals((e['word'] as String).trim()),
          reason: '"$word" must be a clean, lowercased headword');

      final List<dynamic> meanings =
          (e['urduMeanings'] as List<dynamic>?) ?? <dynamic>[];
      expect(meanings, isNotEmpty, reason: '"$word" has no Urdu meaning');
      for (final dynamic m in meanings) {
        expect(urduScript.hasMatch(m as String), isTrue,
            reason: '"$word" Urdu meaning is not Urdu script: $m');
        expect(latin.hasMatch(m), isFalse,
            reason: '"$word" Urdu meaning contains Latin text: $m');
      }

      expect((e['englishDefinition'] as String? ?? '').trim(), isNotEmpty,
          reason: '"$word" has no English definition');
      expect((e['partOfSpeech'] as String? ?? '').trim(), isNotEmpty,
          reason: '"$word" has no part of speech');
      final List<dynamic> synonyms = (e['synonyms'] as List<dynamic>?) ?? const <dynamic>[];
      final List<dynamic> antonyms = (e['antonyms'] as List<dynamic>?) ?? const <dynamic>[];
      expect(synonyms.isNotEmpty || antonyms.isNotEmpty, isTrue,
          reason: '"$word" has neither synonyms nor antonyms');
      expect((e['usage'] as Map<String, dynamic>?)?['english'], isNotNull,
          reason: '"$word" has no usage sentence');
    }
  });

  test('single-word headwords carry no stray trailing period', () {
    // A trailing dot breaks the exact-word dictionary lookup, so only the
    // multi-word proverbs may keep it.
    final List<String> offenders = <String>[];
    for (final String pack in vocabularyPacks()) {
      for (final dynamic raw in readWords(pack)) {
        final String word = ((raw as Map<String, dynamic>)['word'] as String).trim();
        if (word.endsWith('.') && !word.contains(' ')) offenders.add('$word ($pack)');
      }
    }
    expect(offenders, isEmpty,
        reason: 'single-word headwords ending in a dot: $offenders');
  });

  test('known wrong machine translations stay corrected', () {
    final Map<String, String> expected = <String, String>{
      'zealot': 'شدت پسند',
      'point-blank': 'دو ٹوک',
      'pessimist': 'مایوس',
      'teetotaler': 'پرہیز',
      'virago': 'جھگڑالو',
    };
    final Map<String, String> found = <String, String>{};
    for (final dynamic raw in jsonDecode(
            File('assets/dictionary/zzz_vocabulary_core_urdu.json')
                .readAsStringSync()) as List<dynamic>) {
      final Map<String, dynamic> e = raw as Map<String, dynamic>;
      found[normalize(e['word'] as String?)] =
          (e['urduMeanings'] as List<dynamic>).join(' ');
    }
    expected.forEach((String word, String fragment) {
      expect(found[word], isNotNull, reason: '"$word" is missing from the pack');
      expect(found[word], contains(fragment),
          reason: '"$word" lost its corrected Urdu meaning');
    });
  });
}
