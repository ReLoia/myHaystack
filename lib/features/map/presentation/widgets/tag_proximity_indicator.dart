import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:myhaystack/core/providers/core_providers.dart';
import 'package:myhaystack/features/tracking/data/services/ble_proximity_service.dart';
import 'package:myhaystack/features/tracking/domain/entities/tracked_item.dart';

class TagProximityBuilder extends ConsumerStatefulWidget {
  const TagProximityBuilder({
    super.key,
    required this.item,
    required this.builder,
  });

  final TrackedItem item;
  final Widget Function(Widget? dot, Widget? bar) builder;

  @override
  ConsumerState<TagProximityBuilder> createState() =>
      _TagProximityBuilderState();
}

class _TagProximityBuilderState extends ConsumerState<TagProximityBuilder> {
  late final _ble = BleProximityService.instance;
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<Map<Object?, Object?>>? _subscription;
  Timer? _expiry;
  int? _watchId;
  int? _nativeWatchId;
  double? _signal;
  final _latestRssi = ValueNotifier<int?>(null);
  String _status = 'scanning';
  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _sync());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.isCurrentOf(context);
    _syncAfterBuild();
  }

  @override
  void didUpdateWidget(TagProximityBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.item.publicKey != oldWidget.item.publicKey) {
      _clearReading();
      _status = 'scanning';
      _syncAfterBuild();
    }
  }

  void _syncAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  void _sync() {
    if (!mounted || !BleProximityService.supported) return;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent != false) {
      if (_watchId == null) unawaited(_start());
    } else {
      final wasDetected = _signal != null;
      _stop();
      if (wasDetected) setState(() => _status = 'scanning');
    }
  }

  Future<void> _start() async {
    _clearReading();
    final watchId = _ble.nextWatchId();
    _watchId = watchId;
    setState(() => _status = 'scanning');
    try {
      final privateKey = await ref
          .read(keyStorageServiceProvider)
          .getPrivateKey(widget.item.publicKey);
      if (_watchId != watchId) return;
      if (privateKey == null) {
        _stopNativeScan();
        _showStatus('missingKey');
        return;
      }
      final key = BleProximityService.advertisementKey(privateKey);
      _subscription = _ble.readings(watchId).listen((reading) {
        final rssi = reading['rssi'] as int?;
        if (rssi != null) {
          _latestRssi.value = rssi;
          final previous = _strength;
          _signal = _signal == null
              ? rssi.toDouble()
              : _signal! * .65 + rssi * .35;
          if (_strength != previous) setState(() => _status = 'nearby');
          _expireReading();
        } else if (reading['status'] case final String status) {
          _showStatus(status);
        }
      });
      _nativeWatchId = watchId;
      final status = await _ble.observe(key, watchId);
      if (_watchId != watchId) return;
      if (status != null) {
        _showStatus(status);
      } else if (_status == 'scanning') {
        _expireReading();
      }
    } catch (_) {
      if (_watchId == watchId) {
        _stopNativeScan();
        _showStatus('scanFailed');
      }
    }
  }

  void _showStatus(String status) {
    _expiry?.cancel();
    setState(() {
      _signal = null;
      _latestRssi.value = null;
      _status = status == 'permission' && _permissionDenied
          ? 'permissionDenied'
          : status;
    });
    if (status == 'scanning') _expireReading();
  }

  void _expireReading() {
    _expiry?.cancel();
    _expiry = Timer(const Duration(seconds: 15), () => _showStatus('notSeen'));
  }

  void _stop() {
    _clearReading();
    _stopNativeScan();
  }

  void _clearReading() {
    _watchId = null;
    _expiry?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    _signal = null;
    _latestRssi.value = null;
  }

  void _stopNativeScan() {
    final id = _nativeWatchId;
    _nativeWatchId = null;
    if (id != null) {
      unawaited(_ble.stop(id).onError<PlatformException>((_, _) {}));
    }
  }

  Future<void> _enablePermission() async {
    try {
      if (await _ble.requestPermissions()) {
        if (mounted) {
          _permissionDenied = false;
          _stop();
          _sync();
        }
      } else if (mounted) {
        _permissionDenied = true;
        _showStatus('permissionDenied');
      }
    } on PlatformException {
      if (mounted) _showStatus('scanFailed');
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _stop();
    _latestRssi.dispose();
    super.dispose();
  }

  _Strength get _strength => switch (_signal?.round()) {
    null => _Strength.undetected,
    >= -60 => _Strength.strong,
    >= -78 => _Strength.moderate,
    _ => _Strength.weak,
  };

  @override
  Widget build(BuildContext context) {
    if (!BleProximityService.supported) return widget.builder(null, null);
    final strength = _strength;
    final (label, action) = switch (_status) {
      'nearby' => (strength.label, null),
      'permission' => ('Enable nearby detection', _enablePermission),
      'permissionDenied' => (
        'Allow Bluetooth in settings',
        _ble.openAppSettings,
      ),
      'bluetoothOff' => ('Turn on Bluetooth', _ble.openBluetoothSettings),
      'locationOff' => (
        'Turn on location for Bluetooth',
        _ble.openLocationSettings,
      ),
      'unsupported' => ('Bluetooth LE unavailable', null),
      'missingKey' => ('Bluetooth key unavailable', null),
      'scanFailed' => ('Bluetooth scan failed · Retry', _start),
      'notSeen' => (_Strength.undetected.label, null),
      _ => ('Checking for tag…', null),
    };
    return widget.builder(
      ValueListenableBuilder<int?>(
        valueListenable: _latestRssi,
        builder: (_, rssi, _) => TagProximityDot(
          color: strength.color,
          label: rssi == null ? label : '$label · $rssi dBm',
          showOnTap: action == null,
          onTap: action,
        ),
      ),
      strength == _Strength.undetected
          ? null
          : _ProximityBar(color: strength.color),
    );
  }
}

enum _Strength {
  undetected(Colors.grey, 'Tag not heard'),
  strong(Colors.green, 'Very close'),
  moderate(Colors.orange, 'Medium distance'),
  weak(Colors.red, 'Far away');

  const _Strength(this.color, this.label);
  final Color color;
  final String label;
}

class TagProximityDot extends StatelessWidget {
  const TagProximityDot({
    super.key,
    this.color = Colors.grey,
    this.label = 'Select this tag to check proximity',
    this.onTap,
    this.showOnTap = false,
  });

  final Color color;
  final String label;
  final VoidCallback? onTap;
  final bool showOnTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      triggerMode: showOnTap
          ? TooltipTriggerMode.tap
          : TooltipTriggerMode.longPress,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: Container(
              width: 18,
              height: 18,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 1.2),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProximityBar extends StatefulWidget {
  const _ProximityBar({required this.color});

  final Color color;

  @override
  State<_ProximityBar> createState() => _ProximityBarState();
}

class _ProximityBarState extends State<_ProximityBar>
    with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _breath.value = 1;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _BarPainter(_breath, widget.color)),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.breath, this.color) : super(repaint: breath);
  final Animation<double> breath;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.height / 2;
    final fraction = .06 + .94 * Curves.easeInOut.transform(breath.value);
    final end = radius + (size.width / 2 - radius) * fraction;
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.height
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(radius, radius), Offset(end, radius), paint);
    canvas.drawLine(
      Offset(size.width - radius, radius),
      Offset(size.width - end, radius),
      paint,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.color != color || old.breath != breath;
}
