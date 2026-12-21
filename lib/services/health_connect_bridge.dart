import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Persisted auto-sync state managed natively via WorkManager + SharedPreferences.
class HealthAutoSyncState {
  const HealthAutoSyncState({
    required this.enabled,
    this.intervalMinutes = 15,
    this.foregroundIntervalMinutes = 10,
    this.endpointUrl = 'https://me.choa.info/api/me/health/sync',
    this.hasSessionToken = false,
    this.lastSyncAt,
    this.lastSyncOk = false,
    this.lastSyncMessage,
    this.lastMetricsCount = 0,
    this.lastWorkoutsCount = 0,
  });

  final bool enabled;
  final int intervalMinutes;
  final int foregroundIntervalMinutes;
  final String endpointUrl;
  final bool hasSessionToken;
  final String? lastSyncAt;
  final bool lastSyncOk;
  final String? lastSyncMessage;
  final int lastMetricsCount;
  final int lastWorkoutsCount;

  factory HealthAutoSyncState.fromMap(Map<Object?, Object?>? raw) {
    if (raw == null) return const HealthAutoSyncState(enabled: false);
    return HealthAutoSyncState(
      enabled: raw['enabled'] == true,
      intervalMinutes: (raw['intervalMinutes'] as num?)?.toInt() ?? 15,
      foregroundIntervalMinutes:
          (raw['foregroundIntervalMinutes'] as num?)?.toInt() ?? 10,
      endpointUrl: (raw['endpointUrl'] ??
              'https://me.choa.info/api/me/health/sync')
          .toString(),
      hasSessionToken: raw['hasSessionToken'] == true,
      lastSyncAt: raw['lastSyncAt']?.toString(),
      lastSyncOk: raw['lastSyncOk'] == true,
      lastSyncMessage: raw['lastSyncMessage']?.toString(),
      lastMetricsCount: (raw['lastMetricsCount'] as num?)?.toInt() ?? 0,
      lastWorkoutsCount: (raw['lastWorkoutsCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Status snapshot of Android Health Connect on this device.
class HealthConnectStatus {
  const HealthConnectStatus({
    required this.sdkStatus,
    required this.hasPermissions,
    required this.grantedCount,
    required this.totalCount,
    this.backgroundReadSupported = false,
    this.backgroundReadGranted = false,
    this.syncState = const HealthAutoSyncState(enabled: false),
    this.error,
  });

  final String sdkStatus; // available | update_required | unavailable
  final bool hasPermissions;
  final int grantedCount;
  final int totalCount;
  final bool backgroundReadSupported;
  final bool backgroundReadGranted;
  final HealthAutoSyncState syncState;
  final String? error;

  bool get isAvailable => sdkStatus == 'available';
  bool get allGranted => totalCount > 0 && grantedCount >= totalCount;

  factory HealthConnectStatus.fromMap(Map<Object?, Object?> raw) {
    final rawSync = raw['syncState'];
    return HealthConnectStatus(
      sdkStatus: (raw['sdkStatus'] ?? 'unavailable').toString(),
      hasPermissions: raw['hasPermissions'] == true,
      grantedCount: (raw['grantedCount'] as num?)?.toInt() ?? 0,
      totalCount: (raw['totalCount'] as num?)?.toInt() ?? 23,
      backgroundReadSupported: raw['backgroundReadSupported'] == true,
      backgroundReadGranted: raw['backgroundReadGranted'] == true,
      syncState: HealthAutoSyncState.fromMap(
        rawSync is Map<Object?, Object?> ? rawSync : null,
      ),
      error: raw['error']?.toString(),
    );
  }
}

/// Snapshot of local Health Connect data (Garmin Connect / Samsung Health).
class HealthConnectSnapshot {
  const HealthConnectSnapshot({
    required this.ok,
    required this.sdkStatus,
    required this.hasPermissions,
    required this.grantedCount,
    required this.totalCount,
    required this.today,
    required this.detectedSources,
    required this.stats,
    required this.dailyMetrics,
    required this.workouts,
    this.backgroundReadGranted = false,
    this.todayMetric,
    this.readAt,
    this.message,
  });

  final bool ok;
  final String sdkStatus;
  final bool hasPermissions;
  final int grantedCount;
  final int totalCount;
  final bool backgroundReadGranted;
  final String today;
  final String? readAt;
  final List<String> detectedSources;
  final Map<String, dynamic>? todayMetric;
  final Map<String, dynamic> stats;
  final List<Map<String, dynamic>> dailyMetrics;
  final List<Map<String, dynamic>> workouts;
  final String? message;

  static Map<String, dynamic> _castMap(Object? value) {
    if (value is! Map<Object?, Object?>) return const {};
    final out = <String, dynamic>{};
    for (final entry in value.entries) {
      final key = entry.key?.toString();
      if (key == null) continue;
      final v = entry.value;
      if (v is Map<Object?, Object?>) {
        out[key] = _castMap(v);
      } else if (v is List<Object?>) {
        out[key] = v
            .map((e) => e is Map<Object?, Object?> ? _castMap(e) : e)
            .toList();
      } else {
        out[key] = v;
      }
    }
    return out;
  }

  factory HealthConnectSnapshot.fromMap(Map<Object?, Object?> raw) {
    final map = _castMap(raw);
    final rawSources = (map['detectedSources'] as List<dynamic>?) ?? const [];
    final rawMetrics = (map['dailyMetrics'] as List<dynamic>?) ?? const [];
    final rawWorkouts = (map['workouts'] as List<dynamic>?) ?? const [];
    return HealthConnectSnapshot(
      ok: map['ok'] == true,
      sdkStatus: (map['sdkStatus'] ?? 'unavailable').toString(),
      hasPermissions: map['hasPermissions'] == true,
      grantedCount: (map['grantedCount'] as num?)?.toInt() ?? 0,
      totalCount: (map['totalCount'] as num?)?.toInt() ?? 23,
      backgroundReadGranted: map['backgroundReadGranted'] == true,
      today: (map['today'] ?? '').toString(),
      readAt: map['readAt']?.toString(),
      detectedSources: rawSources.map((e) => e.toString()).toList(),
      todayMetric: map['todayMetric'] is Map<String, dynamic>
          ? map['todayMetric'] as Map<String, dynamic>
          : null,
      stats: map['stats'] is Map<String, dynamic>
          ? map['stats'] as Map<String, dynamic>
          : const {},
      dailyMetrics: rawMetrics.whereType<Map<String, dynamic>>().toList(),
      workouts: rawWorkouts.whereType<Map<String, dynamic>>().toList(),
      message: map['message']?.toString(),
    );
  }
}

/// Native Android Health Connect MethodChannel bridge (`choa.info/health_connect`).
class HealthConnectBridge {
  const HealthConnectBridge();

  static const MethodChannel _channel =
      MethodChannel('choa.info/health_connect');
  static const Duration _timeout = Duration(seconds: 25);

  static bool get _isAndroidNative => !kIsWeb && Platform.isAndroid;

  Future<HealthConnectStatus> getStatus() async {
    if (!_isAndroidNative) {
      return const HealthConnectStatus(
        sdkStatus: 'unavailable',
        hasPermissions: false,
        grantedCount: 0,
        totalCount: 23,
      );
    }
    try {
      final raw = await _channel
          .invokeMethod<Object?>('getStatus')
          .timeout(_timeout, onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return HealthConnectStatus.fromMap(raw);
      }
    } on MissingPluginException {
      // ignore in non-Android test environment
    } on PlatformException catch (e) {
      return HealthConnectStatus(
        sdkStatus: 'unavailable',
        hasPermissions: false,
        grantedCount: 0,
        totalCount: 23,
        error: e.message,
      );
    }
    return const HealthConnectStatus(
      sdkStatus: 'unavailable',
      hasPermissions: false,
      grantedCount: 0,
      totalCount: 23,
    );
  }

  Future<HealthConnectStatus> requestPermissions() async {
    if (!_isAndroidNative) {
      return const HealthConnectStatus(
        sdkStatus: 'unavailable',
        hasPermissions: false,
        grantedCount: 0,
        totalCount: 23,
      );
    }
    try {
      final raw = await _channel
          .invokeMethod<Object?>('requestPermissions')
          .timeout(const Duration(seconds: 60), onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return HealthConnectStatus.fromMap(raw);
      }
    } on MissingPluginException {
      // ignore
    } on PlatformException catch (e) {
      return HealthConnectStatus(
        sdkStatus: 'available',
        hasPermissions: false,
        grantedCount: 0,
        totalCount: 23,
        error: e.message,
      );
    }
    return getStatus();
  }

  Future<HealthConnectStatus> requestBackgroundPermission() async {
    if (!_isAndroidNative) return getStatus();
    try {
      final raw = await _channel
          .invokeMethod<Object?>('requestBackgroundPermission')
          .timeout(const Duration(seconds: 60), onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return HealthConnectStatus.fromMap(raw);
      }
    } on MissingPluginException {
      // ignore
    } on PlatformException {
      // ignore
    }
    return getStatus();
  }

  Future<HealthAutoSyncState> configureAutoSync({
    bool? enabled,
    String? endpointUrl,
    String? sessionToken,
  }) async {
    if (!_isAndroidNative) {
      return HealthAutoSyncState(enabled: enabled ?? false);
    }
    try {
      final raw = await _channel
          .invokeMethod<Object?>('configureAutoSync', {
            'enabled': ?enabled,
            'endpointUrl': ?endpointUrl,
            'sessionToken': ?sessionToken,
          })
          .timeout(const Duration(seconds: 8), onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return HealthAutoSyncState.fromMap(raw);
      }
    } on MissingPluginException {
      // ignore
    } on PlatformException {
      // ignore
    }
    return HealthAutoSyncState(enabled: enabled ?? false);
  }

  Future<Map<String, dynamic>> syncNow({int days = 7}) async {
    if (!_isAndroidNative) {
      return const {'ok': false, 'message': 'Android 전용 기능입니다.'};
    }
    try {
      final raw = await _channel
          .invokeMethod<Object?>('syncNow', {'days': days})
          .timeout(_timeout, onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        final out = <String, dynamic>{};
        for (final entry in raw.entries) {
          if (entry.key != null) out[entry.key.toString()] = entry.value;
        }
        return out;
      }
    } on MissingPluginException {
      // ignore
    } on PlatformException catch (e) {
      return {'ok': false, 'message': e.message ?? '동기화 실패'};
    }
    return const {'ok': false, 'message': '동기화 응답이 없습니다.'};
  }

  Future<bool> openSettings() async {
    if (!_isAndroidNative) return false;
    try {
      final ok = await _channel
          .invokeMethod<bool>('openSettings')
          .timeout(const Duration(seconds: 5), onTimeout: () => false);
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<HealthConnectSnapshot> readSnapshot({int days = 14}) async {
    if (!_isAndroidNative) {
      return const HealthConnectSnapshot(
        ok: false,
        sdkStatus: 'unavailable',
        hasPermissions: false,
        grantedCount: 0,
        totalCount: 23,
        today: '',
        detectedSources: [],
        stats: {},
        dailyMetrics: [],
        workouts: [],
        message: 'Android 기기에서만 Health Connect를 읽을 수 있습니다.',
      );
    }
    try {
      final raw = await _channel
          .invokeMethod<Object?>('readSnapshot', {'days': days})
          .timeout(_timeout, onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return HealthConnectSnapshot.fromMap(raw);
      }
    } on MissingPluginException {
      // ignore
    } on PlatformException catch (e) {
      return HealthConnectSnapshot(
        ok: false,
        sdkStatus: 'available',
        hasPermissions: false,
        grantedCount: 0,
        totalCount: 23,
        today: '',
        detectedSources: const [],
        stats: const {},
        dailyMetrics: const [],
        workouts: const [],
        message: e.message ?? 'Health Connect 데이터를 불러오지 못했습니다.',
      );
    }
    return const HealthConnectSnapshot(
      ok: false,
      sdkStatus: 'unavailable',
      hasPermissions: false,
      grantedCount: 0,
      totalCount: 23,
      today: '',
      detectedSources: [],
      stats: {},
      dailyMetrics: [],
      workouts: [],
      message: 'Health Connect 응답이 없습니다.',
    );
  }
}
