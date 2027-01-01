import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:majika/core/ai/ai_console_log.dart';
import 'package:majika/core/ai/ai_search_tools.dart';
import 'package:majika/core/ai/local_ai_service.dart';
import 'package:majika/core/ai/local_ai_settings.dart';
import 'package:majika/core/models/media_item.dart';
import 'package:majika/core/models/recommendation.dart';
import 'package:majika/core/models/recommendation_query.dart';
import 'package:majika/core/models/taste_profile.dart';
import 'package:majika/core/models/user_taste_signals.dart';
import 'package:majika/core/services/media_service.dart';
import 'package:majika/core/services/steam_service.dart';
import 'package:majika/main.dart';
import 'package:majika/ui/home/home_screen.dart';
import 'package:majika/ui/settings/settings_screen.dart';
import 'package:majika/ui/shared/app_feedback.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpApp(WidgetTester tester, Widget widget) async {
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('app renders AniList connect prompt', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester, const MajikaApp());

    expect(find.text('Majika'), findsOneWidget);
    expect(find.text('Connect AniList'), findsOneWidget);
    expect(find.text('Build profile'), findsOneWidget);
  });

  testWidgets(
    'imported profile renders recommendations with semantics enabled',
    (WidgetTester tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _pumpApp(
          tester,
          MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
        );

        await tester.enterText(find.byType(TextField), 'tester');
        await tester.tap(find.text('Build profile'));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.text('@tester · Mystery + Drama'), findsOneWidget);
        expect(find.text('Top recommendation'), findsOneWidget);
        expect(find.text('Best Match'), findsOneWidget);
        expect(find.textContaining('A distinct mystery drama'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('failed import handles parallel service errors', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FailingImportMediaService())),
    );

    await tester.enterText(find.byType(TextField), 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.textContaining('sign in first'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explicit-content permission waits for an adult request', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.allowExplicitContent: true,
    });
    final service = _TrackingAdultMediaService();

    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: service)),
    );
    await tester.enterText(find.byType(TextField), 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(service.includeAdultRequests, isNot(contains(true)));
    expect(find.byKey(const ValueKey('filter-adult')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile home uses anchored liquid rail and mini player', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    expect(find.byKey(const ValueKey('mobile-liquid-rail')), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mobile-liquid-rail')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('mobile-current-activity-glass')),
      findsOneWidget,
    );
    expect(find.text('Seen Mystery'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
    await tester.pumpAndSettle();

    expect(find.text('Best Match'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile rail settings button opens settings', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Make Majika yours'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile rail stays within short viewports', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaServices: [_FakeMediaService(), _FakeSteamMediaService()],
          mediaService: _FakeMediaService(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mobile-liquid-rail')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search request and chips refill recommendations', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.allowExplicitContent: true,
    });
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'hentai romance ova',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Adult Match'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('filter-format-manga')));
    await tester.pumpAndSettle();

    expect(find.text('Adult Match'), findsNothing);
    expect(find.textContaining('No matches'), findsOneWidget);
  });

  testWidgets('AniList exposes broad content format filters', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pumpAndSettle();

    expect(find.text('Series'), findsOneWidget);
    expect(find.text('Movie'), findsOneWidget);
    expect(find.text('Manga'), findsWidgets);
    expect(find.text('Book'), findsOneWidget);
    expect(find.text('Type'), findsNothing);
    expect(find.byKey(const ValueKey('filter-type-anime')), findsNothing);
    expect(find.byKey(const ValueKey('filter-adult')), findsNothing);
    expect(find.text('OVA'), findsNothing);
    expect(find.text('ONA'), findsNothing);
    expect(find.text('Special'), findsNothing);
  });

  testWidgets('hidden explicit content overrides an adult search', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.allowExplicitContent: false,
    });
    final service = _TrackingAdultMediaService();

    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: service)),
    );
    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'hentai romance ova',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pumpAndSettle();

    expect(service.includeAdultRequests, isNot(contains(true)));
    expect(find.text('Adult Match'), findsNothing);
  });

  testWidgets('natural language search fetches matching candidates', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'romance movie about time travel',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Time Travel Movie'), findsOneWidget);
    expect(find.textContaining('time travel changes'), findsOneWidget);
    expect(find.text('Romance'), findsWidgets);
    expect(find.text('Time Manipulation'), findsWidgets);
  });

  testWidgets('distinctive AniList plot requests keep only evidenced matches', (
    WidgetTester tester,
  ) async {
    final mediaService = _DistinctivePlotMediaService();
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaService: mediaService,
          aiService: _distinctivePlotAiService(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'the main characters hand turns into a living thing that he can talk to',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pumpAndSettle();

    expect(find.text('Parasyte -the maxim-'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Midori Days'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Midori Days'), findsOneWidget);
    expect(find.text('Mushishi'), findsNothing);
    expect(find.text('Spice and Wolf'), findsNothing);
    expect(mediaService.searchRequests, contains('Midori Days'));
    expect(mediaService.searchRequests, contains('Parasyte'));
    expect(
      mediaService.searchRequests,
      isNot(
        contains(
          'the main characters hand turns into a living thing that he can talk to',
        ),
      ),
    );
  });

  testWidgets('AI chat button opens recommendation chat', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    expect(find.text('AI chat'), findsOneWidget);

    await tester.tap(find.byTooltip('Open AI chat'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('recommendation-chat-input')), findsOne);
    expect(
      find.textContaining('Ask me about the current recommendations'),
      findsOneWidget,
    );
  });

  testWidgets('AI chat sends messages and action chips run search', (
    WidgetTester tester,
  ) async {
    final aiService = _ChatActionAiService();
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaService: _FakeMediaService(),
          aiService: aiService,
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Open AI chat'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('recommendation-chat-input')),
      'Find time travel romance',
    );
    await tester.tap(find.byTooltip('Send chat message'));
    await tester.pump();

    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();
    expect(
      find.text('I can search for a time travel romance movie.'),
      findsOne,
    );
    expect(find.text('Run time search'), findsOneWidget);
    expect(
      aiService.lastRequest?.messages.last.text,
      'Find time travel romance',
    );

    await tester.tap(find.text('Run time search'));
    await tester.pumpAndSettle();

    expect(find.text('Time Travel Movie'), findsOneWidget);
    expect(find.text('Search complete.'), findsOneWidget);
  });

  testWidgets('direct AI pick can resolve a title outside fetched candidates', (
    WidgetTester tester,
  ) async {
    final mediaService = _DirectPickMediaService();

    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaService: mediaService,
          aiService: const _DirectSuggestionAiService(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'find a deeply personal mystery recommendation',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(mediaService.searchRequests, contains('AI Outside Pick'));
    await tester.scrollUntilVisible(
      find.text('AI Outside Pick'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('AI Outside Pick'), findsOneWidget);
    expect(find.text('AI recommendation'), findsOneWidget);
    expect(
      find.text('A personal recommendation beyond the fetched tag results.'),
      findsOneWidget,
    );
  });

  testWidgets('Steam prompt search hides weak fun title matches', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaService: _WeakFunSteamMediaService(),
          aiService: const _GooseSteamAiService(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a genre, mode, game, or vibe'),
      'fun game that makes you laugh a lot',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Untitled Goose Game'), findsOneWidget);
    expect(find.text('AI recommendation'), findsOneWidget);
    expect(find.text('Fun with Ragdolls Plus'), findsNothing);
    expect(find.text('Funko Fusion'), findsNothing);
    expect(find.text('More matching this request'), findsNothing);
  });

  testWidgets('new Steam searches do not reuse previous search candidates', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaService: _SwitchingSearchSteamMediaService(),
          aiService: const _ActionSteamAiService(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    final searchField = find.widgetWithText(
      TextField,
      'Search a genre, mode, game, or vibe',
    );
    await tester.enterText(searchField, 'first action game');
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Old Action Result'), findsOneWidget);

    await tester.enterText(searchField, 'second action game');
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('New Action Result'), findsOneWidget);
    expect(find.text('Old Action Result'), findsNothing);
  });

  testWidgets('invalid direct AI pick falls back to ranked recommendations', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaService: _FakeMediaService(),
          aiService: const _InvalidDirectSuggestionAiService(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'anime recommendation for beginners',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pumpAndSettle();

    expect(find.text('Best Match'), findsOneWidget);
    expect(find.textContaining('No matches'), findsNothing);
  });

  testWidgets('manual AI mode prompts for pasted search responses', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.localAiMode: localAiModeManual,
      LocalAiSettingsKeys.useLocalAi: true,
    });

    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'romance movie about time travel',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Manual AI response'), findsOneWidget);
    expect(find.textContaining('Return JSON only'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('manual-ai-response')), '''
{"tags":["Romance","Time Manipulation"],"formats":["MOVIE"],"mediaTypes":["ANIME"],"includeAdult":false,"searchText":"romance movie"}
''');
    await tester.tap(find.text('Use response'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Manual AI response'), findsOneWidget);
    expect(find.textContaining('Suggest up to'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('manual-ai-response')),
      '{"titles":["Time Travel Movie"]}',
    );
    await tester.tap(find.text('Use response'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Manual AI response'), findsOneWidget);
    expect(
      find.textContaining('Personally recommend exactly one real anime'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-ai-response')),
      '{"title":"Time Travel Movie","reason":"Manual pick."}',
    );
    await tester.tap(find.text('Use response'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Time Travel Movie'), findsOneWidget);
    expect(find.text('Manual pick.'), findsOneWidget);
  });

  testWidgets('manual AI explains unresolved title and reports no matches', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.localAiMode: localAiModeManual,
      LocalAiSettingsKeys.useLocalAi: true,
    });

    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'female character experiencing severe chronic pain and rare illness',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Manual AI response'), findsOneWidget);
    expect(find.textContaining('Return JSON only'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('manual-ai-response')), '''
{"tags":[],"formats":[],"mediaTypes":["ANIME"],"includeAdult":false,"searchText":"female character experiencing severe chronic pain and rare illness"}
''');
    await tester.tap(find.text('Use response'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Manual AI response'), findsOneWidget);
    expect(find.textContaining('Suggest up to'), findsOneWidget);
    final toastGesture = tester.widget<GestureDetector>(
      find
          .descendant(
            of: find.byKey(const ValueKey('app-progress-toast')),
            matching: find.byWidgetPredicate(
              (widget) => widget is GestureDetector && widget.onTap != null,
            ),
          )
          .first,
    );
    toastGesture.onTap!();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.enterText(
      find.byKey(const ValueKey('manual-ai-response')),
      '{"titles":["Missing Catalog Title"]}',
    );
    await tester.tap(find.text('Use response'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Manual AI response'), findsOneWidget);
    expect(
      find.textContaining('Personally recommend exactly one real anime'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-ai-response')),
      '{"title":"Missing Catalog Title","reason":"Manual pick."}',
    );
    await tester.tap(find.text('Use response'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Manual pick.'), findsNothing);
    expect(find.textContaining('No matches for this'), findsOneWidget);
    expect(
      find.text('Search finished: no verified matches. Swipe to dismiss.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('no exact title or alias match in AniList.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'manual AI explains insufficient catalog evidence and reports no matches',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        LocalAiSettingsKeys.localAiMode: localAiModeManual,
        LocalAiSettingsKeys.useLocalAi: true,
      });

      await _pumpApp(
        tester,
        MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
      );

      await tester.enterText(find.byType(TextField).first, 'tester');
      await tester.tap(find.text('Build profile'));
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Search a vibe, tag, format, or request',
        ),
        'female character experiencing severe chronic pain and rare illness',
      );
      await tester.tap(find.byTooltip('Search recommendations'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Manual AI response'), findsOneWidget);
      expect(find.textContaining('Return JSON only'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('manual-ai-response')),
        '''
{"tags":[],"formats":[],"mediaTypes":["ANIME"],"includeAdult":false,"searchText":"female character experiencing severe chronic pain and rare illness"}
''',
      );
      await tester.tap(find.text('Use response'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Manual AI response'), findsOneWidget);
      expect(find.textContaining('Suggest up to'), findsOneWidget);
      final toastGesture = tester.widget<GestureDetector>(
        find
            .descendant(
              of: find.byKey(const ValueKey('app-progress-toast')),
              matching: find.byWidgetPredicate(
                (widget) => widget is GestureDetector && widget.onTap != null,
              ),
            )
            .first,
      );
      toastGesture.onTap!();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.enterText(
        find.byKey(const ValueKey('manual-ai-response')),
        '{"titles":["Time Travel Movie"]}',
      );
      await tester.tap(find.text('Use response'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Manual AI response'), findsOneWidget);
      expect(
        find.textContaining('Personally recommend exactly one real anime'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('manual-ai-response')),
        '{"title":"Time Travel Movie","reason":"Manual pick."}',
      );
      await tester.tap(find.text('Use response'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Manual pick.'), findsNothing);
      expect(find.textContaining('No matches for this'), findsOneWidget);
      expect(
        find.text('Search finished: no verified matches. Swipe to dismiss.'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'catalog metadata does not provide enough evidence for the specific request.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('unsent recommendation search edits survive rebuilds', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    final searchField = find.widgetWithText(
      TextField,
      'Search a vibe, tag, format, or request',
    );
    await tester.enterText(searchField, 'romance movie about time travel');
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'unsent draft');
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );
    await tester.pump();

    expect(find.text('unsent draft'), findsOneWidget);
    expect(find.text('romance movie about time travel'), findsNothing);
  });

  testWidgets('Steam controller language selects controller mode', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeSteamMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a genre, mode, game, or vibe'),
      'fun game to play with two players on one pc with controllers',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    final controllerChip = tester.widget<FilterChip>(
      find.descendant(
        of: find.byKey(const ValueKey('filter-format-controller')),
        matching: find.byType(FilterChip),
      ),
    );
    expect(controllerChip.selected, isTrue);
    expect(find.text('Funny PC Game'), findsNothing);
  });

  testWidgets('new Steam text search clears stale mode filters', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeSteamMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    final searchField = find.widgetWithText(
      TextField,
      'Search a genre, mode, game, or vibe',
    );

    await tester.enterText(
      searchField,
      'fun game to play with two players on one pc with controllers',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      searchField,
      'i want to pretend to be a boring office worker who gets to solve tasks',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    final controllerChip = tester.widget<FilterChip>(
      find.descendant(
        of: find.byKey(const ValueKey('filter-format-controller')),
        matching: find.byType(FilterChip),
      ),
    );
    expect(controllerChip.selected, isFalse);
    expect(find.text('Couch Co-op Controller Game'), findsNothing);
  });

  testWidgets(
    'same Steam request does not keep AI-inferred controller mode sticky',
    (WidgetTester tester) async {
      final aiService = _StickyControllerSteamAiService();
      await _pumpApp(
        tester,
        MaterialApp(
          home: HomeScreen(
            mediaService: _FakeSteamMediaService(),
            aiService: aiService,
          ),
        ),
      );

      await tester.enterText(find.byType(TextField).first, 'tester');
      await tester.tap(find.text('Build game profile'));
      await tester.pump();
      await tester.pumpAndSettle();

      final searchField = find.widgetWithText(
        TextField,
        'Search a genre, mode, game, or vibe',
      );
      const request =
          'i want to pretend to be a boring office worker who gets to solve tasks';

      await tester.enterText(searchField, request);
      await tester.tap(find.byTooltip('Search recommendations'));
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.enterText(searchField, request);
      await tester.tap(find.byTooltip('Search recommendations'));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(aiService.seenFormats.length, 2);
      expect(aiService.seenFormats.first, isEmpty);
      expect(aiService.seenFormats.last, isEmpty);
    },
  );

  testWidgets(
    'Steam comparison sends catalog matches including owned games to the chooser',
    (tester) async {
      final ai = _ComparisonChooser();
      await _pumpApp(
        tester,
        MaterialApp(
          home: HomeScreen(
            mediaService: _CatalogComparisonService(),
            aiService: ai,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).first, 'tester');
      await tester.tap(find.text('Build game profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search a genre, mode, game, or vibe'),
        'anything like Widget Wroks?',
      );
      await tester.tap(find.byTooltip('Search recommendations'));
      await tester.pumpAndSettle();
      expect(
        ai.options,
        containsAll([
          'Played RPG',
          'Found Game 2',
          'Found Game 3',
          'Found Game 4',
          'Found Game 5',
        ]),
      );
      expect(ai.titleGuesses, 0);
    },
  );

  testWidgets('Steam AI discovery still augments with broader ranked matches', (
    WidgetTester tester,
  ) async {
    final service = _OfficeSearchSteamMediaService();
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaService: service,
          aiService: const _OfficeSteamDiscoveryAiService(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a genre, mode, game, or vibe'),
      'i want to pretend to be a boring office worker who gets to solve tasks',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      service.searchRequests,
      containsAll([
        'Papers, Please',
        'i want to pretend to be a boring office worker who gets to solve tasks',
      ]),
    );
    expect(service.lastBroadQueryResultCount, 3);
  });

  testWidgets('cancelled recommendation search ignores late results', (
    WidgetTester tester,
  ) async {
    final service = _SlowSearchMediaService();
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: service)),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'slow search',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();

    expect(find.byTooltip('Cancel recommendation search'), findsOneWidget);

    await tester.tap(find.byTooltip('Cancel recommendation search'));
    await tester.pump();

    service.completeSearch();
    await tester.pumpAndSettle();

    expect(find.text('Canceled Search Result'), findsNothing);
    expect(find.byTooltip('Search recommendations'), findsOneWidget);
  });

  testWidgets('tag picker keeps the long tag list out of the main feed', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('browse-tags-button')), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('browse-tags-button')));
    await tester.pumpAndSettle();

    expect(find.text('Choose tags'), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-picker-search')), findsOneWidget);
    expect(find.text('Yandere'), findsOneWidget);
  });

  testWidgets('recommendation results expose AniList links', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byTooltip('Open on AniList'), findsWidgets);
  });

  testWidgets('Steam service switch imports a game profile', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaServices: [_FakeMediaService(), _FakeSteamMediaService()],
        ),
      ),
    );

    await tester.tap(find.byTooltip('Steam'));
    await tester.pumpAndSettle();

    expect(find.text('Connect Steam'), findsOneWidget);
    expect(find.text('Build game profile'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'steamtester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('@Steam Tester · RPG + Strategy'), findsOneWidget);
    expect(find.text('Steam Tester'), findsWidgets);
    expect(find.text('Strategy RPG Match'), findsOneWidget);
    expect(find.byTooltip('Open on Steam'), findsWidgets);
  });

  testWidgets('service switching keeps imported profiles', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaServices: [_FakeMediaService(), _FakeSteamMediaService()],
        ),
      ),
    );

    await tester.tap(find.byTooltip('AniList'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('@tester · Mystery + Drama'), findsOneWidget);

    await tester.tap(find.byTooltip('Steam'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'steamtester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('@Steam Tester · RPG + Strategy'), findsOneWidget);

    await tester.tap(find.byTooltip('AniList'));
    await tester.pumpAndSettle();

    expect(find.text('@tester · Mystery + Drama'), findsOneWidget);
    expect(find.text('Best Match'), findsOneWidget);
  });

  testWidgets('saved profile restores after HomeScreen restart', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('@tester · Mystery + Drama'), findsOneWidget);

    await _pumpApp(tester, const SizedBox.shrink());
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );
    await tester.pumpAndSettle();

    expect(find.text('@tester · Mystery + Drama'), findsOneWidget);
    expect(find.text('Best Match'), findsOneWidget);
  });

  testWidgets('home aggregates services and AI-style query prefers PC games', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaServices: [_FakeMediaService(), _FakeSteamMediaService()],
        ),
      ),
    );

    await tester.tap(find.byTooltip('AniList'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Steam'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'steamtester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();

    expect(
      find.text('Find your next favorite. Keep it for later.'),
      findsOneWidget,
    );
    expect(find.text('Best Match'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Strategy RPG Match'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Strategy RPG Match'), findsWidgets);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-recommendation-query')),
      -350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('home-recommendation-query')),
      'I want something entertaining where I can laugh a lot and do it on my PC',
    );
    await tester.tap(find.byTooltip('Search Home recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Funny PC Game'), findsWidgets);
  });

  testWidgets('direct Home AI pick resolves through its chosen service', (
    WidgetTester tester,
  ) async {
    final steamService = _DirectPickSteamMediaService();
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaServices: [_FakeMediaService(), steamService],
          aiService: const _DirectHomeSuggestionAiService(),
        ),
      ),
    );

    await tester.tap(find.byTooltip('AniList'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Steam'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'steamtester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('home-recommendation-query')),
      'find a game from outside the usual results',
    );
    await tester.tap(find.byTooltip('Search Home recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(steamService.searchRequests, contains('AI Outside Steam Pick'));
    await tester.scrollUntilVisible(
      find.text('AI Outside Steam Pick'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('AI Outside Steam Pick'), findsWidgets);
    expect(find.text('Direct cross-service personal pick.'), findsWidgets);
  });

  testWidgets('AniList AI discovery resolves english titles through aliases', (
    WidgetTester tester,
  ) async {
    final service = _AliasAniListMediaService();
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaService: service,
          aiService: const _AliasAniListAiService(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Search a vibe, tag, format, or request'),
      'a romance film involving timetravel',
    );
    await tester.tap(find.byTooltip('Search recommendations'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(service.searchRequests, contains('Your Name'));
    expect(find.text('Kimi no Na wa.'), findsWidgets);
  });

  testWidgets('sign out clears only the active saved service', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(
        home: HomeScreen(
          mediaServices: [_FakeMediaService(), _FakeSteamMediaService()],
        ),
      ),
    );

    await tester.tap(find.byTooltip('AniList'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Steam'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'steamtester');
    await tester.tap(find.text('Build game profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();

    expect(find.text('Connect Steam'), findsOneWidget);

    await tester.tap(find.byTooltip('AniList'));
    await tester.pumpAndSettle();

    expect(find.text('@tester · Mystery + Drama'), findsOneWidget);
  });

  testWidgets(
    'switch user returns to the import form without layout overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pumpApp(
        tester,
        MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
      );

      await tester.enterText(find.byType(TextField).first, 'tester');
      await tester.tap(find.text('Build profile'));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Top recommendation'), findsOneWidget);

      await tester.tap(find.byTooltip('Switch user'));
      await tester.pumpAndSettle();

      expect(find.text('Connect AniList'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    },
  );

  testWidgets('sign out clears the imported AniList profile', (
    WidgetTester tester,
  ) async {
    await _pumpApp(
      tester,
      MaterialApp(home: HomeScreen(mediaService: _FakeMediaService())),
    );

    await tester.enterText(find.byType(TextField).first, 'tester');
    await tester.tap(find.text('Build profile'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('@tester · Mystery + Drama'), findsOneWidget);

    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();

    expect(find.text('Connect AniList'), findsOneWidget);
    expect(find.text('@tester · Mystery + Drama'), findsNothing);
  });

  testWidgets('settings offers public AI without server or account setup', (
    tester,
  ) async {
    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));
    await tester.scrollUntilVisible(
      find.text('AI mode'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Qwen 2.5 1.5B Instruct'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('download-recommended-ai-model')),
      findsOneWidget,
    );
    expect(find.text('Hugging Face token'), findsNothing);
    expect(find.text('Local server endpoint'), findsNothing);
    await tester.tap(find.text('Fallback rules only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Automatic on-device').last);
    await tester.pumpAndSettle();
    expect(find.text('On-device backend'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Advanced model choice'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final tile = find.widgetWithText(ListTile, 'Advanced model choice');
    await tester.tap(find.descendant(of: tile, matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(find.text('On-device backend'), findsOneWidget);
  });

  testWidgets('settings local model card fits on phone widths', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.localAiMode: localAiModeOnDevice,
      LocalAiSettingsKeys.useLocalAi: true,
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('AI mode'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Qwen 2.5 1.5B Instruct'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('download-recommended-ai-model')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings shows delete control for downloaded local model', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.localAiMode: localAiModeRulesOnly,
      LocalAiSettingsKeys.useLocalAi: false,
      LocalAiSettingsKeys.selectedModelId: 'gemma3_1b_it',
      LocalAiSettingsKeys.selectedModelName: 'Gemma 3 1B IT',
      LocalAiSettingsKeys.downloadedModelId: 'gemma3_1b_it',
      LocalAiSettingsKeys.downloadedModelName: 'Gemma 3 1B IT',
    });

    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('AI mode'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Ready'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('delete-downloaded-ai-model')),
      findsOneWidget,
    );
  });

  testWidgets('settings persists Hugging Face token locally', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.selectedModelId: 'gemma3_1b_it',
      LocalAiSettingsKeys.downloadedModelId: 'gemma3_1b_it',
    });
    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('Local AI'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Fallback rules only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Automatic on-device').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('hugging-face-token')),
      'hf_test_token',
    );
    await tester.pump(const Duration(milliseconds: 800));

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(LocalAiSettingsKeys.huggingFaceToken),
      'hf_test_token',
    );
  });

  testWidgets('settings shows local server fields only for external mode', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('Local AI'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Local server endpoint'), findsNothing);
    await tester.tap(find.text('Fallback rules only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('External local server').last);
    await tester.pumpAndSettle();

    expect(find.text('Local server endpoint'), findsOneWidget);
    expect(find.text('Server model catalog'), findsOneWidget);
    expect(find.text('qwen3:4b-instruct'), findsWidgets);
    expect(find.text('Needs download'), findsOneWidget);
    expect(find.textContaining('ollama pull qwen3:4b-instruct'), findsWidgets);
    expect(find.text(defaultLocalAiEndpoint), findsWidgets);
    expect(find.text('Local server model'), findsOneWidget);
    expect(find.text('Serve a local model'), findsOneWidget);
    expect(find.textContaining('flm serve llama3.2:1b'), findsOneWidget);
    expect(find.text('Gemma 3 1B IT'), findsNothing);
  });

  testWidgets('settings can switch external server defaults to FastFlowLM', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.localAiMode: localAiModeExternalServer,
      LocalAiSettingsKeys.useLocalAi: true,
    });

    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('Serve a local model'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Use FastFlowLM settings'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(LocalAiSettingsKeys.localEndpoint),
      'http://127.0.0.1:52625/v1/chat/completions',
    );
    expect(
      prefs.getString(LocalAiSettingsKeys.localServerModel),
      'llama3.2:1b',
    );
    expect(
      find.text('http://127.0.0.1:52625/v1/chat/completions'),
      findsOneWidget,
    );
    expect(find.text('llama3.2:1b'), findsWidgets);
  });

  testWidgets('settings keeps a custom local server endpoint', (
    WidgetTester tester,
  ) async {
    const customEndpoint = 'http://127.0.0.1:52625/v1/chat/completions';
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.localAiMode: localAiModeExternalServer,
      LocalAiSettingsKeys.useLocalAi: true,
      LocalAiSettingsKeys.localEndpoint: customEndpoint,
    });

    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('Local AI'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final endpointFinder = find.byKey(const ValueKey('local-ai-endpoint'));
    expect(endpointFinder, findsOneWidget);
    expect(find.text(customEndpoint), findsOneWidget);

    const changedEndpoint = 'http://192.168.1.8:8080';
    await tester.enterText(endpointFinder, changedEndpoint);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(LocalAiSettingsKeys.localEndpoint), changedEndpoint);

    await _pumpApp(tester, const SizedBox.shrink());
    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Local AI'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text(changedEndpoint), findsOneWidget);
  });

  testWidgets(
    'free cloud shortcut fills endpoint and model without a download',
    (tester) async {
      await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));
      await tester.scrollUntilVisible(
        find.text('Set up free cloud AI'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Set up free cloud AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set up free cloud AI'));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(LocalAiSettingsKeys.localAiMode),
        localAiModeExternalCloud,
      );
      expect(
        prefs.getString(LocalAiSettingsKeys.cloudAiProvider),
        'OpenRouter',
      );
      expect(
        prefs.getString(LocalAiSettingsKeys.cloudModel),
        'openrouter/free',
      );
      expect(
        prefs.getString(LocalAiSettingsKeys.cloudEndpoint),
        'https://openrouter.ai/api/v1',
      );
      expect(find.text('Test AI capabilities'), findsOneWidget);
    },
  );

  testWidgets('settings can configure cloud AI providers', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      LocalAiSettingsKeys.localAiMode: localAiModeExternalCloud,
      LocalAiSettingsKeys.useLocalAi: true,
      LocalAiSettingsKeys.aiContextWindowTokens: 131072,
    });

    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('Cloud AI provider'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Cloud API key'), findsOneWidget);
    expect(
      find.textContaining('Google Gemini · gemini-3.5-flash-lite'),
      findsOneWidget,
    );
    expect(find.text('Advanced connection settings'), findsOneWidget);
    expect(find.text('Cloud endpoint'), findsNothing);
    expect(find.text('Test AI capabilities'), findsOneWidget);
    expect(find.text('Cloud model with free-tier access'), findsOneWidget);
    expect(find.text('gemini-3.5-flash-lite'), findsWidgets);
    expect(find.textContaining('Cloud privacy note'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Resolved AI context window'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1M tokens'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Google Gemini · gemini-3.5-flash-lite'),
      -500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('cloud-ai-api-key')),
      'gemini_test_key',
    );
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(LocalAiSettingsKeys.cloudApiKey), 'gemini_test_key');
    expect(
      cloudApiKeysFromJson(
        prefs.getString(LocalAiSettingsKeys.cloudApiKeys),
      )[cloudApiKeySlot('Google Gemini')],
      'gemini_test_key',
    );

    await tester.ensureVisible(
      find.textContaining('Google Gemini · gemini-3.5-flash-lite'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.textContaining('Google Gemini · gemini-3.5-flash-lite'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('OpenRouter · openrouter/free').last);
    await tester.pumpAndSettle();
    expect(prefs.getString(LocalAiSettingsKeys.cloudApiKey), '');
    await tester.scrollUntilVisible(
      find.text('Resolved AI context window'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('200000 tokens'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('cloud-ai-api-key')),
      'openrouter_test_key',
    );
    await tester.pumpAndSettle();

    expect(prefs.getString(LocalAiSettingsKeys.cloudAiProvider), 'OpenRouter');
    expect(
      prefs.getString(LocalAiSettingsKeys.cloudEndpoint),
      'https://openrouter.ai/api/v1',
    );
    expect(prefs.getString(LocalAiSettingsKeys.cloudModel), 'openrouter/free');
    await tester.enterText(
      find.byKey(const ValueKey('cloud-ai-api-key')),
      'sk-proj-synthetic',
    );
    await tester.pumpAndSettle();
    expect(
      prefs.getString(LocalAiSettingsKeys.cloudApiKey),
      'openrouter_test_key',
    );
    expect(
      prefs.getString(LocalAiSettingsKeys.cloudApiKeys),
      isNot(contains('synthetic')),
    );
    final cloudApiKeys = cloudApiKeysFromJson(
      prefs.getString(LocalAiSettingsKeys.cloudApiKeys),
    );
    expect(cloudApiKeys[cloudApiKeySlot('Google Gemini')], 'gemini_test_key');
    expect(cloudApiKeys[cloudApiKeySlot('OpenRouter')], 'openrouter_test_key');
  });

  testWidgets('settings can select manual copy paste AI mode', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

    await tester.scrollUntilVisible(
      find.text('AI mode'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Fallback rules only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual copy/paste').last);
    await tester.pumpAndSettle();

    expect(find.text('Manual AI prompt handoff'), findsOneWidget);
    expect(
      find.textContaining('Paste it into ChatGPT or another AI'),
      findsOneWidget,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(LocalAiSettingsKeys.localAiMode), localAiModeManual);
    expect(prefs.getBool(LocalAiSettingsKeys.useLocalAi), isTrue);
  });

  testWidgets('progress toast expands logs and copies prompt response text', (
    WidgetTester tester,
  ) async {
    final log = AiConsoleLog();
    late AppProgressToast toast;

    await _pumpApp(
      tester,
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () {
                  toast = showProgressToast(
                    context,
                    'AI loading...',
                    consoleLog: log,
                  );
                  log.addSection('Prompt', 'Prompt body');
                  toast.update('Waiting for model...');
                  log.addSection('Response', 'Response body');
                },
                child: const Text('Start toast'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Start toast'));
    await tester.pump(const Duration(milliseconds: 250));

    final toastFinder = find.byKey(const ValueKey('app-progress-toast'));
    expect(toastFinder, findsOneWidget);
    expect(find.text('Prompt body'), findsNothing);

    await tester.tap(toastFinder);
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.textContaining('Waiting for model...'), findsWidgets);
    expect(find.textContaining('Response body'), findsNothing);

    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (methodCall) async {
        if (methodCall.method == 'Clipboard.setData') {
          final data = methodCall.arguments as Map<dynamic, dynamic>;
          copiedText = data['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final copyButton = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Copy AI details',
      ),
    );
    copyButton.onPressed?.call();
    await tester.pump(const Duration(milliseconds: 250));
    expect(copiedText, contains('Prompt body'));
    expect(copiedText, contains('Response body'));

    toast.dismiss();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('AI log complete. Swipe to dismiss.'), findsOneWidget);

    toast.forceDismiss();
    await tester.pump(const Duration(milliseconds: 250));
    expect(toastFinder, findsNothing);
  });

  testWidgets('settings supports downloadable on-device AI on Linux', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      SharedPreferences.setMockInitialValues({
        LocalAiSettingsKeys.localAiMode: localAiModeOnDevice,
        LocalAiSettingsKeys.useLocalAi: true,
      });

      await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));

      await tester.scrollUntilVisible(
        find.text('Local AI'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Automatic on-device'), findsWidgets);
      expect(find.text('Qwen 2.5 1.5B Instruct'), findsNothing);
      expect(find.text('Qwen3 0.6B'), findsWidgets);
      expect(find.text('Gemma 3 1B IT'), findsNothing);

      await tester.tap(find.text('Qwen3 0.6B'));
      await tester.pumpAndSettle();

      expect(find.text('Gemma 3 1B IT'), findsNothing);
      expect(find.text('Gemma 3n E4B IT'), findsNothing);
      expect(find.text('Qwen 2.5 1.5B Instruct'), findsNothing);
      expect(find.text('Qwen3 0.6B'), findsWidgets);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('settings persists AI context window override', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('AI context window override'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('ai-context-window-tokens')),
      '32768',
    );
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(LocalAiSettingsKeys.aiContextWindowTokens), 32768);

    await _pumpApp(tester, const SizedBox.shrink());
    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('AI context window override'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('ai-context-window-tokens')),
          )
          .controller
          ?.text,
      '32768',
    );
    expect(find.textContaining('32K tokens'), findsOneWidget);
  });

  testWidgets('settings explains Steam connection requirements', (
    WidgetTester tester,
  ) async {
    await _pumpApp(tester, const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Steam connection'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Steam import requires'), findsOneWidget);
    expect(find.byKey(const ValueKey('steam-api-key')), findsNothing);
  });
}

