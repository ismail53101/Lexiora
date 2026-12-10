import 'package:flutter/material.dart';
import 'package:lexiora/core/reader_engine/word_action.dart';

/// Floating toolbar shown while text is selected in the reader. Offers
/// multi-color highlighting, underline, note, bookmark and copy actions — plus,
/// when a single word is selected, one button per registered [WordAction]
/// (e.g. "Look up", "Translate"), rendered generically from the registry.
class ReaderSelectionToolbar extends StatelessWidget {
  const ReaderSelectionToolbar({
    super.key,
    required this.colors,
    required this.onHighlight,
    required this.onUnderline,
    required this.onNote,
    required this.onBookmark,
    required this.onCopy,
    required this.onDismiss,
    this.selectedWord,
    this.wordActions = const <WordAction>[],
    this.onWordAction,
    this.compact = false,
  });

  final List<int> colors;
  final ValueChanged<int> onHighlight;
  final ValueChanged<int> onUnderline;
  final VoidCallback onNote;
  final VoidCallback onBookmark;
  final VoidCallback onCopy;
  final VoidCallback onDismiss;

  /// The single selected word eligible for word actions, or null when the
  /// selection is not a single word.
  final String? selectedWord;

  /// Registered word actions to offer for [selectedWord] (empty when none apply).
  final List<WordAction> wordActions;
  final ValueChanged<WordAction>? onWordAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int primaryColor = colors.isNotEmpty ? colors.first : 0xFFFFF176;
    final bool showWordActions = selectedWord != null &&
        selectedWord!.isNotEmpty &&
        wordActions.isNotEmpty &&
        onWordAction != null;
    if (compact) {
      return Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(16),
        color: theme.colorScheme.surface.withValues(alpha: 0.97),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showWordActions)
                  for (final WordAction action in wordActions)
                    IconButton(
                      tooltip: action.label,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      icon: Icon(action.icon, size: 21),
                      onPressed: () => onWordAction!(action),
                    ),
                if (showWordActions)
                  const SizedBox(width: 4),
                for (final int color in colors)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      onTap: () => onHighlight(color),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: Color(color),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 5),
                _CompactAction(
                  icon: Icons.format_underlined,
                  label: 'Underline',
                  onTap: () => onUnderline(primaryColor),
                ),
                _CompactAction(
                  icon: Icons.note_add_outlined,
                  label: 'Note',
                  onTap: onNote,
                ),
                _CompactAction(
                  icon: Icons.bookmark_add_outlined,
                  label: 'Bookmark',
                  onTap: onBookmark,
                ),
                _CompactAction(
                  icon: Icons.copy_outlined,
                  label: 'Copy',
                  onTap: onCopy,
                ),
                _CompactAction(
                  icon: Icons.close,
                  label: 'Dismiss',
                  onTap: onDismiss,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(18),
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showWordActions) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 6),
                  child: Text(
                    '“${selectedWord!}”',
                    style: theme.textTheme.labelLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final WordAction a in wordActions)
                    FilledButton.tonalIcon(
                      icon: Icon(a.icon, size: 20),
                      label: Text(a.label),
                      onPressed: () => onWordAction!(a),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(height: 8),
              const SizedBox(height: 2),
            ],
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final int c in colors)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: InkWell(
                      onTap: () => onHighlight(c),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(c),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            const Divider(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Action(
                  icon: Icons.format_underlined,
                  label: 'Underline',
                  onTap: () => onUnderline(primaryColor),
                ),
                _Action(icon: Icons.note_add_outlined, label: 'Note', onTap: onNote),
                _Action(
                  icon: Icons.bookmark_add_outlined,
                  label: 'Bookmark',
                  onTap: onBookmark,
                ),
                _Action(icon: Icons.copy_outlined, label: 'Copy', onTap: onCopy),
                _Action(icon: Icons.close, label: 'Dismiss', onTap: onDismiss),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: IconButton(icon: Icon(icon), onPressed: onTap),
    );
  }
}


class _CompactAction extends StatelessWidget {
  const _CompactAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: label,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        icon: Icon(icon, size: 21),
        onPressed: onTap,
      );
}
