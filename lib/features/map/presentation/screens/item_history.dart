import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_animations/flutter_map_animations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/services/server_history_service.dart';
import '../../../../core/utils/time_utils.dart';
import '../../../../shared/domain/entities/tracked_item.dart';
import '../utils/map_math_utils.dart';
import '../viewmodels/item_history_viewmodel.dart';
import '../widgets/core_map.dart';
import '../widgets/history_bottom_sheet.dart';

class ItemHistoryScreen extends ConsumerStatefulWidget {
  final TrackedItem item;

  const ItemHistoryScreen({super.key, required this.item});

  @override
  ConsumerState<ItemHistoryScreen> createState() => _DeviceHistoryScreenState();
}

class _DeviceHistoryScreenState extends ConsumerState<ItemHistoryScreen>
    with TickerProviderStateMixin {
  late final AnimatedMapController _animatedMapController =
      AnimatedMapController(
        vsync: this,
        cancelPreviousAnimations: true,
        duration: const Duration(milliseconds: 750),
        curve: Curves.easeInOutCubic,
      );

  static const _maxMapDots = 128;
  final _focusedPoint = ValueNotifier<LatLng?>(null);
  double _currentSheetExtent = 0.4;

  @override
  void dispose() {
    _focusedPoint.dispose();
    _animatedMapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final viewDataProvider = itemHistoryViewDataProvider(widget.item);
    final viewDataAsync = ref.watch(viewDataProvider);
    final serverHistoryProvider = serverItemHistoryProvider(widget.item);
    final serverHistory = ref.watch(serverHistoryProvider);
    final hasServerHistory =
        ref.watch(serverHistoryBackendProvider(widget.item.id)) != null;
    final serverError = serverHistory.error;

    ref.listen(viewDataProvider, (previous, next) {
      final oldGroups = previous?.value?.groupedLocations;
      final groups = next.value?.groupedLocations;
      if (groups != oldGroups) _focusedPoint.value = null;
      if (oldGroups == null ||
          oldGroups.isEmpty ||
          groups == null ||
          groups.isEmpty) {
        return;
      }
      final destination = groups.last.averageLocation;
      if (destination == oldGroups.last.averageLocation) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(ref.read(viewDataProvider), next)) {
          _animatedMapController.animateTo(dest: destination);
        }
      });
    });

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.item.name} History'),
        actions: [
          if (hasServerHistory)
            IconButton(
              icon: const Icon(Icons.date_range),
              tooltip: 'Change server history date range',
              onPressed: _pickServerRange,
            ),
        ],
        bottom: hasServerHistory && serverHistory.isLoading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(
                  semanticsLabel: 'Downloading server history',
                ),
              )
            : null,
      ),
      body: Column(
        children: [
          if (serverError != null && !serverHistory.isLoading)
            MaterialBanner(
              content: Text(
                serverError is ServerHistoryException
                    ? serverError.message
                    : 'Could not load server history.',
              ),
              actions: [
                TextButton(
                  onPressed: () => ref.invalidate(serverHistoryProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          Expanded(child: _buildHistory(theme, viewDataAsync)),
        ],
      ),
    );
  }

  Widget _buildHistory(
    ThemeData theme,
    AsyncValue<ItemHistoryViewData> viewDataAsync,
  ) {
    return Stack(
      children: [
        viewDataAsync.when(
          skipLoadingOnReload: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => const SizedBox.shrink(),
          data: (viewData) {
            final points = viewData.routePoints;
            if (points.isEmpty) {
              return const Center(
                child: Text('No history found for this date.'),
              );
            }

            return CoreMap(
              mapController: _animatedMapController.mapController,
              initialCenter: points.last,
              layers: [
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: points,
                      color: theme.colorScheme.primary,
                      strokeWidth: 4.0,
                    ),
                  ],
                ),
                ValueListenableBuilder<LatLng?>(
                  valueListenable: _focusedPoint,
                  builder: (context, focused, _) =>
                      CircleLayer(circles: _buildMapDots(points, focused)),
                ),
              ],
            );
          },
        ),

        NotificationListener<DraggableScrollableNotification>(
          onNotification: (notification) {
            _currentSheetExtent = notification.extent;
            return true;
          },
          child: HistoryBottomSheet(
            item: widget.item,
            onLocationTapped: _handleMapZoomLogic,
          ),
        ),
      ],
    );
  }

  Future<void> _pickServerRange() async {
    final today = DateTime.now().dateOnly;
    final currentRange = ref.read(serverHistoryRangeProvider(widget.item.id));
    final range = await showDateRangePicker(
      context: context,
      helpText: 'Server history date range',
      firstDate: DateTime(2001),
      lastDate: today,
      initialDateRange: currentRange,
    );
    if (!mounted || range == null || range == currentRange) return;
    ref
        .read(historySelectionProvider(widget.item.id).notifier)
        .selectRange(range);
  }

  void _handleMapZoomLogic(LatLng targetLocation) {
    _focusedPoint.value = targetLocation;
    final camera = _animatedMapController.mapController.camera;
    final currentZoom = camera.zoom;
    final currentCenter = camera.center;

    const distanceCalc = Distance();
    final distanceToTarget = distanceCalc.as(
      LengthUnit.Meter,
      currentCenter,
      targetLocation,
    );

    final double targetZoom;
    if (distanceToTarget < 20.0) {
      targetZoom = 17.0;
    } else {
      targetZoom = currentZoom >= 19.0 ? currentZoom : 19.0;
    }

    LatLng destination = targetLocation;

    if (_currentSheetExtent <= 0.6) {
      final screenHeight = MediaQuery.of(context).size.height;
      final sheetHeightPixels = screenHeight * _currentSheetExtent;
      final offsetYPixels = sheetHeightPixels / 2;

      destination = MapMathUtils.offsetLatLngForDrawer(
        targetLocation,
        offsetYPixels,
        targetZoom,
      );
    }

    _animatedMapController.animateTo(dest: destination, zoom: targetZoom);
  }

  List<CircleMarker> _buildMapDots(List<LatLng> points, LatLng? focused) {
    final last = points.length - 1;
    final dotCount = points.length.clamp(1, _maxMapDots);
    CircleMarker dot(LatLng point, double radius, Color color) => CircleMarker(
      point: point,
      radius: radius,
      color: color,
      borderColor: Colors.white,
      borderStrokeWidth: 1.5,
    );

    return [
      for (var i = 1; i < dotCount - 1; i++)
        dot(points[(i * last / (dotCount - 1)).round()], 4, Colors.blue),
      if (points.length > dotCount && focused != null)
        dot(focused, 4, Colors.blue),
      if (last > 0) dot(points.first, 8, Colors.green),
      dot(points.last, 10, Colors.red),
    ];
  }
}
