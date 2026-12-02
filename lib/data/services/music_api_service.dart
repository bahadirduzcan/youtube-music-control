import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/media_status_model.dart';
import '../../domain/entities/media_status.dart';
import '../models/track_model.dart';
import '../parsers/ytm_parsers.dart';

class MusicServiceException implements Exception {
  final String message;
  MusicServiceException(this.message);

  @override
  String toString() => 'MusicServiceException: $message';
}

/// Real-time player auxiliary metadata pushed over Pear Desktop WebSocket.
class PlayerMetaUpdate {
  final double? volume;
  final bool? isMuted;
  final String? repeatMode;
  final bool? shuffle;

  const PlayerMetaUpdate({
    this.volume,
    this.isMuted,
    this.repeatMode,
    this.shuffle,
  });

  bool get isEmpty =>
      volume == null &&
      isMuted == null &&
      repeatMode == null &&
      shuffle == null;
}

class MusicApiService {
  final String host;
  final int port;
  final String authId;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  late String _baseUrl;
  late String _wsUrl;

  WebSocketChannel? _wsChannel;
  StreamSubscription? _wsSubscription;
  StreamController<MediaStatusModel>? _statusController;
  final StreamController<PlayerMetaUpdate> _metaController =
      StreamController<PlayerMetaUpdate>.broadcast();
  String? _accessToken;
  bool _noAuthMode = false;
  Future<void>? _tokenRequestFuture;
  Timer? _reconnectTimer;
  Timer? _progressTimer;
  Timer? _pollTimer;
  Timer? _trackEndRefreshTimer;
  int _reconnectAttempt = 0;
  bool _isConnecting = false;
  bool _wsReceivedFrame = false;
  bool _disposed = false;
  bool _isProgressRunning = false;
  double? _lastVolume;
  MediaStatusModel? _lastStatus;
  DateTime? _optimisticGuardUntil;
  PlaybackState? _optimisticState;

  MusicApiService({
    required this.host,
    required this.port,
    required this.authId,
    http.Client? httpClient,
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null {
    _baseUrl = 'http://$host:$port';
    _wsUrl = 'ws://$host:$port/api/v1/ws';
  }

  Map<String, String> _authHeaders() => {
        'Content-Type': 'application/json',
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
      };

  Future<void> _ensureToken() {
    if (_noAuthMode || _accessToken != null) return Future<void>.value();
    final inFlight = _tokenRequestFuture;
    if (inFlight != null) return inFlight;

    final future = _fetchToken();
    _tokenRequestFuture = future;
    future.whenComplete(() {
      if (identical(_tokenRequestFuture, future)) {
        _tokenRequestFuture = null;
      }
    }).ignore();
    return future;
  }

  Future<void> _fetchToken() async {
    final encodedAuthId = Uri.encodeComponent(authId.trim());
    final response = await _httpClient
        .post(Uri.parse('$_baseUrl/auth/$encodedAuthId'))
        .timeout(const Duration(seconds: 5));

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      final token = json is Map ? json['accessToken'] : null;
      if (token is! String || token.isEmpty) {
        throw MusicServiceException('Invalid access token');
      }

      _accessToken = token;
      return;
    }

    // Some Pear Desktop configurations run with "No authorization" where
    // /api/v1/song succeeds directly without a Bearer token.
    if (response.statusCode == 404 || response.statusCode == 405) {
      final probe = await _httpClient
          .get(Uri.parse('$_baseUrl/api/v1/song'))
          .timeout(const Duration(seconds: 3));
      if (probe.statusCode == 200 || probe.statusCode == 204) {
        _noAuthMode = true;
        return;
      }
    }

    throw MusicServiceException(
      'Failed to authenticate: ${response.statusCode}',
    );
  }

  Future<http.Response> _authorizedRequest(
    Future<http.Response> Function(Map<String, String> headers) request,
  ) async {
    await _ensureToken();
    var headers = _authHeaders();
    var response = await request(headers);

    if (response.statusCode == 401) {
      _accessToken = null;
      _noAuthMode = false;
      await _ensureToken();
      headers = _authHeaders();
      response = await request(headers);
    }

    return response;
  }

  /// Tests connectivity and auth against the configured Pear Desktop server.
  Future<({bool ok, int? latencyMs, String? error, String? trackTitle})>
      testConnection() async {
    final sw = Stopwatch()..start();
    try {
      final status = await getStatus();
      return (
        ok: true,
        latencyMs: sw.elapsedMilliseconds,
        error: null,
        trackTitle: status.track.title.isNotEmpty ? status.track.title : null,
      );
    } catch (e) {
      return (
        ok: false,
        latencyMs: null,
        error: e.toString(),
        trackTitle: null,
      );
    }
  }

  Map<String, dynamic> _decodeJsonMap(String body, String contextLabel) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    throw MusicServiceException('Invalid JSON response for $contextLabel');
  }

