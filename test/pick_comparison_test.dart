import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majika/core/ai/local_ai_settings.dart';
import 'package:majika/core/models/media_item.dart';
import 'package:majika/core/models/recommendation.dart';
import 'package:majika/core/models/recommendation_query.dart';
import 'package:majika/core/models/taste_profile.dart';
import 'package:majika/core/recommendations/pick_comparison.dart';
import 'package:majika/core/storage/local_profile_store.dart';
import 'package:majika/core/storage/media_library.dart';
import 'package:majika/main.dart';
import 'package:majika/ui/shared/media_actions.dart';
import 'package:majika/ui/home/pick_tools.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem item(String name, List<String> tags, {double? rating}) => MediaItem(
  id: 'anilist_$name',
  title: name,
  coverUrl: '',
  tags: tags,
  format: 'TV',
  rating: rating,
);
final history = item('Private title', ['Mystery'], rating: 9);
final profile = TasteProfile.fromJson({
  'userName': 'private-account',
  'favoriteGenres': ['Drama', 'Mystery', 'Fantasy'],
  'library': [
    history.toJson(),
    item('Private dislike', ['Combat'], rating: 2).toJson(),
  ],
  'highRatedItems': [history.toJson()],
  'tagWeights': {'Mystery': 6, 'Drama': 4, 'Fantasy': 2},
});
final candidates = [
  item('The Last Observatory', ['Mystery', 'Drama']),
  item('Night Ferry', ['Mystery', 'Combat']),
  item('Glass Meadow', ['Fantasy']),
  item('Only Popular', ['Unrelated']),
];
final picks = [
  for (final c in candidates)
    Recommendation(item: c, matchScore: 70, reason: 'Local pick', signals: []),
];
final comparison = PickComparison(
  picks,
  [profile],
  const RecommendationQuery(),
  hidden: [
    item('Hidden', ['Combat']),
  ],
);
const valid = {
  'ranking': [
    {
      'id': 2,
      'why': [0],
    },
    {
      'id': 0,
      'why': [0, 1],
    },
    {
      'id': 1,
      'why': [0],
    },
    {
      'id': 3,
      'why': [0],
    },
  ],
};
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('only catalog evidence and scoped request leave the device', () {
    final body = jsonEncode(comparison.payload);
    expect(body, contains('hidden title'));
    expect(body, contains('low rating'));
    expect(body.toLowerCase(), isNot(contains('private')));
    expect(body, isNot(contains('anilist_')));
    final response = comparison.explain(valid);
    expect(response.first.item.title, 'Glass Meadow');
    expect(response.first.reason, contains('The Last Observatory'));
    expect(response[2].reason, contains('Trade-off'));
    for (final bad in [null, -1, 4, '3', 0]) {
      expect(
        () => comparison.explain({
          'ranking': [
            {
              'id': bad,
              'why': [0],
            },
            ...valid['ranking']!.skip(1),
          ],
        }),
        throwsFormatException,
      );
    }
    expect(
      () => comparison.explain({
        'ranking': [
          {
            'id': 2,
            'why': [9],
          },
          ...valid['ranking']!.skip(1),
        ],
      }),
      throwsFormatException,
    );
  });
  test(
    'weighted draws cover distinct matches and skip hidden and unrelated titles',
    () {
      final roller = TasteShuffle(Random(4));
      final kept = PickComparison(
        picks,
        [profile],
        const RecommendationQuery(),
        hidden: [candidates[1]],
      );
      expect(roller.next(kept)!.item.title, 'Glass Meadow');
      expect(roller.next(kept)!.item.title, 'The Last Observatory');
      expect(roller.next(kept)!.item.title, 'Glass Meadow');
      expect(
        roller.next(
          PickComparison([picks.last], [profile], const RecommendationQuery()),
        ),
        isNull,
      );
    },
  );
  test(
    'cancellation discards late responses and cache is bound to evidence',
    () async {
      final session = ComparisonSession();
      final pending = Completer<Object?>();
      final future = session.run(comparison, (_) => pending.future);
      session.cancel();
      pending.complete(valid);
      expect(await future, isNull);
      expect(session.cached(comparison), false);
      await session.run(comparison, (_) async => valid);
      expect(
        (await session.run(
          comparison,
          (_) => throw StateError('unexpected network'),
        ))!.first.item.title,
        'Glass Meadow',
      );
      expect(
        session.cached(
          PickComparison(picks, [
            profile,
          ], const RecommendationQuery(request: 'New mood')),
        ),
        false,
      );
    },
  );
  test('OpenAI secret material is refused in old provider paths', () {
    const example = 'sk-proj-synthetic';
    expect(cloudApiKeyForProvider({}, 'Custom', legacyApiKey: example), '');
    expect(
      cloudApiKeysToJson({'custom': example, 'other': 'retained'}),
      '{"other":"retained"}',
    );
    expect(cloudApiKeysFromJson('{"custom":"$example"}'), isEmpty);
    expect(looksLikeOpenAiSecret('sk-or-v1-synthetic'), false);
  });
  test('ambiguous custom credentials remain untouched and unusable', () async {
    const old = '{"other":"sk-custom-unrecognized","groq":"synthetic"}';
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.cloudApiKeys: old,
      LocalAiSettingsKeys.cloudApiKey: 'sk-proj-synthetic',
    });
    final prefs = await SharedPreferences.getInstance();
    final map = cloudApiKeysFromJson(providerMap(prefs));
    expect(map, {'groq': 'synthetic'});
    await prefs.setString(
      providerMapKey(prefs),
      cloudApiKeysToJson({...map, 'other2': 'test'}),
    );
    await rememberProviderKey(prefs, 'test');
    expect(prefs.getString(LocalAiSettingsKeys.cloudApiKeys), old);
    expect(
      prefs.getString(LocalAiSettingsKeys.cloudApiKey),
      'sk-proj-synthetic',
    );
    expect(cloudApiKeysFromJson(providerMap(prefs))['other2'], 'test');
    const settings = LocalAiRuntimeSettings(
      useLocalAi: true,
      useAiForSearch: true,
      provider: 'test',
      endpoint: '',
      serverModel: '',
      contextItems: 8,
      cloudEndpoint: 'https://api.openai.com/v1',
    );
    expect(() => settings.cloudChatCompletionsUri, throwsStateError);
  });
  testWidgets(
    'only confirmed comparison sends and a repeat reuses the result',
    (tester) async {
      int calls = 0;
      final library = MediaLibrary();
      await tester.pumpWidget(
        MaterialApp(
          home: MediaLibraryScope(
            library: library,
            child: Scaffold(
              body: PickTools(
                picks: picks,
                profiles: [profile],
                query: const RecommendationQuery(),
                compare: (_) async {
                  calls++;
                  return valid;
                },
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      await tap('Compare picks');
      await tap('Compare with OpenAI');
      await tap('Stay local');
      expect(calls, 0);
      await tap('Compare with OpenAI');
      await tap('Send once');
      expect(find.text('OpenAI comparison'), findsOneWidget);
      await tap('Show original order');
      await tap('Show cached comparison');
      expect(calls, 1);
    },
  );
  testWidgets(
    'Majika Home restores a local profile and offers comparison and shuffle after IME dismissal',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(415, 865);
      addTearDown(tester.view.reset);
      await const LocalProfileStore().saveSession(
        LocalProfileSession(
          serviceId: profile.serviceId,
          profile: profile,
          candidates: candidates,
          serviceTags: const [],
          query: const RecommendationQuery(),
          adultCandidatesLoaded: false,
          userNameDraft: '',
        ),
      );
      final boundary = GlobalKey();
      const capture = bool.fromEnvironment('MAJIKA_CAPTURE');
      if (capture) {
        await tester.runAsync(() async {
          await (FontLoader(
            'Outfit',
          )..addFont(rootBundle.load('assets/fonts/Outfit.ttf'))).load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
      }
      Future<void> snap(String name) async {
        if (!capture) return;
        await tester.pumpAndSettle();
        final surface =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await surface.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/Majika-$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.pumpWidget(
        RepaintBoundary(key: boundary, child: const MajikaApp()),
      );
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 385);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.byType(ListView).first).dy, 865);
      await snap('Settings');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, false);
      await snap('Discover');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Why this pick?').first);
      await tester.tap(find.text('Why this pick?').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Edge over Night Ferry'), findsOneWidget);
      await tester.tap(find.byTooltip('Close details'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, 1200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compare picks'));
      await tester.pumpAndSettle();
      expect(find.text('Compare with OpenAI'), findsOneWidget);
      await snap('Compare');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shuffle'));
      await tester.pumpAndSettle();
      await snap('Shuffle');
      expect(find.text('Shuffle again'), findsOneWidget);
      await tester.tap(find.text('Shuffle again'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
