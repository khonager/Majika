import 'dart:convert';

import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:shared_preferences/shared_preferences.dart';

const externalLocalAiProvider = 'External local server';
const externalCloudAiProvider = 'External cloud API';
const fallbackRulesProvider = 'Fallback rules only';
const localAiModeOnDevice = 'Automatic on-device';
const localAiModeExternalServer = externalLocalAiProvider;
const localAiModeExternalCloud = externalCloudAiProvider;
const localAiModeManual = 'Manual copy/paste';
const localAiModeRulesOnly = fallbackRulesProvider;
const localAiBackendAuto = 'auto';
const localAiBackendCpu = 'cpu';
const localAiBackendGpu = 'gpu';
const localAiBackendNpu = 'npu';
const defaultLocalAiEndpoint = 'http://127.0.0.1:11434';
const defaultLocalAiModel = 'qwen3:4b-instruct';
const defaultCloudAiProvider = 'Google Gemini';
const defaultCloudAiEndpoint =
    'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions';
const defaultCloudAiModel = 'gemini-3.5-flash-lite';
const legacyGeminiCloudAiModel = 'gemini-3.1-flash-lite';
const freeCloudAiModelsByProvider = {
  'Google Gemini': ['gemini-3.5-flash-lite', 'gemini-3.5-flash'],
  'Groq': [
    'llama-3.1-8b-instant',
    'llama-3.3-70b-versatile',
    'meta-llama/llama-4-scout-17b-16e-instruct',
    'openai/gpt-oss-20b',
    'qwen/qwen3-32b',
  ],
  'OpenRouter': [
    'openrouter/free',
    'meta-llama/llama-3.2-3b-instruct:free',
    'openai/gpt-oss-20b:free',
    'qwen/qwen3-coder:free',
  ],
};
const cloudAiModelContextWindowTokens = {
  'gemini-3.5-flash-lite': 1048576,
  'gemini-3.5-flash': 1048576,
  'llama-3.1-8b-instant': 131072,
  'llama-3.3-70b-versatile': 131072,
  'meta-llama/llama-4-scout-17b-16e-instruct': 131072,
  'openai/gpt-oss-20b': 131072,
  'qwen/qwen3-32b': 131072,
  'openrouter/free': 200000,
  'meta-llama/llama-3.2-3b-instruct:free': 131072,
  'openai/gpt-oss-20b:free': 131072,
  'qwen/qwen3-coder:free': 1048576,
};
const defaultOnDeviceContextWindowTokens = 4096;
const defaultLocalServerContextWindowTokens = 16384;
const defaultCloudContextWindowTokens = 131072;
const defaultManualContextWindowTokens = 1048576;
const minimumAiContextWindowTokens = 2048;
const maximumAiContextWindowTokens = 1048576;

enum AiModelTrustTier { unsupported, constrained, trusted }

class LocalAiSettingsKeys {
  static const immersiveReader = 'settings.immersiveReader';
  static const downloadOnWifiOnly = 'settings.downloadOnWifiOnly';
  static const allowExplicitContent = 'settings.allowExplicitContent';
  static const enableMotionEffects = 'settings.enableMotionEffects';
  static const useLocalAi = 'settings.useLocalAi';
  static const useAiForSearch = 'settings.useAiForSearch';
  static const allowCloudFallback = 'settings.allowCloudFallback';
  static const localAiMode = 'settings.localAiMode';
  static const localBackend = 'settings.localBackend';
  static const localAiProvider = 'settings.localAiProvider';
  static const selectedModelId = 'settings.selectedModelId';
  static const selectedModelName = 'settings.selectedModelName';
  static const downloadedModelId = 'settings.downloadedModelId';
  static const downloadedModelName = 'settings.downloadedModelName';
  static const huggingFaceToken = 'settings.huggingFaceToken';
  static const imageQuality = 'settings.imageQuality';
  static const aiContextItems = 'settings.aiContextItems';
  static const aiContextWindowTokens = 'settings.aiContextWindowTokens';
  static const localEndpoint = 'settings.localEndpoint';
  static const localServerModel = 'settings.localServerModel';
  static const cloudAiProvider = 'settings.cloudAiProvider';
  static const cloudEndpoint = 'settings.cloudEndpoint';
  static const cloudModel = 'settings.cloudModel';
  static const cloudApiKey = 'settings.cloudApiKey';
  static const cloudApiKeys = 'settings.cloudApiKeys';
  static const steamApiKey = 'settings.steamApiKey';
}

