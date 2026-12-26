import 'package:flutter_test/flutter_test.dart';
import 'package:majika/core/models/offline_title.dart';
import 'package:majika/core/recommendations/offline_ranker.dart';

OfflineTitle _title(String name, String medium, String tags, [int? rating]) =>
    OfflineTitle(
      title: name,
      medium: medium,
      tags: tags.split(' '),
      rating: rating,
    );

void main() {
  test('cold start has no invented evidence and stable title/medium ties', () {
    final game = _title('Dusk', 'Game', 'quiet');
    final film = _title('Dusk', 'Film', 'quiet');
    final book = _title('afterglow', 'Book', 'quiet');
    final entries = [game, film, book];
    expect(rankOffline([]), isEmpty);
    for (final order in [entries, entries.reversed]) {
      final picks = rankOffline(order);
      expect(picks.map((p) => p.item), [book, film, game]);
      expect(picks.map((p) => p.score), everyElement(0));
      expect(picks.map((p) => p.reasons), everyElement(isEmpty));
    }
  });

  test('a medium filter keeps positive and negative cross-media evidence', () {
    final game = _title('Archive', 'Game', 'mystery', 5);
    final film = _title('Festival', 'Film', 'noisy', 1);
    final book = _title('Ledger', 'Book', 'mystery', 4);
    final show = _title('Signs', 'TV', 'mystery');
    final mixed = _title('Side street', 'TV', 'mystery noisy new');
    final entries = [
      game,
      film,
      book,
      mixed,
      show,
      _title('Parade', 'Anime', 'noisy'),
    ];
    final picks = rankOffline(entries, medium: 'TV');
    expect(picks.map((p) => p.item), [show, mixed]);
    expect(picks.first.score, 1.5);
    expect(picks.last.score, -0.5);
    final reasons = picks.last.reasons;
    expect(reasons.map((r) => r.tag), ['noisy', 'mystery']);
    expect(reasons.map((r) => r.points), [-2, 1.5]);
    expect(reasons.first.sources, [film]);
    expect(reasons.last.sources, [game, book]);
    expect(rankOffline(entries, medium: 'Film'), isEmpty);
    expect(rankOffline(entries), hasLength(3));
  });

  test(
    'rating a pick removes it and correcting that rating reranks the rest',
    () {
      final quiet = _title('Window', 'Manga', 'quiet');
      final bright = _title('Beacon', 'Anime', 'bright');
      List<OfflinePick> picks([int? rating]) => rankOffline([
        quiet,
        bright,
        _title('Estuary', 'Film', 'quiet', rating),
      ]);

      expect(picks().length, 3);
      expect(picks(5).map((p) => p.item), [quiet, bright]);
      expect(picks(1).map((p) => p.item), [bright, quiet]);
      expect(picks(3).last.reasons.single.points, 0);
      expect(picks().last.reasons, isEmpty);
    },
  );

  test('weights work alone and can cancel ratings without hiding sources', () {
    final rated = _title('Copper', 'Game', 'warm', 5);
    final book = _title('Letters', 'Book', 'warm');
    final film = _title('Tundra', 'Film', 'cold');
    final entries = [rated, book, film];
    final picks = rankOffline(entries, weights: {'warm': -2, 'cold': 1});
    expect(picks.map((p) => p.item), [film, book]);
    expect(picks.first.score, 1);
    expect(picks.first.reasons.single.sources, isEmpty);
    expect(picks.last.score, 0);
    expect(picks.last.reasons.single.weight, -2);
    expect(picks.last.reasons.single.sources, [rated]);
    expect(rankOffline(entries).first.item, book);
  });

  test('rounded reasons sum to the score and equal scores use title order', () {
    final picks = rankOffline([
      _title('Pine', 'Film', 'forest', 4),
      _title('Ash', 'Book', 'forest', 3),
      _title('Fir', 'Game', 'forest', 3),
      _title('Pearl', 'TV', 'sea', 5),
      _title('Reef', 'Manga', 'sea', 3),
      _title('Coral', 'Anime', 'sea', 3),
      _title('Wheat', 'Film', 'fields', 4),
      _title('Shore', 'Book', 'forest sea'),
      _title('Grove', 'Book', 'fields'),
    ]);
    expect(picks.map((p) => p.score), [1, 1]);
    expect(picks.first.item.title, 'Grove');
    expect(picks.last.reasons.map((r) => r.points), [0.7, 0.3]);
  });
}
