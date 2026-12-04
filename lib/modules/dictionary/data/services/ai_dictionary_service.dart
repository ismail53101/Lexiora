import 'dart:convert';

import 'package:lexiora/modules/ai_assistant/config/ai_config.dart';
import 'package:lexiora/modules/ai_assistant/data/services/ai_api_client.dart';
import 'package:lexiora/modules/dictionary/domain/entities/word_profile.dart';

/// Requests a strict, exam-focused word profile directly from the existing AI
/// Worker. This is intentionally separate from the conversational Assistant UI.
class AiDictionaryService {
  const AiDictionaryService(this._client, this._config);

  final AiApiClient _client;
  final AiConfig _config;

  Future<AiWordProfile?> define(
    String word, {
    List<String> missingFields = const <String>[],
  }) async {
    final String query = word.trim();
    if (query.isEmpty || !_config.isConfigured) return null;

    try {
      final List<String> fields = missingFields.isEmpty
          ? const <String>[
              'englishDefinition',
              'urduMeanings',
            ]
          : missingFields;
      final Map<String, dynamic> response = await _client.postJson(
        <String, dynamic>{
          'model': _config.model,
          'provider': _config.provider.wireValue,
          'stream': false,
          'temperature': 0.1,
          'max_tokens': 1100,
          'messages': <Map<String, String>>[
            <String, String>{
              'role': 'system',
              'content': '''You are DarsNexa's exam English dictionary. Return ONLY one valid JSON object, with no markdown, commentary, or extra text. The response MUST contain every key: word, englishDefinition, urduMeanings, partOfSpeech, synonyms, antonyms, exampleSentence, exampleSentenceUrdu, collocations, wordForms, examNote. Generate ONLY the fields listed as missing in the user message; for every other field return null or an empty array so existing dictionary data is never overwritten. When englishDefinition is requested, give a short, accurate, learner-friendly English meaning. When urduMeanings is requested, give 1-3 natural Urdu meanings. When synonyms is requested, return exactly 3 common, context-appropriate synonyms when possible; do not repeat the headword. When antonyms is requested, return up to 3 genuine opposites; if fewer exist, return fewer, and return an empty array if no reliable antonym exists. Never invent an antonym. When wordForms is requested, return useful word-family forms (for example noun, verb, adjective, adverb) only when they genuinely exist; otherwise return an empty array. When exampleSentence is requested, give exactly one short, natural sentence that demonstrates the word correctly. If exampleSentenceUrdu is also requested, translate that same sentence naturally into Urdu. Do not fabricate rare or questionable forms. Keep the requested word exactly as supplied.''',
            },
            <String, String>{
              'role': 'user',
              'content': 'Create the dictionary data requested for the English word "$query". Requested fields: ${fields.join(', ')}. Generate ONLY those requested fields; leave all other fields null or empty. The returned word must exactly match the requested headword.',
            },
          ],
        },
      );
      final String raw = (_content(response) ?? '').trim();
      if (raw.isEmpty) return null;
      return _parse(raw, query);
    } on Object {
      // AI is an optional enhancement. The caller keeps the offline profile.
      return null;
    }
  }

  static String? _streamDelta(String payload) {
    try {
      final Object? decoded = jsonDecode(payload);
      if (decoded is! Map) return null;
      final Object? choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return null;
      final Object? first = choices.first;
      if (first is! Map) return null;
      final Object? delta = first['delta'];
      if (delta is Map && delta['content'] is String) {
        return (delta['content'] as String);
      }
      final Object? message = first['message'];
      if (message is Map && message['content'] is String) {
        return (message['content'] as String);
      }
      return null;
    } on Object {
      return null;
    }
  }

  static String? _content(Map<String, dynamic> response) {
    final Object? choices = response['choices'];
    if (choices is! List || choices.isEmpty) return null;
    final Object? first = choices.first;
    if (first is! Map<String, dynamic>) return null;
    final Object? message = first['message'];
    if (message is Map<String, dynamic>) {
      final Object? value = message['content'];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    final Object? text = first['text'];
    return text is String && text.trim().isNotEmpty ? text.trim() : null;
  }

  static AiWordProfile? _parse(String raw, String requestedWord) {
    String jsonText = raw.trim();
    if (jsonText.startsWith('```')) {
      jsonText = jsonText.replaceFirst(RegExp(r'^```(?:json)?\s*'), '');
      jsonText = jsonText.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final int start = jsonText.indexOf('{');
    final int end = jsonText.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final Object? decoded = jsonDecode(jsonText.substring(start, end + 1));
      if (decoded is! Map<String, dynamic>) return null;
      final String returnedWord = decoded['word']?.toString().trim().toLowerCase() ?? '';
      if (returnedWord.isEmpty || returnedWord != requestedWord.toLowerCase()) return null;
      return AiWordProfile.fromJson(decoded);
    } on Object {
      return null;
    }
  }
}
