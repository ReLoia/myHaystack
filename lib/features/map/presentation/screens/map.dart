import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_animations/flutter_map_animations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:myhaystack/features/map/presentation/widgets/core_map.dart';
import 'package:myhaystack/features/preferences/presentation/screens/settings.dart';
import 'package:myhaystack/features/preferences/presentation/viewmodels/preferences_viewmodel.dart';
import 'package:myhaystack/shared/domain/entities/tracked_item.dart';

import '../../../../core/services/location_service.dart';
import '../viewmodels/map_viewmodel.dart';
import '../widgets/map_action_button.dart';
import '../widgets/tag_card.dart';
import '../widgets/tag_marker.dart';
import '../widgets/tag_proximity_indicator.dart';

class MapPage extends ConsumerStatefulWidget {
  const MapPage({super.key});

  @override
  ConsumerState<MapPage> createState() => _MapPageState();
}

class _MapPageState extends ConsumerState<MapPage>
    with TickerProviderStateMixin {
  late final AnimatedMapController _animatedMapController =
      AnimatedMapController(
        vsync: this,
        cancelPreviousAnimations: true,
        duration: const Duration(milliseconds: 750),
        curve: Curves.easeInOutCubic,
      );

  final PageController _pageController = PageController(viewportFraction: 0.85);

  late final AnimationController _locationAnimController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  // This fixes a weird bug with the AnimationController making the app crash. idk why
  late final AnimationController _refreshAnimController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  bool _isLocating = false;
  bool _isSyncing = false;
  int? _syncResult;

  void _onPageChanged(int index) {
    final state = ref.read(mapViewModelProvider).value;
    if (state == null || index < 0 || index >= state.items.length) return;
    ref.read(mapViewModelProvider.notifier).updateIndex(index);
    if (!state.items[index].hasNoData) {
      _animatedMapController.animateTo(
        dest: state.items[index].currLocation,
        zoom: 17.0,
      );
    }
  }

  Future<bool> _moveToUser() async {
    if (_isLocating) return false;

    final startCamera = _animatedMapController.mapController.camera;
    setState(() => _isLocating = true);
    _locationAnimController.repeat(reverse: true);
    try {
      final userPos = await ref.read(locationServiceProvider).getUserLocation();
      if (userPos == null || !mounted) return false;
      final camera = _animatedMapController.mapController.camera;
      if (ModalRoute.isCurrentOf(context) != false &&
          camera.center == startCamera.center &&
          camera.zoom == startCamera.zoom) {
        _animatedMapController.animateTo(dest: userPos, zoom: 15);
      }
      return true;
    } on Exception {
      return false;
    } finally {
      if (mounted) {
        _locationAnimController.reset();
        setState(() => _isLocating = false);
      }
    }
  }

  Future<void> _syncLocations() async {
    if (_isSyncing) return;

    setState(() {
      _isSyncing = true;
      _syncResult = null;
    });

    _refreshAnimController.repeat();

    final newItemsCount = await ref
        .read(mapViewModelProvider.notifier)
        .syncLocations();

    if (!mounted) return;

    _refreshAnimController.stop();
    _refreshAnimController.reset();

    if (newItemsCount > 0) {
      setState(() {
        _syncResult = newItemsCount;
      });

      await Future.delayed(const Duration(seconds: 2));
    }

    if (mounted) {
      setState(() {
        _syncResult = null;
        _isSyncing = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final hasRun = ref.read(initialSyncProvider);

      if (!hasRun) {
        ref.read(initialSyncProvider.notifier).markAsRun();

        _syncLocations();
      }
    });
  }

  @override
  void dispose() {
    _locationAnimController.dispose();
    _refreshAnimController.dispose();
    _animatedMapController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mapStateAsync = ref.watch(mapViewModelProvider);
    ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: mapStateAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(child: Text('Error: $error')),
        data: (mapState) {
          final items = mapState.items;
          final currentIndex = mapState.currentIndex;

          final selectedItem = items.elementAtOrNull(currentIndex);
          final initialLocation =
              selectedItem != null && !selectedItem.hasNoData
              ? selectedItem.currLocation
              : items
                    .where((item) => !item.hasNoData)
                    .firstOrNull
                    ?.currLocation;
          final accuracyLayer = CircleLayer(
            circles: [
              for (final item in items)
                if (!item.hasNoData && (item.accuracy ?? 0) > 5)
                  CircleMarker(
                    point: item.currLocation,
                    radius: item.accuracy!.toDouble(),
                    color: Color(item.color).withValues(alpha: .15),
                    borderColor: Color(item.color).withValues(alpha: .5),
                    borderStrokeWidth: 1.5,
                    useRadiusInMeter: true,
                  ),
            ],
          );

          return Stack(
            children: [
              CoreMap(
                mapController: _animatedMapController,
                initialCenter:
                    initialLocation ?? const LatLng(50.85045, 4.34878),
                onMapReady: () {
                  if (mounted &&
                      ref.read(preferencesViewModelProvider).autoPanAtStartup) {
                    _moveToUser();
                  }
                },
                layers: [
                  Builder(
                    builder: (context) => MapCamera.of(context).zoom > 8
                        ? accuracyLayer
                        : const SizedBox.shrink(),
                  ),
                  const _UserLocationLayer(),
                  MarkerLayer(
                    markers: [
                      // All the items except the noData ones
                      ...items.indexed
                          .where((record) {
                            final (index, item) = record;
                            return !item.hasNoData && index != currentIndex;
                          })
                          .map((record) {
                            final (index, item) = record;
                            return _buildMarker(item, false, index);
                          }),
                      if (selectedItem != null && !selectedItem.hasNoData)
                        _buildMarker(selectedItem, true, currentIndex),
                    ],
                  ),
                ],
              ),

              // Top Icons
              Positioned(
                top: MediaQuery.of(context).padding.top + 16,
                left: 16,
                right: 16,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      spacing: 8,
                      children: [
                        MapActionButton(
                          icon: Icons.settings,
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const SettingsPage(),
                              ),
                            );
                          },
                        ),
                        ScaleTransition(
                          scale: Tween<double>(begin: 1.0, end: 1.15).animate(
                            CurvedAnimation(
                              parent: _locationAnimController,
                              curve: Curves.easeInOut,
                            ),
                          ),
                          child: MapActionButton(
                            icon: Icons.my_location,
                            onPressed: () async {
                              if (!await _moveToUser()) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Could not get user location',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                            size: 38,
                          ),
                        ),
                        _buildAnimatedRefreshButton(colorScheme),
                      ],
                    ),
                  ],
                ),
              ),

              // Bottom list of tags
              if (selectedItem != null)
                Positioned(
                  bottom: 24,
                  left: 0,
                  right: 0,
                  height: 190,
                  child: TagProximityBuilder(
                    item: selectedItem,
                    builder: (dot, bar) => PageView.builder(
                      controller: _pageController,
                      itemCount: items.length,
                      onPageChanged: _onPageChanged,
                      itemBuilder: (context, index) {
                        final selected = currentIndex == index;
                        return TagCard(
                          item: items[index],
                          selected: selected,
                          proximityDot: selected ? dot : null,
                          proximityBar: selected ? bar : null,
                          onTap: () {
                            if (!selected) {
                              _pageTo(index);
                            }
                          },
                        );
                      },
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAnimatedRefreshButton(ColorScheme colorScheme) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: _syncResult != null
          ? Container(
              key: const ValueKey('text'),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colorScheme.surface.withValues(alpha: 0.9),
                shape: BoxShape.circle,
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  '+$_syncResult',
                  style: TextStyle(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            )
          : Container(
              key: const ValueKey('icon'),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colorScheme.surface.withValues(alpha: 0.9),
                shape: BoxShape.circle,
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _isSyncing ? null : _syncLocations,
                  child: Center(
                    child: RotationTransition(
                      turns: _refreshAnimController,
                      child: const Icon(Icons.refresh, size: 22),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Marker _buildMarker(TrackedItem item, bool isSelected, int index) {
    return Marker(
      point: item.currLocation,
      alignment: Alignment.topCenter,
      width: isSelected ? 55 : 42,
      height: isSelected ? 55 : 42,
      rotate: true,
      child: GestureDetector(
        onTap: () {
          if (!isSelected) {
            _pageTo(index);
          }
        },
        child: TagMarker(item: item, isSelected: isSelected),
      ),
    );
  }

  void _pageTo(int index) {
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOutCubic,
    );
  }
}

class _UserLocationLayer extends ConsumerWidget {
  const _UserLocationLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = ref.watch(userLocationProvider).value;
    if (location == null) return const SizedBox.shrink();
    return MarkerLayer(
      markers: [
        Marker(
          point: location,
          width: 24,
          height: 24,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class InitialSyncNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markAsRun() {
    state = true;
  }
}

final initialSyncProvider = NotifierProvider<InitialSyncNotifier, bool>(() {
  return InitialSyncNotifier();
});