class _FakeMediaService implements MediaService {
  @override
  String get displayName => 'AniList';

  @override
  String get id => 'com.majika.service.anilist';

  @override
  String get connectTitle => 'Connect AniList';

  @override
  String get connectDescription => 'Enter a public AniList username.';

  @override
  String get userNameHint => 'AniList username';

  @override
  String get userNameEmptyMessage => 'Enter an AniList username first.';

  @override
  String get importButtonLabel => 'Build profile';

  @override
  String get searchPlaceholder => 'Search a vibe, tag, format, or request';

  @override
  String get openTooltipLabel => 'Open on AniList';

  @override
  List<String> get supportedMediaTypes => RecommendationQuery.aniListMediaTypes;

  @override
  List<String> get supportedFormats => RecommendationQuery.aniListFormats;

  @override
  bool get supportsAdultContent => true;

  @override
  Future<ServiceUserProfile?> fetchUserProfile(String userName) async {
    return ServiceUserProfile(userName: userName);
  }

  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) async {
    return [
      MediaItem(
        id: 'anilist_2',
        title: 'Best Match',
        coverUrl: '',
        tags: const ['Mystery', 'Drama'],
        rating: 8.5,
        format: 'TV',
        popularity: 50000,
        startYear: DateTime.now().year,
        siteUrl: 'https://anilist.co/anime/2',
        description: 'A distinct mystery drama about one tense case.',
      ),
      MediaItem(
        id: 'anilist_3',
        title: 'Another Match',
        coverUrl: '',
        tags: const ['Mystery'],
        rating: 8,
        format: 'MOVIE',
        siteUrl: 'https://anilist.co/anime/3',
        description: 'A separate movie mystery with its own premise.',
      ),
      if (includeAdult)
        MediaItem(
          id: 'anilist_4',
          title: 'Adult Match',
          coverUrl: '',
          tags: const ['Romance'],
          rating: 7.8,
          format: 'OVA',
          mediaType: 'ANIME',
          isAdult: true,
          siteUrl: 'https://anilist.co/anime/4',
        ),
    ];
  }

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    final tags = query.effectiveTags(await fetchAvailableTags());
    return [
      if (tags.contains('Time Manipulation'))
        MediaItem(
          id: 'anilist_5',
          title: 'Time Travel Movie',
          coverUrl: '',
          tags: const ['Romance', 'Time Manipulation'],
          rating: 8.4,
          format: 'MOVIE',
          mediaType: 'ANIME',
          siteUrl: 'https://anilist.co/anime/5',
          description:
              'A romance movie where time travel changes the relationship.',
        ),
      ...await fetchRecommendationCandidates(includeAdult: query.allowsAdult),
    ];
  }

  @override
  Future<List<String>> fetchAvailableTags() async {
    return const [
      'Drama',
      'Mystery',
      'Romance',
      'Time Manipulation',
      'Yandere',
    ];
  }

  @override
  Future<UserTasteSignals> fetchTasteSignals(String userName) async {
    return const UserTasteSignals(
      favoriteCharacters: ['Odokawa'],
      favoriteStudios: ['OLM'],
    );
  }

  @override
  Future<List<MediaItem>> fetchUserLibrary(String userName) async {
    return [
      MediaItem(
        id: 'anilist_1',
        title: 'Seen Mystery',
        coverUrl: '',
        tags: const ['Mystery', 'Drama'],
        rating: 9,
        format: 'TV',
        status: 'CURRENT',
        updatedAt: 100,
        characters: const ['Odokawa'],
        studios: const ['OLM'],
        siteUrl: 'https://anilist.co/anime/1',
      ),
    ];
  }
}

