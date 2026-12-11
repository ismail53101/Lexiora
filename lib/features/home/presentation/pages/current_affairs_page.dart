import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lexiora/features/home/data/current_affairs_store.dart';
import 'package:lexiora/features/home/data/latest_update_mock_data.dart';
import 'package:lexiora/features/home/domain/entities/current_affairs_feed.dart';
import 'package:lexiora/features/home/domain/entities/latest_update.dart';
import 'package:lexiora/features/home/presentation/providers/current_affairs_providers.dart';
import 'package:lexiora/features/home/presentation/pages/current_affairs_summary_page.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

// Future feature flag. Keep the implementation, but hide it and block all AI requests until launch.
const bool kAiSummaryEnabled = false;

class CurrentAffairsPage extends ConsumerStatefulWidget {
  const CurrentAffairsPage({super.key});

  @override
  ConsumerState<CurrentAffairsPage> createState() => _CurrentAffairsPageState();
}

class _CurrentAffairsPageState extends ConsumerState<CurrentAffairsPage>
    with WidgetsBindingObserver {
  int _selectedSection = 0;
  int _selectedFeedType = 0;
  Timer? _autoRefresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Always pull fresh stories when the page opens (the provider otherwise
    // keeps the first result for the whole app session), then keep checking
    // every 2 minutes so new opinions appear quickly.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(currentAffairsProvider);
    });
    _autoRefresh = Timer.periodic(const Duration(minutes: 2), (_) {
      if (mounted) ref.invalidate(currentAffairsProvider);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(currentAffairsProvider);
    }
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(currentAffairsProvider);
    await ref.read(currentAffairsProvider.future);
    // The saved stories arrive first; keep the spinner while fresh ones load.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AsyncValue<CurrentAffairsFeed?> feedAsync = ref.watch(currentAffairsProvider);
    // `value` keeps the previous feed while a background refresh is loading,
    // so the list never flashes back to the offline sample stories.
    final CurrentAffairsFeed? liveFeed = feedAsync.value;
    final List<LatestUpdate> national = liveFeed?.national ?? _fallback('National');
    final List<LatestUpdate> international = liveFeed?.international ?? _fallback('International');
    final List<LatestUpdate> sectionStories = _selectedSection == 0 ? national : international;
    final String sectionLabel = _selectedSection == 0 ? 'National' : 'International';
    final String feedLabel = _selectedFeedType == 1 ? 'Opinions' : 'Latest';
    final List<LatestUpdate> stories = sectionStories
        .where((LatestUpdate story) => _matchesFeedType(story, _selectedFeedType))
        .toList(growable: false);
    final bool isRefreshing = feedAsync.isLoading && liveFeed == null;

    final Color pageBackground = theme.brightness == Brightness.light
        ? Color.lerp(scheme.surface, scheme.primaryContainer, 0.16)!
        : scheme.surface;

    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Image.asset('assets/branding/darsnexa_icon.webp'),
            ),
            const SizedBox(width: 10),
            const Text('Current Affairs'),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Saved articles',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SavedStoriesPage(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: _LivePill(color: scheme.tertiary),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: scheme.primary,
        backgroundColor: scheme.surfaceContainerHigh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: _IntroBlock(
                  selectedSection: _selectedSection,
                  onSectionChanged: (int index) => setState(() => _selectedSection = index),
                ),
              ),
            ),
            SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: _FeedTypeSwitcher(
                    selectedFeedType: _selectedFeedType,
                    onFeedTypeChanged: (int index) => setState(() => _selectedFeedType = index),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                child: _SectionHeading(
                  sectionLabel: sectionLabel,
                  feedLabel: feedLabel,
                  storyCount: stories.length,
                  isLive: liveFeed != null,
                ),
              ),
            ),
            if (isRefreshing)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
                sliver: SliverList.builder(
                  itemCount: 6,
                  itemBuilder: (BuildContext context, int index) =>
                      const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: _Pulse(child: _SkeletonCard()),
                  ),
                ),
              )
            else if (stories.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                  child: _EmptyStoriesCard(sectionLabel: sectionLabel),
                ),
              )
            else ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: _FeaturedStoryCard(story: stories.first),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
                sliver: SliverList.builder(
                  itemCount: stories.length > 1 ? stories.length - 1 : 0,
                  itemBuilder: (BuildContext context, int index) {
                    final LatestUpdate story = stories[index + 1];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _EditorialStoryCard(story: story),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool _matchesFeedType(LatestUpdate story, int selectedFeedType) {
    return selectedFeedType == 1 ? story.isOpinion : !story.isOpinion;
  }

  List<LatestUpdate> _fallback(String category) {
    return mockLatestUpdates
        .where((LatestUpdate story) => story.category.toLowerCase() == category.toLowerCase())
        .toList(growable: false);
  }
}

Future<void> _openAiSummary(BuildContext context, LatestUpdate story) async {
  // Safety guard: disabled means no summary API request and therefore no AI token usage.
  if (!kAiSummaryEnabled || story.id.trim().isEmpty) return;
  final repository = ProviderScope.containerOf(context, listen: false)
      .read(currentAffairsRepositoryProvider);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );
  try {
    final summary = await repository.fetchSummary(story.id);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CurrentAffairsSummaryPage(
          story: story,
          summary: summary,
        ),
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('AI summary is temporarily unavailable.')),
    );
  }
}

