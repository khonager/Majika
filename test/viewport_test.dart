import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:majika/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'Keyboard transitions preserve full route bounds on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          tester.view.reset();
        });
        SharedPreferences.setMockInitialValues({});
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(410, 832);
        await tester.pumpWidget(const MajikaApp());
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('AniList'));
        await tester.pumpAndSettle();
        final field = find.byType(TextField).first;
        await tester.showKeyboard(field);
        Future<void> inset(double h) async {
          tester.view.viewInsets = FakeViewPadding(bottom: h);
          await tester.pump(const Duration(milliseconds: 40));
        }

        await inset(140);
        await inset(372);
        await tester.pumpAndSettle();
        expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(460));
        await inset(300);
        await tester.tap(find.byTooltip('Settings'));
        await inset(220);
        // Late IME frame remains even after the old field lost its route.
        await inset(372);
        await tester.pumpAndSettle();
        expect(find.text('Make Majika yours'), findsOneWidget);
        expect(tester.getBottomLeft(find.byType(ListView).first).dy, 832);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isFalse);
        expect(tester.getBottomLeft(find.byType(SafeArea).first).dy, 832);
        await inset(0);
        await tester.showKeyboard(field);
        await inset(340);
        await inset(0);
        await tester.pumpAndSettle();
        expect(tester.getBottomLeft(find.byType(SafeArea).first).dy, 832);
        expect(tester.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}