class LocalAiRuntimeSettings {
  final bool useLocalAi;
  final bool useAiForSearch;
  final bool allowCloudFallback;
  final String mode;
  final String provider;
  final String endpoint;
  final String serverModel;
  final String cloudProvider;
  final String cloudEndpoint;
  final String cloudModel;
  final String cloudApiKey;
  final String deviceModelName;
  final String backend;
  final double contextItems;
  final int? contextWindowOverrideTokens;
  final bool allowExplicitContent;

  const LocalAiRuntimeSettings({
    required this.useLocalAi,
    required this.useAiForSearch,
    this.allowCloudFallback = false,
    this.mode = localAiModeRulesOnly,
    required this.provider,
    required this.endpoint,
    required this.serverModel,
    this.cloudProvider = defaultCloudAiProvider,
    this.cloudEndpoint = defaultCloudAiEndpoint,
    this.cloudModel = defaultCloudAiModel,
    this.cloudApiKey = '',
    this.deviceModelName = '',
    this.backend = localAiBackendAuto,
    required this.contextItems,
    this.contextWindowOverrideTokens,
    this.allowExplicitContent = false,
  });

  const LocalAiRuntimeSettings.defaults({bool enabled = false})
    : useLocalAi = enabled,
      useAiForSearch = true,
      allowCloudFallback = false,
      mode = enabled ? localAiModeOnDevice : localAiModeRulesOnly,
      provider = fallbackRulesProvider,
      endpoint = defaultLocalAiEndpoint,
      serverModel = defaultLocalAiModel,
      cloudProvider = defaultCloudAiProvider,
      cloudEndpoint = defaultCloudAiEndpoint,
      cloudModel = defaultCloudAiModel,
      cloudApiKey = '',
      deviceModelName = '',
      backend = localAiBackendAuto,
      contextItems = 24,
      contextWindowOverrideTokens = null,
      allowExplicitContent = false;

  bool get usesExternalServer =>
      useLocalAi &&
      mode == localAiModeExternalServer &&
      endpoint.trim().isNotEmpty;

  bool get usesExternalCloud =>
      useLocalAi &&
      mode == localAiModeExternalCloud &&
      cloudEndpoint.trim().isNotEmpty;

  bool get usesManualAi => useLocalAi && mode == localAiModeManual;

  bool get usesOnDeviceModel =>
      useLocalAi &&
      mode == localAiModeOnDevice &&
      !usesExternalServer &&
      !usesExternalCloud &&
      !usesManualAi;

  int get contextItemLimit => contextItems.round().clamp(8, 48);

  int get contextWindowTokens {
    final override = resolveAiContextWindowOverrideTokens(
      overrideTokens: contextWindowOverrideTokens,
      mode: mode,
      modelName: activeModelName,
      cloudProvider: usesExternalCloud ? cloudProvider : '',
    );
    if (override != null) return override;
    return resolveAiContextWindowTokens(
      mode: mode,
      modelName: activeModelName,
      cloudProvider: usesExternalCloud ? cloudProvider : '',
    );
  }

  String get activeModelName {
    if (usesExternalCloud) return cloudModel;
    if (usesExternalServer) return serverModel;
    if (usesOnDeviceModel) return deviceModelName;
    return provider;
  }

  bool get supportsSearchTools => supportsAiSearchTools(
    mode: mode,
    modelName: activeModelName,
    cloudProvider: usesExternalCloud ? cloudProvider : '',
  );

  AiModelTrustTier get searchInterpretationTrustTier => resolveAiModelTrustTier(
    mode: mode,
    modelName: activeModelName,
    cloudProvider: usesExternalCloud ? cloudProvider : '',
    task: 'search_interpretation',
  );

  AiModelTrustTier get steamDiscoveryTrustTier => resolveAiModelTrustTier(
    mode: mode,
    modelName: activeModelName,
    cloudProvider: usesExternalCloud ? cloudProvider : '',
    task: 'steam_discovery',
  );

  AiModelTrustTier get recommendationSelectionTrustTier =>
      resolveAiModelTrustTier(
        mode: mode,
        modelName: activeModelName,
        cloudProvider: usesExternalCloud ? cloudProvider : '',
        task: 'recommendation_selection',
      );

