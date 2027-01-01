import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:majika/core/firebase/firebase_bootstrap.dart';
import 'package:majika/core/models/recommendation.dart';
import 'package:majika/core/models/recommendation_query.dart';
import 'package:majika/core/models/taste_profile.dart';
import 'package:majika/core/recommendations/pick_comparison.dart';
import 'package:majika/ui/shared/media_actions.dart';

Future<Object?> _ownerCall(Map<String, Object> data) async {
  if (!FirebaseBootstrap.isConfigured ||
      FirebaseAuth.instance.currentUser == null) {
    throw StateError('Owner sign-in required');
  }
  final fn = FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(
    'comparePicks',
    options: HttpsCallableOptions(timeout: const Duration(seconds: 48)),
  );
  return (await fn.call(data)).data;
}

class PickTools extends StatefulWidget {
  final List<Recommendation> picks;
  final List<TasteProfile> profiles;
  final RecommendationQuery query;
  final CompareCall? compare;
  const PickTools({
    super.key,
    required this.picks,
    required this.profiles,
    required this.query,
    this.compare,
  });
  @override
  State<PickTools> createState() => _PickToolsState();
}

class _PickToolsState extends State<PickTools> {
  final shuffle = TasteShuffle();
  final session = ComparisonSession();
  @override
  void dispose() {
    session.cancel();
    super.dispose();
  }

  void open(bool random) {
    FocusManager.instance.primaryFocus?.unfocus();
    final library = MediaLibraryScope.of(context);
    final comparison = PickComparison(
      widget.picks,
      widget.profiles,
      widget.query,
      saved: library.saved,
      hidden: library.hidden,
    );
    final draw = random ? shuffle.next(comparison) : null;
    if (comparison.options.isEmpty || random && draw == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No matching taste signals here yet. Save a title or try a tag.',
          ),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => MediaLibraryScope(
        library: library,
        child: _ComparisonSheet(
          comparison,
          session,
          widget.compare ?? _ownerCall,
          shuffle,
          draw,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    children: [
      TextButton.icon(
        onPressed: () => open(true),
        icon: const Icon(Icons.shuffle_rounded, size: 18),
        label: const Text('Shuffle'),
      ),
      TextButton.icon(
        onPressed: () => open(false),
        icon: const Icon(Icons.compare_arrows_rounded, size: 18),
        label: const Text('Compare picks'),
      ),
    ],
  );
}

class _ComparisonSheet extends StatefulWidget {
  final PickComparison comparison;
  final ComparisonSession session;
  final CompareCall call;
  final TasteShuffle shuffle;
  final Recommendation? draw;
  const _ComparisonSheet(
    this.comparison,
    this.session,
    this.call,
    this.shuffle,
    this.draw,
  );
  @override
  State<_ComparisonSheet> createState() => _ComparisonSheetState();
}

class _ComparisonSheetState extends State<_ComparisonSheet> {
  late List<Recommendation> picks = widget.draw == null
      ? widget.comparison.explain()
      : [widget.draw!];
  bool waiting = false, cloud = false, failed = false;
  int generation = 0;
  void cancel() {
    generation++;
    widget.session.cancel();
    waiting = false;
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }

  Future<void> compare() async {
    if (!widget.session.cached(widget.comparison)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Compare with OpenAI?'),
          content: SingleChildScrollView(
            child: Text(
              'Requires the owner’s configured gateway and sign-in. This one request may cost the owner money. Sends your submitted search, filters, ${picks.length} catalog entries and matching taste signals (including saved, hidden and rating overlaps). No account name or full history. Do not include private details in your search.\n\nCanceling stops display, but cannot undo a submitted request.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Stay local'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Send once'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    final run = ++generation;
    setState(() {
      waiting = true;
      failed = false;
    });
    try {
      final result = await widget.session.run(widget.comparison, widget.call);
      if (!mounted || generation != run || result == null) return;
      setState(() {
        cloud = true;
        picks = result;
      });
    } catch (_) {
      if (mounted && generation == run) setState(() => failed = true);
    } finally {
      if (mounted && generation == run) setState(() => waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final random = widget.draw != null;
    final theme = Theme.of(context);
    final library = MediaLibraryScope.of(context);
    return FractionallySizedBox(
      heightFactor: random ? 0.65 : 0.9,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 40),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  random
                      ? 'Taste shuffle'
                      : cloud
                      ? 'OpenAI comparison'
                      : 'Compare picks',
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (random) ...[
            const Text(
              'Drawn locally from your matches. Stronger signals get better odds.',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  final draw = widget.shuffle.next(widget.comparison);
                  if (draw != null) setState(() => picks = [draw]);
                },
                icon: const Icon(Icons.shuffle),
                label: const Text('Shuffle again'),
              ),
            ),
          ] else ...[
            Text(
              cloud
                  ? 'Ranked by the owner gateway using catalog evidence.'
                  : 'Current order · ${picks.length} picks. Explanations are assembled on this device.',
            ),
            if (waiting) const LinearProgressIndicator(),
            if (picks.length > 1)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: Icon(
                    waiting
                        ? Icons.stop_circle_outlined
                        : cloud
                        ? Icons.undo
                        : Icons.auto_awesome_outlined,
                  ),
                  label: Text(
                    waiting
                        ? 'Cancel comparison'
                        : cloud
                        ? 'Show original order'
                        : widget.session.cached(widget.comparison)
                        ? 'Show cached comparison'
                        : 'Compare with OpenAI',
                  ),
                  onPressed: waiting
                      ? () => setState(cancel)
                      : cloud
                      ? () => setState(() {
                          cloud = false;
                          picks = widget.comparison.explain();
                        })
                      : compare,
                ),
              ),
            if (failed)
              const Text(
                'Comparison unavailable. Check owner sign-in, gateway setup and daily limit. Your original order is unchanged.',
              ),
          ],
          for (final (i, pick) in picks.indexed) ...[
            const Divider(height: 26),
            Text(
              random
                  ? pick.item.serviceLabel
                  : i == 0
                  ? 'TOP PICK  ·  ${pick.item.serviceLabel}'
                  : '${i + 1}  ·  ${pick.item.serviceLabel}',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.secondary,
              ),
            ),
            const SizedBox(height: 6),
            Text(pick.item.title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(pick.reason, style: theme.textTheme.bodyLarge),
            Wrap(
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 17),
                  label: const Text('Open title'),
                  onPressed: () => openMediaPage(context, pick.item),
                ),
                TextButton.icon(
                  icon: Icon(
                    library.isSaved(pick.item)
                        ? Icons.bookmark
                        : Icons.bookmark_border,
                    size: 17,
                  ),
                  label: Text(library.isSaved(pick.item) ? 'Saved' : 'Save'),
                  onPressed: () async {
                    try {
                      await library.toggleSaved(pick.item);
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Could not save this change.'),
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