class _FailingImportMediaService extends _FakeMediaService {
  @override
  Future<ServiceUserProfile?> fetchUserProfile(String userName) async {
    await Future<void>.delayed(Duration.zero);
    throw const FormatException('sign in first');
  }

  @override
  Future<List<MediaItem>> fetchUserLibrary(String userName) async {
    await Future<void>.delayed(Duration.zero);
    throw const FormatException('sign in first');
  }
}

class _DirectPickMediaService extends _FakeMediaService {
  final List<String> searchRequests = [];

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    searchRequests.add(query.request);
    if (query.request == 'AI Outside Pick') {
      return [
        MediaItem(
          id: 'anilist_direct_pick',
          title: 'AI Outside Pick',
          coverUrl: '',
          tags: const ['Mystery', 'Psychological'],
          rating: 8.9,
          format: 'TV',
          mediaType: 'ANIME',
          siteUrl: 'https://anilist.co/anime/direct-pick',
          description: 'A unique resolved title absent from the fetched pool.',
        ),
      ];
    }
    return super.searchRecommendationCandidates(query);
  }
}

class _DirectSuggestionAiService extends DeterministicLocalAiService {
  const _DirectSuggestionAiService();

  @override
  Future<AiRecommendationSuggestion?> suggestRecommendation(
    TasteProfile profile,
    List<Recommendation> knownRecommendations, {
    required RecommendationQuery query,
  }) async {
    if (!query.isActive) return null;
    return const AiRecommendationSuggestion(
      title: 'AI Outside Pick',
      serviceName: 'AniList',
      reason: 'A personal recommendation beyond the fetched tag results.',
    );
  }
}

