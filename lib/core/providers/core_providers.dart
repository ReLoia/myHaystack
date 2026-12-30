import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/key_storage_service.dart';
import '../services/nominatim_api_service.dart';
import '../services/preferences_service.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('Initialize sharedPreferencesProvider in main.dart');
});

final preferencesServiceProvider = Provider<PreferencesService>(
  (ref) => PreferencesService(ref.watch(sharedPreferencesProvider)),
);

final nominatimApiProvider = Provider<NominatimApiService>(
  (ref) => NominatimApiService(),
);

final keyStorageServiceProvider = Provider<KeyStorageService>(
  (ref) => KeyStorageService(),
);