class _LivePill extends StatelessWidget {
  const _LivePill({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(
              'LIVE',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IntroBlock extends StatelessWidget {
  const _IntroBlock({required this.selectedSection, required this.onSectionChanged});

  final int selectedSection;
  final ValueChanged<int> onSectionChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'The daily brief',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w900,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Stay sharp on the stories shaping Pakistan and the world.',
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 18),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              children: <Widget>[
                _Segment(
                  label: 'National',
                  detail: 'Pakistan',
                  selected: selectedSection == 0,
                  onTap: () => onSectionChanged(0),
                ),
                _Segment(
                  label: 'International',
                  detail: 'World',
                  selected: selectedSection == 1,
                  onTap: () => onSectionChanged(1),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FeedTypeSwitcher extends StatelessWidget {
  const _FeedTypeSwitcher({required this.selectedFeedType, required this.onFeedTypeChanged});

  final int selectedFeedType;
  final ValueChanged<int> onFeedTypeChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.58)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: <Widget>[
            _FeedTypeSegment(
              label: 'Latest',
              icon: Icons.bolt_rounded,
              selected: selectedFeedType == 0,
              onTap: () => onFeedTypeChanged(0),
            ),
            _FeedTypeSegment(
              label: 'Opinions',
              icon: Icons.forum_outlined,
              selected: selectedFeedType == 1,
              onTap: () => onFeedTypeChanged(1),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedTypeSegment extends StatelessWidget {
  const _FeedTypeSegment({required this.label, required this.icon, required this.selected, required this.onTap});

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color foreground = selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return Expanded(
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.detail, required this.selected, required this.onTap});

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color foreground = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Expanded(
      child: Material(
        color: selected ? scheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  detail.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground.withValues(alpha: selected ? 0.78 : 0.72),
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.sectionLabel, required this.feedLabel, required this.storyCount, required this.isLive});

  final String sectionLabel;
  final String feedLabel;
  final int storyCount;
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '$sectionLabel · $feedLabel headlines',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 3),
              Text(
                '$storyCount $feedLabel reports',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Icon(isLive ? Icons.wifi_tethering_rounded : Icons.cloud_off_rounded, size: 16, color: isLive ? scheme.tertiary : scheme.onSurfaceVariant),
        const SizedBox(width: 5),
        Text(
          isLive ? 'Live feed' : 'Saved fallback',
          style: theme.textTheme.labelMedium?.copyWith(
            color: isLive ? scheme.tertiary : scheme.onSurfaceVariant,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _FeaturedStoryCard extends StatelessWidget {
  const _FeaturedStoryCard({required this.story});

  final LatestUpdate story;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openArticle(context, story),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _StoryImage(story: story, height: 170, radius: 18),
              Padding(
                padding: const EdgeInsets.fromLTRB(7, 15, 7, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        _CategoryTag(label: story.category),
                        const Spacer(),
                        _FeedOriginTag(feedType: story.feedType),
                        const SizedBox(width: 7),
                        Text(
                          '${story.source} · ${story.relativeTime}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    if (_isAlJazeera(story.source)) ...[
                      const SizedBox(height: 7),
                      const _AlJazeeraNotice(),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      story.headline,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                        height: 1.08,
                        letterSpacing: -0.4,
                      ),
                    ),
                    if (_plainText(story.excerpt).isNotEmpty) ...[
                      const SizedBox(height: 9),
                      Text(
                        _plainText(story.excerpt),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 13),
                    Row(
                      children: <Widget>[
                        if (kAiSummaryEnabled)
                          InkWell(
                            onTap: () => _openAiSummary(context, story),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.auto_awesome_rounded, size: 16, color: scheme.primary),
                                const SizedBox(width: 5),
                                Text(
                                  'AI Summary',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        _SaveButton(story: story),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => _openArticle(context, story),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Read article', style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w800)),
                              const SizedBox(width: 4),
                              Icon(Icons.open_in_new_rounded, size: 16, color: scheme.onSurfaceVariant),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorialStoryCard extends ConsumerWidget {
  const _EditorialStoryCard({required this.story, this.savedLabel});

  final LatestUpdate story;

  /// e.g. "Saved 2h ago" (only used on the Saved screen).
  final String? savedLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String id = CurrentAffairsStore.identityOf(story);
    final bool isRead = ref.watch(
      storyMetaProvider.select(
        (AsyncValue<StoryMeta> meta) => meta.value?.isRead(id) ?? false,
      ),
    );
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openArticle(context, story),
        onLongPress: () => _showStoryActions(context, story),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Opacity(
                  opacity: isRead ? 0.6 : 1,
                  child: Row(
                    children: <Widget>[
                      _StoryImage(story: story, height: 76, width: 88, radius: 13),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    story.source,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                _FeedOriginTag(feedType: story.feedType),
                                Text(
                                  ' · ${story.relativeTime}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                if (isRead)
                                  Text(
                                    ' · Read',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                              ],
                            ),
                            if (_isAlJazeera(story.source)) ...[
                              const SizedBox(height: 7),
                              const _AlJazeeraNotice(),
                            ],
                            const SizedBox(height: 7),
                            Text(
                              story.headline,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w900,
                                height: 1.15,
                              ),
                            ),
                            if (savedLabel != null) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.bookmark_added_outlined,
                                    size: 13,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    savedLabel!,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _SaveButton(story: story),
              if (kAiSummaryEnabled) ...[
                const SizedBox(width: 7),
                InkWell(
                  onTap: () => _openAiSummary(context, story),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(Icons.auto_awesome_rounded, size: 19, color: scheme.primary),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Loading placeholder shaped like [_EditorialStoryCard].
class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    Widget bar(double height, {double? width, double radius = 6}) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: scheme.onSurface.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(radius),
          ),
        );
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: <Widget>[
            bar(76, width: 88, radius: 13),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  bar(10, width: 110),
                  const SizedBox(height: 10),
                  bar(14),
                  const SizedBox(height: 7),
                  bar(14, width: 150),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Soft pulsing fade used by the skeleton cards.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});

  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 1).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
      ),
      child: widget.child,
    );
  }
}

/// Long-press menu on a story: share, copy link, open.
Future<void> _showStoryActions(BuildContext context, LatestUpdate story) async {
  HapticFeedback.selectionClick();
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final String url = story.articleUrl?.trim() ?? '';
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      final ThemeData theme = Theme.of(sheetContext);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  story.headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('Share'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                SharePlus.instance
                    .share(
                      ShareParams(
                        text: url.isEmpty
                            ? story.headline
                            : '${story.headline}\n$url',
                      ),
                    )
                    .ignore();
              },
            ),
            if (url.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('Copy link'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await Clipboard.setData(ClipboardData(text: url));
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        duration: Duration(seconds: 2),
                        content: Text('Link copied'),
                      ),
                    );
                },
              ),
            if (url.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: const Text('Open article'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  if (context.mounted) _openArticle(context, story);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

bool _isAlJazeera(String source) =>
    source.trim().toLowerCase().contains('al jazeera');

class _AlJazeeraNotice extends StatelessWidget {
  const _AlJazeeraNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF7EE),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.info_outline_rounded, size: 13, color: Color(0xFF31804A)),
          SizedBox(width: 5),
          Flexible(
            child: Text(
              'Al Jazeera may be blocked in Pakistan · VPN may be required',
              style: TextStyle(
                color: Color(0xFF31804A),
                fontSize: 10,
                fontWeight: FontWeight.w600,
                height: 1.15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoryImage extends StatelessWidget {
  const _StoryImage({required this.story, required this.height, required this.radius, this.width});

  final LatestUpdate story;
  final double height;
  final double radius;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Widget fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[scheme.primaryContainer, scheme.tertiaryContainer],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Icon(Icons.public_rounded, color: scheme.onPrimaryContainer, size: height * 0.30),
      ),
    );
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: story.imageUrl == null
            ? fallback
            : CachedNetworkImage(
                imageUrl: story.imageUrl!,
                fit: BoxFit.cover,
                fadeInDuration: const Duration(milliseconds: 180),
                placeholder: (_, _) => fallback,
                errorWidget: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

class _CategoryTag extends StatelessWidget {
  const _CategoryTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          label.toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSecondaryContainer,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.45,
          ),
        ),
      ),
    );
  }
}

class _FeedOriginTag extends StatelessWidget {
  const _FeedOriginTag({required this.feedType});

  final String feedType;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool isGNews = feedType.trim().toLowerCase() == 'gnews';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isGNews ? scheme.tertiaryContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Text(
          isGNews ? 'GNEWS' : 'RSS',
          style: theme.textTheme.labelSmall?.copyWith(
            color: isGNews ? scheme.onTertiaryContainer : scheme.onSurfaceVariant,
            fontWeight: FontWeight.w900,
            fontSize: 9,
            letterSpacing: 0.35,
          ),
        ),
      ),
    );
  }
}

class _EmptyStoriesCard extends StatelessWidget {
  const _EmptyStoriesCard({required this.sectionLabel});

  final String sectionLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Column(
        children: <Widget>[
          Icon(Icons.newspaper_outlined, color: scheme.primary, size: 30),
          const SizedBox(height: 10),
          Text(
            'No $sectionLabel stories available yet.',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Pull down to refresh the live feed.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

Future<void> _openArticle(BuildContext context, LatestUpdate story) async {
  final String? articleUrl = story.articleUrl?.trim();
  if (articleUrl == null || articleUrl.isEmpty) {
    await _showArticleUnavailable(context, story);
    return;
  }

  final Uri? uri = Uri.tryParse(articleUrl);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    await _showArticleUnavailable(context, story);
    return;
  }

  final ProviderContainer container =
      ProviderScope.containerOf(context, listen: false);
  try {
    final bool opened = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (opened) {
      container.read(storyMetaProvider.notifier).markRead(story).ignore();
    } else if (context.mounted) {
      await _showArticleUnavailable(context, story);
    }
  } on Object {
    if (context.mounted) {
      await _showArticleUnavailable(context, story);
    }
  }
}

Future<void> _showArticleUnavailable(
  BuildContext context,
  LatestUpdate story,
) async {
  if (!context.mounted) return;
  final ThemeData theme = Theme.of(context);
  final ColorScheme scheme = theme.colorScheme;
  final String url = story.articleUrl?.trim() ?? '';

  await showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        icon: Icon(Icons.public_off_rounded, color: scheme.tertiary),
        title: const Text('Source temporarily unavailable'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'This ${story.source} article could not be opened. The original news source may be unavailable on your network or may be blocking access from this device.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Original source',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                story.source,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (url.isNotEmpty) ...[
                const SizedBox(height: 10),
                SelectableText(
                  url,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
          if (url.isNotEmpty)
            FilledButton.tonal(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _openArticle(context, story);
              },
              child: const Text('Try again'),
            ),
        ],
      );
    },
  );
}


/// RSS descriptions often contain raw HTML (<p>, <a href=...>) and entities.
/// Strip them so excerpts read as clean text.
String _plainText(String html) {
  String strip(String v) => v.replaceAll(RegExp(r'<[^>]*>'), ' ');
  final String out = strip(
    strip(html)
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#8217;', '\u2019')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&'),
  );
  return out.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Bookmark toggle used on every story card (feed and Saved screen).
class _SaveButton extends ConsumerWidget {
  const _SaveButton({required this.story});

  final LatestUpdate story;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<LatestUpdate> favorites =
        ref.watch(favoriteStoriesProvider).value ?? const <LatestUpdate>[];
    final String id = CurrentAffairsStore.identityOf(story);
    final bool saved = favorites.any(
      (LatestUpdate item) => CurrentAffairsStore.identityOf(item) == id,
    );
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        // Capture everything before the await: on the Saved screen this card
        // disappears as soon as it is removed, and its context goes away.
        final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
        final FavoriteStoriesNotifier notifier =
            ref.read(favoriteStoriesProvider.notifier);
        HapticFeedback.selectionClick();
        try {
          await notifier.toggle(story);
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 3),
                content: Text(
                  saved ? 'Removed from saved articles' : 'Saved to study later',
                ),
                action: saved
                    ? SnackBarAction(
                        label: 'Undo',
                        onPressed: () => notifier.toggle(story).ignore(),
                      )
                    : null,
              ),
            );
        } on Object {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                duration: Duration(seconds: 2),
                content: Text('Could not update saved articles. Please try again.'),
              ),
            );
        }
      },
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (Widget child, Animation<double> animation) =>
              ScaleTransition(scale: animation, child: child),
          child: Icon(
            saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
            key: ValueKey<bool>(saved),
            size: 22,
            color: scheme.primary,
          ),
        ),
      ),
    );
  }
}

