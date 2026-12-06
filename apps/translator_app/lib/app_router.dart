import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:asr_service/asr_service.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:local_database/local_database.dart';
import 'package:model_registry/model_registry.dart';

import 'conversation_page.dart';
import 'engine_manager_page.dart';
import 'glossary_page.dart';
import 'history_page.dart';
import 'language_picker.dart';
import 'model_catalog_page.dart';
import 'model_center.dart';
import 'ocr_page.dart';
import 'settings_page.dart';
import 'speech_page.dart';
import 'translation_style_page.dart';

abstract final class LingoraRoutes {
  static const home = '/';
  static const settings = '/settings';
  static const history = '/history';
  static const glossary = '/glossary';
  static const style = '/style';
  static const speech = '/speech';
  static const conversation = '/conversation';
  static const ocr = '/ocr';
  static const modelCenter = '/models/center';
  static const modelCatalog = '/models/catalog';
  static const engineManager = '/models/engines';
  static const languagePicker = '/language-picker';
}

final class LanguagePickerRouteArgs {
  const LanguagePickerRouteArgs({
    required this.title,
    required this.languages,
    required this.selected,
    required this.pinned,
    required this.recent,
    this.onPin,
  });

  final String title;
  final Map<String, String> languages;
  final String selected;
  final Set<String> pinned;
  final List<String> recent;
  final Future<void> Function(String code, bool pinned)? onPin;
}

final class HistoryRouteArgs {
  const HistoryRouteArgs({required this.store, required this.languages});

  final HistoryStore store;
  final Map<String, String> languages;
}

final class SpeechRouteArgs {
  const SpeechRouteArgs({
    required this.recorder,
    required this.tts,
    required this.engine,
    required this.model,
    required this.modelFile,
    required this.languages,
    required this.source,
    required this.target,
    required this.preferences,
    required this.incognito,
    required this.store,
  });

  final AndroidAudioRecorder recorder;
  final SpeechService tts;
  final LocalEngine engine;
  final TranslationModel model;
  final File modelFile;
  final Map<String, String> languages;
  final String source;
  final String target;
  final TranslationPreferences preferences;
  final bool incognito;
  final HistoryStore store;
}

final class OcrRouteArgs {
  const OcrRouteArgs({
    required this.engine,
    required this.translationModel,
    required this.translationModelFile,
    required this.store,
    required this.languages,
    required this.source,
    required this.target,
    required this.preferences,
    required this.incognito,
  });

  final LocalEngine engine;
  final TranslationModel translationModel;
  final File translationModelFile;
  final HistoryStore store;
  final Map<String, String> languages;
  final String source;
  final String target;
  final TranslationPreferences preferences;
  final bool incognito;
}

final class ConversationRouteArgs {
  const ConversationRouteArgs({
    required this.recorder,
    required this.tts,
    required this.engine,
    required this.model,
    required this.modelFile,
    required this.store,
    required this.languages,
    required this.source,
    required this.target,
    required this.preferences,
    required this.incognito,
  });

  final AndroidAudioRecorder recorder;
  final SpeechService tts;
  final LocalEngine engine;
  final TranslationModel model;
  final String modelFile;
  final HistoryStore store;
  final Map<String, String> languages;
  final String source;
  final String target;
  final TranslationPreferences preferences;
  final bool incognito;
}

final class SettingsRouteArgs {
  const SettingsRouteArgs({
    required this.store,
    required this.modelName,
    required this.modelInstalled,
    required this.initialApiKey,
    required this.onSessionApiKeyChanged,
    required this.onOpenModelCenter,
    required this.onOpenGlossary,
    required this.onOpenStyle,
    required this.onInterfaceLanguageChanged,
    required this.onAutomaticTranslationChanged,
    required this.themeSettings,
    required this.onThemeSettingsChanged,
  });

  final HistoryStore store;
  final String modelName;
  final bool modelInstalled;
  final String initialApiKey;
  final void Function(String endpoint, String key) onSessionApiKeyChanged;
  final Future<void> Function() onOpenModelCenter;
  final Future<void> Function() onOpenGlossary;
  final Future<void> Function() onOpenStyle;
  final ValueChanged<String> onInterfaceLanguageChanged;
  final ValueChanged<bool> onAutomaticTranslationChanged;
  final AppThemeSettings themeSettings;
  final ValueChanged<AppThemeSettings> onThemeSettingsChanged;
}

final class GlossaryRouteArgs {
  const GlossaryRouteArgs({
    required this.store,
    required this.languages,
    required this.source,
    required this.target,
  });

  final HistoryStore store;
  final Map<String, String> languages;
  final String source;
  final String target;
}

