import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:myhaystack/features/preferences/application/preferences.dart';
import 'package:myhaystack/features/tracking/data/services/server_history_service.dart';
import 'package:myhaystack/features/tracking/domain/entities/location_point.dart';
import 'package:myhaystack/features/tracking/domain/entities/tracked_item.dart';
import 'package:myhaystack/features/tracking/providers/tracking_providers.dart';

import '../../../../core/utils/time_utils.dart';
import '../../data/models/grouped_location.dart';

final itemHistoryDatesProvider = FutureProvider.autoDispose
    .family<List<DateTime>, String>(
      (ref, itemId) =>
          ref.watch(trackedItemRepositoryProvider).getItemHistoryDates(itemId),
    );

final itemHistoryDayProvider = FutureProvider.autoDispose
    .family<List<LocationPoint>, ({String itemId, DateTime day})>(
      (ref, request) => ref
          .watch(trackedItemRepositoryProvider)
          .getItemLocationHistory(request.itemId, request.day),
    );

final serverHistoryBackendProvider = FutureProvider.autoDispose
    .family<String?, TrackedItem>((ref, item) async {
      final url = ref.watch(
        preferencesProvider.select((state) => state.serverUrl),
      );
      final backend = ServerHistoryService.backendOrigin(url);
      final service = ref.watch(serverHistoryServiceProvider);
      return backend != null && await service.discoverEnrollment(backend, item)
          ? backend
          : null;
    }, retry: (_, _) => null);

final serverItemHistoryProvider = FutureProvider.autoDispose
    .family<Map<DateTime, List<LocationPoint>>, TrackedItem>((ref, item) async {
      final backend = ref
          .watch(serverHistoryBackendProvider(item))
          .requireValue;
      if (backend == null) return const {};

      final range = ref.watch(serverHistoryRangeProvider(item.id));
      final end = range.end;
      final reports = await ref
          .watch(serverHistoryServiceProvider)
          .fetchReports(
            backend,
            item,
            start: range.start,
            end: DateTime(end.year, end.month, end.day + 1),
          );
      return compute(
        _serverPointsByDay,
        reports,
        debugLabel: 'Index history dates',
      );
    }, retry: (_, _) => null);

Map<DateTime, List<LocationPoint>> _serverPointsByDay(
  List<ServerHistoryPoint> reports,
) {
  final days = <DateTime, List<LocationPoint>>{};
  for (final report in reports) {
    final day = report.location.timestamp.toLocal().dateOnly;
    (days[day] ??= []).add(report.location);
  }
  return days;
}

typedef HistorySelection = ({DateTime? date, DateTimeRange? range});

class HistorySelectionNotifier extends Notifier<HistorySelection> {
  @override
  HistorySelection build() => (date: null, range: null);

  void selectDate(DateTime date) =>
      state = (date: date.dateOnly, range: state.range);

  void selectRange(DateTimeRange range) => state = (date: null, range: range);
}

final historySelectionProvider = NotifierProvider.autoDispose
    .family<HistorySelectionNotifier, HistorySelection, String>(
      (_) => HistorySelectionNotifier(),
    );

final serverHistoryRangeProvider = Provider.autoDispose
    .family<DateTimeRange, String>((ref, itemId) {
      final range = ref.watch(
        historySelectionProvider(itemId).select((selection) => selection.range),
      );
      if (range != null) return range;

      final days = ref
          .watch(preferencesProvider.select((state) => state.daysRetrieval))
          .clamp(1, 7);
      final today = DateTime.now().dateOnly;
      return DateTimeRange(
        start: DateTime(today.year, today.month, today.day - (days - 1)),
        end: today,
      );
    });

const _distanceCalc = Distance();
const _distanceThresholdMeters = 30.0;
const _maxGroupDuration = Duration(minutes: 30);

class IndividualSightings extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

final individualSightingsProvider = NotifierProvider.autoDispose
    .family<IndividualSightings, bool, String>((_) => IndividualSightings());

