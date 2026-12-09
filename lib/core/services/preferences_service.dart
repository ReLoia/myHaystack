import 'dart:convert';

import 'package:myhaystack/core/utils/url_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PreferencesService {
  final SharedPreferences _prefs;

  PreferencesService(this._prefs);

  static const _serverUrlKey = 'serverUrl';
  static const _usernameKey = 'username';
  static const _passwordKey = 'password';
  static const _daysRetrievalKey = 'daysRetrieval';
  static const _autoPanAtStartupKey = 'autoPanAtStartup';
  static const _basemapProviderKey = 'basemapProvider';
  static const _cartoApiKeyKey = 'cartoApiKey';
  static const _stadiaApiKeyKey = 'stadiaApiKey';
  static const _onboardingCompletedKey = 'onboardingCompleted';

  String get serverUrl => _prefs.getString(_serverUrlKey) ?? '';

  Future<void> setServerUrl(String value) =>
      _prefs.setString(_serverUrlKey, UrlUtils.normalizeServerUrl(value));

  String? getServerTagId(String backend, String itemId) =>
      _prefs.getString('server_tag_${jsonEncode([backend, itemId])}');

  Future<void> setServerTagId(
    String backend,
    String itemId,
    String tagId,
  ) async {
    if (!await _prefs.setString(
      'server_tag_${jsonEncode([backend, itemId])}',
      tagId,
    )) {
      throw StateError('Could not save server enrollment.');
    }
  }

  String get username => _prefs.getString(_usernameKey) ?? '';

  Future<void> setUsername(String value) =>
      _prefs.setString(_usernameKey, value);

  String get password => _prefs.getString(_passwordKey) ?? '';

  Future<void> setPassword(String value) =>
      _prefs.setString(_passwordKey, value);

  int get daysRetrieval => (_prefs.getInt(_daysRetrievalKey) ?? 7).clamp(1, 7);

  Future<void> setDaysRetrieval(int value) =>
      _prefs.setInt(_daysRetrievalKey, value.clamp(1, 7));

  bool get autoPanAtStartup => _prefs.getBool(_autoPanAtStartupKey) ?? true;

  Future<void> setAutoPanAtStartup(bool value) =>
      _prefs.setBool(_autoPanAtStartupKey, value);

  String get basemapProvider => _prefs.getString(_basemapProviderKey) ?? '';

  Future<void> setBasemapProvider(String value) =>
      _prefs.setString(_basemapProviderKey, value);

  String get cartoApiKey => _prefs.getString(_cartoApiKeyKey) ?? '';

  Future<void> setCartoApiKey(String value) =>
      _prefs.setString(_cartoApiKeyKey, value);

  String get stadiaApiKey => _prefs.getString(_stadiaApiKeyKey) ?? '';

  Future<void> setStadiaApiKey(String value) =>
      _prefs.setString(_stadiaApiKeyKey, value);

  bool get onboardingCompleted =>
      _prefs.getBool(_onboardingCompletedKey) ?? false;

  Future<void> setOnboardingCompleted(bool value) =>
      _prefs.setBool(_onboardingCompletedKey, value);
}
