import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/entities/media_status.dart';

/// Synchronizes playback state and connection info with the native Android
/// home-screen AppWidget via [MethodChannel], deduplicating identical snapshots
/// so 1-second progress ticks never trigger platform channel traffic.
class WidgetSyncService {
  static const String channelName = 'com.bahadirduzcan.ytmusic/widget';

  static final WidgetSyncService instance = WidgetSyncService();

  final MethodChannel _channel;
  final bool Function() _isSupportedPlatform;

  String? _lastSignature;

  WidgetSyncService({
    MethodChannel? channel,
    bool Function()? isSupportedPlatform,
  })  : _channel = channel ?? const MethodChannel(channelName),
        _isSupportedPlatform =
            isSupportedPlatform ?? (() => !kIsWeb && Platform.isAndroid);

  /// Pushes track, playback, and server state to the Android home widget only
  /// when any displayed field actually changed.
  Future<bool> syncStatus({
    required MediaStatus? status,
    required bool isConnected,
    required String host,
    required int port,
    required String authId,
  }) async {
    if (!_isSupportedPlatform()) return false;

    final title = status?.track.title ?? '';
    final artist = status?.track.artist ?? '';
    final isPlaying = status?.state == PlaybackState.playing;
    final albumArtUrl = status?.track.albumArtUrl ?? '';

    final signature =
        '$title|$artist|$isPlaying|$isConnected|$albumArtUrl|$host|$port|$authId';
    if (signature == _lastSignature) return false;
    _lastSignature = signature;

    try {
      await _channel.invokeMethod<bool>('updateWidget', {
        'title': title,
        'artist': artist,
        'isPlaying': isPlaying,
        'isConnected': isConnected,
        'albumArtUrl': albumArtUrl,
        'host': host,
        'port': port,
        'authId': authId,
      });
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Triggers an immediate native background refresh from Pear Desktop.
  Future<bool> requestRefresh() async {
    if (!_isSupportedPlatform()) return false;
    try {
      return await _channel.invokeMethod<bool>('refreshWidget') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the native Android dialog to pin the widget onto the home screen.
  Future<bool> requestPinWidget() async {
    if (!_isSupportedPlatform()) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPinWidget') ?? false;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  void resetCache() {
    _lastSignature = null;
  }
}
