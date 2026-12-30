import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../utils/findmy_crypto_utils.dart';

typedef TagAlertSettings = ({int seconds, int? rssi});

class BleProximityService {
  BleProximityService._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'reading') {
        _readings.add(Map<Object?, Object?>.from(call.arguments as Map));
      }
    });
  }

  static final instance = BleProximityService._();
  static const _channel = MethodChannel('myhaystack/ble_proximity');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final _readings = StreamController<Map<Object?, Object?>>.broadcast();
  int _watchId = 0;

  int nextWatchId() => ++_watchId;

  Stream<Map<Object?, Object?>> readings(int watchId) =>
      _readings.stream.where((reading) => reading['watchId'] == watchId);

  static Uint8List advertisementKey(String privateKey) =>
      FindMyCryptoUtils.getAdvertisementKey(privateKey);

  Future<String?> observe(Uint8List key, int watchId) => _channel
      .invokeMethod<String>('observe', {'key': key, 'watchId': watchId});

  Future<void> stop(int watchId) =>
      _channel.invokeMethod<void>('stop', watchId);

  Future<bool> requestPermissions({bool forAlerts = false}) async =>
      await _channel.invokeMethod<bool>('requestPermissions', forAlerts) ??
      false;

  Future<void> openAppSettings() =>
      _channel.invokeMethod<void>('openAppSettings');

  Future<void> openBluetoothSettings() =>
      _channel.invokeMethod<void>('openBluetoothSettings');

  Future<void> openLocationSettings() =>
      _channel.invokeMethod<void>('openLocationSettings');

  Future<TagAlertSettings?> getAlert(String itemId) async {
    final settings = await _channel.invokeMapMethod<String, int?>(
      'getAlert',
      itemId,
    );
    return settings == null
        ? null
        : (seconds: settings['seconds']!, rssi: settings['rssi']);
  }

  Future<void> setAlert({
    required String itemId,
    required String name,
    required Uint8List key,
    required TagAlertSettings settings,
  }) => _channel.invokeMethod<void>('setAlert', {
    'id': itemId,
    'name': name,
    'key': key,
    'seconds': settings.seconds,
    'rssi': settings.rssi,
  });

  Future<void> removeAlert(String itemId) =>
      _channel.invokeMethod<void>('setAlert', {'id': itemId});

  Future<void> renameAlert(String itemId, String name) =>
      _channel.invokeMethod<void>('renameAlert', {'id': itemId, 'name': name});
}
