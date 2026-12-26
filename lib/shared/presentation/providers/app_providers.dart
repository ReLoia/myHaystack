import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/core/services/key_storage_service.dart';
import 'package:myhaystack/core/services/macless_haystack_api_service.dart';
import 'package:myhaystack/core/services/nominatim_api_service.dart';
import 'package:myhaystack/core/services/preferences_service.dart';
import 'package:myhaystack/core/services/server_history_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/local/database.dart';
import '../../data/repositories/tracked_item_repository_impl.dart';
import '../../domain/repositories/tracked_item_repository.dart';
import '../../domain/usecases/sync_locations_usecase.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('Initialize sharedPreferencesProvider in main.dart');
});

final preferencesServiceProvider = Provider<PreferencesService>(
  (ref) => PreferencesService(ref.watch(sharedPreferencesProvider)),
);

final databaseProvider = Provider<AppDatabase>((ref) => AppDatabase());

final nominatimApiProvider = Provider<NominatimApiService>(
  (ref) => NominatimApiService(),
);

final maclessHaystackAPIServiceProvider = Provider<MaclessHaystackApiService>(
  (ref) => MaclessHaystackApiService(),
);

final keyStorageServiceProvider = Provider<KeyStorageService>(
  (ref) => KeyStorageService(),
);

final serverHistoryServiceProvider = Provider<ServerHistoryService>(
  (ref) => ServerHistoryService(
    ref.watch(preferencesServiceProvider),
    ref.watch(keyStorageServiceProvider),
  ),
);

typedef CollectionRequest = ({String backend, String itemId, String publicKey});

final collectionStatusProvider = FutureProvider.autoDispose
    .family<ServerAutoFetchStatus, CollectionRequest>((ref, request) {
      // Keep the last response in memory between visits, and recheck on return.
      ref.keepAlive();
      ref.onResume(
        () => scheduleMicrotask(() {
          if (ref.mounted) ref.invalidateSelf();
        }),
      );
      return ref
          .watch(serverHistoryServiceProvider)
          .getCollectionStatus(
            request.backend,
            request.itemId,
            request.publicKey,
          );
    }, retry: (_, _) => null);

final trackedItemRepositoryProvider = Provider<TrackedItemRepository>((ref) {
  final db = ref.watch(databaseProvider);
  final apiService = ref.watch(maclessHaystackAPIServiceProvider);
  final prefs = ref.watch(preferencesServiceProvider);
  final keyStorage = ref.watch(keyStorageServiceProvider);
  return TrackedItemRepositoryImpl(db, apiService, prefs, keyStorage);
});

final syncLocationsUseCaseProvider = Provider<SyncLocationsUseCase>((ref) {
  final repository = ref.watch(trackedItemRepositoryProvider);

  return SyncLocationsUseCase(repository);
});
