import 'package:flutter_test/flutter_test.dart';
import 'package:lexiora/modules/dictionary/domain/entities/word_profile.dart';

void main() {
  group('AiWordProfile wordForms', () {
    test('extracts form values from structured family-word objects', () {
      final AiWordProfile profile = AiWordProfile.fromJson(<String, dynamic>{
        'word': 'whimper',
        'wordForms': <Object?>[
          <String, Object?>{'form': 'whimpers', 'partOfSpeech': 'verb'},
          <String, Object?>{'form': 'whimpering', 'partOfSpeech': 'verb'},
          <String, Object?>{'form': 'whimpered', 'partOfSpeech': 'verb'},
          <String, Object?>{'form': 'whimper', 'partOfSpeech': 'noun'},
          <String, Object?>{'form': 'whimperer', 'partOfSpeech': 'noun'},
          <String, Object?>{'form': 'whimperingly', 'partOfSpeech': 'adverb'},
        ],
      });

      expect(profile.wordForms, <String>[
        'whimpers',
        'whimpering',
        'whimpered',
        'whimper',
        'whimperer',
        'whimperingly',
      ]);
    });

    test('recovers forms from legacy cached Map.toString values', () {
      final AiWordProfile profile = AiWordProfile.fromJson(<String, dynamic>{
        'word': 'whimper',
        'wordForms': <String>[
          '{form: whimpers, partOfSpeech: verb, note: plural}',
          '{form: whimpering, partOfSpeech: verb}',
        ],
      });

      expect(profile.wordForms, <String>['whimpers', 'whimpering']);
    });

    test('preserves plain string forms and removes duplicates', () {
      final AiWordProfile profile = AiWordProfile.fromJson(<String, dynamic>{
        'word': 'whimper',
        'wordForms': <String>['whimpers', 'whimpering', 'WHIMPERS'],
      });

      expect(profile.wordForms, <String>['whimpers', 'whimpering']);
    });

    test('ignores objects without a readable form', () {
      final AiWordProfile profile = AiWordProfile.fromJson(<String, dynamic>{
        'word': 'whimper',
        'wordForms': <Object?>[
          <String, Object?>{'partOfSpeech': 'verb'},
          <String, Object?>{'form': 'whimpers'},
        ],
      });

      expect(profile.wordForms, <String>['whimpers']);
    });
  });
}