  bool get hasCloudFallback =>
      allowCloudFallback &&
      cloudApiKey.trim().isNotEmpty &&
      cloudEndpoint.trim().isNotEmpty;

  LocalAiRuntimeSettings asCloudFallback() {
    return LocalAiRuntimeSettings(
      useLocalAi: useLocalAi,
      useAiForSearch: useAiForSearch,
      allowCloudFallback: allowCloudFallback,
      mode: localAiModeExternalCloud,
      provider: provider,
      endpoint: endpoint,
      serverModel: serverModel,
      cloudProvider: cloudProvider,
      cloudEndpoint: cloudEndpoint,
      cloudModel: cloudModel,
      cloudApiKey: cloudApiKey,
      deviceModelName: deviceModelName,
      backend: backend,
      contextItems: contextItems,
      contextWindowOverrideTokens: contextWindowOverrideTokens,
      allowExplicitContent: allowExplicitContent,
    );
  }

  PreferredBackend? get preferredBackend {
    return switch (backend) {
      localAiBackendCpu => PreferredBackend.cpu,
      localAiBackendGpu => PreferredBackend.gpu,
      localAiBackendNpu => PreferredBackend.npu,
      _ => null,
    };
  }

  Uri get localChatCompletionsUri => _chatCompletionsUri(endpoint);

  Uri get cloudChatCompletionsUri {
    final uri = _chatCompletionsUri(cloudEndpoint);
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.+$'), '');
    if (host == 'openai.com' ||
        host.endsWith('.openai.com') ||
        looksLikeOpenAiSecret(cloudApiKey)) {
      throw StateError('Use the owner gateway for OpenAI.');
    }
    return uri;
  }

  Uri _chatCompletionsUri(String value) {
    final parsed = Uri.parse(value.trim());
    final path = parsed.path.endsWith('/')
        ? parsed.path.substring(0, parsed.path.length - 1)
        : parsed.path;

    if (path.endsWith('/chat/completions')) return parsed;
    if (path.endsWith('/v1')) {
      return parsed.replace(path: '$path/chat/completions');
    }
    if (path.endsWith('/openai')) {
      return parsed.replace(path: '$path/chat/completions');
    }
    return parsed.replace(path: '$path/v1/chat/completions');
  }

