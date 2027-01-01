import 'dart:convert';
import 'dart:math';
import 'package:majika/core/models/media_item.dart';
import 'package:majika/core/models/recommendation.dart';
import 'package:majika/core/models/recommendation_query.dart';
import 'package:majika/core/models/taste_profile.dart';

String _clip(String s, int n) => s.trim().length <= n
    ? s.trim()
    : String.fromCharCodes(s.trim().runes.take(n ~/ 2));
String _key(String tag) => tag.toLowerCase().trim();

class PickEvidence {
  final Recommendation pick;
  final List<String> evidence;
  final List<String> cautions;
  final double weight;
  PickEvidence(this.pick, this.evidence, this.cautions, this.weight);

  Map<String, Object> encode(int index) {
    final item = pick.item;
    return {
      'id': index,
      'title': _clip(item.title, 160),
      'format': _clip('${item.mediaType} ${item.format}', 60),
      'synopsis': _clip(
        (item.description ?? '').replaceAll(RegExp('<[^>]*>'), ' '),
        600,
      ),
      'tags': item.tags
          .where((t) => t.trim().isNotEmpty)
          .take(16)
          .map((t) => _clip(t, 60))
          .toList(),
      'evidence': evidence,
      'cautions': cautions,
    };
  }
}

class PickComparison {
  final List<PickEvidence> options;
  final RecommendationQuery query;
  PickComparison._(this.options, this.query);

  factory PickComparison(
    List<Recommendation> picks,
    List<TasteProfile> profiles,
    RecommendationQuery query, {
    List<MediaItem> saved = const [],
    List<MediaItem> hidden = const [],
  }) {
    final seen = hidden.map((x) => x.id).toSet();
    final options = <PickEvidence>[];
    final savedTags = {
      for (final x in saved)
        for (final t in x.tags) _key(t),
    };
    final hiddenTags = {
      for (final x in hidden)
        for (final t in x.tags) _key(t),
    };
    final prefs = <String>{};
    final played = <String>{}, recent = <String>{};
    final negatives = <String>{};
    for (final profile in profiles) {
      for (final item in profile.highRatedItems) {
        if (item.mediaType != 'GAME' && (item.rating ?? 0) >= 8) {
          for (final t in item.tags) {
            prefs.add(_key(t));
          }
        }
      }
      for (final item in profile.library) {
        if (item.mediaType == 'GAME') {
          if ((item.playtimeMinutes ?? 0) >= 600) {
            played.addAll(item.tags.map(_key));
          }
          if ((item.recentPlaytimeMinutes ?? 0) > 0) {
            recent.addAll(item.tags.map(_key));
          }
          continue;
        }
        if (item.status == 'DROPPED' ||
            (item.rating != null && item.rating! > 0 && item.rating! <= 4)) {
          negatives.addAll(item.tags.map(_key));
        }
      }
    }
    for (final pick in picks) {
      final item = pick.item;
      if (item.id.isEmpty ||
          item.title.trim().isEmpty ||
          !seen.add(item.id) ||
          item.isAdult && !query.allowsAdult) {
        continue;
      }
      final tags = item.tags.where((s) => s.trim().isNotEmpty).toSet();
      final requested = {
        ...query.selectedTags,
        ...query.inferredTags(tags),
      }.map(_key).toSet();
      final positive = <String>{}, risks = <String>{};
      for (final tag in tags) {
        final key = _key(tag);
        if (requested.contains(key)) {
          positive.add('Matches your request for $tag');
        } else if (savedTags.contains(key)) {
          positive.add('$tag appears in your saved picks');
        } else if (recent.contains(key)) {
          positive.add('Shares $tag with a game you played recently');
        } else if (played.contains(key)) {
          positive.add('Shares $tag with a game you played for 10+ hours');
        } else if (prefs.contains(key)) {
          positive.add('Shares $tag with a highly rated title');
        }
        if (hiddenTags.contains(key)) {
          risks.add('$tag also appears in a hidden title');
        }
        if (negatives.contains(key)) {
          risks.add('$tag overlaps a low rating or dropped title');
        }
      }
      for (final profile in profiles) {
        for (final name in item.studios.where(
          profile.favoriteStudios.contains,
        )) {
          positive.add('Features favorite studio $name');
        }
        for (final name in item.characters.where(
          profile.favoriteCharacters.contains,
        )) {
          positive.add('Features favorite character $name');
        }
        for (final tag in tags.where(profile.favoriteGenres.contains)) {
          final key = _key(tag);
          if (!requested.contains(key) &&
              !savedTags.contains(key) &&
              !played.contains(key) &&
              !recent.contains(key) &&
              !prefs.contains(key)) {
            positive.add('$tag is among your top interests');
          }
        }
      }
      final affinity = positive.length;
      if (affinity == 0 && tags.isNotEmpty) {
        positive.add('Catalog tags include ${tags.take(2).join(", ")}');
      }
      if (positive.isEmpty) positive.add('Catalog format: ${item.format}');
      final score = pick.matchScore.clamp(0, 100).toDouble();
      final weight = affinity == 0
          ? 0.0
          : (1 + score / 50) * min(affinity, 5) / (1 + risks.length * 2);
      options.add(
        PickEvidence(
          pick,
          positive.take(12).map((s) => _clip(s, 180)).toSet().toList(),
          risks.take(6).map((s) => _clip(s, 100)).toList(),
          weight,
        ),
      );
      if (options.length == 24) break;
    }
    return PickComparison._(options, query);
  }

