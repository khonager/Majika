import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:majika/core/firebase/firebase_bootstrap.dart';
import 'package:majika/core/app_startup.dart';
import 'package:majika/core/ai/model_download_manager.dart';
import 'package:majika/ui/shared/model_download_notice.dart';
import 'package:majika/ui/home/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['Outfit'], license);
  });
  final initialization = initializeOptionalServices([
    () async {
      await FirebaseBootstrap.initialize();
    },
    () async {
      await FlutterGemma.initialize();
      await ModelDownloadManager.instance.restoreInstalledModel();
    },
  ]);
  unawaited(
    initialization
        .then((_) => ModelDownloadManager.instance.restorePendingDownload())
        .catchError((Object error) {
          debugPrint('Model recovery unavailable: ${error.runtimeType}');
        }),
  );
  runApp(MajikaApp(initialization: initialization));
}

class MajikaApp extends StatelessWidget {
  final Future<void>? initialization;
  const MajikaApp({super.key, this.initialization});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Majika',
      builder: (context, child) =>
          ModelDownloadNotice(child: _KeyboardReveal(child: child!)),
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F1115),
        primaryColor: const Color(0xFFB9C4C9),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFE7ECEF),
          secondary: Color(0xFF89D6B3),
          surface: Color(0xFF171A20),
        ),
        fontFamily: 'Outfit',
        useMaterial3: true,
      ),
      home: FutureBuilder<void>(
        future: initialization,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Majika',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 20),
                    CircularProgressIndicator(
                      semanticsLabel: 'Starting Majika',
                    ),
                    SizedBox(height: 16),
                    Text('Getting your space ready…'),
                  ],
                ),
              ),
            );
          }
          return const HomeScreen();
        },
      ),
    );
  }
}

// Keep full-height routes even when the host leaves a stale IME inset.
// Only the active editor scrolls. Never cache keyboard height across routes.
class _KeyboardReveal extends StatefulWidget {
  final Widget child;
  const _KeyboardReveal({required this.child});
  @override
  State<_KeyboardReveal> createState() => _KeyboardRevealState();
}

class _KeyboardRevealState extends State<_KeyboardReveal> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_reveal);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_reveal);
    super.dispose();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final field = FocusManager.instance.primaryFocus?.context;
      if (field == null ||
          !field.mounted ||
          ModalRoute.isCurrentOf(field) != true) {
        return;
      }
      if (field.findAncestorWidgetOfExactType<EditableText>() == null ||
          Scaffold.maybeOf(field)?.widget.resizeToAvoidBottomInset != false) {
        return;
      }
      final box = field.findRenderObject();
      final view = View.of(context);
      if (box is! RenderBox ||
          !box.attached ||
          !box.hasSize ||
          view.viewInsets.bottom == 0) {
        return;
      }
      final scroll = Scrollable.maybeOf(field, axis: Axis.vertical)?.position;
      if (scroll == null || !scroll.hasContentDimensions) return;
      final limit =
          (view.physicalSize.height - view.viewInsets.bottom) /
          view.devicePixelRatio;
      final overlap =
          box.localToGlobal(box.size.bottomLeft(Offset.zero)).dy + 16 - limit;
      if (overlap > 0) {
        scroll.jumpTo(
          (scroll.pixels + overlap)
              .clamp(scroll.minScrollExtent, scroll.maxScrollExtent)
              .toDouble(),
        );
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.viewInsetsOf(context).bottom > 0) _reveal();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