  /// Fetch current playback status (one-time request)
  Future<MediaStatusModel> getStatus() async {
    final response = await _authorizedRequest(
      (headers) => _httpClient.get(
        Uri.parse('$_baseUrl/api/v1/song'),
        headers: headers,
      ),
    ).timeout(const Duration(seconds: 5));

    if (response.statusCode == 200) {
      final json = _decodeJsonMap(response.body, 'status');
      return MediaStatusModel.fromJson(json);
    } else if (response.statusCode == 204) {
      return MediaStatusModel.fromJson({});
    } else {
      throw MusicServiceException(
        'Failed to fetch status: ${response.statusCode}',
      );
    }
  }

  /// Safely emit status to stream (prevents crash after dispose)
  void _emitStatus(MediaStatusModel status) {
    if (_disposed) return;
    if (status.track.durationMs > 0 &&
        status.positionMs < status.track.durationMs) {
      _trackEndRefreshTimer?.cancel();
      _trackEndRefreshTimer = null;
    }
    _lastStatus = status;
    _statusController?.add(status);
  }

  /// Refresh status from server and update the stream
  Future<void> refreshStatus() async {
    if (_disposed) return;
    try {
      final status = await getStatus();
      if (_disposed) return;
      final previousState = _lastStatus?.state;

      // Use server position if non-zero, otherwise keep local
      final int syncedPosition;
      if (status.positionMs > 0) {
        syncedPosition = status.positionMs;
      } else if (_lastStatus != null &&
          _lastStatus!.track.title == status.track.title) {
        // Same track, server returned 0 - keep local position
        syncedPosition = _lastStatus!.positionMs;
      } else {
        syncedPosition = 0;
      }

      // Respect optimistic guard during refresh — never clear early,
      // let it expire naturally to prevent stale WS messages from flipping state
      final PlaybackState effectiveState;
      if (_isOptimisticGuardActive && status.state != _optimisticState) {
        effectiveState = _optimisticState!;
      } else {
        effectiveState = status.state;
      }

      final merged = MediaStatusModel(
        track: status.track,
        state: effectiveState,
        positionMs: syncedPosition,
      );

      _emitStatus(merged);

      if (merged.state != previousState || previousState == null) {
        if (merged.state == PlaybackState.playing) {
          _startProgress();
        } else {
          _stopProgress();
        }
      }
    } catch (_) {}
  }

  /// Stream of live volume / mute / repeat / shuffle events pushed via WebSocket.
  Stream<PlayerMetaUpdate> get metaStream => _metaController.stream;

  /// Stream status updates over WebSocket
  Stream<MediaStatusModel> statusStream() {
    _statusController ??= StreamController<MediaStatusModel>.broadcast();

    _connectWebSocket();
    _startPolling();

    return _statusController!.stream;
  }

