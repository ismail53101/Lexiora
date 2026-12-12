import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lexiora/app/router/app_routes.dart';
import 'package:lexiora/modules/study_hub/domain/exams/exam_models.dart';
import 'package:lexiora/modules/study_hub/domain/repositories/exam_repository.dart';
import 'package:lexiora/modules/study_hub/presentation/providers/study_hub_providers.dart';
import 'package:lexiora/modules/study_hub/presentation/widgets/exam_dialogs.dart';

/// Nearest upcoming exams with days left and syllabus pace, for the planner's
/// daily view. Shows a small "add your exams" prompt when there are none.
class ExamCountdownCard extends ConsumerWidget {
  const ExamCountdownCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<ExamCountdown>? all = ref.watch(examCountdownsProvider).asData?.value;
    if (all == null) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final List<ExamCountdown> next = all
        .where((ExamCountdown c) => c.isUpcoming && (c.isSelfPaced || c.daysLeft <= 120))
        .take(3)
        .toList();

    if (all.isEmpty) {
      return Card(
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 4),
        color: cs.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ListTile(
          leading: Icon(Icons.event_available_outlined, color: cs.primary),
          title: const Text('Add your exam dates'),
          subtitle: const Text('No date yet? Start a self-paced syllabus instead'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(AppRoutes.studyHubExams),
        ),
      );
    }
    if (next.isEmpty) return const SizedBox.shrink();

    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.push(AppRoutes.studyHubExams),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.event_note_outlined, size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Exam countdown', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
                  IconButton(
                    tooltip: 'Add exam',
                    icon: const Icon(Icons.add),
                    onPressed: () => showExamEditor(context),
                  ),
                ],
              ),
              for (final ExamCountdown c in next)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8, right: 8),
                  child: _Row(c: c),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({required this.c});
  final ExamCountdown c;

  Future<void> _markDone(
    BuildContext context,
    WidgetRef ref,
    SyllabusTopic topic,
    SyllabusTopic? next,
  ) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final ExamRepository repo = ref.read(examRepositoryProvider);
    try {
      await repo.setTopicDone(topic.id, true);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            content: Text(
              next == null ? 'Syllabus complete' : 'Done. Next: ${next.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => repo.setTopicDone(topic.id, false).ignore(),
            ),
          ),
        );
    } on Object {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Could not update the topic. Please try again.')),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final bool selfPaced = c.isSelfPaced;
    final Color color = selfPaced ? cs.primary : examUrgencyColor(cs, c.urgency);
    // Only a syllabus that actually has topics is used below.
    final SubjectSyllabus? s = (c.syllabus != null && c.syllabus!.total > 0) ? c.syllabus : null;
    final SyllabusTopic? current = selfPaced && s != null ? s.current : null;

    final String subtitle;
    if (s == null) {
      subtitle = selfPaced ? 'Self-paced · add your topics to start' : c.label;
    } else {
      subtitle = '${s.done}/${s.total} topics${c.paceText == null ? '' : ' · ${c.paceText}'}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 52,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)),
              child: selfPaced
                  ? Column(
                      children: <Widget>[
                        Icon(Icons.all_inclusive, size: 20, color: color),
                        const SizedBox(height: 2),
                        Text('no date', style: theme.textTheme.labelSmall?.copyWith(color: color)),
                      ],
                    )
                  : Column(
                      children: <Widget>[
                        Text('${c.daysLeft}', style: theme.textTheme.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w900, height: 1)),
                        Text(c.daysLeft == 1 ? 'day' : 'days', style: theme.textTheme.labelSmall?.copyWith(color: color)),
                      ],
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('${c.exam.subject} · ${selfPaced ? 'Self-paced' : c.exam.title}',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                  Text(
                    subtitle,
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  if (s != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: LinearProgressIndicator(value: s.fraction, minHeight: 5, borderRadius: BorderRadius.circular(5)),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (current != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Studying now',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          current.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => _markDone(context, ref, current, s?.upNext),
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Done'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
