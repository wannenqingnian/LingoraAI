import 'package:app_core/app_core.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_database/local_database.dart';
import 'package:localization/localization.dart';
import 'package:model_manager/model_manager.dart';
import 'package:platform_interface/platform_interface.dart';

final class ThemeSettingsNotifier extends StateNotifier<AppThemeSettings> {
  ThemeSettingsNotifier([super.state = defaultAppThemeSettings]);

  void update(AppThemeSettings settings) {
    if (settings != state) state = settings;
  }
}

final themeSettingsProvider =
    StateNotifierProvider<ThemeSettingsNotifier, AppThemeSettings>(
      (ref) => ThemeSettingsNotifier(),
    );

final class InterfaceLanguageNotifier extends StateNotifier<String> {
  InterfaceLanguageNotifier([super.state = 'system']);

  void setTag(String tag) {
    if (tag != state) state = tag;
  }
}

final interfaceLanguageProvider =
    StateNotifierProvider<InterfaceLanguageNotifier, String>(
      (ref) => InterfaceLanguageNotifier(),
    );

final interfaceLocaleProvider = Provider<Locale?>((ref) {
  final tag = ref.watch(interfaceLanguageProvider);
  return interfaceLocale(tag);
});

final class TranslationPreferencesNotifier
    extends StateNotifier<TranslationPreferences> {
  TranslationPreferencesNotifier([super.state = const TranslationPreferences()]);

  void update(TranslationPreferences preferences) {
    if (preferences != state) state = preferences;
  }
}

final translationPreferencesProvider =
    StateNotifierProvider<
      TranslationPreferencesNotifier,
      TranslationPreferences
    >((ref) => TranslationPreferencesNotifier());

typedef TranslationModeState = ({
  TranslationMode mode,
  String endpoint,
  String provider,
  String model,
});

final class TranslationModeNotifier extends StateNotifier<TranslationModeState> {
  TranslationModeNotifier([
    super.state = const (
      mode: TranslationMode.local,
      endpoint: '',
      provider: '',
      model: '',
    ),
  ]);

  void update(TranslationModeState next) {
    if (next != state) state = next;
  }
}

final translationModeProvider =
    StateNotifierProvider<TranslationModeNotifier, TranslationModeState>(
      (ref) => TranslationModeNotifier(),
    );

final historyStoreProvider = Provider<Future<HistoryStore>>(
  (ref) => HistoryStore.open(),
);

final modelCatalogRepositoryProvider = Provider<ModelCatalogRepository>(
  (ref) => const ModelCatalogRepository(),
);

final modelDownloadQueueProvider = ChangeNotifierProvider<ModelDownloadQueue>(
  (ref) => ModelDownloadQueue.shared,
);

final deviceResourcesProvider = StateProvider<DeviceResourceSnapshot?>(
  (ref) => null,
);