  static Future<LocalAiRuntimeSettings> load({
    bool defaultEnabled = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final legacyProvider = prefs.getString(LocalAiSettingsKeys.localAiProvider);
    final mode =
        prefs.getString(LocalAiSettingsKeys.localAiMode) ??
        _modeFromLegacyProvider(legacyProvider);
    final useLocalAi =
        prefs.getBool(LocalAiSettingsKeys.useLocalAi) ??
        (defaultEnabled ||
            mode == localAiModeOnDevice ||
            mode == localAiModeExternalServer ||
            mode == localAiModeExternalCloud ||
            mode == localAiModeManual);

    final cloudProvider =
        prefs.getString(LocalAiSettingsKeys.cloudAiProvider) ??
        defaultCloudAiProvider;
    final cloudModel = normalizedFreeCloudAiModel(
      provider: cloudProvider,
      model:
          prefs.getString(LocalAiSettingsKeys.cloudModel) ??
          defaultCloudAiModel,
    );
    if (prefs.getString(LocalAiSettingsKeys.cloudModel) != null &&
        prefs.getString(LocalAiSettingsKeys.cloudModel) != cloudModel) {
      await prefs.setString(LocalAiSettingsKeys.cloudModel, cloudModel);
    }
    final cloudApiKeys = cloudApiKeysFromJson(providerMap(prefs));
    final cloudApiKey = cloudApiKeyForProvider(
      cloudApiKeys,
      cloudProvider,
      legacyApiKey: prefs.getString(LocalAiSettingsKeys.cloudApiKey),
    );

    return LocalAiRuntimeSettings(
      useLocalAi: mode == localAiModeRulesOnly ? false : useLocalAi,
      useAiForSearch: prefs.getBool(LocalAiSettingsKeys.useAiForSearch) ?? true,
      allowCloudFallback:
          prefs.getBool(LocalAiSettingsKeys.allowCloudFallback) ?? false,
      mode: mode,
      provider: legacyProvider ?? fallbackRulesProvider,
      endpoint:
          prefs.getString(LocalAiSettingsKeys.localEndpoint) ??
          defaultLocalAiEndpoint,
      serverModel:
          prefs.getString(LocalAiSettingsKeys.localServerModel) ??
          defaultLocalAiModel,
      cloudProvider: cloudProvider,
      cloudEndpoint:
          prefs.getString(LocalAiSettingsKeys.cloudEndpoint) ??
          defaultCloudAiEndpoint,
      cloudModel: cloudModel,
      cloudApiKey: cloudApiKey,
      deviceModelName:
          prefs.getString(LocalAiSettingsKeys.downloadedModelName) ??
          prefs.getString(LocalAiSettingsKeys.selectedModelName) ??
          '',
      backend:
          prefs.getString(LocalAiSettingsKeys.localBackend) ??
          localAiBackendAuto,
      contextItems: prefs.getDouble(LocalAiSettingsKeys.aiContextItems) ?? 24,
      contextWindowOverrideTokens: prefs.getInt(
        LocalAiSettingsKeys.aiContextWindowTokens,
      ),
      allowExplicitContent:
          prefs.getBool(LocalAiSettingsKeys.allowExplicitContent) ?? false,
    );
  }

  static String _modeFromLegacyProvider(String? provider) {
    return switch (provider) {
      externalLocalAiProvider => localAiModeExternalServer,
      externalCloudAiProvider => localAiModeExternalCloud,
      localAiModeManual => localAiModeManual,
      fallbackRulesProvider => localAiModeRulesOnly,
      null => localAiModeRulesOnly,
      _ => localAiModeOnDevice,
    };
  }
}

String normalizedFreeCloudAiModel({
  required String provider,
  required String model,
}) {
  var normalizedModel = model.trim();
  if (provider == defaultCloudAiProvider &&
      const {
        'gemini-2.5-flash-lite',
        legacyGeminiCloudAiModel,
      }.contains(normalizedModel)) {
    normalizedModel = defaultCloudAiModel;
  }
  if (provider == defaultCloudAiProvider &&
      normalizedModel == 'gemini-2.5-flash') {
    normalizedModel = 'gemini-3.5-flash';
  }
  final freeModels = freeCloudAiModelsByProvider[provider];
  if (freeModels == null || freeModels.isEmpty) return normalizedModel;
  return freeModels.contains(normalizedModel)
      ? normalizedModel
      : freeModels.first;
}

String cloudApiKeySlot(String provider) {
  final normalized = provider.trim().toLowerCase();
  if (normalized.isEmpty) return 'custom';
  final buffer = StringBuffer();
  var lastWasSeparator = true;
  for (final codeUnit in normalized.codeUnits) {
    final isDigit = codeUnit >= 48 && codeUnit <= 57;
    final isLowercaseLetter = codeUnit >= 97 && codeUnit <= 122;
    if (isDigit || isLowercaseLetter) {
      buffer.writeCharCode(codeUnit);
      lastWasSeparator = false;
    } else if (!lastWasSeparator) {
      buffer.write('_');
      lastWasSeparator = true;
    }
  }
  final value = buffer.toString();
  return value.endsWith('_') ? value.substring(0, value.length - 1) : value;
}

// OpenRouter keys share the first three characters with OpenAI.
bool looksLikeOpenAiSecret(String value) {
  final key = value.trim();
  return key.contains(RegExp(r'(^|[^a-zA-Z0-9])sk-(?!or-v1-)'));
}

// Do not rewrite an ambiguous legacy provider map. Some unrelated custom
// providers also issued sk- keys. Preserve the original for owner migration.
String providerMapKey(SharedPreferences prefs) {
  const legacy = LocalAiSettingsKeys.cloudApiKeys;
  const separate = 'settings.otherProviders.v2';
  if (prefs.containsKey(separate) ||
      looksLikeOpenAiSecret(prefs.getString(legacy) ?? '')) {
    return separate;
  }
  return legacy;
}

String? providerMap(SharedPreferences prefs) =>
    prefs.getString(providerMapKey(prefs)) ??
    prefs.getString(LocalAiSettingsKeys.cloudApiKeys);

Future<void> rememberProviderKey(SharedPreferences prefs, String value) async {
  const key = LocalAiSettingsKeys.cloudApiKey;
  if (!looksLikeOpenAiSecret(prefs.getString(key) ?? '') &&
      !looksLikeOpenAiSecret(value)) {
    await prefs.setString(key, value);
  }
}

Map<String, String> cloudApiKeysFromJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    return {
      for (final entry in decoded.entries)
        if (entry.value != null &&
            !looksLikeOpenAiSecret(entry.value.toString()) &&
            entry.value.toString().trim().isNotEmpty)
          entry.key.toString(): entry.value.toString().trim(),
    };
  } catch (_) {
    return {};
  }
}

