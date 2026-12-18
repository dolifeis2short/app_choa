import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

class CardNotificationDeviceStatus {
  const CardNotificationDeviceStatus({
    required this.supported,
    required this.permissionGranted,
    required this.enabled,
    required this.hasToken,
    required this.endpointUrl,
    required this.includeSms,
    required this.pendingCount,
    required this.lastEventAt,
    required this.lastEventTitle,
    required this.lastEventResult,
    required this.totalSent,
  });

  static const CardNotificationDeviceStatus unsupported =
      CardNotificationDeviceStatus(
    supported: false,
    permissionGranted: false,
    enabled: false,
    hasToken: false,
    endpointUrl: 'https://fin.choa.info/api/fin/notifications/ingest',
    includeSms: false,
    pendingCount: 0,
    lastEventAt: 0,
    lastEventTitle: '',
    lastEventResult: '',
    totalSent: 0,
  );

  final bool supported;
  final bool permissionGranted;
  final bool enabled;
  final bool hasToken;
  final String endpointUrl;
  final bool includeSms;
  final int pendingCount;
  final int lastEventAt;
  final String lastEventTitle;
  final String lastEventResult;
  final int totalSent;

  factory CardNotificationDeviceStatus.fromMap(Map<Object?, Object?> map) {
    int toInt(Object? raw) {
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      return int.tryParse(raw?.toString() ?? '') ?? 0;
    }

    return CardNotificationDeviceStatus(
      supported: map['supported'] == true,
      permissionGranted: map['permissionGranted'] == true,
      enabled: map['enabled'] == true,
      hasToken: map['hasToken'] == true,
      endpointUrl: (map['endpointUrl'] ??
              'https://fin.choa.info/api/fin/notifications/ingest')
          .toString(),
      includeSms: map['includeSms'] == true,
      pendingCount: toInt(map['pendingCount']),
      lastEventAt: toInt(map['lastEventAt']),
      lastEventTitle: (map['lastEventTitle'] ?? '').toString(),
      lastEventResult: (map['lastEventResult'] ?? '').toString(),
      totalSent: toInt(map['totalSent']),
    );
  }
}

/// Native Android bridge for Hana Pay / Hana Card NotificationListenerService.
class CardNotificationBridge {
  static const MethodChannel _channel =
      MethodChannel('choa.info/card_notifications');
  static const Duration _channelTimeout = Duration(seconds: 3);

  static bool get _isAndroidNative => !kIsWeb && Platform.isAndroid;

  Future<CardNotificationDeviceStatus> getStatus() async {
    if (!_isAndroidNative) return CardNotificationDeviceStatus.unsupported;
    try {
      final raw = await _channel
          .invokeMethod<Object?>('getStatus')
          .timeout(_channelTimeout, onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return CardNotificationDeviceStatus.fromMap(raw);
      }
      return CardNotificationDeviceStatus.unsupported;
    } on MissingPluginException {
      return CardNotificationDeviceStatus.unsupported;
    } on PlatformException {
      return CardNotificationDeviceStatus.unsupported;
    }
  }

  Future<CardNotificationDeviceStatus> configure({
    bool? enabled,
    String? endpointUrl,
    String? ingestToken,
    bool? includeSms,
  }) async {
    if (!_isAndroidNative) return CardNotificationDeviceStatus.unsupported;
    try {
      final args = <String, Object?>{};
      if (enabled != null) args['enabled'] = enabled;
      if (endpointUrl != null) args['endpointUrl'] = endpointUrl;
      if (ingestToken != null) args['ingestToken'] = ingestToken;
      if (includeSms != null) args['includeSms'] = includeSms;
      final raw = await _channel
          .invokeMethod<Object?>('configure', args)
          .timeout(_channelTimeout, onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return CardNotificationDeviceStatus.fromMap(raw);
      }
      return CardNotificationDeviceStatus.unsupported;
    } on MissingPluginException {
      return CardNotificationDeviceStatus.unsupported;
    } on PlatformException {
      return CardNotificationDeviceStatus.unsupported;
    }
  }

  Future<bool> openPermissionSettings() async {
    if (!_isAndroidNative) return false;
    try {
      return (await _channel
              .invokeMethod<bool>('openPermissionSettings')
              .timeout(_channelTimeout, onTimeout: () => false)) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openAppDetailsSettings() async {
    if (!_isAndroidNative) return false;
    try {
      return (await _channel
              .invokeMethod<bool>('openAppDetailsSettings')
              .timeout(_channelTimeout, onTimeout: () => false)) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<CardNotificationDeviceStatus> flushQueue() async {
    if (!_isAndroidNative) return CardNotificationDeviceStatus.unsupported;
    try {
      final raw = await _channel
          .invokeMethod<Object?>('flushQueue')
          .timeout(const Duration(seconds: 15), onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return CardNotificationDeviceStatus.fromMap(raw);
      }
      return CardNotificationDeviceStatus.unsupported;
    } on MissingPluginException {
      return CardNotificationDeviceStatus.unsupported;
    } on PlatformException {
      return CardNotificationDeviceStatus.unsupported;
    }
  }
}
