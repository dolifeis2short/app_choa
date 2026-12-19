import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Parsed draft created from an Android Share Sheet (ACTION_SEND) intent.
class SharedDocDraft {
  const SharedDocDraft({
    required this.receivedAtMs,
    required this.title,
    required this.category,
    required this.tags,
    required this.body,
    this.primaryUrl,
    this.imageFilename,
    this.imageMimeType,
    this.imageBase64,
  });

  final int receivedAtMs;
  final String title;
  final String category;
  final List<String> tags;
  final String body;
  final String? primaryUrl;
  final String? imageFilename;
  final String? imageMimeType;
  final String? imageBase64;

  bool get hasImage =>
      imageBase64 != null &&
      imageBase64!.isNotEmpty &&
      imageFilename != null &&
      imageFilename!.isNotEmpty;

  static final RegExp _urlRegex = RegExp(r'https?://[^\s<>"\)]+');

  factory SharedDocDraft.fromMap(Map<Object?, Object?> raw) {
    final subject = (raw['subject'] ?? '').toString().trim();
    final text = (raw['text'] ?? '').toString().trim();
    final imageFilename = raw['imageFilename']?.toString().trim();
    final imageMimeType = raw['imageMimeType']?.toString().trim();
    final imageBase64 = raw['imageBase64']?.toString().trim();
    final receivedAtMs = (raw['receivedAtMs'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;

    final urlMatch = _urlRegex.firstMatch(text);
    final url = urlMatch?.group(0)?.trim();

    final now = DateTime.fromMillisecondsSinceEpoch(receivedAtMs);
    final stamp =
        '${now.month.toString().padLeft(2, '0')}.${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    String title = subject;
    if (title.isEmpty && text.isNotEmpty) {
      final nonUrlLine = text
          .split('\n')
          .map((l) => l.trim())
          .firstWhere(
            (l) => l.isNotEmpty && !_urlRegex.hasMatch(l),
            orElse: () => '',
          );
      if (nonUrlLine.isNotEmpty) {
        title = nonUrlLine.length > 80
            ? '${nonUrlLine.substring(0, 80)}…'
            : nonUrlLine;
      }
    }
    if (title.isEmpty && url != null) {
      final host = Uri.tryParse(url)?.host.replaceFirst('www.', '') ?? '';
      title = host.isNotEmpty ? '$host 스크랩 ($stamp)' : '웹 스크랩 ($stamp)';
    }
    if (title.isEmpty) {
      title = (imageBase64 != null && imageBase64.isNotEmpty)
          ? '공유 이미지 ($stamp)'
          : '공유 메모 ($stamp)';
    }

    final tags = <String>[];
    String category = '일상 · 메모';
    if (url != null) {
      category = '독서 · 스크랩';
      tags.add('스크랩');
      final lowerUrl = url.toLowerCase();
      if (lowerUrl.contains('youtube.com') || lowerUrl.contains('youtu.be')) {
        tags.add('유튜브');
      } else if (lowerUrl.contains('news.naver.com') ||
          lowerUrl.contains('news.daum.net') ||
          lowerUrl.contains('news')) {
        tags.add('뉴스');
      } else if (lowerUrl.contains('github.com')) {
        tags.add('개발');
      }
    } else if (imageBase64 != null && imageBase64.isNotEmpty) {
      tags.add('이미지');
    } else {
      tags.add('공유메모');
    }

    final bodyParts = <String>[];
    if (url != null) {
      bodyParts.add('🔗 [원본 링크]($url)');
      final remainder = text.replaceAll(url, '').trim();
      if (remainder.isNotEmpty && remainder != title) {
        bodyParts.add('');
        bodyParts.add('> ${remainder.replaceAll('\n', '\n> ')}');
      }
    } else if (text.isNotEmpty) {
      bodyParts.add(text);
    }

    return SharedDocDraft(
      receivedAtMs: receivedAtMs,
      title: title,
      category: category,
      tags: tags,
      body: bodyParts.join('\n').trim(),
      primaryUrl: url,
      imageFilename:
          (imageFilename != null && imageFilename.isNotEmpty) ? imageFilename : null,
      imageMimeType:
          (imageMimeType != null && imageMimeType.isNotEmpty) ? imageMimeType : null,
      imageBase64:
          (imageBase64 != null && imageBase64.isNotEmpty) ? imageBase64 : null,
    );
  }
}

/// Native Android Share Sheet bridge (choa.info/share).
class DocShareBridge {
  static const MethodChannel _channel = MethodChannel('choa.info/share');
  static const Duration _timeout = Duration(seconds: 3);

  static bool get _isAndroidNative => !kIsWeb && Platform.isAndroid;

  void setShareListener(void Function(SharedDocDraft draft)? onShare) {
    if (!_isAndroidNative) return;
    if (onShare == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShareReceived' &&
          call.arguments is Map<Object?, Object?>) {
        onShare(SharedDocDraft.fromMap(call.arguments as Map<Object?, Object?>));
      }
    });
  }

  Future<SharedDocDraft?> consumePendingShare() async {
    if (!_isAndroidNative) return null;
    try {
      final raw = await _channel
          .invokeMethod<Object?>('consumePendingShare')
          .timeout(_timeout, onTimeout: () => null);
      if (raw is Map<Object?, Object?>) {
        return SharedDocDraft.fromMap(raw);
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
