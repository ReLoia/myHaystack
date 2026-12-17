import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:latlong2/latlong.dart';
import 'package:myhaystack/shared/domain/entities/location_point.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/entities/tracked_item.dart' as domain;
import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(tables: [TrackedItems, LocationPoints])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          await m.addColumn(trackedItems, trackedItems.orderIndex);
        }
        if (from < 3) {
          await m.alterTable(TableMigration(trackedItems));
        }
        if (from < 4) {
          // Earlier versions read signed coordinates as unsigned 32-bit
          // integers in units of 1e-7 degrees. Only repair that wrapped range.
          await customStatement('''
            UPDATE location_points
            SET latitude = round(latitude - 429.4967296, 7)
            WHERE latitude >= 339.4967296 AND latitude < 429.4967296
          ''');
          await customStatement('''
            UPDATE location_points
            SET longitude = round(longitude - 429.4967296, 7)
            WHERE longitude >= 249.4967296 AND longitude < 429.4967296
          ''');
        }
      },
    );
  }

  Stream<List<domain.TrackedItem>> watchItemsWithLatestLocation() {
    return customSelect(
      '''
    SELECT 
      t.id, 
      t.name, 
      t.public_key, 
      t.color, 
      t.emoji,
      t.order_index,
      l.latitude, 
      l.longitude, 
      l.accuracy,
      l.timestamp,
      l.battery_status
    FROM tracked_items t
    LEFT JOIN location_points l ON l.tracked_item_id = t.id
    AND l.timestamp = (
      SELECT MAX(timestamp) 
      FROM location_points 
      WHERE tracked_item_id = t.id
    )
    ORDER BY t.order_index ASC
    ''',
      readsFrom: {trackedItems, locationPoints},
    ).watch().map((rows) {
      return rows.map((row) {
        final lat = row.read<double?>('latitude');
        final lng = row.read<double?>('longitude');

        return domain.TrackedItem(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          publicKey: row.read<String>('public_key'),
          color: row.read<int>('color'),
          emoji: row.read<String?>('emoji'),
          orderIndex: row.read<int>('order_index'),
          currLocation: LatLng(lat ?? 0.0, lng ?? 0.0),
          accuracy: row.read<int?>('accuracy'),
          lastSeen: row.read<DateTime?>('timestamp'),
          batteryStatus: row.read<int?>('battery_status'),
        );
      }).toList();
    });
  }

  Future<List<domain.TrackedItem>> getAllItemsWithLatestLocation() async {
    final items = await (select(trackedItems)..orderBy([(t) => OrderingTerm(expression: t.orderIndex)])).get();
    List<domain.TrackedItem> result = [];

    for (final item in items) {
      final latestLocation =
          await (select(locationPoints)
                ..where((loc) => loc.trackedItemId.equals(item.id))
                ..orderBy([
                  (loc) => OrderingTerm(
                    expression: loc.timestamp,
                    mode: OrderingMode.desc,
                  ),
                ])
                ..limit(1))
              .getSingleOrNull();

      result.add(
        domain.TrackedItem(
          id: item.id,
          name: item.name,
          publicKey: item.publicKey,
          color: item.color,
          emoji: item.emoji,
          orderIndex: item.orderIndex,
          currLocation: latestLocation != null
              ? LatLng(latestLocation.latitude, latestLocation.longitude)
              : const LatLng(0, 0),
        ),
      );
    }
    return result;
  }

  Future<void> deleteItem(String itemId) => transaction(() async {
    await (delete(
      locationPoints,
    )..where((p) => p.trackedItemId.equals(itemId))).go();
    await (delete(trackedItems)..where((t) => t.id.equals(itemId))).go();
  });

  Future<List<DateTime>> getItemHistoryDates(String itemId) => customSelect(
    '''
    SELECT DISTINCT date(timestamp, 'unixepoch', 'localtime') AS day
    FROM location_points WHERE tracked_item_id = ? ORDER BY day
    ''',
    variables: [Variable.withString(itemId)],
    readsFrom: {locationPoints},
  ).map((row) => DateTime.parse(row.read<String>('day'))).get();

  Future<List<LocationPoint>> getItemLocationPoints(
    String itemId,
    DateTime day,
  ) {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final query = select(locationPoints)
      ..where(
        (p) =>
            p.trackedItemId.equals(itemId) &
            p.timestamp.isBiggerOrEqualValue(start) &
            p.timestamp.isSmallerThanValue(end),
      )
      ..orderBy([(p) => OrderingTerm.asc(p.timestamp)]);
    return query
        .map(
          (p) => LocationPoint(
            location: LatLng(p.latitude, p.longitude),
            timestamp: p.timestamp,
            trackedItemId: p.trackedItemId,
            accuracy: p.accuracy,
            batteryStatus: p.batteryStatus,
          ),
        )
        .get();
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'haystack.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