/// Everything the user bookmarked. Cards are identical to the feed cards
/// (image, source, RSS tag, time, bookmark). Stories are stored on the device,
/// so they can be read offline; the full article opens in the browser.
class SavedStoriesPage extends ConsumerStatefulWidget {
  const SavedStoriesPage({super.key});

  @override
  ConsumerState<SavedStoriesPage> createState() => _SavedStoriesPageState();
}

class _SavedStoriesPageState extends ConsumerState<SavedStoriesPage> {
  static const List<String> _filters = <String>[
    'All',
    'National',
    'International',
    'Opinions',
  ];

  String _query = '';
  int _filter = 0;

  /// Ids swiped away but not yet confirmed removed by storage, so the
  /// Dismissible leaves the tree immediately.
  final Set<String> _hidden = <String>{};

  bool _matches(LatestUpdate story) {
    final bool international = story.category.toLowerCase().contains('inter');
    final bool filterOk = switch (_filter) {
      1 => !international,
      2 => international,
      3 => story.isOpinion,
      _ => true,
    };
    if (!filterOk) return false;
    final String q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return story.headline.toLowerCase().contains(q) ||
        story.source.toLowerCase().contains(q);
  }

  String? _savedLabel(DateTime? savedAt) {
    if (savedAt == null) return null;
    final Duration age = DateTime.now().difference(savedAt);
    if (age.inMinutes < 1) return 'Saved just now';
    if (age.inMinutes < 60) return 'Saved ${age.inMinutes}m ago';
    if (age.inHours < 24) return 'Saved ${age.inHours}h ago';
    if (age.inDays == 1) return 'Saved yesterday';
    return 'Saved ${age.inDays}d ago';
  }

