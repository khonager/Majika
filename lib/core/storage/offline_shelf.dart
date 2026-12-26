import 'dart:convert';

import 'package:majika/core/models/offline_title.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Publish a new snapshot only after the whole change is saved.
/// This key is independent of every service and the Saved/Hidden lists.
class OfflineShelf {
  final List<OfflineTitle> titles;
  final Map<String, int> weights;

  const OfflineShelf.empty() : titles = const [], weights = const {};

  OfflineShelf._(List<OfflineTitle> titles, Map<String, int> weights)
    : titles = List.unmodifiable(titles),
      weights = Map.unmodifiable(weights);

  Set<String> get tags => titles.expand((entry) => entry.tags).toSet();

  OfflineShelf change(List<OfflineTitle> additions, {OfflineTitle? replacing}) {
    final next = {for (final item in titles) item.key: item};
    if (replacing != null) next.remove(replacing.key);
    for (final item in additions) {
      if (next.containsKey(item.key)) {
        throw FormatException(
          '“${item.title}” (${item.medium}) is already here. Edit the existing title or remove it from this import.',
        );
      }
      next[item.key] = item;
    }
    if (next.length > 500) {
      throw const FormatException(
        'Your offline list can hold up to 500 titles.',
      );
    }
    final result = OfflineShelf._(next.values.toList(), weights);
    // Deleting the last occurrence of a tag also removes its preference.
    return result.withWeights(weights);
  }

  OfflineShelf withWeights(Map<String, int> values) {
    final known = tags;
    final adjusted = <String, int>{};
    for (final entry in values.entries) {
      if (entry.value.abs() > 2) {
        throw const FormatException('Use a weight between −2 and +2.');
      }
      if (known.contains(entry.key) && entry.value != 0) {
        adjusted[entry.key] = entry.value;
      }
    }
    return OfflineShelf._(titles, adjusted);
  }

  static const storageKey = 'offline.shelf.v1';

  static Future<OfflineShelf> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null) return const OfflineShelf.empty();
    // A malformed or newer snapshot must not turn into a writable empty one.
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (data['version'] != 1) {
      throw const FormatException('Unknown shelf version');
    }
    final items = [
      for (final item in data['titles'] as List)
        OfflineTitle.fromJson(item as Map<String, dynamic>),
    ];
    return const OfflineShelf.empty()
        .change(items)
        .withWeights(Map<String, int>.from(data['weights'] as Map));
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode({
      'version': 1,
      'titles': titles,
      'weights': weights,
    });
    try {
      if (!await prefs.setString(storageKey, payload)) {
        throw StateError('Could not save your offline titles.');
      }
    } catch (_) {
      // The preferences plugin updates its memory cache before writing.
      await prefs.reload();
      rethrow;
    }
  }
}
