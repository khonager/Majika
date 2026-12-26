import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majika/core/storage/offline_shelf.dart';
import 'package:majika/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _tap(WidgetTester tester, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty)
    await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _launch(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(const MajikaApp());
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'phone Home → manual rating → CSV → explain and adjust, without HTTP',
    (tester) async {
      final guard = _NoNetwork();
      await HttpOverrides.runZoned(() async {
        await _launch(tester, const Size(390, 844));
        await _tap(tester, find.text('Offline picks'));
        expect(find.text('Try a sample'), findsOneWidget);
        await _tap(tester, find.text('Add title'));
        await tester.enterText(find.byType(TextField).first, 'Night train');
        await tester.enterText(find.byType(TextField).last, 'quiet | rainy');
        await _tap(tester, find.byTooltip('Rate 5 of 5'));
        await _tap(tester, find.text('Save title'));
        expect(find.text('Night train'), findsOneWidget);
        expect(find.text('Rated · 1'), findsOneWidget);
        await _tap(tester, find.byTooltip('Import CSV'));
        const input =
            'title,medium,rating,tags\nClouds,Film,,quiet\nBeach,Book,,rainy|quiet';
        await tester.enterText(
          find.byType(TextField),
          '$input\nBad,TV,7,rainy',
        );
        await _tap(tester, find.text('Import titles'));
        expect(find.textContaining('Row 4'), findsOneWidget);
        expect((await OfflineShelf.load()).titles, hasLength(1));
        await tester.enterText(find.byType(TextField), input);
        await _tap(tester, find.text('Import titles'));
        expect(find.text('Up next · 2'), findsOneWidget);
        expect(find.text('Top pick  ·  Book'), findsOneWidget);
        expect(find.text('+4 pts'), findsOneWidget);
        await _tap(tester, find.text('Why this pick?').first);
        expect(find.text('Night train · Game · 5/5'), findsNWidgets(2));
        await _tap(tester, find.text('Close'));
        await _tap(tester, find.text('Tune tags'));
        await _tap(tester, find.byTooltip('Lower rainy'));
        await _tap(tester, find.text('Apply'));
        expect(find.text('+3 pts'), findsOneWidget);
        await _tap(tester, find.text('All media'));
        await _tap(tester, find.text('Film').last);
        expect(find.text('Clouds'), findsOneWidget);
        expect(find.text('Beach'), findsNothing);
        expect(find.text('+2 pts'), findsOneWidget);
        await _tap(tester, find.text('Rate or edit'));
        await _tap(tester, find.byTooltip('Rate 1 of 5'));
        await _tap(tester, find.text('Save title'));
        expect(find.text('Up next · 0'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await _tap(tester, find.byTooltip('Offline picks'));
        expect(find.text('Rated · 2'), findsOneWidget);
        expect(find.text('Up next · 1'), findsOneWidget);
        expect(find.text('Beach'), findsOneWidget);
        expect(find.text('+1 pt'), findsOneWidget);
        expect((await OfflineShelf.load()).weights, {'rainy': -1});
      }, createHttpClient: (_) => guard);
      expect(guard.calls, isEmpty);
    },
  );

  testWidgets(
    'desktop dock sample is temporary, changing it never writes to preferences',
    (tester) async {
      await _launch(tester, const Size(1200, 780));
      await _tap(tester, find.byTooltip('Offline picks'));
      await _tap(tester, find.text('Try a sample'));
      expect(find.textContaining('FICTIONAL SAMPLE'), findsOneWidget);
      await _tap(tester, find.text('Rate or edit').first);
      await _tap(tester, find.byTooltip('Rate 3 of 5'));
      await _tap(tester, find.text('Apply'));
      expect(find.text('Rated · 4'), findsOneWidget);
      await _tap(tester, find.text('Exit sample'));
      expect(find.text('Try a sample'), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).containsKey(
          OfflineShelf.storageKey,
        ),
        isFalse,
      );
    },
  );

  testWidgets('narrow screen can add an unrated book, edit it and remove it', (
    tester,
  ) async {
    await _launch(tester, const Size(320, 640));
    await _tap(tester, find.byTooltip('Offline picks'));
    await _tap(tester, find.text('Add title'));
    await tester.enterText(find.byType(TextField).first, 'Glass Garden');
    await _tap(tester, find.text('Game').first);
    await _tap(tester, find.text('Book').last);
    await tester.enterText(find.byType(TextField).last, 'mystery');
    await _tap(tester, find.text('Save title'));
    expect(find.textContaining('No matching ratings yet'), findsOneWidget);
    expect(find.text('Book'), findsOneWidget);
    await _tap(tester, find.text('Rate or edit'));
    await _tap(tester, find.byTooltip('Rate 4 of 5'));
    await _tap(tester, find.text('Save title'));
    await _tap(tester, find.text('Rated · 1'));
    await _tap(tester, find.text('Edit rating'));
    await _tap(tester, find.byTooltip('Remove title'));
    await _tap(tester, find.text('Remove'));
    expect(find.text('Try a sample'), findsOneWidget);
    expect((await OfflineShelf.load()).titles, isEmpty);
  });
  testWidgets(
    'large text keeps explanations and tag controls reachable at phone width',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _launch(tester, const Size(340, 700));
      await _tap(tester, find.byTooltip('Offline picks'));
      await _tap(tester, find.text('Try a sample'));
      await _tap(tester, find.text('Tune tags'));
      await _tap(tester, find.byTooltip('Raise adventure'));
      await _tap(tester, find.text('Apply'));
      expect(find.byType(AlertDialog), findsNothing);
      final why = find.text('Why this pick?');
      await tester.dragUntilVisible(
        why.hitTestable(),
        find.byType(CustomScrollView).last,
        const Offset(0, -180),
      );
      await _tap(tester, why.hitTestable().first);
      expect(find.text('Match score   +5 pts'), findsOneWidget);
      await _tap(tester, find.text('Close'));
    },
  );
}

// Home constructs service clients up front. Any attempt to actually use one
// must fail this test even if a service catches the exception internally.
class _NoNetwork extends Fake implements HttpClient {
  final calls = <Symbol>[];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add(invocation.memberName);
    throw StateError('Unexpected HTTP call');
  }
}
