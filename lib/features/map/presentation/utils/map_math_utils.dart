/*
 * Note by reloia:
 * Done using an LLM (I suck at math)
 */

import 'dart:math';

import 'package:latlong2/latlong.dart';

class MapMathUtils {
  static LatLng offsetLatLngForDrawer(
    LatLng center,
    double offsetYPixels,
    double zoom,
  ) {
    const double tileSize = 256.0;
    final double scale = pow(2.0, zoom).toDouble();
    final double worldSize = tileSize * scale;

    final double x = (center.longitude + 180.0) / 360.0 * worldSize;
    final double sinLat = sin(center.latitude * pi / 180.0);
    final double y =
        (0.5 - log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * pi)) * worldSize;

    final double newY = y + offsetYPixels;

    final double newLng = (x / worldSize) * 360.0 - 180.0;
    final double newLat =
        (2.0 * atan(exp(pi - 2.0 * pi * newY / worldSize)) - pi / 2.0) *
        180.0 /
        pi;

    return LatLng(newLat, newLng);
  }
}
