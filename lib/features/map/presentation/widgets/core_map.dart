import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_animations/flutter_map_animations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:myhaystack/features/preferences/application/preferences.dart';
import 'package:myhaystack/shared/models/basemap_provider.dart';
import 'package:url_launcher/url_launcher.dart';

class CoreMap extends ConsumerWidget {
  final AnimatedMapController mapController;
  final LatLng initialCenter;
  final double initialZoom;
  final List<Widget> layers;
  final VoidCallback? onMapReady;

  const CoreMap({
    super.key,
    required this.mapController,
    required this.initialCenter,
    this.initialZoom = 15.0,
    required this.layers,
    this.onMapReady,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (provider, key) = ref.watch(
      preferencesProvider.select((prefs) {
        final selected = BasemapProvider.fromStorage(prefs.basemapProvider);
        final key = prefs.keyFor(selected).trim();
        return (
          selected.requiresApiKey && key.isEmpty
              ? BasemapProvider.openstreetmap
              : selected,
          key,
        );
      }),
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tiles = _MapTiles(
      url: provider.urlTemplate(key, dark: dark),
      maxNativeZoom: provider.maxNativeZoom,
    );

    return FlutterMap(
      mapController: mapController.mapController,
      options: MapOptions(
        initialCenter: initialCenter,
        initialZoom: initialZoom,
        maxZoom: 20,
        minZoom: 4,
        onMapReady: onMapReady,
        onPositionChanged: (_, hasGesture) {
          if (hasGesture) mapController.stopAnimations();
        },
        cameraConstraint: CameraConstraint.contain(
          bounds: LatLngBounds(const LatLng(-90, -180), const LatLng(90, 180)),
        ),
      ),
      children: [
        if (dark && provider == BasemapProvider.openstreetmap)
          ColorFiltered(
            colorFilter: const ColorFilter.matrix(<double>[
              -.98, 0, 0, 0, 255, // red
              0, -.98, 0, 0, 255, // green
              0, 0, -.98, 0, 255, // blue
              0, 0, 0, 1, 0, // alpha
            ]),
            child: tiles,
          )
        else
          tiles,
        ...layers,
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 72, 0),
              child: ColoredBox(
                color: Theme.of(
                  context,
                ).colorScheme.surface.withValues(alpha: .9),
                child: Wrap(
                  spacing: 5,
                  children: [
                    _credit(
                      'OpenStreetMap contributors',
                      'https://www.openstreetmap.org/copyright',
                    ),
                    if (provider == BasemapProvider.carto)
                      _credit('CARTO', 'https://carto.com/attributions'),
                    if (provider == BasemapProvider.stadia) ...[
                      _credit(
                        'Stadia Maps',
                        'https://stadiamaps.com/attribution/',
                      ),
                      _credit('OpenMapTiles', 'https://openmaptiles.org/'),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _credit(String name, String link) => TextSourceAttribution(
    name,
    textStyle: const TextStyle(fontSize: 11),
    onTap: () => launchUrl(Uri.parse(link)),
  );
}

class _MapTiles extends StatefulWidget {
  const _MapTiles({required this.url, required this.maxNativeZoom});

  final String url;
  final int maxNativeZoom;

  @override
  State<_MapTiles> createState() => _MapTilesState();
}

class _MapTilesState extends State<_MapTiles> {
  // TileLayer disposes the provider and its HTTP client when it unmounts.
  final _provider = NetworkTileProvider();

  static final _updates = TileUpdateTransformer.fromHandlers(
    handleData: (event, sink) {
      if (event.wasTriggeredByTap()) return;
      final flight = AnimationId.fromMapEvent(event.mapEvent);
      switch (flight?.moveId) {
        case AnimatedMoveId.started:
          sink.add(
            event.loadOnly(
              loadCenterOverride: flight!.destLocation,
              loadZoomOverride: flight.destZoom,
            ),
          );
        case AnimatedMoveId.inProgress:
          break;
        case AnimatedMoveId.finished:
        case null:
          sink.add(event);
      }
    },
  );

  @override
  Widget build(BuildContext context) => TileLayer(
    tileProvider: _provider,
    urlTemplate: widget.url,
    maxNativeZoom: widget.maxNativeZoom,
    tileUpdateTransformer: _updates,
    tileDisplay: const TileDisplay.instantaneous(),
    panBuffer: 0,
    userAgentPackageName: 'it.reloia.myhaystack',
  );
}
