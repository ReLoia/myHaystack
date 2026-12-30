import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:myhaystack/core/services/key_storage_service.dart';
import 'package:myhaystack/core/services/preferences_service.dart';
import 'package:myhaystack/core/utils/logger.dart';
import 'package:myhaystack/features/tracking/domain/entities/location_point.dart';

import '../../domain/entities/tracked_item.dart';
import '../../domain/repositories/tracked_item_repository.dart';
import '../local/database.dart';
import '../models/location_report_model.dart';
import '../services/macless_haystack_api_service.dart';
import '../utils/findmy_crypto_utils.dart';

class TrackedItemRepositoryImpl implements TrackedItemRepository {
  final AppDatabase _db;
  final MaclessHaystackApiService apiService;
  final PreferencesService _prefs;
  final KeyStorageService _keyStorage;

  TrackedItemRepositoryImpl(
    this._db,
    this.apiService,
    this._prefs,
    this._keyStorage,
  );

  @override
  Stream<List<TrackedItem>> watchItems() =>
      _db.itemsWithLatestLocation().watch();

  @override
  Future<List<TrackedItem>> getAllItems() =>
      _db.itemsWithLatestLocation().get();

  TrackedItemDbData _row(TrackedItem item) => TrackedItemDbData(
    id: item.id,
    name: item.name,
    publicKey: item.publicKey,
    color: item.color,
    emoji: item.emoji,
    orderIndex: item.orderIndex,
  );

  @override
  Future<void> addTrackedItem(TrackedItem item) =>
      _db.into(_db.trackedItems).insert(_row(item));

  @override
  Future<void> updateTrackedItem(TrackedItem item) =>
      _db.update(_db.trackedItems).replace(_row(item));

  @override
  Future<void> reorderTrackedItems(List<TrackedItem> items) =>
      _db.batch((batch) {
        for (final (index, item) in items.indexed) {
          batch.update(
            _db.trackedItems,
            TrackedItemsCompanion(orderIndex: Value(index)),
            where: (t) => t.id.equals(item.id),
          );
        }
      });

  @override
  Future<void> deleteTrackedItem(String itemId) => _db.deleteItem(itemId);

  @override
  Future<int> syncLocationsWithServer() async {
    final items = await _db.select(_db.trackedItems).get();

    int totalSynced = 0;

    for (final item in items) {
      try {
        final privateKey = await _keyStorage.getPrivateKey(item.publicKey);
        if (privateKey == null) continue;

        final hashedKey = await compute(
          FindMyCryptoUtils.getHashedAdvKeyFromPrivateKey,
          privateKey,
          debugLabel: 'Prepare tag lookup',
        );

        final results = await apiService.fetchLocationReports(
          hashedAdvertisementKeys: [hashedKey],
          daysToFetch: _prefs.daysRetrieval,
          serverUrl: _prefs.serverUrl,
          username: _prefs.username,
          password: _prefs.password,
        );

        if (results.isEmpty) continue;
        final companions = await compute(_decryptReports, (
          key: privateKey,
          itemId: item.id,
          reports: results,
        ), debugLabel: 'Decrypt tag locations');

        if (companions.isNotEmpty) {
          totalSynced += await _db.saveReports(companions);
        }
      } catch (_) {
        Logger.error(
          "Skipping item after a report sync failure",
          prefix: "TrackedItemRepository",
        );
      }
    }

    return totalSynced;
  }

  @override
  Future<List<DateTime>> getItemHistoryDates(String itemId) {
    return _db.getItemHistoryDates(itemId);
  }

  @override
  Future<List<LocationPoint>> getItemLocationHistory(
    String itemId,
    DateTime day,
  ) {
    return _db.getItemLocationPoints(itemId, day);
  }
}

List<LocationPointsCompanion> _decryptReports(
  ({String key, String itemId, List<LocationReportModel> reports}) batch,
) {
  final companions = <LocationPointsCompanion>[];

  for (var report in batch.reports) {
    final decrypted = FindMyCryptoUtils.decryptReport(report, batch.key);

    if (decrypted != null) {
      companions.add(
        LocationPointsCompanion.insert(
          trackedItemId: batch.itemId,
          latitude: decrypted.latitude,
          longitude: decrypted.longitude,
          timestamp: decrypted.timestamp,
          accuracy: Value(decrypted.accuracy),
          batteryStatus: Value(decrypted.batteryStatus),
        ),
      );
    }
  }

  return companions;
}
