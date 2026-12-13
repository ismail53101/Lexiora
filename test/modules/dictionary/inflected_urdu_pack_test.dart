import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the generated pack that gives regular inflected forms the Urdu of
/// their lemma. It must stay derived-only: every entry names a lemma that is
/// itself translated, and it must never shadow a headword that already has a
/// hand-checked gloss.
void main() {
  const String packPath = 'assets/dictionary/zzzz_z_inflected_urdu.json';
  final RegExp urduScript = RegExp(r'[\u0600-\u06FF]');

  List<Map<String, dynamic>> readPack(String path) =>
      (jsonDecode(File(path).readAsStringSync()) as List<dynamic>)
          .cast<Map<String, dynamic>>();

  Map<String, List<String>> urduByWord(String path) {
    final Map<String, List<String>> out = <String, List<String>>{};
    for (final Map<String, dynamic> e in readPack(path)) {
      final List<dynamic> meanings =
          (e['urduMeanings'] as List<dynamic>?) ?? const <dynamic>[];
      final List<String> urdu = meanings
          .cast<String>()
          .where((String m) => urduScript.hasMatch(m))
          .toList();
      if (urdu.isNotEmpty) {
        out[(e['word'] as String).trim().toLowerCase()] = urdu;
      }
    }
    return out;
  }

  test('$packPath derives every gloss from a translated lemma', () {
    expect(File(packPath).existsSync(), isTrue, reason: '$packPath is missing');
    final List<String> otherPacks = Directory('assets/dictionary')
        .listSync()
        .whereType<File>()
        .map((File f) => f.path)
        .where((String p) => p.endsWith('.json') && p != packPath)
        .toList()
      ..sort();
    final Map<String, List<String>> curated = <String, List<String>>{};
    for (final String path in otherPacks) {
      curated.addAll(urduByWord(path));
    }

    final List<Map<String, dynamic>> entries = readPack(packPath);
    expect(entries.length, greaterThan(2000));
    final Set<String> seen = <String>{};
    for (final Map<String, dynamic> e in entries) {
      final String word = (e['word'] as String).trim().toLowerCase();
      expect(seen.add(word), isTrue, reason: 'duplicate "$word"');
      expect(curated.containsKey(word), isFalse,
          reason: '"$word" already has a curated Urdu gloss');

      final String lemma = (e['urduDerivedFrom'] as String? ?? '').trim();
      expect(lemma, isNotEmpty, reason: '"$word" has no urduDerivedFrom');
      expect(curated.containsKey(lemma), isTrue,
          reason: '"$word" derives from untranslated lemma "$lemma"');

      final List<dynamic> meanings =
          (e['urduMeanings'] as List<dynamic>?) ?? const <dynamic>[];
      expect(meanings, isNotEmpty, reason: '"$word" has no Urdu meaning');
      expect(meanings.cast<String>(), orderedEquals(curated[lemma]!),
          reason: '"$word" does not carry its lemma gloss');
      for (final dynamic m in meanings) {
        expect(urduScript.hasMatch(m as String), isTrue,
            reason: '"$word" Urdu is not Urdu script: $m');
      }
    }
  });

  test('the generated pack wins the merge', () {
    final List<String> files = Directory('assets/dictionary')
        .listSync()
        .whereType<File>()
        .map((File f) => f.path.split('/').last)
        .where((String name) => name.endsWith('.json'))
        .toList()
      ..sort();
    expect(files.last, packPath.split('/').last);
  });
}
