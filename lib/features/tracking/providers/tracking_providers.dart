import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/core/providers/core_providers.dart';

import '../data/local/database.dart';
import '../data/repositories/tracked_item_repository_impl.dart';
import '../data/services/ble_proximity_service.dart';
import '../data/services/item_export_service.dart';
import '../data/services/item_import_service.dart';
import '../data/services/macless_haystack_api_service.dart';
import '../data/services/server_history_service.dart';
import '../data/utils/findmy_crypto_utils.dart';
import '../domain/repositories/tracked_item_repository.dart';
import '../domain/usecases/add_items_usecase.dart';
import '../domain/usecases/delete_item_usecase.dart';
import '../domain/usecases/sync_locations_usecase.dart';

final itemExportServiceProvider = Provider((ref) {
  return ItemExportService(ref.watch(keyStorageServiceProvider));
});

final itemImportServiceProvider = Provider((ref) => ItemImportService());

final databaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});

final maclessHaystackAPIServiceProvider = Provider<MaclessHaystackApiService>(
  (ref) => MaclessHaystackApiService(),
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

final addItemsUseCaseProvider = Provider(
  (ref) => AddItemsUseCase(
    repository: ref.watch(trackedItemRepositoryProvider),
    savePrivateKey: ref.watch(keyStorageServiceProvider).savePrivateKey,
    publicKeyFor: FindMyCryptoUtils.getHashedPublicKeyFromPrivateKey,
    syncLocations: ref.watch(syncLocationsUseCaseProvider),
  ),
);

final deleteItemUseCaseProvider = Provider(
  (ref) => DeleteItemUseCase(
    repository: ref.watch(trackedItemRepositoryProvider),
    deletePrivateKey: ref.watch(keyStorageServiceProvider).deletePrivateKey,
    removeAlert: BleProximityService.supported
        ? BleProximityService.instance.removeAlert
        : null,
  ),
);