final class StyleRouteArgs {
  const StyleRouteArgs({required this.initial, required this.onSave});

  final TranslationPreferences initial;
  final Future<void> Function(TranslationPreferences preferences) onSave;
}

final class ModelCenterRouteArgs {
  const ModelCenterRouteArgs({
    required this.model,
    required this.installed,
    required this.file,
  });

  final TranslationModel model;
  final bool installed;
  final File file;
}

final class ModelCatalogRouteArgs {
  const ModelCatalogRouteArgs({required this.store, this.initialFilter});

  final HistoryStore store;
  final ModelKind? initialFilter;
}

GoRouter createLingoraRouter({required WidgetBuilder homeBuilder}) {
  return GoRouter(
    initialLocation: LingoraRoutes.home,
    routes: [
      GoRoute(
        path: LingoraRoutes.home,
        builder: (context, state) => homeBuilder(context),
      ),
      GoRoute(
        path: LingoraRoutes.languagePicker,
        pageBuilder: (context, state) {
          final args = state.extra! as LanguagePickerRouteArgs;
          return MaterialPage<String>(
            fullscreenDialog: true,
            child: LanguagePicker(
              title: args.title,
              languages: args.languages,
              selected: args.selected,
              pinned: args.pinned,
              recent: args.recent,
              onPin: args.onPin,
            ),
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.history,
        builder: (context, state) {
          final args = state.extra! as HistoryRouteArgs;
          return HistoryPage(store: args.store, languages: args.languages);
        },
      ),
      GoRoute(
        path: LingoraRoutes.speech,
        builder: (context, state) {
          final args = state.extra! as SpeechRouteArgs;
          return SpeechPage(
            recorder: args.recorder,
            tts: args.tts,
            engine: args.engine,
            model: args.model,
            modelFile: args.modelFile,
            languages: args.languages,
            source: args.source,
            target: args.target,
            preferences: args.preferences,
            incognito: args.incognito,
            store: args.store,
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.ocr,
        builder: (context, state) {
          final args = state.extra! as OcrRouteArgs;
          return OcrPage(
            engine: args.engine,
            translationModel: args.translationModel,
            translationModelFile: args.translationModelFile,
            store: args.store,
            languages: args.languages,
            source: args.source,
            target: args.target,
            preferences: args.preferences,
            incognito: args.incognito,
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.conversation,
        builder: (context, state) {
          final args = state.extra! as ConversationRouteArgs;
          return ConversationPage(
            recorder: args.recorder,
            tts: args.tts,
            engine: args.engine,
            model: args.model,
            modelFile: args.modelFile,
            store: args.store,
            languages: args.languages,
            source: args.source,
            target: args.target,
            preferences: args.preferences,
            incognito: args.incognito,
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.settings,
        builder: (context, state) {
          final args = state.extra! as SettingsRouteArgs;
          return SettingsPage(
            store: args.store,
            modelName: args.modelName,
            modelInstalled: args.modelInstalled,
            initialApiKey: args.initialApiKey,
            onSessionApiKeyChanged: args.onSessionApiKeyChanged,
            onOpenModelCenter: args.onOpenModelCenter,
            onOpenGlossary: args.onOpenGlossary,
            onOpenStyle: args.onOpenStyle,
            onInterfaceLanguageChanged: args.onInterfaceLanguageChanged,
            onAutomaticTranslationChanged: args.onAutomaticTranslationChanged,
            themeSettings: args.themeSettings,
            onThemeSettingsChanged: args.onThemeSettingsChanged,
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.glossary,
        builder: (context, state) {
          final args = state.extra! as GlossaryRouteArgs;
          return GlossaryPage(
            store: args.store,
            languages: args.languages,
            source: args.source,
            target: args.target,
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.style,
        builder: (context, state) {
          final args = state.extra! as StyleRouteArgs;
          return TranslationStylePage(
            initial: args.initial,
            onSave: args.onSave,
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.modelCenter,
        builder: (context, state) {
          final args = state.extra! as ModelCenterRouteArgs;
          return ModelCenter(
            model: args.model,
            installed: args.installed,
            file: args.file,
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.modelCatalog,
        builder: (context, state) {
          final args = state.extra! as ModelCatalogRouteArgs;
          return ModelCatalogPage(
            store: args.store,
            initialFilter: args.initialFilter,
          );
        },
      ),
      GoRoute(
        path: LingoraRoutes.engineManager,
        builder: (context, state) => const EngineManagerPage(),
      ),
    ],
  );
}

final routerFactoryProvider = Provider<GoRouter Function(WidgetBuilder)>(
  (ref) => (homeBuilder) => createLingoraRouter(homeBuilder: homeBuilder),
);