  Map<String, Object> get payload => {
    'request': _clip(query.request, 500),
    'filters': {...query.selectedTags, ...query.formats, ...query.mediaTypes}
        .where((s) => s.trim().isNotEmpty)
        .take(16)
        .map((s) => _clip(s, 60))
        .toList(),
    'candidates': [
      for (int i = 0; i < options.length; i++) options[i].encode(i),
    ],
  };

  List<Recommendation> explain([Object? response]) {
    final rows = response == null
        ? [
            for (final (i, o) in options.indexed)
              {
                'id': i,
                'why': [for (int j = 0; j < min(2, o.evidence.length); j++) j],
              },
          ]
        : response is Map && response.length == 1
        ? response['ranking']
        : null;
    if (rows is! List || rows.length != options.length) {
      throw const FormatException();
    }
    final seen = <int>{};
    final results = <Recommendation>[];
    for (final row in rows) {
      if (row is! Map || row.length != 2) throw const FormatException();
      final id = row['id'], why = row['why'];
      if (id is! int ||
          id < 0 ||
          id >= options.length ||
          !seen.add(id) ||
          why is! List ||
          why.isEmpty ||
          why.length > 2 ||
          why.toSet().length != why.length) {
        throw const FormatException();
      }
      final o = options[id];
      if (why.any((j) => j is! int || j < 0 || j >= o.evidence.length)) {
        throw const FormatException();
      }
      final reason = [
        for (final j in why) o.evidence[j],
        if (o.cautions.isNotEmpty) 'Trade-off: ${o.cautions.first}',
      ].join('. ');
      results.add(
        o.pick.copyWith(
          isAiPick: response != null,
          isTopPick: results.isEmpty,
          reason: '$reason.',
        ),
      );
    }
    if (results.length >= 2) {
      final top = results.first, other = results[1];
      final a = options[rows[0]['id']], b = options[rows[1]['id']];
      final unique = (rows[0]['why'] as List)
          .map((j) => a.evidence[j])
          .where((s) => !b.evidence.contains(s));
      final shown = top.reason;
      final difference = unique.isNotEmpty
          ? 'Edge over ${other.item.title}: ${unique.first}.'
          : b.cautions.any((s) => !a.cautions.contains(s))
          ? 'Unlike this pick, ${other.item.title} has a caution: ${b.cautions.firstWhere((s) => !a.cautions.contains(s))}.'
          : '${other.item.title} shares the same cited strengths. There’s no clear winner on those signals.';
      final rest = unique.isEmpty
          ? shown
          : shown.replaceFirst('${unique.first}.', '').trim();
      results[0] = top.copyWith(
        reason: [if (rest.isNotEmpty) rest, difference].join('\n'),
      );
    }
    return results;
  }
}

class TasteShuffle {
  final Random random;
  TasteShuffle([Random? rng]) : random = rng ?? Random();
  final _recent = <String>[];
  Recommendation? next(PickComparison comparison) {
    final choices = comparison.options.where((o) => o.weight > 0).toList();
    if (choices.isEmpty) return null;
    while (_recent.isNotEmpty &&
        choices.every((o) => _recent.contains(o.pick.item.id))) {
      _recent.removeAt(0);
    }
    choices.removeWhere((o) => _recent.contains(o.pick.item.id));
    if (choices.length > 1 && _recent.isEmpty) {
      choices.removeWhere((o) => o == comparison.options.first);
    }
    var draw =
        random.nextDouble() * choices.fold<double>(0, (n, o) => n + o.weight);
    final choice = choices.firstWhere(
      (o) => (draw -= o.weight) <= 0,
      orElse: () => choices.last,
    );
    _recent.add(choice.pick.item.id);
    if (_recent.length > 5) _recent.removeAt(0);
    return choice.pick.copyWith(
      isTopPick: false,
      isAiPick: false,
      reason:
          "${[...choice.evidence.take(2), ...choice.cautions.take(1)].join('. ')}.",
    );
  }
}

typedef CompareCall = Future<Object?> Function(Map<String, Object>);

class ComparisonSession {
  String? _snapshot;
  Object? _reply;
  int _revision = 0;
  void cancel() {
    _revision++;
  }

  bool cached(PickComparison c) => _snapshot == jsonEncode(c.payload);
  Future<List<Recommendation>?> run(PickComparison c, CompareCall call) async {
    final revision = ++_revision;
    final data = c.payload;
    final result = cached(c)
        ? _reply
        : await call(data).timeout(const Duration(seconds: 50));
    if (revision != _revision) return null;
    if (result == null) throw const FormatException();
    final picks = c.explain(result);
    _snapshot = jsonEncode(data);
    _reply = result;
    return picks;
  }
}
