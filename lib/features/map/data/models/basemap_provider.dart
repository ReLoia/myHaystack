import 'package:flutter/material.dart';

enum BasemapProvider {
  carto(
    'carto',
    'CARTO Voyager',
    'Stylish CARTO basemap. Requires a free API key.',
    Icons.map_outlined,
  ),
  stadia(
    'stadia',
    'Stadia Maps',
    'Alidade Smooth with light and dark street maps. Requires a Stadia API key.',
    Icons.layers_outlined,
  ),
  openstreetmap(
    'openstreetmap',
    'OpenStreetMap',
    'Community-maintained basemap. No API key needed.',
    Icons.public,
  );

  const BasemapProvider(
    this.storageValue,
    this.label,
    this.description,
    this.icon,
  );

  final String storageValue;
  final String label;
  final String description;
  final IconData icon;

  bool get requiresApiKey => this != openstreetmap;

  static BasemapProvider fromStorage(String? value) => values.firstWhere(
    (p) => p.storageValue == value,
    orElse: () => BasemapProvider.openstreetmap,
  );

  int get maxNativeZoom => this == openstreetmap ? 19 : 20;

  String urlTemplate(String apiKey, {required bool dark}) {
    final key = Uri.encodeQueryComponent(apiKey);
    return switch (this) {
      BasemapProvider.carto =>
        'https://basemaps.cartocdn.com/${dark ? 'dark_all' : 'rastertiles/voyager'}/{z}/{x}/{y}{r}.png?key=$key',
      BasemapProvider.stadia =>
        'https://tiles.stadiamaps.com/tiles/${dark ? 'alidade_smooth_dark' : 'alidade_smooth'}/{z}/{x}/{y}{r}.png?api_key=$key',
      BasemapProvider.openstreetmap =>
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    };
  }
}
