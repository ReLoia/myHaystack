import 'package:latlong2/latlong.dart';
import 'package:myhaystack/features/tracking/domain/entities/location_point.dart';

class GroupedLocation {
  final int pointCount;
  final LatLng averageLocation;
  final DateTime startTime;
  final LocationPoint lastPoint;
  final double averageAccuracy;

  const GroupedLocation({
    required this.pointCount,
    required this.averageLocation,
    required this.startTime,
    required this.lastPoint,
    required this.averageAccuracy,
  });

  DateTime get endTime => lastPoint.timestamp;
  bool get isGroup => pointCount > 1;
}