List<GroupedLocation> _groupLocations(
  List<LocationPoint> points,
  bool individual,
) {
  final grouped = <GroupedLocation>[];
  var start = 0;
  while (start < points.length) {
    final first = points[start];
    var lat = first.location.latitude;
    var lng = first.location.longitude;
    var accuracy = first.accuracy;
    var end = start + 1;
    while (!individual && end < points.length) {
      final point = points[end];
      if (point.timestamp.difference(first.timestamp) > _maxGroupDuration ||
          _distanceCalc.as(LengthUnit.Meter, first.location, point.location) >
              _distanceThresholdMeters) {
        break;
      }
      lat += point.location.latitude;
      lng += point.location.longitude;
      accuracy += point.accuracy;
      end++;
    }
    final count = end - start;
    grouped.add(
      GroupedLocation(
        pointCount: count,
        averageLocation: LatLng(lat / count, lng / count),
        startTime: first.timestamp,
        lastPoint: points[end - 1],
        averageAccuracy: accuracy / count,
      ),
    );
    start = end;
  }
  return grouped;
}

class ItemHistoryViewData {
  final DateTime selectedDate;
  final List<DateTime> availableDates;
  final List<GroupedLocation> groupedLocations;
  final List<LatLng> routePoints;
  final int pointCount;

  const ItemHistoryViewData({
    required this.selectedDate,
    required this.availableDates,
    this.groupedLocations = const [],
    this.routePoints = const [],
    this.pointCount = 0,
  });
}

final itemHistoryViewDataProvider = FutureProvider.autoDispose
    .family<ItemHistoryViewData, TrackedItem>((ref, item) {
      final server = ref.watch(serverItemHistoryProvider(item));
      final localDates = ref
          .watch(itemHistoryDatesProvider(item.id))
          .requireValue;
      // Show local history while a download is pending or unavailable.
      final serverDays = localDates.isEmpty && !server.hasError
          ? server.requireValue
          : server.asData?.value ?? const <DateTime, List<LocationPoint>>{};
      final dates = {...localDates, ...serverDays.keys}.toList()..sort();
      if (dates.isEmpty) {
        return ItemHistoryViewData(
          selectedDate: DateTime.now().dateOnly,
          availableDates: dates,
        );
      }
      final selection = ref.watch(historySelectionProvider(item.id));
      final range = selection.range;
      final day = dates.contains(selection.date)
          ? selection.date!
          : dates.lastWhere(
              (date) =>
                  range == null ||
                  (!date.isBefore(range.start) && !date.isAfter(range.end)),
              orElse: () => dates.last,
            );
      final local = localDates.contains(day)
          ? ref
                .watch(itemHistoryDayProvider((itemId: item.id, day: day)))
                .requireValue
          : const <LocationPoint>[];
      return compute(_prepareDay, (
        individual: ref.watch(individualSightingsProvider(item.id)),
        day: day,
        dates: dates,
        local: local,
        remote: serverDays[day] ?? const <LocationPoint>[],
      ), debugLabel: 'Prepare history day');
    }, retry: (_, _) => null);

ItemHistoryViewData _prepareDay(
  ({
    bool individual,
    DateTime day,
    List<DateTime> dates,
    List<LocationPoint> local,
    List<LocationPoint> remote,
  })
  data,
) {
  var points = data.local;
  if (data.remote.isNotEmpty) {
    // Local storage records timestamps at second precision.
    (int, double, double) key(LocationPoint p) => (
      p.timestamp.millisecondsSinceEpoch ~/ 1000,
      p.location.latitude,
      p.location.longitude,
    );
    final seen = points.map(key).toSet();
    points = [...points, ...data.remote.where((point) => seen.add(key(point)))]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }
  final groups = _groupLocations(points, data.individual);
  return ItemHistoryViewData(
    selectedDate: data.day,
    availableDates: data.dates,
    groupedLocations: groups,
    routePoints: [for (final g in groups) g.averageLocation],
    pointCount: points.length,
  );
}