class _DistinctivePlotMediaService extends _FakeMediaService {
  final List<String> searchRequests = [];

  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) async {
    return const <MediaItem>[];
  }

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    searchRequests.add(query.request);
    return switch (query.request) {
      'Parasyte' => [
        MediaItem(
          id: 'anilist_20623',
          title: 'Parasyte -the maxim-',
          alternativeTitles: const ['Parasyte', 'Kiseijuu: Sei no Kakuritsu'],
          coverUrl: '',
          tags: const ['Body Horror', 'Shapeshifting', 'Aliens'],
          rating: 8.4,
          format: 'TV',
          description:
              'Alien creatures invade a human host. Shin battles for control of his body against an alien parasite with blades for hands.',
        ),
      ],
      'Midori Days' => [
        MediaItem(
          id: 'anilist_330',
          title: 'Midori Days',
          alternativeTitles: const ['Midori no Hibi'],
          coverUrl: '',
          tags: const ['Surreal Comedy', 'Romance'],
          rating: 7.3,
          format: 'TV',
          description:
              'He wakes up and discovers that his right hand has become a girl named Midori, his new companion.',
        ),
      ],
      _
          when query.request !=
              'the main characters hand turns into a living thing that he can talk to' =>
        [
          MediaItem(
            id: 'unrelated_${query.request.hashCode}',
            title: query.request,
            coverUrl: '',
            tags: const ['Fantasy'],
            rating: 9.5,
            format: 'TV',
            description: 'An unrelated popular fantasy adventure.',
          ),
        ],
      _ => const <MediaItem>[],
    };
  }
}

