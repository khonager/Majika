import 'package:flutter/material.dart';
import 'package:majika/core/models/offline_title.dart';
import 'package:majika/core/recommendations/offline_ranker.dart';
import 'package:majika/core/storage/offline_csv.dart';
import 'package:majika/core/storage/offline_shelf.dart';
import 'package:majika/ui/offline/offline_editors.dart';
import 'package:majika/ui/shared/glass_panel.dart';

// Fictional examples, only loaded on request. The sample never touches storage.
const _sample = '''title,medium,rating,tags
The Paper Observatory,Game,5,mystery|exploration
Morning at Pier Six,Anime,4,quiet|found family
Cinder Circuit,Film,1,combat|racing
A Map of Small Hours,Book,,exploration|mystery|quiet
The Lantern Station,TV,,mystery|found family
Letters from a Tidemill,Manga,,quiet|friendship
Midnight Relay,Game,,racing|mystery
Sunward Bound,Film,,exploration|adventure
The Glass Arena,Anime,,combat''';

class OfflineScreen extends StatefulWidget {
  const OfflineScreen({super.key});

  static void open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => const OfflineScreen()),
  );

  @override
  State<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<OfflineScreen> {
  OfflineShelf? _shelf;
  bool _demo = false;
  bool _failed = false;
  bool _rated = false;
  String? _medium;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final shelf = await OfflineShelf.load();
      if (mounted) setState(() => _shelf = shelf);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _switchSample() {
    setState(() {
      _demo = !_demo;
      _rated = false;
      _medium = null;
      _shelf = _demo
          ? const OfflineShelf.empty().change(parseOfflineCsv(_sample))
          : const OfflineShelf.empty();
    });
  }

  Future<void> _edit(Widget editor) async {
    final updated = await showDialog<OfflineShelf>(
      context: context,
      barrierDismissible: false,
      builder: (context) => editor,
    );
    if (!mounted || updated == null) return;
    setState(() {
      _shelf = updated;
      if (editor is CsvEditor) {
        _medium = null;
        _rated = !updated.titles.any((item) => item.rating == null);
      } else if (editor is TitleEditor) {
        if (editor.item == null) {
          _rated = updated.titles.last.rating != null;
          if (_medium != updated.titles.last.medium) _medium = null;
        }
        if (updated.titles.isEmpty) {
          _medium = null;
          _rated = false;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final shelf = _shelf;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Offline picks'),
        backgroundColor: Colors.transparent,
        actions: [
          if (_demo)
            TextButton(
              onPressed: _switchSample,
              child: const Text('Exit sample'),
            )
          else if (shelf != null)
            IconButton(
              tooltip: 'Import CSV',
              icon: const Icon(Icons.file_upload_outlined),
              onPressed: () => _edit(CsvEditor(shelf: shelf)),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),
            child: shelf != null
                ? _content(shelf)
                : _failed
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Could not read your offline titles. Your data has been left untouched. Try reopening Offline picks.',
                    ),
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      ),
    );
  }

  Widget _content(OfflineShelf shelf) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.secondary;
    final add = FilledButton.icon(
      onPressed: () => _edit(TitleEditor(shelf: shelf, medium: _medium)),
      icon: const Icon(Icons.add_rounded),
      label: const Text('Add title'),
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: const Color(0xFF0F1713),
      ),
    );

    if (shelf.titles.isEmpty && !_demo) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: GlassPanel(
          padding: const EdgeInsets.all(24),
          color: const Color(0xBF1B2124),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.auto_awesome_mosaic_rounded, color: accent, size: 38),
              const SizedBox(height: 20),
              Text(
                'What should you try next?',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Rate a favorite, then add a few unrated titles. Shared tags connect a game you loved to a book, film or show you might enjoy.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Your titles and ratings stay on this device. No account or AI model needed.',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  add,
                  OutlinedButton.icon(
                    onPressed: () => _edit(CsvEditor(shelf: shelf)),
                    icon: const Icon(Icons.file_upload_outlined),
                    label: const Text('Import CSV'),
                  ),
                  TextButton(
                    onPressed: _switchSample,
                    child: const Text('Try a sample'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final picks = rankOffline(
      shelf.titles,
      weights: shelf.weights,
      medium: _medium,
    );
    final ratings = shelf.titles.reversed
        .where(
          (item) =>
              item.rating != null &&
              (_medium == null || item.medium == _medium),
        )
        .toList();
    final count = _rated ? ratings.length : picks.length;
    final cold = picks.every((pick) => pick.reasons.isEmpty);
    final tie = picks.length > 1 && picks.first.score == picks[1].score;
    final status = _rated
        ? 'Edit any rating to update your picks across all media.'
        : cold && picks.isNotEmpty
        ? 'No matching ratings yet. Rate a title with a shared tag or tune your tags. Titles are in alphabetical order.'
        : 'Shared tags connect your ratings across all media. Ties are alphabetical.';
    return CustomScrollView(
      key: ValueKey((_demo, _rated, _medium)),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_demo)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      'FICTIONAL SAMPLE   /   Changes are temporary',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!_demo) add,
                    OutlinedButton.icon(
                      onPressed: shelf.titles.isEmpty
                          ? null
                          : () => _edit(TagEditor(shelf: shelf, demo: _demo)),
                      icon: const Icon(Icons.tune_rounded),
                      label: Text(
                        shelf.weights.isEmpty
                            ? 'Tune tags'
                            : 'Tune tags (${shelf.weights.length})',
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Filter by medium',
                      initialValue: _medium ?? 'All media',
                      onSelected: (kind) => setState(
                        () => _medium = kind == 'All media' ? null : kind,
                      ),
                      itemBuilder: (context) => [
                        for (final kind in ['All media', ...OfflineTitle.media])
                          PopupMenuItem(value: kind, child: Text(kind)),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_medium ?? 'All media'),
                            const Icon(Icons.keyboard_arrow_down_rounded),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  children: [
                    for (final rated in [false, true])
                      ChoiceChip(
                        selected: _rated == rated,
                        showCheckmark: false,
                        label: Text(
                          rated
                              ? 'Rated · ${ratings.length}'
                              : 'Up next · ${picks.length}',
                        ),
                        onSelected: (_) => setState(() => _rated = rated),
                        selectedColor: accent.withValues(alpha: 0.19),
                        labelStyle: TextStyle(
                          color: _rated == rated ? accent : Colors.white70,
                          fontWeight: FontWeight.w600,
                        ),
                        side: BorderSide(
                          color: _rated == rated
                              ? accent.withValues(alpha: 0.42)
                              : Colors.white12,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  status,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white70,
                  ),
                ),
                if (count == 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Text(
                      _medium != null
                          ? 'No titles here. Try All media.'
                          : _rated
                          ? 'Your rated titles will appear here.'
                          : 'Add an unrated title to see how it fits.',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          sliver: SliverList.builder(
            itemCount: count,
            itemBuilder: (context, index) {
              final pick = _rated ? null : picks[index];
              final item = pick?.item ?? ratings[index];
              return _TitleCard(
                key: ValueKey(item.key),
                item: item,
                pick: pick,
                lead: index == 0 && !tie && (pick?.score ?? 0) > 0,
                onEdit: () =>
                    _edit(TitleEditor(shelf: shelf, item: item, demo: _demo)),
              );
            },
          ),
        ),
      ],
    );
  }
}

String _signed(num n) =>
    '${n > 0 ? '+' : ''}${n.toStringAsFixed(n == n.round() ? 0 : 1)}';

String _points(num value) =>
    '${_signed(value)} ${value.abs() == 1 ? 'pt' : 'pts'}';

class _TitleCard extends StatelessWidget {
  final OfflineTitle item;
  final OfflinePick? pick;
  final bool lead;
  final VoidCallback onEdit;

  const _TitleCard({
    super.key,
    required this.item,
    required this.pick,
    required this.lead,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.secondary;
    final (icon, tint) = switch (item.medium) {
      'Game' => (Icons.sports_esports_rounded, const Color(0xFFADACFF)),
      'Film' => (Icons.movie_creation_rounded, const Color(0xFFF9B68B)),
      'TV' => (Icons.live_tv_rounded, const Color(0xFFA9D7FC)),
      'Anime' => (Icons.animation_rounded, const Color(0xFFF6A4C1)),
      'Manga' => (Icons.auto_stories_rounded, const Color(0xFFFFDA85)),
      _ => (Icons.menu_book_rounded, accent),
    };
    final match = pick;
    final score = match?.score ?? 0;
    final evidence = match?.reasons
        .where((reason) => reason.points > 0)
        .firstOrNull;
    final source = evidence?.sources
        .where((entry) => entry.rating! > 3)
        .firstOrNull;
    return Container(
      padding: EdgeInsets.all(lead ? 20 : 16),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: lead ? const Color(0xFF1C302D) : const Color(0xFF191D22),
        border: Border.all(
          color: lead ? accent.withValues(alpha: 0.4) : Colors.white12,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: tint),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  lead ? 'Top pick  ·  ${item.medium}' : item.medium,
                  style: theme.textTheme.labelLarge?.copyWith(color: tint),
                ),
              ),
              if (match != null)
                Text(
                  _points(score),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: score < 0
                        ? const Color(0xFFFFB3A5)
                        : score > 0
                        ? accent
                        : Colors.white60,
                  ),
                )
              else
                Text(
                  '★ ${item.rating}/5',
                  style: const TextStyle(
                    color: Color(0xFFFFCF85),
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            item.title,
            style:
                (lead
                        ? theme.textTheme.headlineSmall
                        : theme.textTheme.titleLarge)
                    ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            item.tags.join('  ·  '),
            style: const TextStyle(color: Colors.white70),
          ),
          if (lead && evidence != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                source == null
                    ? 'You added ${_points(evidence.weight)} for “${evidence.tag}”.'
                    : 'Shares “${evidence.tag}” with ${source.title} (${source.medium}, ${source.rating}/5).',
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (match != null)
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _Explanation(pick: match),
                  ),
                  child: const Text('Why this pick?'),
                ),
              TextButton.icon(
                onPressed: onEdit,
                icon: Icon(
                  match == null
                      ? Icons.edit_outlined
                      : Icons.star_border_rounded,
                  size: 19,
                ),
                label: Text(match == null ? 'Edit rating' : 'Rate or edit'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Explanation extends StatelessWidget {
  final OfflinePick pick;

  const _Explanation({required this.pick});

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.secondary;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      scrollable: true,
      title: Text(pick.item.title),
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Match score   ${_points(pick.score)}',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(color: accent),
            ),
            const SizedBox(height: 12),
            if (pick.reasons.isEmpty)
              const Text(
                'No shared ratings or tag adjustments yet. This title has a neutral score.',
              )
            else ...[
              const Text(
                'Each tag takes its average rating minus 3, then adds your adjustment. We round to tenths and add the tag scores. Unrated tags start at zero.',
              ),
              for (final reason in pick.reasons) ...[
                const Divider(height: 28),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        reason.tag,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      _points(reason.points),
                      style: TextStyle(
                        color: reason.points < 0
                            ? const Color(0xFFFFB3A5)
                            : accent,
                      ),
                    ),
                  ],
                ),
                Text(
                  'Ratings ${_signed(reason.points - reason.weight)}   ·   Adjustment ${_signed(reason.weight)}',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 6),
                if (reason.sources.isNotEmpty)
                  Text(
                    reason.sources
                        .map(
                          (source) =>
                              '${source.title} · ${source.medium} · ${source.rating}/5',
                        )
                        .join('\n'),
                  ),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