  Future<void> _remove(LatestUpdate story) async {
    final String id = CurrentAffairsStore.identityOf(story);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final FavoriteStoriesNotifier notifier =
        ref.read(favoriteStoriesProvider.notifier);
    setState(() => _hidden.add(id));
    try {
      await notifier.toggle(story);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: const Text('Removed from saved articles'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => notifier.toggle(story).ignore(),
            ),
          ),
        );
    } on Object {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 2),
            content: Text('Could not update saved articles. Please try again.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _hidden.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AsyncValue<List<LatestUpdate>> saved =
        ref.watch(favoriteStoriesProvider);
    final StoryMeta meta =
        ref.watch(storyMetaProvider).value ?? const StoryMeta();
    final List<LatestUpdate> stories = saved.value ?? const <LatestUpdate>[];
    final List<LatestUpdate> visible = stories
        .where(
          (LatestUpdate s) =>
              !_hidden.contains(CurrentAffairsStore.identityOf(s)) &&
              _matches(s),
        )
        .toList(growable: false);
    final bool showSearch = stories.length >= 3 || _query.isNotEmpty;
    final bool showChips = stories.length >= 2;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('Saved articles'),
            if (stories.isNotEmpty)
              Text(
                '${stories.length} ${stories.length == 1 ? 'article' : 'articles'} to read later',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
      body: stories.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: saved.isLoading
                    ? const CircularProgressIndicator()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.bookmark_border_rounded,
                              size: 36,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Nothing saved yet',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Tap the bookmark on any story to keep it here for later.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
              ),
            )
          : Column(
              children: <Widget>[
                if (showSearch)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: TextField(
                      onChanged: (String v) => setState(() => _query = v),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Search saved articles',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        filled: true,
                        fillColor: scheme.surfaceContainerHigh,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                if (showChips)
                  SizedBox(
                    height: 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: _filters.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (BuildContext context, int index) {
                        return ChoiceChip(
                          label: Text(_filters[index]),
                          selected: _filter == index,
                          onSelected: (_) => setState(() => _filter = index),
                        );
                      },
                    ),
                  ),
                Expanded(
                  child: visible.isEmpty
                      ? Center(
                          child: Text(
                            'No matching articles',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (BuildContext context, int index) {
                            final LatestUpdate story = visible[index];
                            final String id =
                                CurrentAffairsStore.identityOf(story);
                            return Dismissible(
                              key: ValueKey<String>(id),
                              direction: DismissDirection.endToStart,
                              onDismissed: (_) => _remove(story),
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 22),
                                decoration: BoxDecoration(
                                  color: scheme.errorContainer,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Icon(
                                  Icons.bookmark_remove_rounded,
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                              child: _EditorialStoryCard(
                                story: story,
                                savedLabel: _savedLabel(meta.savedTime(id)),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