FlutterGemmaLocalAiService _distinctivePlotAiService() {
  const wikipediaTitles = [
    'Midori Days',
    'List of Fullmetal Alchemist episodes',
    'Dragon Age: Dawn of the Seeker',
    'List of Gundam manga and novels',
    'Seta Sojiro',
    'Inazuman',
    'Riki-Oh',
    'As the Demon King\'s Right Hand, I\'m Going to Rewrite the Script!',
    'A Certain Magical Index season 1',
    'Cromartie High School',
    'Tico and Friends',
    'Treasure Island',
    'Ark',
    'Parasyte',
  ];
  return FlutterGemmaLocalAiService(
    textGenerator: (prompt, maxTokens) async {
      if (prompt.contains('one object with exactly these keys')) {
        return '''{"tags":[],"formats":["SERIES","MOVIE"],"mediaTypes":["ANIME","MANGA"],"includeAdult":false,"searchText":"main character hand living thing talks"}''';
      }
      return '{"titles":["Mushishi","Spice and Wolf","Somali and the Forest Spirit"]}';
    },
    searchToolbox: AiSearchToolbox(
      httpGet: (url, {headers}) async {
        if (url.host.contains('duckduckgo.com')) {
          return http.Response('<html><title>DuckDuckGo</title></html>', 200);
        }
        expect(url.host, 'en.wikipedia.org');
        return http.Response(
          jsonEncode({
            'query': {
              'search': [
                for (final title in wikipediaTitles)
                  {'title': title, 'snippet': '$title anime or manga result.'},
              ],
            },
          }),
          200,
        );
      },
    ),
  );
}