String cloudApiKeysToJson(Map<String, String> keys) {
  return jsonEncode({
    for (final entry in keys.entries)
      if (!looksLikeOpenAiSecret(entry.value) && entry.value.trim().isNotEmpty)
        entry.key: entry.value.trim(),
  });
}

String cloudApiKeyForProvider(
  Map<String, String> keys,
  String provider, {
  String? legacyApiKey,
}) {
  final providerKey = keys[cloudApiKeySlot(provider)]?.trim();
  final key = providerKey != null && providerKey.isNotEmpty
      ? providerKey
      : legacyApiKey?.trim() ?? '';
  return looksLikeOpenAiSecret(key) ? '' : key;
}

int resolveAiContextWindowTokens({
  required String mode,
  required String modelName,
  String cloudProvider = '',
}) {
  final normalized = '$cloudProvider $modelName'.toLowerCase();
  if (mode == localAiModeManual) return defaultManualContextWindowTokens;

  if (mode == localAiModeExternalCloud) {
    final cloudContextWindow =
        cloudAiModelContextWindowTokens[modelName.trim()];
    if (cloudContextWindow != null) return cloudContextWindow;
  }

  if (normalized.contains('gemini')) return 1048576;
  if (normalized.contains('llama-3.1') ||
      normalized.contains('llama3.1') ||
      normalized.contains('llama-3.2') ||
      normalized.contains('llama3.2')) {
    return 131072;
  }

  if (normalized.contains('gemma 3n') ||
      normalized.contains('gemma3n') ||
      normalized.contains('qwen3:4b') ||
      normalized.contains('qwen3:8b') ||
      normalized.contains('gemma3:4b') ||
      normalized.contains('gemma3:12b')) {
    return 32768;
  }

  if (mode == localAiModeExternalCloud) {
    return defaultCloudContextWindowTokens;
  }
  if (mode == localAiModeExternalServer) {
    return defaultLocalServerContextWindowTokens;
  }
  return defaultOnDeviceContextWindowTokens;
}

int? resolveAiContextWindowOverrideTokens({
  required int? overrideTokens,
  required String mode,
  required String modelName,
  String cloudProvider = '',
}) {
  if (overrideTokens == null) return null;
  if (isSelectableCloudAiModel(
    mode: mode,
    modelName: modelName,
    cloudProvider: cloudProvider,
  )) {
    return null;
  }
  return overrideTokens.clamp(
    minimumAiContextWindowTokens,
    maximumAiContextWindowTokens,
  );
}

bool isSelectableCloudAiModel({
  required String mode,
  required String modelName,
  String cloudProvider = '',
}) {
  if (mode != localAiModeExternalCloud) return false;
  final freeModels = freeCloudAiModelsByProvider[cloudProvider];
  if (freeModels == null) return false;
  return freeModels.contains(modelName.trim());
}

bool supportsAiSearchTools({
  required String mode,
  required String modelName,
  String cloudProvider = '',
}) {
  if (mode == localAiModeExternalCloud) {
    final normalizedProvider = cloudProvider.trim().toLowerCase();
    if (normalizedProvider.contains('gemini') ||
        normalizedProvider.contains('groq') ||
        normalizedProvider.contains('openrouter')) {
      return true;
    }
    return _looksLikeToolCapableModel(modelName);
  }
  if (mode == localAiModeExternalServer) {
    return _looksLikeToolCapableModel(modelName);
  }
  return false;
}

bool _looksLikeToolCapableModel(String modelName) {
  final normalized = modelName.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  if (normalized.contains('embed')) return false;
  return normalized.contains('qwen') ||
      normalized.contains('llama') ||
      normalized.contains('gemma') ||
      normalized.contains('gpt') ||
      normalized.contains('claude') ||
      normalized.contains('deepseek') ||
      normalized.contains('mistral');
}

