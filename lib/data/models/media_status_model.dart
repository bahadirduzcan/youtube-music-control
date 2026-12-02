import '../../domain/entities/media_status.dart';
import 'track_model.dart';

class MediaStatusModel extends MediaStatus {
  const MediaStatusModel({
    required super.track,
    required super.state,
    required super.positionMs,
  });

  factory MediaStatusModel.fromJson(Map<String, dynamic> json) {
    final dynamic rawNested =
        json['song'] ?? json['Song'] ?? json['track'] ?? json['Track'];
    final Map<String, dynamic> trackJson = rawNested is Map
        ? Map<String, dynamic>.from(rawNested)
        : json;

    final PlaybackState playbackState = _parseState(json, trackJson);
    final int positionMs = _resolvePositionMs(json, trackJson);

    return MediaStatusModel(
      track: TrackModel.fromJson(trackJson),
      state: playbackState,
      positionMs: positionMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'track': track is TrackModel
            ? (track as TrackModel).toJson()
            : {
                'title': track.title,
                'artist': track.artist,
                'album': track.album,
                'albumArtUrl': track.albumArtUrl,
                'durationMs': track.durationMs,
              },
        'state': state.name,
        'positionMs': positionMs,
      };

  static bool _toBool(dynamic value, {bool defaultValue = false}) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) return value.toLowerCase() == 'true' || value == '1';
    return defaultValue;
  }

  static PlaybackState _parseState(
    Map<String, dynamic> root,
    Map<String, dynamic> nested,
  ) {
    final isPlayingVal = root['isPlaying'] ??
        root['IsPlaying'] ??
        nested['isPlaying'] ??
        nested['IsPlaying'];
    if (isPlayingVal != null) {
      return _toBool(isPlayingVal) ? PlaybackState.playing : PlaybackState.paused;
    }

    final isPausedVal = root['isPaused'] ??
        root['IsPaused'] ??
        nested['isPaused'] ??
        nested['IsPaused'];
    if (isPausedVal != null) {
      return _toBool(isPausedVal, defaultValue: true)
          ? PlaybackState.paused
          : PlaybackState.playing;
    }

    final playbackStateStr =
        (root['state'] ?? root['State'] ?? nested['state'] ?? nested['State'])
                ?.toString()
                .toLowerCase() ??
            'stopped';
    return PlaybackState.values.firstWhere(
      (e) => e.name == playbackStateStr,
      orElse: () => PlaybackState.stopped,
    );
  }

  static int _resolvePositionMs(
    Map<String, dynamic> root,
    Map<String, dynamic> nested,
  ) {
    // Explicit millisecond fields
    final msVal = root['positionMs'] ??
        root['PositionMs'] ??
        nested['positionMs'] ??
        nested['PositionMs'];
    if (msVal is num && msVal >= 0) {
      return msVal.round();
    }

    // Pear Desktop WebSocket 'position' is always in seconds
    final posVal = root['position'] ??
        root['Position'] ??
        nested['position'] ??
        nested['Position'];
    if (posVal is num && posVal >= 0) {
      // Values > 86400 (>24h) can only be legacy millisecond payloads
      if (posVal > 86400) return posVal.round();
      return (posVal * 1000).round();
    }

    // Pear Desktop REST 'elapsedSeconds' is always in seconds
    final secVal = root['elapsedSeconds'] ??
        root['ElapsedSeconds'] ??
        nested['elapsedSeconds'] ??
        nested['ElapsedSeconds'];
    if (secVal is num && secVal >= 0) {
      return (secVal * 1000).round();
    }

    return 0;
  }
}