class _AliasAniListMediaService extends _FakeMediaService {
  final List<String> searchRequests = [];

  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) async {
    return const <MediaItem>[];
  }

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    searchRequests.add(query.request);
    if (query.request == 'Your Name') {
      return [
        MediaItem(
          id: 'anilist_your_name',
          title: 'Kimi no Na wa.',
          alternativeTitles: const ['Your Name'],
          coverUrl: '',
          tags: const ['Romance', 'Time Manipulation'],
          rating: 8.9,
          format: 'MOVIE',
          mediaType: 'ANIME',
          siteUrl: 'https://anilist.co/anime/21519',
          description:
              'A romance movie about two teenagers linked across time.',
        ),
      ];
    }
    return const <MediaItem>[];
  }
}

class _AliasAniListAiService extends DeterministicLocalAiService {
  const _AliasAniListAiService();

  @override
  Future<RecommendationQuery> interpretRecommendationRequest(
    RecommendationQuery query, {
    required Iterable<String> availableTags,
    String serviceName = 'AniList',
    Iterable<String> allowedMediaTypes = RecommendationQuery.allMediaTypes,
    Iterable<String> allowedFormats = RecommendationQuery.allFormats,
  }) async {
    return query.copyWith(
      aiSelectedTags: const {'Romance', 'Time Manipulation'},
      mediaTypes: const {'ANIME'},
      formats: const {'MOVIE'},
    );
  }

  @override
  Future<List<AiRecommendationSuggestion>> suggestRecommendationCandidates(
    TasteProfile profile,
    List<Recommendation> knownRecommendations, {
    required RecommendationQuery query,
    int limit = 5,
  }) async {
    if (!query.isActive) return const [];
    return const [
      AiRecommendationSuggestion(
        title: 'Your Name',
        serviceName: 'AniList',
        reason: 'Canonical english title for the strongest match.',
      ),
    ];
  }
}

class _ChatActionAiService extends DeterministicLocalAiService {
  AiChatRequest? lastRequest;

  @override
  Future<AiChatResponse> chatAboutRecommendations(AiChatRequest request) async {
    lastRequest = request;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return const AiChatResponse(
      message: 'I can search for a time travel romance movie.',
      actions: [
        AiChatAction(
          type: AiChatActionType.runSearch,
          label: 'Run time search',
          query: RecommendationQuery(
            request: 'romance movie about time travel',
            aiSelectedTags: {'Time Manipulation', 'Romance'},
            formats: {'MOVIE'},
            mediaTypes: {'ANIME'},
          ),
        ),
      ],
    );
  }
}

class _GooseSteamAiService extends DeterministicLocalAiService {
  const _GooseSteamAiService();

  @override
  Future<RecommendationQuery> interpretRecommendationRequest(
    RecommendationQuery query, {
    required Iterable<String> availableTags,
    String serviceName = 'AniList',
    Iterable<String> allowedMediaTypes = RecommendationQuery.allMediaTypes,
    Iterable<String> allowedFormats = RecommendationQuery.allFormats,
  }) async {
    return query.copyWith(
      aiSelectedTags: const {'Comedy', 'Funny'},
      mediaTypes: const {'GAME'},
      formats: const {'SINGLE_PLAYER'},
    );
  }

