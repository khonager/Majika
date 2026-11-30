import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_gemma/flutter_gemma.dart' show ModelFileType;
import 'package:majika/core/ai/device_capacity.dart';
import 'package:majika/core/ai/local_ai_service.dart';
import 'package:majika/core/ai/local_ai_settings.dart';
import 'package:majika/core/ai/model_download_manager.dart';
import 'package:majika/core/ai/on_device_models.dart';
import 'package:majika/ui/settings/settings_screen.dart';
import 'package:majika/ui/shared/model_download_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final balanced = downloadableAiModels.firstWhere(
    (m) => m.id == 'qwen25_1_5b_instruct',
  );
  const capacity = DeviceCapacity(
    platform: TargetPlatform.android,
    ramMb: 8000,
    freeStorageBytes: 10000000000,
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('readiness requires the requested answer after any thinking block', () {
    expect(passesModelReadinessCheck('<think>Testing</think> Ready.'), isTrue);
    expect(
      passesModelReadinessCheck('Hello! How can I assist you today?'),
      isFalse,
    );
    expect(passesModelReadinessCheck('<think>Ready</think> Hello!'), isFalse);
  });

  test(
    'Gemma E4B uses the artifact and access page for the current platform',
    () {
      final gemma = downloadableAiModels.singleWhere(
        (m) => m.id == 'gemma3n_e4b_it',
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
        debugDefaultTargetPlatformOverride = platform;
        final desktop = platform == TargetPlatform.linux;
        expect(
          gemma.downloadBytesFor(platform),
          desktop ? 4919541760 : 4405655031,
        );
        expect(gemma.sizeLabel, desktop ? '4.9 GB' : '4.4 GB');
        expect(gemma.accessPageUrl, gemma.url.split('/resolve/').first);
      }
    },
  );

  test('the larger Qwen download is pinned and respects device capacity', () {
    final model = downloadableAiModels.singleWhere(
      (m) => m.id == 'qwen3_4b_int4',
    );
    expect(model.mobileUrl, isNot(contains('/resolve/main/')));
    expect(model.needsHuggingFaceToken, isFalse);
    expect(capacity.blockingReason(model), isNull);
    expect(
      const DeviceCapacity(
        platform: TargetPlatform.android,
        ramMb: 4000,
      ).blockingReason(model),
      contains('RAM'),
    );
    expect(model.fileType, ModelFileType.litertlm);
    const iphone = DeviceCapacity(
      platform: TargetPlatform.iOS,
      ramMb: 8192,
      freeStorageBytes: 8000000000,
    );
    expect(iphone.blockingReason(model), isNull);
    const simulator = DeviceCapacity(
      platform: TargetPlatform.iOS,
      supportedArchitecture: false,
    );
    expect(simulator.blockingReason(model), isNotNull);
  });

  testWidgets('iOS settings can select and activate the larger Qwen model', (
    tester,
  ) async {
    const phone = DeviceCapacity(
      platform: TargetPlatform.iOS,
      ramMb: 8192,
      freeStorageBytes: 8000000000,
    );
    final manager = ModelDownloadManager(
      capacityLoader: () async => phone,
      installer: (model, cancellation, progress, token) async {
        expect(model.fileType, ModelFileType.litertlm);
        expect(model.url, endsWith('qwen3_4b_mixed_int4.litertlm'));
      },
      validator: (model) async => expect(model.id, 'qwen3_4b_int4'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(downloadManager: manager, deviceCapacity: phone),
      ),
    );
    await tester.pumpAndSettle();
    final picker = find.byType(DropdownButton<DownloadableAiModel>);
    await tester.scrollUntilVisible(
      picker.hitTestable(),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Qwen3 4B').last);
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('download-recommended-ai-model'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(manager.phase, ModelDownloadPhase.ready);
    expect((await LocalAiRuntimeSettings.load()).deviceModelName, 'Qwen3 4B');
    await tester.pumpWidget(const SizedBox());
    manager.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  test('Qwen3 uses its documented short-response protocol', () {
    expect(
      onDevicePrompt('Qwen3-0.6B', 'Return JSON'),
      'Return JSON\n/no_think',
    );
    expect(
      onDevicePrompt('Qwen 2.5 1.5B Instruct', 'Return JSON'),
      'Return JSON',
    );
  });

  test('public recommendations use platform, RAM and available storage', () {
    expect(capacity.recommended, balanced);
    const modestDesktop = DeviceCapacity(
      platform: TargetPlatform.linux,
      ramMb: 4000,
    );
    expect(modestDesktop.recommended?.id, 'qwen3_0_6b');
    expect(
      const DeviceCapacity(
        platform: TargetPlatform.linux,
        ramMb: 32000,
      ).recommended?.id,
      'qwen3_0_6b',
    );
    const lowMemory = DeviceCapacity(
      platform: TargetPlatform.android,
      ramMb: 2000,
    );
    expect(lowMemory.recommended, isNull);
    expect(lowMemory.blockingReason(balanced), contains('RAM'));
    const fullDisk = DeviceCapacity(
      platform: TargetPlatform.android,
      ramMb: 8000,
      freeStorageBytes: 500,
    );
    expect(fullDisk.blockingReason(balanced), contains('storage'));
    expect(
      const DeviceCapacity(platform: TargetPlatform.iOS).guidance(balanced),
      contains('could not be checked'),
    );
  });

  test(
    'download activates only after device generation check succeeds',
    () async {
      final downloaded = Completer<void>();
      final checked = Completer<void>();
      late void Function(double) report;
      final manager = ModelDownloadManager(
        capacityLoader: () async => capacity,
        installer: (_, cancellation, progress, token) {
          report = progress;
          return downloaded.future;
        },
        validator: (_) => checked.future,
      );
      final pending = manager.download(balanced);
      await Future<void>.delayed(Duration.zero);
      report(.5);
      expect(manager.progress, .5);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(LocalAiSettingsKeys.useLocalAi), isNull);
      downloaded.complete();
      await Future<void>.delayed(Duration.zero);
      expect(manager.phase, ModelDownloadPhase.checking);
      expect(prefs.getString(LocalAiSettingsKeys.downloadedModelId), isNull);
      checked.complete();
      await pending;
      expect(manager.phase, ModelDownloadPhase.ready);
      expect(
        prefs.getString(LocalAiSettingsKeys.downloadedModelId),
        balanced.id,
      );
      expect(
        prefs.getString(LocalAiSettingsKeys.localAiMode),
        localAiModeOnDevice,
      );
      expect(prefs.getString(ModelDownloadManager.pendingModelKey), isNull);
      manager.dispose();
    },
  );

  test(
    'cancellation cannot activate a late download and blocks duplicates',
    () async {
      final completed = Completer<void>();
      var installs = 0;
      var checks = 0;
      final manager = ModelDownloadManager(
        capacityLoader: () async => capacity,
        installer: (_, cancellation, progress, token) {
          installs++;
          return completed.future;
        },
        validator: (_) async {
          checks++;
        },
      );
      final pending = manager.download(balanced);
      await Future<void>.delayed(Duration.zero);
      await manager.download(balanced);
      manager.cancel();
      completed.complete();
      await pending;
      expect(installs, 1);
      expect(checks, 0);
      expect(manager.phase, ModelDownloadPhase.canceled);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(LocalAiSettingsKeys.downloadedModelId), isNull);
      expect(prefs.getString(ModelDownloadManager.pendingModelKey), isNull);
      manager.dispose();
    },
  );

  test(
    'a failed load preserves the previous AI mode and can be retried',
    () async {
      SharedPreferences.setMockInitialValues({
        LocalAiSettingsKeys.localAiMode: localAiModeExternalCloud,
      });
      var fail = true;
      final manager = ModelDownloadManager(
        capacityLoader: () async => capacity,
        installer: (_, cancellation, progress, token) async {},
        validator: (_) async {
          if (fail) throw StateError('Not enough memory');
        },
      );
      await manager.download(balanced);
      expect(manager.phase, ModelDownloadPhase.failed);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(LocalAiSettingsKeys.localAiMode),
        localAiModeExternalCloud,
      );
      expect(prefs.getString(LocalAiSettingsKeys.downloadedModelId), isNull);
      fail = false;
      await manager.download(balanced);
      expect(manager.phase, ModelDownloadPhase.ready);
      manager.dispose();
    },
  );

  test(
    'interrupted network transfer offers a readable error and retry',
    () async {
      var attempts = 0;
      final manager = ModelDownloadManager(
        capacityLoader: () async => capacity,
        installer: (_, cancellation, progress, token) async {
          if (attempts++ == 0) {
            throw StateError(
              'DownloadException: Network error: Existing download failed',
            );
          }
        },
        validator: (_) async {},
      );
      await manager.download(balanced);
      expect(manager.phase, ModelDownloadPhase.failed);
      expect(manager.error, contains('Check your connection and retry.'));
      expect(manager.error, isNot(contains('DownloadException')));
      await manager.download(balanced);
      expect(manager.phase, ModelDownloadPhase.ready);
      manager.dispose();
    },
  );

  test('relaunch recovers the persisted model installation intent', () async {
    SharedPreferences.setMockInitialValues({
      ModelDownloadManager.pendingModelKey: balanced.id,
    });
    String? installedId;
    final manager = ModelDownloadManager(
      capacityLoader: () async => capacity,
      installer: (m, cancellation, progress, token) async {
        installedId = m.id;
      },
      validator: (_) async {},
    );
    await manager.restorePendingDownload();
    expect(installedId, balanced.id);
    expect(manager.phase, ModelDownloadPhase.ready);
    manager.dispose();
  });

  test(
    'installed model is re-registered on restart without a new transfer',
    () async {
      SharedPreferences.setMockInitialValues({
        LocalAiSettingsKeys.downloadedModelId: balanced.id,
        LocalAiSettingsKeys.localAiMode: localAiModeOnDevice,
      });
      var restores = 0;
      final manager = ModelDownloadManager(
        restorer: (model) async {
          restores++;
          expect(model.id, balanced.id);
          return true;
        },
        installer: (_, cancellation, progress, token) async {
          fail('Must not download');
        },
      );
      await manager.restoreInstalledModel();
      expect(restores, 1);
      expect(
        (await SharedPreferences.getInstance()).getString(
          LocalAiSettingsKeys.downloadedModelId,
        ),
        balanced.id,
      );
      manager.dispose();
    },
  );

  test(
    'a missing installed file offers download again without erasing cloud setup',
    () async {
      SharedPreferences.setMockInitialValues({
        LocalAiSettingsKeys.downloadedModelId: balanced.id,
        LocalAiSettingsKeys.localAiMode: localAiModeOnDevice,
        LocalAiSettingsKeys.cloudApiKey: 'retained-key',
      });
      final manager = ModelDownloadManager(restorer: (_) async => false);
      await manager.restoreInstalledModel();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(LocalAiSettingsKeys.downloadedModelId), isNull);
      expect(
        prefs.getString(LocalAiSettingsKeys.localAiMode),
        localAiModeRulesOnly,
      );
      expect(prefs.getString(LocalAiSettingsKeys.cloudApiKey), 'retained-key');
      expect(manager.phase, ModelDownloadPhase.failed);
      manager.dispose();
    },
  );

  test(
    'on-device mode does not use a stored cloud key without opting in',
    () async {
      SharedPreferences.setMockInitialValues({
        LocalAiSettingsKeys.localAiMode: localAiModeOnDevice,
        LocalAiSettingsKeys.cloudApiKey: 'existing-key',
      });
      expect((await LocalAiRuntimeSettings.load()).hasCloudFallback, isFalse);
      await (await SharedPreferences.getInstance()).setBool(
        LocalAiSettingsKeys.allowCloudFallback,
        true,
      );
      expect((await LocalAiRuntimeSettings.load()).hasCloudFallback, isTrue);
    },
  );

  test(
    'old Gemini preferences migrate while custom endpoints retain model IDs',
    () async {
      for (final old in ['gemini-2.5-flash-lite', 'gemini-3.1-flash-lite']) {
        SharedPreferences.setMockInitialValues({
          LocalAiSettingsKeys.cloudModel: old,
        });
        final settings = await LocalAiRuntimeSettings.load();
        expect(settings.cloudModel, 'gemini-3.5-flash-lite');
        expect(
          (await SharedPreferences.getInstance()).getString(
            LocalAiSettingsKeys.cloudModel,
          ),
          settings.cloudModel,
        );
      }
      expect(
        normalizedFreeCloudAiModel(
          provider: 'Custom OpenAI-compatible',
          model: 'my-model',
        ),
        'my-model',
      );
      final failure = AiProviderException.fromResponse(
        http.Response('[{"error":{"message":"model retired"}}]', 404),
        provider: 'Google Gemini',
        model: defaultCloudAiModel,
      );
      expect(failure.toString(), contains('Choose a current cloud model'));
      expect(failure.toString(), isNot(contains('Bad state')));
    },
  );

  testWidgets(
    'download survives closing settings and reports ready across routes',
    (tester) async {
      final completed = Completer<void>();
      final manager = ModelDownloadManager(
        capacityLoader: () async => capacity,
        installer: (_, cancellation, progress, token) async {
          progress(.4);
          await completed.future;
        },
        validator: (_) async {},
      );
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          builder: (context, child) =>
              ModelDownloadNotice(manager: manager, child: child!),
          home: const Scaffold(body: Text('Home')),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => SettingsScreen(
            downloadManager: manager,
            deviceCapacity: capacity,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final download = find.byKey(
        const ValueKey('download-recommended-ai-model'),
      );
      await tester.scrollUntilVisible(
        download,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(download);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(manager.busy, isTrue);
      nav.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(find.textContaining('40%'), findsOneWidget);
      completed.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('is ready to use'), findsOneWidget);
      expect(
        (await LocalAiRuntimeSettings.load()).deviceModelName,
        balanced.name,
      );
      await tester.pumpWidget(const SizedBox());
      manager.dispose();
    },
  );
}
