import 'dart:io' as macHost;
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
  if (const bool.fromEnvironment('IS_DEV') && const bool.fromEnvironment('dart.library.io') &&
      macHost.Platform.isMacOS &&
      macHost.Platform.environment['MACOS_CI_FIRST_FRAME'] == '1') {
    WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
      macHost.stdout.writeln('MACOS_FIRST_FRAME_OK');
    });
  }
  runApp(MajikaApp(initialization: initialization));
}

class MajikaApp extends StatelessWidget {
  final Future<void>? initialization;
  const MajikaApp({super.key, this.initialization});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Majika',
      builder: (context, child) => ModelDownloadNotice(child: child!),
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
