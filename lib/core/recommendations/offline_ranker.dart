import 'package:majika/core/models/offline_title.dart';

class OfflinePick {
  final OfflineTitle item;
  final List<OfflineReason> reasons;
  final double score;

  OfflinePick._(this.item, List<OfflineReason> reasons)
    : reasons = List.unmodifiable(reasons),
      score = reasons.fold<int>(0, (sum, reason) => sum + reason._tenths) / 10;
}

/// A tag's supporting ratings and the user's explicit adjustment, if any.
class OfflineReason {
  final String tag;
  final int weight;
  final List<OfflineTitle> sources;
  final int _tenths;

  double get points => _tenths / 10;

  OfflineReason._(this.tag, this.weight, List<OfflineTitle> rated)
    : sources = List.unmodifiable(rated),
      _tenths = weight * 10 + _affinity(rated);

  // Average instead of summing so frequently used tags do not swamp others.
  // Round each reason once and add integer tenths so displayed ties stay ties.
  static int _affinity(List<OfflineTitle> rated) {
    if (rated.isEmpty) return 0;
    final total = rated.fold<int>(0, (sum, item) => sum + (item.rating! - 3));
    return (10 * total / rated.length).round();
  }
}

/// Ranks only unrated titles. Filtering by medium never discards evidence
/// from other media. Unknown tags contribute nothing, even on a cold start.
List<OfflinePick> rankOffline(
  Iterable<OfflineTitle> titles, {
  Map<String, int> weights = const {},
  String? medium,
}) {
  final evidence = <String, List<OfflineTitle>>{};
  final candidates = <OfflineTitle>[];
  for (final item in titles) {
    if (item.rating == null) {
      if (medium == null || item.medium == medium) candidates.add(item);
    } else {
      for (final tag in item.tags) {
        (evidence[tag] ??= []).add(item);
      }
    }
  }

  // Share each tag's evidence across all picks, even for large imports.
  final signals = <String, OfflineReason>{};
  for (final tag in {...evidence.keys, ...weights.keys}) {
    final weight = weights[tag] ?? 0;
    final rated = evidence[tag] ?? const <OfflineTitle>[];
    if (weight == 0 && rated.isEmpty) continue;
    signals[tag] = OfflineReason._(tag, weight, rated);
  }

  final picks = <OfflinePick>[];
  for (final item in candidates) {
    final reasons = [for (final tag in item.tags) ?signals[tag]]
      ..sort((a, b) {
        final impact = b._tenths.abs().compareTo(a._tenths.abs());
        return impact != 0 ? impact : a.tag.compareTo(b.tag);
      });
    picks.add(OfflinePick._(item, reasons));
  }
  return picks..sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final byTitle = a.item.title.toLowerCase().compareTo(
      b.item.title.toLowerCase(),
    );
    return byTitle != 0 ? byTitle : a.item.medium.compareTo(b.item.medium);
  });
}
