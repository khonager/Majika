import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:majika/core/models/offline_title.dart';
import 'package:majika/core/storage/local_profile_store.dart';
import 'package:majika/core/storage/media_library.dart';
import 'package:majika/core/storage/offline_shelf.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const empty = OfflineShelf.empty();
  final game = OfflineTitle(
    title: 'North Tide',
    medium: 'Game',
    tags: ['Quiet', 'Exploration'],
    rating: 5,
  );
  final film = OfflineTitle(
    title: 'North Tide',
    medium: 'Film',
    tags: ['quiet', 'drama'],
  );

  test(
    'upgrading keeps service sessions, saved and hidden titles intact',
    () async {
      const service = 'com.majika.service.anilist';
      final existing = {
        LocalProfileStore.sessionsKey: jsonEncode({
          service: {
            'serviceId': service,
            'profile': {
              'library': [
                {'id': 'anilist_1', 'title': 'Imported'},
              ],
            },
          },
        }),
        MediaLibrary.storageKey: jsonEncode({
          'saved': [
            {'id': 'anilist_2', 'title': 'Saved'},
          ],
          'hidden': [
            {'id': 'steam_3', 'title': 'Hidden'},
          ],
        }),
        'other.setting': true,
      };
      SharedPreferences.setMockInitialValues(existing);
      final shelf = await OfflineShelf.load();
      expect(shelf.titles, isEmpty);
      expect(shelf.weights, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(OfflineShelf.storageKey), isFalse);

      await shelf.change([game]).save();
      await prefs.reload();
      for (final entry in existing.entries) {
        expect(prefs.get(entry.key), entry.value);
      }
      final sessions = await const LocalProfileStore().loadSessions();
      expect(sessions[service]!.profile.library.single.title, 'Imported');
      final library = MediaLibrary();
      addTearDown(library.dispose);
      await library.load();
      expect(library.saved.single.title, 'Saved');
      expect(library.hidden.single.title, 'Hidden');
    },
  );

  test(
    'restores personal ratings, unrated adaptations and signed weights',
    () async {
      final shelf = empty.change([game, film]).withWeights({
        'quiet': 2,
        'drama': -2,
        'exploration': 0,
        'unknown': 1,
      });
      await shelf.save();
      await (await SharedPreferences.getInstance()).reload();
      final restored = await OfflineShelf.load();
      expect(restored.titles.map((title) => title.toJson()), [
        game.toJson(),
        film.toJson(),
      ]);
      expect(restored.weights, {'quiet': 2, 'drama': -2});
      for (final value in [-3, 3]) {
        expect(
          () => restored.withWeights({'quiet': value}),
          throwsFormatException,
        );
      }
    },
  );

  test('a duplicate cancels the entire import or edit', () async {
    final shelf = empty.change([game, film]);
    await shelf.save();
    final book = OfflineTitle(title: 'New', medium: 'Book', tags: ['sky']);
    final duplicate = OfflineTitle(
      title: ' NORTH   tide ',
      medium: 'game',
      tags: ['sky'],
      rating: 1,
    );
    expect(() => shelf.change([book, duplicate]), throwsFormatException);
    expect(
      () => shelf.change([duplicate], replacing: film),
      throwsFormatException,
    );
    expect(shelf.titles, [game, film]);
    final restored = await OfflineShelf.load();
    expect(restored.titles.map((title) => title.toJson()), [
      game.toJson(),
      film.toJson(),
    ]);
  });

  test(
    'editing and deleting drop only the last use of a weighted tag',
    () async {
      final shelf = empty.change([game, film]).withWeights({
        'quiet': 2,
        'drama': -1,
        'exploration': 1,
      });
      final rated = OfflineTitle(
        title: film.title,
        medium: film.medium,
        tags: ['drama'],
        rating: 2,
      );
      final edited = shelf.change([rated], replacing: film);
      expect(edited.weights, shelf.weights);
      expect(edited.titles, [game, rated]);
      await edited.change([], replacing: game).save();
      final restored = await OfflineShelf.load();
      expect(restored.titles.single.toJson(), rated.toJson());
      expect(restored.weights, {'drama': -1});
      expect(restored.change([], replacing: rated).weights, isEmpty);
      expect(shelf.titles, [game, film]);
    },
  );

  test('the title limit counts both existing and incoming titles', () {
    final batch = List.generate(
      499,
      (i) => OfflineTitle(title: 'Story $i', medium: 'TV', tags: ['story']),
    );
    final shelf = empty.change([game]);
    expect(shelf.change(batch).titles, hasLength(500));
    expect(() => shelf.change([...batch, film]), throwsFormatException);
    expect(shelf.titles.single, same(game));
  });

  test('refuses damaged or newer snapshots without overwriting them', () async {
    final valid = {
      'version': 1,
      'titles': [game],
      'weights': {'quiet': 1},
    };
    for (final raw in [
      '{"version":1,',
      jsonEncode({...valid, 'version': 2}),
      jsonEncode({
        ...valid,
        'titles': [game, game],
      }),
      jsonEncode({
        ...valid,
        'titles': [
          game,
          {...film.toJson(), 'rating': 9},
        ],
      }),
      jsonEncode({
        ...valid,
        'weights': {'quiet': -3},
      }),
    ]) {
      SharedPreferences.setMockInitialValues({OfflineShelf.storageKey: raw});
      await expectLater(OfflineShelf.load(), throwsFormatException);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      expect(prefs.getString(OfflineShelf.storageKey), raw);
    }
  });

  test(
    'a failed save restores the last snapshot in memory and allows retry',
    () async {
      final store = _FailingStore();
      SharedPreferencesStorePlatform.instance = store;
      final original = empty.change([game]).withWeights({'quiet': 1});
      await original.save();
      final updated = original.change([film]).withWeights({'quiet': -1});
      store.fail = true;
      await expectLater(updated.save(), throwsStateError);
      // Avoid reloading preferences here. The failed save must repair the cache.
      final previous = await OfflineShelf.load();
      expect(previous.titles.single.toJson(), game.toJson());
      expect(previous.weights, original.weights);
      store.fail = false;
      await updated.save();
      await (await SharedPreferences.getInstance()).reload();
      final restored = await OfflineShelf.load();
      expect(restored.titles, hasLength(2));
      expect(restored.weights, updated.weights);
    },
  );
}

class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore() : super.empty();
  bool fail = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (fail) return false;
    return super.setValue(valueType, key, value);
  }
}
