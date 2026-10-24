import 'package:flutter/material.dart';

enum BasemapProvider {
  carto(
    'carto',
    'CARTO Voyager',
    'Stylish CARTO basemap. Requires a free API key.',
    Icons.map_outlined,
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

  bool get requiresApiKey => this == carto;

  static BasemapProvider fromStorage(String? value) =>
      values.firstWhere((p) => p.storageValue == value,
          orElse: () => BasemapProvider.openstreetmap);

  String urlTemplate(String cartoApiKey) => switch (this) {
        BasemapProvider.carto =>
          'https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png?key=$cartoApiKey',
        BasemapProvider.openstreetmap =>
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      };
}
