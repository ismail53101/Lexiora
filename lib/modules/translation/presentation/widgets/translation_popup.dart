
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lexiora/app/di/injector.dart';
import 'package:lexiora/core/constants/translation_languages.dart';
import 'package:lexiora/features/settings/presentation/providers/settings_providers.dart';
import 'package:lexiora/modules/dictionary/domain/repositories/dictionary_repository.dart';
import 'package:lexiora/modules/dictionary/domain/entities/word_profile.dart';
import 'package:lexiora/modules/dictionary/presentation/providers/dictionary_providers.dart';
import 'package:lexiora/modules/translation/domain/entities/translation.dart';
import 'package:lexiora/modules/translation/domain/entities/translation_outcome.dart';
import 'package:lexiora/modules/translation/presentation/providers/translation_providers.dart';
import 'package:lexiora/modules/vocabulary/presentation/widgets/vocab_pronunciation_button.dart';

/// Shows the lightweight reader translation popup for a single selected word.
///
/// Hybrid behaviour: it shows an offline translation instantly when one exists;
/// otherwise, if the device is online, it fetches an English→target translation
/// from the configurable provider, saves it for offline reuse, and labels the
/// source. When offline with no local result, it explains how to fetch it.
Future<void> showTranslationPopup(
  BuildContext context,
  String selectedWord, {
  Offset? anchorGlobal,
  Future<void> Function()? onReturnToPortrait,
}) {
  // The compact side card is exclusive to the reader's 90-degree
  // (landscape) mode. Portrait keeps the existing bottom-sheet experience.
  if (MediaQuery.orientationOf(context) == Orientation.landscape) {
    return _showLandscapeTranslationPopup(
      context,
      selectedWord,
      anchorGlobal: anchorGlobal,
      onReturnToPortrait: onReturnToPortrait,
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (BuildContext sheetContext) {
      final double maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.58;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: _TranslationSheet(
            selectedWord: selectedWord,
            onClose: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      );
    },
  );
}

Future<void> _showLandscapeTranslationPopup(
  BuildContext context,
  String selectedWord, {
  Offset? anchorGlobal,
  Future<void> Function()? onReturnToPortrait,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close translation',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (
      BuildContext dialogContext,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
    ) {
      final Size screen = MediaQuery.sizeOf(dialogContext);
      final EdgeInsets safe = MediaQuery.paddingOf(dialogContext);
      final double panelWidth = (screen.width * 0.34)
          .clamp(280.0, 360.0)
          .clamp(0.0, screen.width - 24)
          .toDouble();
      final double panelMaxHeight = screen.height * 0.62;
      final Offset anchor = anchorGlobal ??
          Offset(screen.width * 0.5, screen.height * 0.5);

      // Keep the selected text visible: dock the card at the far edge opposite
      // the selection instead of placing it directly over the paragraph.
      final bool placeRight = anchor.dx < screen.width * 0.5;
      final double rawLeft =
          placeRight ? screen.width - panelWidth - 16 : 16;
      final double left = rawLeft
          .clamp(12.0, screen.width - panelWidth - 12)
          .toDouble();
      final double rawTop = anchor.dy - panelMaxHeight * 0.5;
      final double top = rawTop
          .clamp(
            safe.top + 12,
            screen.height - panelMaxHeight - safe.bottom - 12,
          )
          .toDouble();

      return Material(
        type: MaterialType.transparency,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(dialogContext).pop(),
                child: const SizedBox.expand(),
              ),
            ),
            Positioned(
              left: left,
              top: top,
              width: panelWidth,
              child: Material(
                color: Theme.of(dialogContext).colorScheme.surface,
                elevation: 14,
                shadowColor: Colors.black.withValues(alpha: 0.22),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(
                    color: Theme.of(dialogContext)
                        .colorScheme
                        .outlineVariant
                        .withValues(alpha: 0.65),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: panelMaxHeight),
                  child: SingleChildScrollView(
                    child: _TranslationSheet(
                      selectedWord: selectedWord,
                      onClose: () => Navigator.of(dialogContext).pop(),
                      isLandscape: true,
                      onReturnToPortrait: onReturnToPortrait == null
                          ? null
                          : () async {
                              Navigator.of(dialogContext).pop();
                              await onReturnToPortrait();
                            },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
    transitionBuilder: (
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    ) {
      final Animation<double> curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Strips whitespace and stray leading/trailing punctuation from a reader
/// selection (PDF selections frequently include ":", ",", ".", quotes) so a
/// single word is treated as a single word — the English-meaning block and the
/// dictionary lookup depend on it, and translators render "execution:" quite
/// differently from "execution".
String cleanSelectedText(String raw) {
  String text = raw.trim();
  text = text.replaceFirst(RegExp(r'^[^A-Za-z0-9]+'), '');
  text = text.replaceFirst(RegExp(r'[^A-Za-z0-9]+$'), '');
  return text;
}

class _TranslationSheet extends ConsumerWidget {
  const _TranslationSheet({
    required this.selectedWord,
    required this.onClose,
    this.isLandscape = false,
    this.onReturnToPortrait,
  });

  final String selectedWord;
  final VoidCallback onClose;
  final bool isLandscape;
  final Future<void> Function()? onReturnToPortrait;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final String word = cleanSelectedText(selectedWord);

    final String langCode = ref.watch(settingsProvider).maybeWhen(
          data: (s) => s.translationLanguage,
          orElse: () => kDefaultTranslationLanguage,
        );
    final TranslationLanguage language = translationLanguageByCode(langCode);
    final TranslateKey key = (word: word.toLowerCase(), lang: language.code);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (isLandscape)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        word.isEmpty ? 'No word selected' : word,
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      if (word.isNotEmpty)
                        VocabPronunciationButton(text: word),
                      if (word.isNotEmpty) const SizedBox(width: 8),
                      _LanguageChip(language: language),
                      const Spacer(),
                      if (onReturnToPortrait != null)
                        TextButton.icon(
                          onPressed: onReturnToPortrait,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 36),
                          ),
                          icon: const Icon(
                            Icons.stay_current_portrait,
                            size: 18,
                          ),
                          label: const Text('Portrait'),
                        ),
                      IconButton(
                        tooltip: 'Close translation',
                        visualDensity: VisualDensity.compact,
                        onPressed: onClose,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ],
              )
            else
              Row(
                children: <Widget>[
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        word.isEmpty ? 'No word selected' : word,
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  if (word.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 4),
                    VocabPronunciationButton(text: word),
                  ],
                  const SizedBox(width: 4),
                  _LanguageChip(language: language),
                  IconButton(
                    tooltip: 'Close translation',
                    visualDensity: VisualDensity.compact,
                    onPressed: onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            if (word.isEmpty)
              Text(
                'Select a word, phrase, or sentence in the reader to translate it.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              )
            else
              ref.watch(hybridTranslationProvider(key)).when(
                    loading: () => const _Loading(),
                    error: (_, _) => _NeedsInternet(
                      language: language,
                      onRetry: () =>
                          ref.invalidate(hybridTranslationProvider(key)),
                      isError: true,
                    ),
                    data: (TranslationOutcome outcome) => _Outcome(
                      word: word,
                      language: language,
                      outcome: outcome,
                      onRetry: () =>
                          ref.invalidate(hybridTranslationProvider(key)),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Row(
        children: <Widget>[
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          const SizedBox(width: 16),
          Text(
            'Translating…',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

/// Routes an outcome to the right view.
class _Outcome extends StatelessWidget {
  const _Outcome({
    required this.word,
    required this.language,
    required this.outcome,
    required this.onRetry,
  });

  final String word;
  final TranslationLanguage language;
  final TranslationOutcome outcome;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    switch (outcome.status) {
      case TranslationOutcomeStatus.offline:
      case TranslationOutcomeStatus.online:
      case TranslationOutcomeStatus.ai:
        return _Available(
          word: word,
          language: language,
          translation: outcome.translation!,
          aiResult: outcome.status == TranslationOutcomeStatus.ai,
          compact: true,
        );
      case TranslationOutcomeStatus.unavailableOffline:
        return _NeedsInternet(language: language, onRetry: onRetry);
      case TranslationOutcomeStatus.notFound:
        return _NotFound(language: language, onRetry: onRetry);
      case TranslationOutcomeStatus.error:
        return _NeedsInternet(
          language: language,
          onRetry: onRetry,
          isError: true,
        );
    }
  }
}

/// Maps a translation target's 2-letter code to a full TTS locale — the
/// pronunciation service checks device voice availability per locale and
/// simply hides its button when one isn't installed, so an unmapped/missing
/// voice degrades gracefully rather than breaking anything.
String _ttsLocaleFor(String languageCode) => switch (languageCode) {
      'ur' => 'ur-PK',
      'ar' => 'ar-SA',
      'hi' => 'hi-IN',
      'fr' => 'fr-FR',
      'pt' => 'pt-PT',
      _ => 'en-US',
    };

class _Available extends ConsumerWidget {
  const _Available({
    required this.word,
    required this.language,
    required this.translation,
    this.aiResult = false,
    this.compact = false,
  });

  final String word;
  final TranslationLanguage language;
  final Translation translation;
  final bool aiResult;
  final bool compact;

  bool get _isRtl => language.code == 'ur' || language.code == 'ar';

  /// Only a single word has a dictionary definition — phrases/sentences use
  /// the translation service directly.
  bool get _isSingleWord =>
      RegExp(r"^[A-Za-z][A-Za-z'’\-]*$").hasMatch(word);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);

    // The dictionary provider is the single source of truth for the
    // offline -> AI fallback. Successful AI results are persisted in the
    // on-device cache, so this does not call AI again on later lookups.
    final AsyncValue<AiWordProfile?> aiAsync = _isSingleWord
        ? ref.watch(wordAiEnrichmentProvider(word.toLowerCase()))
        : const AsyncData<AiWordProfile?>(null);

    final AiWordProfile? aiProfile = aiAsync.maybeWhen(
      data: (AiWordProfile? value) => value,
      orElse: () => null,
    );

    // For Urdu, an AI dictionary profile is authoritative when the word is
    // missing from the offline dictionary. Never replace it with the generic
    // online translator, which was the source of the inaccurate screenshot.
    final bool useAiUrdu =
        language.code == 'ur' && aiProfile?.urduMeanings.isNotEmpty == true;
    final String displayedText = useAiUrdu
        ? aiProfile!.urduMeanings.join('، ')
        : translation.text;
    final bool sourceIsAi = aiResult || useAiUrdu;

    final Widget englishBlock = _isSingleWord
        ? _EnglishMeaning(word: word, compact: compact)
        : const SizedBox.shrink();
    final Widget translatedBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          language.englishName.toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Directionality(
                textDirection: _isRtl ? TextDirection.rtl : TextDirection.ltr,
                child: Text(
                  displayedText,
                  style: (compact
                          ? theme.textTheme.bodyLarge
                          : theme.textTheme.titleLarge)
                      ?.copyWith(height: 1.25),
                ),
              ),
            ),
            const SizedBox(width: 4),
            VocabPronunciationButton(
              text: displayedText,
              languageCode: _ttsLocaleFor(language.code),
            ),
          ],
        ),
        SizedBox(height: compact ? 5 : 8),
        _SourceBadge(
          online: !sourceIsAi && translation.source == TranslationSource.online,
          ai: sourceIsAi,
        ),
        if (sourceIsAi) ...<Widget>[
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Icon(Icons.cloud_done_outlined,
                  size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Text(
                'AI result saved for offline use.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ] else if (translation.source == TranslationSource.online) ...<Widget>[
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Icon(Icons.download_done,
                  size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Text(
                'Saved for offline use.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (_isSingleWord) ...<Widget>[
          englishBlock,
          SizedBox(height: compact ? 7 : 12),
        ],
        translatedBlock,
        SizedBox(height: compact ? 10 : 20),
        Row(
          children: <Widget>[
            OutlinedButton.icon(
              style: compact
                  ? OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    )
                  : null,
              icon: const Icon(Icons.copy_outlined, size: 18),
              label: const Text('Copy'),
              onPressed: () => _copy(context, displayedText),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _SaveToVocabularyButton(
                compact: compact,
                word: word,
                meaning: displayedText,
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _copy(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Copied translation')));
  }
}

/// A single word's real English dictionary definition (not just the word
/// itself echoed back) — looked up from the same offline dictionary the
/// "Look up" reader action uses. Renders nothing when the word isn't in the
/// dictionary, rather than showing an empty/misleading section.
class _EnglishMeaning extends ConsumerWidget {
  const _EnglishMeaning({required this.word, this.compact = false});

  final String word;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final String wordLower = word.toLowerCase();

    final AsyncValue<WordProfile> profileAsync =
        ref.watch(wordProfileProvider(wordLower));
    final AsyncValue<AiWordProfile?> aiAsync =
        ref.watch(wordAiEnrichmentProvider(wordLower));

    final WordProfile? local = profileAsync.maybeWhen(
      data: (WordProfile value) => value,
      orElse: () => null,
    );
    final AiWordProfile? ai = aiAsync.maybeWhen(
      data: (AiWordProfile? value) => value,
      orElse: () => null,
    );

    // Offline content wins. If the word is absent offline, the provider
    // supplies the cached AI profile or generates it once and caches it.
    final bool isAi =
        ai?.hasContent == true &&
        (local == null || !local.existsLocally || local.isExternalOnly);
    final String? meaning = isAi
        ? ai!.englishDefinition
        : local?.englishDefinition;
    final String? pos = isAi ? ai!.partOfSpeech : local?.partOfSpeech;

    if (meaning == null || meaning.trim().isEmpty) {
      if (profileAsync.isLoading || aiAsync.isLoading) {
        return const SizedBox(
          height: 20,
          width: 20,
          child: Padding(
            padding: EdgeInsets.only(top: 2),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              'ENGLISH MEANING',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
            if (isAi) ...<Widget>[
              const SizedBox(width: 6),
              Icon(
                Icons.auto_awesome,
                size: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          meaning,
          style: (compact
                  ? theme.textTheme.bodyMedium
                  : theme.textTheme.titleMedium)
              ?.copyWith(height: 1.25),
        ),
        if (pos != null && pos.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            pos.trim(),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ],
    );
  }
}

/// The "Source: Offline / Online" pill.
class _SourceBadge extends StatelessWidget {
  const _SourceBadge({
    required this.online,
    this.ai = false,
  });

  final bool online;
  final bool ai;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color bg = ai
        ? theme.colorScheme.tertiaryContainer
        : online
            ? theme.colorScheme.tertiaryContainer
            : theme.colorScheme.secondaryContainer;
    final Color fg = ai
        ? theme.colorScheme.onTertiaryContainer
        : online
            ? theme.colorScheme.onTertiaryContainer
            : theme.colorScheme.onSecondaryContainer;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            ai
                ? Icons.auto_awesome
                : online
                    ? Icons.cloud_done_outlined
                    : Icons.offline_bolt_outlined,
            size: 14,
            color: fg,
          ),
          const SizedBox(width: 6),
          Text(
            ai ? 'Source: AI' : online ? 'Source: Online' : 'Source: Offline',
            style: theme.textTheme.labelMedium
                ?.copyWith(color: fg, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// No offline result and either offline, or the online attempt failed.
class _NeedsInternet extends StatelessWidget {
  const _NeedsInternet({
    required this.language,
    required this.onRetry,
    this.isError = false,
  });

  final TranslationLanguage language;
  final VoidCallback onRetry;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          'No offline translation found.',
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          isError
              ? 'Couldn’t reach the translation service. Check your connection '
                  'and try again.'
              : 'Connect to the internet to fetch and save this translation in '
                  '${language.englishName}.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Retry'),
        ),
      ],
    );
  }
}

/// The online provider was reached but had no translation for this word.
class _NotFound extends StatelessWidget {
  const _NotFound({required this.language, required this.onRetry});

  final TranslationLanguage language;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          'No translation found.',
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'The online dictionary has no ${language.englishName} translation for '
          'this word yet.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Try again'),
        ),
      ],
    );
  }
}

class _LanguageChip extends StatelessWidget {
  const _LanguageChip({required this.language});
  final TranslationLanguage language;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.translate,
              size: 14, color: theme.colorScheme.onSecondaryContainer),
          const SizedBox(width: 6),
          Text(
            language.nativeName,
            style: theme.textTheme.labelMedium
                ?.copyWith(color: theme.colorScheme.onSecondaryContainer),
          ),
        ],
      ),
    );
  }
}

/// Saves the translated word into the shared vocabulary (the Dictionary
/// favorites store) via its public repository — the Dictionary module is used,
/// not modified. Toggles, reflecting the current saved state.
class _SaveToVocabularyButton extends StatefulWidget {
  const _SaveToVocabularyButton({
    required this.word,
    required this.meaning,
    this.compact = false,
  });

  final String word;
  final String meaning;
  final bool compact;

  @override
  State<_SaveToVocabularyButton> createState() =>
      _SaveToVocabularyButtonState();
}

class _SaveToVocabularyButtonState extends State<_SaveToVocabularyButton> {
  final DictionaryRepository _vocab = sl<DictionaryRepository>();
  bool _saved = false;
  bool _busy = true;

  String get _key => widget.word.toLowerCase();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bool saved = await _vocab.isFavorite(_key);
    if (mounted) {
      setState(() {
        _saved = saved;
        _busy = false;
      });
    }
  }

  Future<void> _toggle() async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    if (_saved) {
      await _vocab.removeFavorite(_key);
    } else {
      await _vocab.addFavorite(
        wordLower: _key,
        word: widget.word,
        meaning: widget.meaning,
      );
    }
    if (!mounted) return;
    setState(() {
      _saved = !_saved;
      _busy = false;
    });
    messenger.showSnackBar(
      SnackBar(
        content: Text(_saved
            ? 'Saved “${widget.word}” to vocabulary'
            : 'Removed “${widget.word}” from vocabulary'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      style: widget.compact
          ? FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: Theme.of(context).textTheme.labelLarge,
            )
          : null,
      icon: Icon(_saved ? Icons.star : Icons.star_border, size: 18),
      label: Text(_saved ? 'Saved' : 'Save'),
      onPressed: _busy ? null : _toggle,
    );
  }
}