  /// Periodic poll as safety net for missed WS events
  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!_disposed) refreshStatus();
    });
  }

  Future<void> _connectWebSocket() async {
    if (_disposed) return;
    if (_isConnecting) return;
    _isConnecting = true;

    try {
      await _ensureToken();
      if (_disposed) return;

      // Cancel old subscription before replacing channel
      _wsSubscription?.cancel();
      _wsChannel?.sink.close();

      // Pear Desktop /api/v1/ws requires ?token=<JWT> query parameter when
      // authStrategy is enabled (header-only closes with 1008 Unauthorized).
      final wsUri = Uri.parse(_wsUrl).replace(
        queryParameters: _accessToken != null && _accessToken!.isNotEmpty
            ? {'token': _accessToken!}
            : null,
      );
      final channel = IOWebSocketChannel.connect(
        wsUri,
        headers: _authHeaders(),
        connectTimeout: const Duration(seconds: 10),
      );
      _wsChannel = channel;
      _wsReceivedFrame = false;

      // Fetch status from API on (re)connect
      try {
        final freshStatus = await getStatus();
        if (_disposed) return;
        _reconnectAttempt = 0;
        final previousState = _lastStatus?.state;

        // Use server position if non-zero, otherwise keep local for same track
        final int syncedPosition;
        if (freshStatus.positionMs > 0) {
          syncedPosition = freshStatus.positionMs;
        } else if (_lastStatus != null &&
            _lastStatus!.track.title == freshStatus.track.title) {
          syncedPosition = _lastStatus!.positionMs;
        } else {
          syncedPosition = 0;
        }

        // Respect optimistic guard on (re)connect fetch too
        final PlaybackState effectiveState;
        if (_isOptimisticGuardActive && freshStatus.state != _optimisticState) {
          effectiveState = _optimisticState!;
        } else {
          effectiveState = freshStatus.state;
        }

        final merged = MediaStatusModel(
          track: freshStatus.track,
          state: effectiveState,
          positionMs: syncedPosition,
        );
        _emitStatus(merged);

        // Timer'ı sadece state değiştiyse veya ilk bağlantıysa yönet
        if (merged.state != previousState || previousState == null) {
          if (merged.state == PlaybackState.playing) {
            _startProgress();
          } else {
            _stopProgress();
          }
        }
      } catch (e) {
        // Ignore fetch errors, WS will provide updates
      }

      _isConnecting = false;

      _wsSubscription = channel.stream.listen(
        (message) {
          if (!identical(_wsChannel, channel)) return;
          _wsReceivedFrame = true;
          _reconnectAttempt = 0;
          try {
            final String payload =
                message is String ? message : utf8.decode(message as List<int>);
            final json = jsonDecode(payload) as Map<String, dynamic>;
            _handleIncoming(json);
          } catch (e) {
            // Silent catch for malformed messages
          }
        },
        onError: (error) {
          if (!identical(_wsChannel, channel)) return;
          if (!_disposed) _statusController?.addError(error);
          _scheduleReconnect();
        },
        onDone: () {
          if (!identical(_wsChannel, channel)) return;
          final closeCode = channel.closeCode;
          // Clear cached JWT when server rejects the WebSocket (e.g. 1008 Unauthorized
          // after a Pear Desktop restart) or closes before delivering any frame.
          if (closeCode == 1008 ||
              closeCode == 4001 ||
              closeCode == 4003 ||
              (!_wsReceivedFrame && _accessToken != null)) {
            _accessToken = null;
            _noAuthMode = false;
          }
          _scheduleReconnect();
        },
      );
    } catch (e) {
      _isConnecting = false;
      if (!_disposed) _statusController?.addError(e);
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _wsChannel = null;
    _reconnectTimer?.cancel();

    final delaySeconds = (2 << _reconnectAttempt).clamp(2, 30);
    _reconnectAttempt = (_reconnectAttempt + 1).clamp(0, 6);

    _reconnectTimer = Timer(
      Duration(seconds: delaySeconds),
      () async {
        try {
          await _connectWebSocket();
        } catch (_) {
          // Swallow reconnect errors to avoid crashing the app.
        }
      },
    );
  }

  /// Whether we are within the optimistic guard window
  bool get _isOptimisticGuardActive =>
      _optimisticGuardUntil != null &&
      _optimisticState != null &&
      DateTime.now().isBefore(_optimisticGuardUntil!);

  void _emitMetaFromJson(Map<String, dynamic> json) {
    if (_disposed) return;
    final volRaw = json['volume'];
    final double? volume =
        volRaw is num ? volRaw.toDouble().clamp(0.0, 100.0) : null;
    if (volume != null) {
      _lastVolume = volume;
    }

    final mutedRaw = json['muted'] ?? json['isMuted'];
    final bool? isMuted = mutedRaw is bool ? mutedRaw : null;

    final repeatRaw = json['repeat'] ?? json['mode'];
    final String? repeatMode = repeatRaw is String ? repeatRaw : null;

    final shuffleRaw = json['shuffle'];
    final bool? shuffle = shuffleRaw is bool ? shuffleRaw : null;

    final update = PlayerMetaUpdate(
      volume: volume,
      isMuted: isMuted,
      repeatMode: repeatMode,
      shuffle: shuffle,
    );
    if (!update.isEmpty) {
      _metaController.add(update);
    }
  }

  void _handleIncoming(Map<String, dynamic> json) {
    final String? eventType = json['type'] as String?;

    // Sync auxiliary live fields from PLAYER_INFO, VOLUME_CHANGED, REPEAT_CHANGED, SHUFFLE_CHANGED.
    _emitMetaFromJson(json);
    if (eventType == 'VOLUME_CHANGED' ||
        eventType == 'REPEAT_CHANGED' ||
        eventType == 'SHUFFLE_CHANGED') {
      return;
    }

    // POSITION_CHANGED updates only elapsed time on the current track.
    if (eventType == 'POSITION_CHANGED') {
      final current = _lastStatus;
      if (current == null) return;
      final incoming = MediaStatusModel.fromJson(json);
      _emitStatus(MediaStatusModel(
        track: current.track,
        state: current.state,
        positionMs: incoming.positionMs,
      ));
      return;
    }

    // PLAYER_STATE_CHANGED only has isPlaying + position (no track info)
    // VIDEO_CHANGED has full track info but often no state field
    final isStateChangeOnly = eventType == 'PLAYER_STATE_CHANGED';
    final isVideoChanged = eventType == 'VIDEO_CHANGED';

    final incoming = MediaStatusModel.fromJson(json);
    final nestedSong = json['song'] is Map<String, dynamic>
        ? json['song'] as Map<String, dynamic>
        : null;

    // Check if the raw JSON (or nested song object) contains an explicit state field
    final hasExplicitState = json.containsKey('isPlaying') ||
        json.containsKey('IsPlaying') ||
        json.containsKey('isPaused') ||
        json.containsKey('IsPaused') ||
        json.containsKey('state') ||
        json.containsKey('State') ||
        (nestedSong != null &&
            (nestedSong.containsKey('isPaused') ||
                nestedSong.containsKey('isPlaying')));

    // Check if YTM is closed (no track info)
    final hasValidTrack = incoming.track.title.isNotEmpty ||
        incoming.track.artist.isNotEmpty ||
        incoming.track.durationMs > 0;

    // Only use incoming state if the event actually has a state field.
    // Otherwise preserve last known state (prevents defaulting to 'stopped').
    final effectiveIncomingState = hasExplicitState
        ? incoming.state
        : (_lastStatus?.state ?? incoming.state);

    MediaStatusModel merged;
    if (!hasValidTrack && _lastStatus != null && isStateChangeOnly) {
      // State change only - preserve track info from last status
      final hasPosition = json.containsKey('position');
      merged = MediaStatusModel(
        track: _lastStatus!.track,
        state: effectiveIncomingState,
        positionMs: hasPosition ? incoming.positionMs : _lastStatus!.positionMs,
      );
    } else if (!hasValidTrack && _lastStatus != null) {
      // No track info and not a state-change event - preserve last track
      merged = MediaStatusModel(
        track: _lastStatus!.track,
        state: effectiveIncomingState,
        positionMs: _lastStatus!.positionMs,
      );
    } else if (!hasValidTrack) {
      // No track info and no previous status - skip emitting
      return;
    } else {
      merged = _mergeStatus(incoming, json);
    }

    // VIDEO_CHANGED without explicit state means a new track started playing.
    // Set state to playing AND activate guard to block transitional
    // PLAYER_STATE_CHANGED {isPlaying: false} events that the server sends
    // briefly during track transitions.
    if (isVideoChanged && !hasExplicitState) {
      merged = MediaStatusModel(
        track: merged.track,
        state: PlaybackState.playing,
        positionMs: merged.positionMs,
      );
      _optimisticState = PlaybackState.playing;
      _optimisticGuardUntil = DateTime.now().add(const Duration(seconds: 3));
    }

    // Guard: After play/pause or track change, ignore contradicting state from WebSocket
    // for the full guard window. Never clear early — a single "confirmation"
    // doesn't guarantee no more stale messages are in flight.
    if (_isOptimisticGuardActive && merged.state != _optimisticState) {
      merged = MediaStatusModel(
        track: merged.track,
        state: _optimisticState!,
        positionMs: merged.positionMs,
      );
    }

    _emitStatus(merged);

    // Manage progress timer: restart if playing with valid duration, stop otherwise
    if (merged.state == PlaybackState.playing && merged.track.durationMs > 0) {
      _startProgress();
    } else if (merged.state != PlaybackState.playing) {
      _stopProgress();
    }
  }

  MediaStatusModel _mergeStatus(
    MediaStatusModel incoming,
    Map<String, dynamic> raw,
  ) {
    if (_lastStatus == null) return incoming;

    final last = _lastStatus!;
    final nestedSong = raw['song'] is Map<String, dynamic>
        ? raw['song'] as Map<String, dynamic>
        : null;
    final hasState = raw.containsKey('isPlaying') ||
        raw.containsKey('IsPlaying') ||
        raw.containsKey('isPaused') ||
        raw.containsKey('IsPaused') ||
        raw.containsKey('state') ||
        raw.containsKey('State') ||
        (nestedSong != null &&
            (nestedSong.containsKey('isPaused') ||
                nestedSong.containsKey('isPlaying')));
    final hasPosition = raw.containsKey('position') ||
        raw.containsKey('Position') ||
        raw.containsKey('positionMs') ||
        raw.containsKey('PositionMs') ||
        raw.containsKey('elapsedSeconds') ||
        raw.containsKey('ElapsedSeconds') ||
        (nestedSong != null &&
            (nestedSong.containsKey('elapsedSeconds') ||
                nestedSong.containsKey('position') ||
                nestedSong.containsKey('positionMs')));

    final sameTrack = (incoming.track.videoId != null &&
            last.track.videoId != null &&
            incoming.track.videoId == last.track.videoId) ||
        (incoming.track.title.isNotEmpty &&
            incoming.track.title == last.track.title &&
            (incoming.track.artist.isEmpty ||
                incoming.track.artist == last.track.artist)) ||
        (incoming.track.title.isEmpty && incoming.track.videoId == null);

    final mergedTrack = sameTrack
        ? TrackModel(
            title: incoming.track.title.isNotEmpty
                ? incoming.track.title
                : last.track.title,
            artist: incoming.track.artist.isNotEmpty
                ? incoming.track.artist
                : last.track.artist,
            album: incoming.track.album.isNotEmpty
                ? incoming.track.album
                : last.track.album,
            albumArtUrl: incoming.track.albumArtUrl ?? last.track.albumArtUrl,
            durationMs: incoming.track.durationMs > 0
                ? incoming.track.durationMs
                : last.track.durationMs,
            videoId: incoming.track.videoId ?? last.track.videoId,
            url: incoming.track.url ?? last.track.url,
          )
        : incoming.track;

    final mergedState = hasState ? incoming.state : last.state;
    final mergedPosition =
        hasPosition ? incoming.positionMs : (sameTrack ? last.positionMs : 0);

    return MediaStatusModel(
      track: mergedTrack,
      state: mergedState,
      positionMs: mergedPosition,
    );
  }

  void _startProgress() {
    // Zaten çalışıyorsa tekrar başlatma — timer leak'in ana sebebi buydu
    if (_isProgressRunning) return;

    _stopProgress();
    _isProgressRunning = true;

    _progressTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _doProgressTick(),
    );
  }

  void _doProgressTick() {
    if (_disposed) {
      _stopProgress();
      return;
    }
    final current = _lastStatus;
    if (current == null || current.state != PlaybackState.playing) {
      _stopProgress();
      return;
    }

    final nextPosition = current.positionMs + 1000;
    final duration = current.track.durationMs;

    // Duration bilinmiyorsa (0) timer'ı durdur, süre sınırsız artmasın
    if (duration <= 0) {
      _stopProgress();
      return;
    }

    // Şarkı süresine ulaştıysa artık artırma ve olası kaçan VIDEO_CHANGED için kısa refresh planla
    if (nextPosition >= duration) {
      _emitStatus(MediaStatusModel(
        track: current.track,
        state: current.state,
        positionMs: duration,
      ));
      _stopProgress();
      _trackEndRefreshTimer?.cancel();
      _trackEndRefreshTimer = Timer(const Duration(milliseconds: 1200), () {
        if (!_disposed) refreshStatus();
      });
      return;
    }

    _emitStatus(MediaStatusModel(
      track: current.track,
      state: current.state,
      positionMs: nextPosition,
    ));
  }

  void _stopProgress() {
    _progressTimer?.cancel();
    _progressTimer = null;
    _isProgressRunning = false;
  }

  /// Send a control command (play, pause, next, prev, stop)
  Future<void> sendControl(String action) async {
    final beforeTrackKey = _lastStatus == null
        ? null
        : '${_lastStatus!.track.videoId ?? _lastStatus!.track.title}_${_lastStatus!.track.artist}';

    switch (action) {
      case 'previous':
        _optimisticGuardUntil = null;
        _optimisticState = null;
        await _post('/api/v1/previous');
        break;
      case 'next':
        _optimisticGuardUntil = null;
        _optimisticState = null;
        await _post('/api/v1/next');
        break;
      case 'play':
        _applyLocalPlaybackState(PlaybackState.playing);
        await _post('/api/v1/play');
        break;
      case 'pause':
        _applyLocalPlaybackState(PlaybackState.paused);
        await _post('/api/v1/pause');
        break;
      case 'togglePlay':
        final currentState = _lastStatus?.state;
        final toggledState = currentState == PlaybackState.playing
            ? PlaybackState.paused
            : PlaybackState.playing;
        _applyLocalPlaybackState(toggledState);
        await _post('/api/v1/toggle-play');
        break;
      case 'toggleMute':
        await _post('/api/v1/toggle-mute');
        return;
      case 'volumeUp':
        await _changeVolumeBy(1);
        return;
      case 'volumeDown':
        await _changeVolumeBy(-1);
        return;
      default:
        throw MusicServiceException('Unsupported action: $action');
    }

    // Fetch status after playback/track actions to sync state + position.
    try {
      final isTrackChange = action == 'previous' || action == 'next';
      final isPlayPause =
          action == 'play' || action == 'pause' || action == 'togglePlay';
      await Future.delayed(Duration(milliseconds: isTrackChange ? 350 : 250));
      if (_disposed) return;

      // If WebSocket already delivered the new track during the short wait,
      // skip the redundant HTTP /api/v1/song round-trip.
      if (isTrackChange && beforeTrackKey != null && _lastStatus != null) {
        final afterTrackKey =
            '${_lastStatus!.track.videoId ?? _lastStatus!.track.title}_${_lastStatus!.track.artist}';
        if (afterTrackKey != beforeTrackKey) return;
      }

      final status = await getStatus();
      if (_disposed) return;

      // For track changes, always use server position (new song).
      // For play/pause, use server position if non-zero, otherwise keep local.
      final int syncedPosition;
      if (isTrackChange) {
        syncedPosition = status.positionMs;
      } else if (status.positionMs > 0) {
        syncedPosition = status.positionMs;
      } else if (_lastStatus != null) {
        syncedPosition = _lastStatus!.positionMs;
      } else {
        syncedPosition = 0;
      }

      // For play/pause: respect guard, never clear early
      final PlaybackState effectiveState;
      if (isPlayPause && _isOptimisticGuardActive && status.state != _optimisticState) {
        effectiveState = _optimisticState!;
      } else {
        effectiveState = status.state;
      }

      final previousState = _lastStatus?.state;
      final merged = MediaStatusModel(
        track: status.track,
        state: effectiveState,
        positionMs: syncedPosition,
      );
      _emitStatus(merged);

      if (merged.state != previousState || previousState == null) {
        if (merged.state == PlaybackState.playing) {
          _startProgress();
        } else {
          _stopProgress();
        }
      }
    } catch (_) {
      // Ignore fetch errors, WS will eventually provide updates
    }
  }

  void _applyLocalPlaybackState(PlaybackState newState) {
    final current = _lastStatus;
    if (current == null) return;

    final previousState = current.state;

    // Set optimistic guard to prevent WebSocket from overriding this state
    _optimisticState = newState;
    _optimisticGuardUntil = DateTime.now().add(const Duration(seconds: 3));

    _emitStatus(MediaStatusModel(
      track: current.track,
      state: newState,
      positionMs: current.positionMs,
    ));

    // Timer'ı sadece state gerçekten değiştiyse yönet
    if (newState != previousState) {
      if (newState == PlaybackState.playing) {
        _startProgress();
      } else {
        _stopProgress();
      }
    }
  }

  Future<void> _post(String path, {Map<String, dynamic>? body}) async {
    final response = await _authorizedRequest(
      (headers) => _httpClient.post(
        Uri.parse('$_baseUrl$path'),
        headers: headers,
        body: body == null ? null : jsonEncode(body),
      ),
    ).timeout(const Duration(seconds: 5));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MusicServiceException(
        'Request failed: ${response.statusCode}',
      );
    }
  }

  Future<void> _setVolume(double volume) async {
    final rounded = volume.round().clamp(0, 100);
    await _post('/api/v1/volume', body: {'volume': rounded});
    _lastVolume = rounded.toDouble();
  }

  Future<void> _changeVolumeBy(double delta) async {
    final current = _lastVolume ?? 25;
    final next = (current + delta).clamp(0, 100);
    await _setVolume(next.toDouble());
  }

  Future<void> setVolume(double volume) async {
    await _setVolume(volume.clamp(0, 100).toDouble());
  }

  /// Sets volume and verifies via GET /api/v1/volume whether the server
  /// actually applied the change (some Pear Desktop builds accept POST 204
  /// as a no-op depending on the active YouTube Music player state).
  Future<({bool applied, double actualVolume, bool isMuted})>
      setVolumeVerified(double targetVolume) async {
    final target = targetVolume.round().clamp(0, 100).toDouble();
    final before = await getVolume();
    await _setVolume(target);
    await Future.delayed(const Duration(milliseconds: 300));
    final after = await getVolume();
    if (after == null) {
      return (applied: true, actualVolume: target, isMuted: false);
    }
    final changedOrMatched =
        (after.volume - target).abs() <= 2 ||
            (before != null && (after.volume - before.volume).abs() >= 1);
    return (
      applied: changedOrMatched,
      actualVolume: after.volume,
      isMuted: after.isMuted,
    );
  }

  /// Toggles mute and verifies via GET /api/v1/volume whether the server
  /// actually applied the change.
  Future<({bool applied, double actualVolume, bool isMuted})>
      toggleMuteVerified() async {
    final before = await getVolume();
    await _post('/api/v1/toggle-mute');
    await Future.delayed(const Duration(milliseconds: 300));
    final after = await getVolume();
    if (after == null) {
      final fallbackMuted = !(before?.isMuted ?? false);
      return (
        applied: true,
        actualVolume: before?.volume ?? _lastVolume ?? 25,
        isMuted: fallbackMuted,
      );
    }
    final applied = before == null || after.isMuted != before.isMuted;
    return (
      applied: applied,
      actualVolume: after.volume,
      isMuted: after.isMuted,
    );
  }

  /// Get current volume state from the server (0-100) and mute state.
  /// Also caches the value locally so volumeUp/volumeDown operate from the
  /// real player volume instead of a hardcoded default.
  Future<({double volume, bool isMuted})?> getVolume() async {
    try {
      final response = await _authorizedRequest(
        (headers) => _httpClient.get(
          Uri.parse('$_baseUrl/api/v1/volume'),
          headers: headers,
        ),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        final v = (json['state'] as num?)?.toDouble();
        if (v != null) {
          _lastVolume = v;
          return (
            volume: v.clamp(0, 100).toDouble(),
            isMuted: json['isMuted'] == true,
          );
        }
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// Seek to specific position in milliseconds
  Future<void> seekTo(int positionMs) async {
    final current = _lastStatus;
    final maxMs = current?.track.durationMs ?? 0;
    final clampedMs = maxMs > 0
        ? positionMs.clamp(0, maxMs)
        : (positionMs < 0 ? 0 : positionMs);
    final seconds = (clampedMs / 1000).round();

    await _post('/api/v1/seek-to', body: {'seconds': seconds});

    // Update local status immediately for better UX
    if (current != null) {
      _emitStatus(MediaStatusModel(
        track: current.track,
        state: current.state,
        positionMs: clampedMs,
      ));
    }
  }

  /// Like the current song
  Future<void> like() async {
    await _post('/api/v1/like');
  }

  /// Dislike the current song
  Future<void> dislike() async {
    await _post('/api/v1/dislike');
  }

  /// Get like state of current song
  /// Returns 'LIKE', 'DISLIKE', 'INDIFFERENT', or null
  Future<String?> getLikeState() async {
    try {
      final response = await _authorizedRequest(
        (headers) => _httpClient.get(
          Uri.parse('$_baseUrl/api/v1/like-state'),
          headers: headers,
        ),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        return json['state'] as String?;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// Get current queue (raw map)
  Future<Map<String, dynamic>?> getQueue() async {
    final response = await _authorizedRequest(
      (headers) => _httpClient.get(
        Uri.parse('$_baseUrl/api/v1/queue'),
        headers: headers,
      ),
    ).timeout(const Duration(seconds: 5));

    if (response.statusCode == 200) {
      return _decodeJsonMap(response.body, 'queue');
    } else if (response.statusCode == 204) {
      return null;
    }
    throw MusicServiceException('Failed to fetch queue: ${response.statusCode}');
  }

  /// Fetches and parses `/api/v1/queue` off the UI thread for smooth scrolling.
  Future<List<QueueTrackItem>> getQueueItems() async {
    final response = await _authorizedRequest(
      (headers) => _httpClient.get(
        Uri.parse('$_baseUrl/api/v1/queue'),
        headers: headers,
      ),
    ).timeout(const Duration(seconds: 5));

    if (response.statusCode == 200) {
      return parseQueueBodyAsync(response.body);
    } else if (response.statusCode == 204) {
      return const [];
    }
    throw MusicServiceException('Failed to fetch queue: ${response.statusCode}');
  }

  /// Get queue info (detailed queue information)
  Future<Map<String, dynamic>?> getQueueInfo() async {
    try {
      final response = await _authorizedRequest(
        (headers) => _httpClient.get(
          Uri.parse('$_baseUrl/api/v1/queue-info'),
          headers: headers,
        ),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else if (response.statusCode == 204) {
        return null;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// Toggle shuffle
  Future<void> toggleShuffle() async {
    await _post('/api/v1/shuffle');
  }

  /// Get shuffle state
  Future<bool?> getShuffleState() async {
    try {
      final response = await _authorizedRequest(
        (headers) => _httpClient.get(
          Uri.parse('$_baseUrl/api/v1/shuffle'),
          headers: headers,
        ),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        return json['state'] as bool?;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// Go forward by seconds
  Future<void> goForward(int seconds) async {
    await _post('/api/v1/go-forward', body: {'seconds': seconds});
    final current = _lastStatus;
    if (current != null) {
      final maxMs = current.track.durationMs;
      final nextMs = current.positionMs + seconds * 1000;
      final clamped = maxMs > 0 ? nextMs.clamp(0, maxMs) : nextMs;
      _emitStatus(MediaStatusModel(
        track: current.track,
        state: current.state,
        positionMs: clamped,
      ));
    }
  }

  /// Go back by seconds
  Future<void> goBack(int seconds) async {
    await _post('/api/v1/go-back', body: {'seconds': seconds});
    final current = _lastStatus;
    if (current != null) {
      final nextMs = (current.positionMs - seconds * 1000);
      final clamped = nextMs < 0 ? 0 : nextMs;
      _emitStatus(MediaStatusModel(
        track: current.track,
        state: current.state,
        positionMs: clamped,
      ));
    }
  }

  /// Search for music (raw map)
  Future<Map<String, dynamic>> search(String query,
      {String? params, String? continuation}) async {
    final body = <String, dynamic>{'query': query};
    if (params != null) body['params'] = params;
    if (continuation != null) body['continuation'] = continuation;

    final response = await _authorizedRequest(
      (headers) => _httpClient.post(
        Uri.parse('$_baseUrl/api/v1/search'),
        headers: headers,
        body: jsonEncode(body),
      ),
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      return _decodeJsonMap(response.body, 'search');
    } else {
      throw MusicServiceException(
        'Search failed: ${response.statusCode}',
      );
    }
  }

  /// Searches and parses Innertube JSON off the UI thread in a background isolate.
  Future<List<SearchTrackItem>> searchTracks(String query,
      {String? params, String? continuation}) async {
    final body = <String, dynamic>{'query': query};
    if (params != null) body['params'] = params;
    if (continuation != null) body['continuation'] = continuation;

    final response = await _authorizedRequest(
      (headers) => _httpClient.post(
        Uri.parse('$_baseUrl/api/v1/search'),
        headers: headers,
        body: jsonEncode(body),
      ),
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      return parseSearchBodyAsync(response.body);
    } else {
      throw MusicServiceException(
        'Search failed: ${response.statusCode}',
      );
    }
  }

  /// Add a video to the queue
  Future<void> addToQueue(String videoId,
      {String insertPosition = 'INSERT_AT_END'}) async {
    await _post('/api/v1/queue',
        body: {'videoId': videoId, 'insertPosition': insertPosition});
  }

  /// Extracts ordered `(videoId, selected)` info from a Pear Desktop queue map.
  ({List<String?> videoIds, int selectedIndex}) _extractQueueSnapshot(
    Map<String, dynamic>? queue,
  ) {
    final videoIds = <String?>[];
    int selectedIndex = -1;
    if (queue == null || queue['items'] is! List) {
      return (videoIds: videoIds, selectedIndex: selectedIndex);
    }

    final items = queue['items'] as List;
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      String? vid;
      bool isSelected = false;
      if (item is Map) {
        final wrapperRenderer = item['playlistPanelVideoWrapperRenderer'];
        final primaryRenderer = (wrapperRenderer is Map &&
                wrapperRenderer['primaryRenderer'] is Map)
            ? (wrapperRenderer['primaryRenderer']
                as Map)['playlistPanelVideoRenderer']
            : null;
        final renderer = item['playlistPanelVideoRenderer'] ?? primaryRenderer;
        if (renderer is Map) {
          vid = renderer['videoId']?.toString();
          isSelected = renderer['selected'] == true;
        }
      }
      videoIds.add(vid);
      if (isSelected) selectedIndex = i;
    }
    return (videoIds: videoIds, selectedIndex: selectedIndex);
  }

  /// Play a video immediately by verifying its actual queue index before jumping.
  Future<void> playNow(
    String videoId, {
    Duration pollInterval = const Duration(milliseconds: 110),
    Duration pollTimeout = const Duration(milliseconds: 4000),
  }) async {
    _optimisticGuardUntil = null;
    _optimisticState = null;

    // 1. Read current queue snapshot before inserting
    Map<String, dynamic>? beforeQueue;
    try {
      beforeQueue = await getQueue();
    } catch (_) {}
    final beforeSnap = _extractQueueSnapshot(beforeQueue);

    // If the requested track is ALREADY in the queue, jump directly without
    // creating duplicates or waiting for async insertion.
    final existingIndex = beforeSnap.videoIds.indexOf(videoId);
    if (existingIndex >= 0) {
      if (existingIndex == beforeSnap.selectedIndex) {
        await _post('/api/v1/play');
        await refreshStatus();
      } else {
        await setQueueIndex(existingIndex);
        await _syncAndEnsurePlayingAfterSwitch();
      }
      return;
    }

    // 2. Insert right after current track (or at end if queue is empty)
    final insertPosition = beforeSnap.videoIds.isEmpty
        ? 'INSERT_AT_END'
        : 'INSERT_AFTER_CURRENT_VIDEO';
    await addToQueue(videoId, insertPosition: insertPosition);

    // 3. Poll GET /api/v1/queue until the new videoId actually appears.
    //    Pear Desktop returns HTTP 204 immediately (~1ms) while inserting
    //    into YouTube Music's queue asynchronously (~400-1200ms).
    int? targetIndex;
    final deadline = DateTime.now().add(pollTimeout);
    while (DateTime.now().isBefore(deadline) && !_disposed) {
      await Future.delayed(pollInterval);
      if (_disposed) return;

      Map<String, dynamic>? queue;
      try {
        queue = await getQueue();
      } catch (_) {
        continue;
      }
      final snap = _extractQueueSnapshot(queue);
      final expectedAfter = snap.selectedIndex >= 0
          ? snap.selectedIndex + 1
          : (beforeSnap.selectedIndex >= 0 ? beforeSnap.selectedIndex + 1 : 0);

      if (expectedAfter >= 0 &&
          expectedAfter < snap.videoIds.length &&
          snap.videoIds[expectedAfter] == videoId) {
        targetIndex = expectedAfter;
        break;
      }

      // Fallback: find videoId anywhere in the updated queue (closest to expectedAfter)
      final matches = <int>[];
      for (int i = 0; i < snap.videoIds.length; i++) {
        if (snap.videoIds[i] == videoId) {
          matches.add(i);
        }
      }
      if (matches.isNotEmpty) {
        matches.sort(
          (a, b) => (a - expectedAfter).abs().compareTo((b - expectedAfter).abs()),
        );
        targetIndex = matches.first;
        break;
      }
    }

    if (targetIndex == null) {
      throw MusicServiceException(
        'Track was queued but did not appear in queue in time',
      );
    }

    // 4. Jump to the verified queue index & sync/ensure playback in one round-trip
    await setQueueIndex(targetIndex);
    await _syncAndEnsurePlayingAfterSwitch();
  }

  /// Single-round-trip sync + play guarantee after switching queue index.
  Future<void> _syncAndEnsurePlayingAfterSwitch() async {
    _optimisticState = PlaybackState.playing;
    _optimisticGuardUntil = DateTime.now().add(const Duration(seconds: 2));
    await Future.delayed(const Duration(milliseconds: 260));
    if (_disposed) return;
    try {
      final status = await getStatus();
      if (_disposed) return;
      if (status.state != PlaybackState.playing) {
        await _post('/api/v1/play');
      }
      final merged = MediaStatusModel(
        track: status.track,
        state: PlaybackState.playing,
        positionMs: status.positionMs,
      );
      _emitStatus(merged);
      if (merged.track.durationMs > 0) {
        _startProgress();
      }
    } catch (_) {}
  }

  /// Set queue index to play a specific position in the queue
  Future<void> setQueueIndex(int index) async {
    final response = await _authorizedRequest(
      (headers) => _httpClient.patch(
        Uri.parse('$_baseUrl/api/v1/queue'),
        headers: headers,
        body: jsonEncode({'index': index}),
      ),
    ).timeout(const Duration(seconds: 5));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MusicServiceException(
        'Failed to set queue index: ${response.statusCode}',
      );
    }
  }

  /// Get repeat mode ('NONE', 'ALL', 'ONE', or null)
  Future<String?> getRepeatMode() async {
    try {
      final response = await _authorizedRequest(
        (headers) => _httpClient.get(
          Uri.parse('$_baseUrl/api/v1/repeat-mode'),
          headers: headers,
        ),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        return json['mode'] as String?;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Cycle repeat mode (NONE -> ALL -> ONE -> NONE)
  Future<void> switchRepeat({int iteration = 1}) async {
    await _post('/api/v1/switch-repeat', body: {'iteration': iteration});
  }

  /// Remove a song from the queue at [index]
  Future<void> removeFromQueue(int index) async {
    final response = await _authorizedRequest(
      (headers) => _httpClient.delete(
        Uri.parse('$_baseUrl/api/v1/queue/$index'),
        headers: headers,
      ),
    ).timeout(const Duration(seconds: 5));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MusicServiceException(
        'Failed to remove queue item: ${response.statusCode}',
      );
    }
  }

  /// Cleanup WebSocket connection and HTTP client
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();
    _trackEndRefreshTimer?.cancel();
    _stopProgress();
    _wsSubscription?.cancel();
    _wsChannel?.sink.close();
    _statusController?.close();
    _metaController.close();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }
}
