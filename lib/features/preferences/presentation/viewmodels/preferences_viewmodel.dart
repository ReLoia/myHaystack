import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/core/services/preferences_service.dart';
import 'package:myhaystack/shared/presentation/providers/app_providers.dart';

class PreferencesState {
  final String serverUrl;
  final String username;
  final String password;
  final int daysRetrieval;
  final bool autoPanAtStartup;
  final String basemapProvider;
  final String cartoApiKey;
  final bool onboardingCompleted;

  PreferencesState({
    required this.serverUrl,
    required this.username,
    required this.password,
    required this.daysRetrieval,
    required this.autoPanAtStartup,
    required this.basemapProvider,
    required this.cartoApiKey,
    required this.onboardingCompleted,
  });

  PreferencesState copyWith({
    String? serverUrl,
    String? username,
    String? password,
    int? daysRetrieval,
    bool? autoPanAtStartup,
    String? basemapProvider,
    String? cartoApiKey,
    bool? onboardingCompleted,
  }) {
    return PreferencesState(
      serverUrl: serverUrl ?? this.serverUrl,
      username: username ?? this.username,
      password: password ?? this.password,
      daysRetrieval: daysRetrieval ?? this.daysRetrieval,
      autoPanAtStartup: autoPanAtStartup ?? this.autoPanAtStartup,
      basemapProvider: basemapProvider ?? this.basemapProvider,
      cartoApiKey: cartoApiKey ?? this.cartoApiKey,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
    );
  }
}

class PreferencesNotifier extends Notifier<PreferencesState> {
  late final PreferencesService _prefs;

  @override
  PreferencesState build() {
    _prefs = ref.watch(preferencesServiceProvider);
    return PreferencesState(
      serverUrl: _prefs.serverUrl,
      username: _prefs.username,
      password: _prefs.password,
      daysRetrieval: _prefs.daysRetrieval,
      autoPanAtStartup: _prefs.autoPanAtStartup,
      basemapProvider: _prefs.basemapProvider,
      cartoApiKey: _prefs.cartoApiKey,
      onboardingCompleted: _prefs.onboardingCompleted,
    );
  }

  Future<void> updateServerUrl(String value) async {
    await _prefs.setServerUrl(value);
    state = state.copyWith(serverUrl: value);
  }

  Future<void> updateUsername(String value) async {
    await _prefs.setUsername(value);
    state = state.copyWith(username: value);
  }

  Future<void> updatePassword(String value) async {
    await _prefs.setPassword(value);
    state = state.copyWith(password: value);
  }

  Future<void> updateDaysRetrieval(int value) async {
    await _prefs.setDaysRetrieval(value);
    state = state.copyWith(daysRetrieval: value);
  }

  Future<void> updateAutoPanAtStartup(bool value) async {
    await _prefs.setAutoPanAtStartup(value);
    state = state.copyWith(autoPanAtStartup: value);
  }

  Future<void> updateBasemapProvider(String value) async {
    await _prefs.setBasemapProvider(value);
    state = state.copyWith(basemapProvider: value);
  }

  Future<void> updateCartoApiKey(String value) async {
    await _prefs.setCartoApiKey(value);
    state = state.copyWith(cartoApiKey: value);
  }

  Future<void> updateOnboardingCompleted(bool value) async {
    await _prefs.setOnboardingCompleted(value);
    state = state.copyWith(onboardingCompleted: value);
  }
}

final preferencesViewModelProvider =
    NotifierProvider<PreferencesNotifier, PreferencesState>(
      () => PreferencesNotifier(),
    );