  @override
  Future<AiRecommendationSuggestion?> suggestRecommendation(
    TasteProfile profile,
    List<Recommendation> knownRecommendations, {
    required RecommendationQuery query,
  }) async {
    if (!query.isActive) return null;
    return const AiRecommendationSuggestion(
      title: 'Untitled Goose Game',
      serviceName: 'Steam',
      reason:
          'This slapstick sandbox game directly fits the laugh-focused request.',
    );
  }
}

class _ActionSteamAiService extends DeterministicLocalAiService {
  const _ActionSteamAiService();

  @override
  Future<RecommendationQuery> interpretRecommendationRequest(
    RecommendationQuery query, {
    required Iterable<String> availableTags,
    String serviceName = 'AniList',
    Iterable<String> allowedMediaTypes = RecommendationQuery.allMediaTypes,
    Iterable<String> allowedFormats = RecommendationQuery.allFormats,
  }) async {
    return query.copyWith(
      aiSelectedTags: const {'Action'},
      mediaTypes: const {'GAME'},
      formats: const {'SINGLE_PLAYER'},
    );
  }
}

class _InvalidDirectSuggestionAiService extends DeterministicLocalAiService {
  const _InvalidDirectSuggestionAiService();

  @override
  Future<AiRecommendationSuggestion?> suggestRecommendation(
    TasteProfile profile,
    List<Recommendation> knownRecommendations, {
    required RecommendationQuery query,
  }) async {
    return const AiRecommendationSuggestion(
      title: 'Anya for Animals',
      serviceName: 'AniList',
      reason: 'A made-up title should not erase valid ranked results.',
    );
  }
}

class _DirectHomeSuggestionAiService extends DeterministicLocalAiService {
  const _DirectHomeSuggestionAiService();

  @override
  Future<AiRecommendationSuggestion?> suggestHomeRecommendation(
    List<TasteProfile> profiles,
    List<Recommendation> knownRecommendations, {
    required RecommendationQuery query,
  }) async {
    if (!query.isActive) return null;
    return const AiRecommendationSuggestion(
      title: 'AI Outside Steam Pick',
      serviceName: 'Steam',
      reason: 'Direct cross-service personal pick.',
    );
  }
}

class _StickyControllerSteamAiService extends DeterministicLocalAiService {
  final List<Set<String>> seenFormats = [];

  @override
  Future<RecommendationQuery> interpretRecommendationRequest(
    RecommendationQuery query, {
    required Iterable<String> availableTags,
    String serviceName = 'AniList',
    Iterable<String> allowedMediaTypes = RecommendationQuery.allMediaTypes,
    Iterable<String> allowedFormats = RecommendationQuery.allFormats,
  }) async {
    seenFormats.add({...query.formats});
    return query.copyWith(
      interpretedRequest: 'boring office worker tasks',
      mediaTypes: const {'GAME'},
      formats: const {'CONTROLLER'},
    );
  }
}

class _OfficeSteamDiscoveryAiService extends DeterministicLocalAiService {
  const _OfficeSteamDiscoveryAiService();

  @override
  Future<RecommendationQuery> interpretRecommendationRequest(
    RecommendationQuery query, {
    required Iterable<String> availableTags,
    String serviceName = 'AniList',
    Iterable<String> allowedMediaTypes = RecommendationQuery.allMediaTypes,
    Iterable<String> allowedFormats = RecommendationQuery.allFormats,
  }) async {
    return query.copyWith(
      interpretedRequest: 'boring office worker tasks',
      mediaTypes: const {'GAME'},
    );
  }

  @override
  Future<List<AiRecommendationSuggestion>> suggestRecommendationCandidates(
    TasteProfile profile,
    List<Recommendation> knownRecommendations, {
    required RecommendationQuery query,
    int limit = 5,
  }) async {
    return const [
      AiRecommendationSuggestion(
        title: 'Papers, Please',
        serviceName: 'Steam',
        reason: 'Office bureaucracy fit.',
      ),
    ];
  }
}

class _OfficeSearchSteamMediaService extends _FakeSteamMediaService {
  final List<String> searchRequests = [];
  int lastBroadQueryResultCount = 0;

  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) async {
    return const <MediaItem>[];
  }

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    searchRequests.add(query.request);
    if (query.request == 'Papers, Please') {
      return [
        MediaItem(
          id: 'steam_papers',
          title: 'Papers, Please',
          coverUrl: '',
          tags: const ['Simulation', 'Single-player', 'Puzzle'],
          rating: 9.0,
          format: 'SINGLE_PLAYER',
          mediaType: 'GAME',
          sourceId: id,
          siteUrl: 'https://store.steampowered.com/app/239030',
          description: 'A grim bureaucratic desk job about checking papers.',
        ),
      ];
    }

    final results = [
      MediaItem(
        id: 'steam_papers',
        title: 'Papers, Please',
        coverUrl: '',
        tags: const ['Simulation', 'Single-player', 'Puzzle'],
        rating: 9.0,
        format: 'SINGLE_PLAYER',
        mediaType: 'GAME',
        sourceId: id,
        siteUrl: 'https://store.steampowered.com/app/239030',
        description: 'A grim bureaucratic desk job about checking papers.',
      ),
      MediaItem(
        id: 'steam_stanley',
        title: 'The Stanley Parable',
        coverUrl: '',
        tags: const ['Comedy', 'Story Rich', 'Single-player'],
        rating: 8.8,
        format: 'SINGLE_PLAYER',
        mediaType: 'GAME',
        sourceId: id,
        siteUrl: 'https://store.steampowered.com/app/221910',
        description: 'An office worker wanders a surreal corporate labyrinth.',
      ),
      MediaItem(
        id: 'steam_jobsim',
        title: 'Job Simulator',
        coverUrl: '',
        tags: const ['Simulation', 'Funny', 'VR'],
        rating: 8.3,
        format: 'SINGLE_PLAYER',
        mediaType: 'GAME',
        sourceId: id,
        siteUrl: 'https://store.steampowered.com/app/448280',
        description: 'A comedic simulation of mundane office and service jobs.',
      ),
    ];
    lastBroadQueryResultCount = results.length;
    return results;
  }
}

class _TrackingAdultMediaService extends _FakeMediaService {
  final List<bool> includeAdultRequests = [];

  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) {
    includeAdultRequests.add(includeAdult);
    return super.fetchRecommendationCandidates(includeAdult: includeAdult);
  }
}

class _SlowSearchMediaService extends _FakeMediaService {
  final Completer<List<MediaItem>> _searchCompleter = Completer();

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) {
    return _searchCompleter.future;
  }

  void completeSearch() {
    if (_searchCompleter.isCompleted) return;
    _searchCompleter.complete([
      MediaItem(
        id: 'anilist_cancelled',
        title: 'Canceled Search Result',
        coverUrl: '',
        tags: const ['Mystery'],
        rating: 10,
        format: 'TV',
        mediaType: 'ANIME',
        siteUrl: 'https://anilist.co/anime/cancelled',
      ),
    ]);
  }
}

class _FakeSteamMediaService implements MediaService {
  @override
  String get displayName => 'Steam';

  @override
  String get id => 'com.majika.service.steam';

  @override
  String get connectTitle => 'Connect Steam';

  @override
  String get connectDescription => 'Enter a public Steam profile.';

  @override
  String get userNameHint => 'Steam profile, vanity name, or SteamID64';

  @override
  String get userNameEmptyMessage => 'Enter a Steam profile first.';

  @override
  String get importButtonLabel => 'Build game profile';

  @override
  String get searchPlaceholder => 'Search a genre, mode, game, or vibe';