AiModelTrustTier resolveAiModelTrustTier({
  required String mode,
  required String modelName,
  String cloudProvider = '',
  required String task,
}) {
  final normalizedModel = modelName.trim().toLowerCase();
  final normalizedProvider = cloudProvider.trim().toLowerCase();
  final combined = '$normalizedProvider $normalizedModel'.trim();

  if (normalizedModel.isEmpty) {
    return AiModelTrustTier.unsupported;
  }

  if (task == 'search_interpretation') {
    if (mode == localAiModeExternalCloud) {
      if (_matchesAny(combined, const [
        'google gemini gemini-3.5-flash-lite',
        'google gemini gemini-3.5-flash',
        'groq llama-3.3-70b-versatile',
        'groq openai/gpt-oss-20b',
        'groq qwen/qwen3-32b',
      ])) {
        return AiModelTrustTier.trusted;
      }
      if (_looksLikeToolCapableModel(modelName)) {
        return AiModelTrustTier.constrained;
      }
      return AiModelTrustTier.unsupported;
    }

    if (_matchesAny(combined, const [
      'qwen3:4b-instruct',
      'qwen3:8b',
      'gemma3:4b',
      'gemma 3 1b it',
      'gemma 3n',
    ])) {
      return AiModelTrustTier.constrained;
    }
    return _looksLikeToolCapableModel(modelName)
        ? AiModelTrustTier.constrained
        : AiModelTrustTier.unsupported;
  }

  if (task == 'steam_discovery') {
    if (mode == localAiModeExternalCloud &&
        _matchesAny(combined, const [
          'google gemini gemini-3.5-flash-lite',
          'google gemini gemini-3.5-flash',
          'groq llama-3.3-70b-versatile',
          'groq openai/gpt-oss-20b',
          'groq qwen/qwen3-32b',
        ])) {
      return AiModelTrustTier.trusted;
    }

    if (mode == localAiModeExternalCloud &&
        _matchesAny(combined, const [
          'openrouter openai/gpt-oss-20b:free',
          'openrouter meta-llama/llama-3.2-3b-instruct:free',
          'openrouter qwen/qwen3-coder:free',
          'openrouter openrouter/free',
        ])) {
      return AiModelTrustTier.constrained;
    }

    if ((mode == localAiModeExternalServer || mode == localAiModeOnDevice) &&
        _looksLikeToolCapableModel(modelName)) {
      return AiModelTrustTier.constrained;
    }

    return AiModelTrustTier.unsupported;
  }

  if (task == 'recommendation_selection') {
    if (mode == localAiModeExternalCloud &&
        _matchesAny(combined, const [
          'google gemini gemini-3.5-flash-lite',
          'google gemini gemini-3.5-flash',
          'groq llama-3.3-70b-versatile',
          'groq openai/gpt-oss-20b',
          'groq qwen/qwen3-32b',
        ])) {
      return AiModelTrustTier.trusted;
    }

    if (mode == localAiModeExternalCloud &&
        _matchesAny(combined, const [
          'openrouter openai/gpt-oss-20b:free',
          'openrouter meta-llama/llama-3.2-3b-instruct:free',
          'openrouter qwen/qwen3-coder:free',
          'openrouter openrouter/free',
        ])) {
      return AiModelTrustTier.constrained;
    }

    if (mode == localAiModeExternalServer &&
        _looksLikeToolCapableModel(modelName)) {
      return AiModelTrustTier.constrained;
    }

    return AiModelTrustTier.unsupported;
  }

  return AiModelTrustTier.unsupported;
}

bool _matchesAny(String value, List<String> needles) {
  for (final needle in needles) {
    if (value.contains(needle)) return true;
  }
  return false;
}

String formatAiTokenCount(int tokens) {
  if (tokens >= 1048576 && tokens % 1048576 == 0) {
    return '${tokens ~/ 1048576}M';
  }
  if (tokens >= 1024 && tokens % 1024 == 0) return '${tokens ~/ 1024}K';
  return tokens.toString();
}

/// Keep the built-in OpenRouter route free, including retries and tool rounds.
/// Custom endpoints retain their own provider's billing policy.
Map<String, Object?> cloudAiRoutingOptions(String provider) =>
    provider == 'OpenRouter'
    ? {
        'provider': {
          'require_parameters': true,
          'max_price': {'prompt': 0, 'completion': 0, 'request': 0},
        },
      }
    : const {};
