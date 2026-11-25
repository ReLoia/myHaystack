import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' show TimeOfDay;

import '../../shared/domain/entities/tracked_item.dart';
import '../utils/findmy_crypto_utils.dart';
import 'key_storage_service.dart';
import 'preferences_service.dart';

typedef QuietHours = ({TimeOfDay start, TimeOfDay end, String timezone});
typedef CollectionSettings = ({
  int intervalMinutes,
  int jitterMinutes,
  bool supportsQuietHours,
  QuietHours? quietHours,
});
typedef ServerAppleAccount = ({
  AppleAccountStatus status,
  String? accountLabel,
  bool authPaused,
});
enum AppleAccountStatus { cached, missing, invalid }

class ServerHistoryException implements Exception {
  const ServerHistoryException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ServerHistoryService {
  ServerHistoryService(this._preferences, this._keys, {Dio? dio})
    : _dio =
          dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));

  final PreferencesService _preferences;
  final KeyStorageService _keys;
  final Dio _dio;
  final _retryAfter = <String, DateTime>{};

  static String? backendOrigin(String serverUrl) {
    final uri = Uri.tryParse(serverUrl);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      return null;
    }
    return uri.origin;
  }

  bool isEnrolled(String backend, String itemId) =>
      _preferences.getServerTagId(backend, itemId) != null;

  Future<CollectionSettings> getCollectionSettings(String backend) async =>
      _collectionSettings(await _request(backend, ['collection-settings']));

  Future<CollectionSettings> updateCollectionSettings(
    String backend,
    CollectionSettings settings,
  ) async {
    final window = settings.quietHours;
    if (window != null && window.start == window.end) {
      throw const ServerHistoryException('Start and end times must differ.');
    }
    return _collectionSettings(
      await _request(
        backend,
        ['collection-settings'],
        method: 'PUT',
        data: {
          'interval_minutes': settings.intervalMinutes,
          'jitter_minutes': settings.jitterMinutes,
          if (settings.supportsQuietHours)
            'quiet_hours': window == null
                ? null
                : {
                    'start': _wireTime(window.start),
                    'end': _wireTime(window.end),
                    'timezone': window.timezone,
                  },
        },
      ),
    );
  }

  String _wireTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  static final _clockTime = RegExp(r'^([01][0-9]|2[0-3]):([0-5][0-9])$');

  TimeOfDay _readTime(String value) {
    final match = _clockTime.firstMatch(value);
    if (match == null) {
      throw const ServerHistoryException('Invalid quiet hours from server.');
    }
    return TimeOfDay(hour: int.parse(match[1]!), minute: int.parse(match[2]!));
  }

  Future<ServerAppleAccount> getAppleAccount(String backend) async {
    final response = await _request(backend, ['account']);
    if (response case {
      'status': final String status,
      'account_label': final String? label,
      'auth_paused': final bool paused,
    }) {
      for (final value in AppleAccountStatus.values) {
        if (value.name == status) {
          return (status: value, accountLabel: label, authPaused: paused);
        }
      }
    }
    throw const ServerHistoryException('Invalid Apple account response.');
  }

  CollectionSettings _collectionSettings(Object? response) {
    if (response case {
      'interval_minutes': final int interval,
      'jitter_minutes': final int jitter,
    } when (interval == 30 || interval == 60) && jitter >= 0 && jitter <= 5) {
      final window = response['quiet_hours'];
      QuietHours? quietHours;
      if (window != null) {
        if (window case {
          'start': final String start,
          'end': final String end,
          'timezone': final String timezone,
        } when start != end && timezone.isNotEmpty) {
          quietHours = (
            start: _readTime(start),
            end: _readTime(end),
            timezone: timezone,
          );
        } else {
          throw const ServerHistoryException(
            'Invalid quiet hours from server.',
          );
        }
      }
      return (
        intervalMinutes: interval,
        jitterMinutes: jitter,
        supportsQuietHours: response.containsKey('quiet_hours'),
        quietHours: quietHours,
      );
    }
    throw const ServerHistoryException('Invalid server auto-fetch settings.');
  }

  Future<bool> isAutoFetchEnabled(String backend, TrackedItem item) async {
    final id = _preferences.getServerTagId(backend, item.id) ?? item.id;
    final response = await _request(backend, ['tags']);
    final tags = response is List ? response : _list(response, 'tags');

    for (final tag in tags) {
      if (tag is Map && tag['id'] == id && tag['enabled'] is bool) {
        await _preferences.setServerTagId(backend, item.id, id);
        return tag['enabled'] as bool;
      }
    }
    return false;
  }

  Future<void> setAutoFetch(
    String backend,
    TrackedItem item, {
    required bool enabled,
  }) async {
    final id = _preferences.getServerTagId(backend, item.id) ?? item.id;
    final privateKey = await _privateKey(item);
    await _request(
      backend,
      ['tags'],
      method: 'POST',
      data: {
        'id': id,
        'name': item.name,
        'lookup_ids': [
          FindMyCryptoUtils.getHashedAdvKeyFromPrivateKey(privateKey),
        ],
        'enabled': enabled,
      },
    );
    await _preferences.setServerTagId(backend, item.id, id);
  }

  Future<String> _privateKey(TrackedItem item) async {
    final key = await _keys.getPrivateKey(item.publicKey);
    if (key == null) {
      throw const ServerHistoryException('This item has no local private key.');
    }
    return base64.normalize(key);
  }

  List<dynamic> _list(Object? response, String field) {
    final list = response is Map
        ? response[field] ?? response['results']
        : null;
    if (list is List) return list;
    throw const ServerHistoryException(
      'Invalid response from the history server.',
    );
  }

  Future<Object?> _request(
    String backend,
    List<String> path, {
    String method = 'GET',
    Map<String, String>? query,
    Map<String, Object?>? data,
  }) async {
    final retryAt = _retryAfter[backend];
    if (retryAt != null && DateTime.now().isBefore(retryAt)) {
      throw _temporarilyUnavailable(retryAt);
    }
    _retryAfter.remove(backend);

    final token = await _keys.getServerHistoryToken(backend);
    if (token == null || token.isEmpty) {
      throw const ServerHistoryException(
        'Set a server history token in Settings.',
      );
    }

    final uri = Uri.parse(
      backend,
    ).replace(pathSegments: ['api', 'v1', ...path], queryParameters: query);
    try {
      final response = await _dio.requestUri<Object?>(
        uri,
        data: data,
        options: Options(
          method: method,
          headers: {'Authorization': 'Bearer $token'},
          followRedirects: false,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      if (method == 'POST') return null;
      if (response.data case final String body when body.isNotEmpty) {
        return jsonDecode(body);
      }
      return response.data;
    } on DioException catch (e) {
      switch (e.response?.statusCode) {
        case 401:
          throw const ServerHistoryException(
            'The server rejected the history token. Update it in Settings.',
          );
        case 409:
          throw const ServerHistoryException(
            'The server reported an enrollment conflict. Check the tag on the server.',
          );
        case 422:
          throw const ServerHistoryException(
            'The server rejected the submitted values.',
          );
        case 503:
          final retryAt = _retryTime(e.response!.headers.value('retry-after'));
          if (retryAt != null) _retryAfter[backend] = retryAt;
          throw _temporarilyUnavailable(retryAt);
        case 404:
          throw const ServerHistoryException(
            'The server could not find this tag or history endpoint.',
            statusCode: 404,
          );
        default:
          throw const ServerHistoryException(
            'Could not reach the server history API.',
          );
      }
    } on FormatException {
      throw const ServerHistoryException(
        'Invalid response from the history server.',
      );
    }
  }

  static DateTime? _retryTime(String? header) {
    if (header == null) return null;
    final seconds = int.tryParse(header);
    if (seconds != null && seconds >= 0) {
      return DateTime.now().add(Duration(seconds: seconds));
    }
    try {
      return HttpDate.parse(header);
    } on FormatException {
      return null;
    }
  }

  static ServerHistoryException _temporarilyUnavailable(DateTime? retryAt) {
    var message = 'Server history is temporarily unavailable. Try again later.';
    if (retryAt != null) {
      final seconds = (retryAt.difference(DateTime.now()).inMilliseconds / 1000)
          .ceil();
      if (seconds > 0) {
        message =
            'Server history is temporarily unavailable. Retry in ${seconds}s.';
      }
    }
    return ServerHistoryException(message);
  }
}