  @override
  String get openTooltipLabel => 'Open on Steam';

  @override
  List<String> get supportedMediaTypes => RecommendationQuery.steamMediaTypes;

  @override
  List<String> get supportedFormats => RecommendationQuery.steamFormats;

  @override
  bool get supportsAdultContent => false;

  @override
  Future<ServiceUserProfile?> fetchUserProfile(String userName) async {
    return const ServiceUserProfile(
      userName: '76561198000000000',
      displayName: 'Steam Tester',
      avatarUrl: '',
      profileUrl: 'https://steamcommunity.com/id/steamtester',
    );
  }

  @override
  Future<List<MediaItem>> fetchUserLibrary(String userName) async {
    return [
      MediaItem(
        id: 'steam_1',
        title: 'Played RPG',
        coverUrl: '',
        tags: const ['RPG', 'Strategy'],
        rating: 9,
        format: 'SINGLE_PLAYER',
        mediaType: 'GAME',
        status: 'RECENTLY_PLAYED',
        sourceId: id,
        siteUrl: 'https://store.steampowered.com/app/1',
        playtimeMinutes: 6000,
        recentPlaytimeMinutes: 120,
        lastPlayedAt: 200,
      ),
    ];
  }

  @override
  Future<UserTasteSignals> fetchTasteSignals(String userName) async {
    return UserTasteSignals.empty;
  }

  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) async {
    return [
      MediaItem(
        id: 'steam_2',
        title: 'Strategy RPG Match',
        coverUrl: '',
        tags: const ['RPG', 'Strategy', 'Single-player'],
        rating: 8.8,
        format: 'SINGLE_PLAYER',
        mediaType: 'GAME',
        sourceId: id,
        siteUrl: 'https://store.steampowered.com/app/2',
        popularity: 90000,
      ),
    ];
  }

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    final tags = query.effectiveTags(await fetchAvailableTags());
    final formats = query.effectiveFormats();
    return [
      if (formats.contains('CO_OP') && formats.contains('CONTROLLER'))
        MediaItem(
          id: 'steam_4',
          title: 'Couch Co-op Controller Game',
          coverUrl: '',
          tags: const [
            'Action',
            'Co-op',
            'Shared/Split Screen Co-op',
            'Controller Support',
          ],
          rating: 8.6,
          format: 'CO_OP',
          mediaType: 'GAME',
          sourceId: id,
          siteUrl: 'https://store.steampowered.com/app/4',
          popularity: 50000,
        ),
      if (tags.contains('Comedy') ||
          query.effectiveMediaTypes().contains('GAME'))
        MediaItem(
          id: 'steam_3',
          title: 'Funny PC Game',
          coverUrl: '',
          tags: const ['Comedy', 'Single-player'],
          rating: 8.5,
          format: 'SINGLE_PLAYER',
          mediaType: 'GAME',
          sourceId: id,
          siteUrl: 'https://store.steampowered.com/app/3',
          popularity: 70000,
        ),
      ...await fetchRecommendationCandidates(),
    ];
  }

  @override
  Future<List<String>> fetchAvailableTags() async {
    return const [
      'Comedy',
      'RPG',
      'Strategy',
      'Single-player',
      'Co-op',
      'Controller Support',
    ];
  }
}

class _CatalogComparisonService extends SteamService {
  @override
  Future<ServiceUserProfile?> fetchUserProfile(String userName) =>
      _FakeSteamMediaService().fetchUserProfile(userName);
  @override
  Future<List<MediaItem>> fetchUserLibrary(String userName) =>
      _FakeSteamMediaService().fetchUserLibrary(userName);
  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) async => [];
  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async => [
    for (var i = 1; i <= 5; i++)
      MediaItem(
        id: 'steam_$i',
        title: i == 1 ? 'Played RPG' : 'Found Game $i',
        tags: ['Strategy'],
        coverUrl: '',
        mediaType: 'GAME',
        comparisonReference: query.comparisonReference,
      ),
  ];
}

class _ComparisonChooser extends DeterministicLocalAiService {
  int titleGuesses = 0;
  List<String> options = [];
  @override
  Future<List<AiRecommendationSuggestion>> suggestRecommendationCandidates(
    TasteProfile profile,
    List<Recommendation> knownRecommendations, {
    required RecommendationQuery query,
    int limit = 5,
  }) async {
    titleGuesses++;
    return [];
  }

  @override
  Future<Recommendation?> chooseTopRecommendation(
    TasteProfile profile,
    List<Recommendation> recommendations, {
    required RecommendationQuery query,
  }) async {
    options = recommendations.map((r) => r.item.title).toList();
    return recommendations.firstOrNull;
  }
}

class _WeakFunSteamMediaService extends _FakeSteamMediaService {
  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) async {
    return const <MediaItem>[];
  }

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    if (query.request == 'Untitled Goose Game') {
      return [
        MediaItem(
          id: 'steam_goose',
          title: 'Untitled Goose Game',
          coverUrl: '',
          tags: const ['Action', 'Single-player', 'Steam Achievements'],
          format: 'SINGLE_PLAYER',
          mediaType: 'GAME',
          sourceId: id,
          siteUrl: 'https://store.steampowered.com/app/837470',
          description:
              'A hilarious slapstick sandbox game about causing chaos as a goose.',
        ),
      ];
    }
    return [
      MediaItem(
        id: 'steam_ragdolls',
        title: 'Fun with Ragdolls Plus',
        coverUrl: '',
        tags: const ['Action', 'Adventure', 'Single-player'],
        format: 'SINGLE_PLAYER',
        mediaType: 'GAME',
        sourceId: id,
        siteUrl: 'https://store.steampowered.com/app/ragdolls',
        description:
            'A 3D physics platformer with a cinematic story and sandbox chaos.',
      ),
      MediaItem(
        id: 'steam_funko',
        title: 'Funko Fusion',
        coverUrl: '',
        tags: const ['Action', 'Adventure', 'Single-player'],
        format: 'SINGLE_PLAYER',
        mediaType: 'GAME',
        sourceId: id,
        siteUrl: 'https://store.steampowered.com/app/funko',
        description:
            'A festival of fandom with iconic worlds and mashup characters.',
      ),
    ];
  }
}

class _SwitchingSearchSteamMediaService extends _FakeSteamMediaService {
  @override
  Future<List<MediaItem>> fetchRecommendationCandidates({
    bool includeAdult = false,
  }) async {
    return const <MediaItem>[];
  }

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    final title = query.request.contains('second')
        ? 'New Action Result'
        : 'Old Action Result';
    final id = query.request.contains('second') ? 'steam_new' : 'steam_old';
    return [
      MediaItem(
        id: id,
        title: title,
        coverUrl: '',
        tags: const ['Action', 'Single-player'],
        format: 'SINGLE_PLAYER',
        mediaType: 'GAME',
        sourceId: this.id,
        siteUrl: 'https://store.steampowered.com/app/$id',
        description: 'An action game with strong request evidence.',
      ),
    ];
  }
}

class _DirectPickSteamMediaService extends _FakeSteamMediaService {
  final List<String> searchRequests = [];

  @override
  Future<List<MediaItem>> searchRecommendationCandidates(
    RecommendationQuery query,
  ) async {
    searchRequests.add(query.request);
    if (query.request == 'AI Outside Steam Pick') {
      return [
        MediaItem(
          id: 'steam_direct_pick',
          title: 'AI Outside Steam Pick',
          coverUrl: '',
          tags: const ['RPG', 'Strategy'],
          rating: 9,
          format: 'SINGLE_PLAYER',
          mediaType: 'GAME',
          sourceId: id,
          siteUrl: 'https://store.steampowered.com/app/direct-pick',
          description: 'A resolved Steam title absent from the fetched pool.',
        ),
      ];
    }
    return super.searchRecommendationCandidates(query);
  }
}
