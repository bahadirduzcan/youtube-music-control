import 'dart:convert';
import 'dart:io';

import 'package:controlapp/data/models/media_status_model.dart';
import 'package:controlapp/data/services/music_api_service.dart';
import 'package:controlapp/domain/entities/media_status.dart';
import 'package:controlapp/domain/entities/track.dart';
import 'package:controlapp/presentation/utils/share_helper.dart';
import 'package:controlapp/presentation/utils/validators.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MusicApiService', () {
    test('seekTo clamps negative positionMs safely when track duration is 0',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      int? receivedSeconds;

      server.listen((req) async {
        if (req.uri.path == '/auth/testuser') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'accessToken': 'tok-123'}));
        } else if (req.uri.path == '/api/v1/seek-to') {
          final body = await utf8.decoder.bind(req).join();
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          receivedSeconds = decoded['seconds'] as int?;
          req.response.statusCode = HttpStatus.noContent;
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'testuser',
      );
      addTearDown(api.dispose);

      await expectLater(api.seekTo(-500), completes);
      expect(receivedSeconds, 0);
    });

    test('falls back to no-auth mode when /auth returns 404 and /song returns 200',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((req) async {
        if (req.uri.path.startsWith('/auth/')) {
          req.response.statusCode = HttpStatus.notFound;
        } else if (req.uri.path == '/api/v1/song') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'title': 'Starboy',
              'artist': 'The Weeknd',
              'songDuration': 230,
              'elapsedSeconds': 42,
              'isPaused': false,
            }));
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );
      addTearDown(api.dispose);

      final result = await api.testConnection();
      expect(result.ok, isTrue);
      expect(result.trackTitle, 'Starboy');
      expect(result.latencyMs, isNotNull);
    });

    test('setQueueIndex throws MusicServiceException on non-2xx response',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((req) async {
        if (req.uri.path.startsWith('/auth/')) {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'accessToken': 'tok'}));
        } else if (req.uri.path == '/api/v1/queue') {
          req.response.statusCode = HttpStatus.internalServerError;
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );
      addTearDown(api.dispose);

      await expectLater(
        api.setQueueIndex(2),
        throwsA(isA<MusicServiceException>()),
      );
    });

    test('WebSocket authenticates with ?token= and streams PLAYER_INFO + REPEAT_CHANGED',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      String? receivedWsToken;

      server.listen((req) async {
        if (req.uri.path == '/auth/bahadir') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'accessToken': 'jwt-secret-token'}));
          await req.response.close();
        } else if (req.uri.path == '/api/v1/ws') {
          receivedWsToken = req.uri.queryParameters['token'];
          final ws = await WebSocketTransformer.upgrade(req);
          if (receivedWsToken != 'jwt-secret-token') {
            await ws.close(1008, 'Unauthorized');
            return;
          }
          ws.add(jsonEncode({
            'type': 'PLAYER_INFO',
            'song': {
              'title': 'Around the World',
              'artist': 'Daft Punk',
              'songDuration': 429,
              'elapsedSeconds': 120,
              'isPaused': false,
            },
            'isPlaying': true,
            'position': 120,
            'volume': 45,
            'muted': false,
            'repeat': 'ALL',
            'shuffle': true,
          }));
          ws.add(jsonEncode({
            'type': 'REPEAT_CHANGED',
            'repeat': 'ONE',
          }));
        } else if (req.uri.path == '/api/v1/song') {
          req.response.statusCode = HttpStatus.noContent;
          await req.response.close();
        } else {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        }
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );
      addTearDown(api.dispose);

      final metaEvents = <PlayerMetaUpdate>[];
      final metaSub = api.metaStream.listen(metaEvents.add);
      addTearDown(metaSub.cancel);

      final firstSong = await api.statusStream().firstWhere(
            (s) => s.track.title == 'Around the World',
          );
      await Future.delayed(const Duration(milliseconds: 100));

      expect(receivedWsToken, 'jwt-secret-token');
      expect(firstSong.track.artist, 'Daft Punk');
      expect(firstSong.state, PlaybackState.playing);
      expect(metaEvents.any((m) => m.volume == 45 && m.shuffle == true), isTrue);
      expect(metaEvents.any((m) => m.repeatMode == 'ONE'), isTrue);
    });

    test('setVolumeVerified detects no-op server volume response honestly',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((req) async {
        if (req.uri.path.startsWith('/auth/')) {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'accessToken': 'tok'}));
        } else if (req.uri.path == '/api/v1/volume' && req.method == 'GET') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'state': 11, 'isMuted': false}));
        } else if (req.uri.path == '/api/v1/volume' && req.method == 'POST') {
          req.response.statusCode = HttpStatus.noContent;
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );
      addTearDown(api.dispose);

      final res = await api.setVolumeVerified(50);
      expect(res.applied, isFalse);
      expect(res.actualVolume, 11);
    });

    test('playNow polls queue until async insertion completes before jumping',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      var queuePollsAfterAdd = 0;
      var added = false;
      int? patchedIndex;
      var playCalled = false;

      server.listen((req) async {
        if (req.uri.path.startsWith('/auth/')) {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'accessToken': 'tok'}));
        } else if (req.uri.path == '/api/v1/queue' && req.method == 'POST') {
          added = true;
          req.response.statusCode = HttpStatus.noContent;
        } else if (req.uri.path == '/api/v1/queue' && req.method == 'GET') {
          if (added) queuePollsAfterAdd++;
          final items = <Map<String, dynamic>>[
            {
              'playlistPanelVideoRenderer': {
                'videoId': 'old-0',
                'selected': true,
              },
            },
            // Only insert requested song on 3rd poll after POST (simulates Pear Desktop ~650ms async delay)
            if (queuePollsAfterAdd >= 3)
              {
                'playlistPanelVideoRenderer': {
                  'videoId': 'new-song-id',
                  'selected': false,
                },
              },
            {
              'playlistPanelVideoRenderer': {
                'videoId': 'old-1',
                'selected': false,
              },
            },
          ];
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'items': items}));
        } else if (req.uri.path == '/api/v1/queue' && req.method == 'PATCH') {
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
          patchedIndex = body['index'] as int?;
          // Assert song was ALREADY present before PATCH was sent!
          expect(queuePollsAfterAdd, greaterThanOrEqualTo(3));
          req.response.statusCode = HttpStatus.noContent;
        } else if (req.uri.path == '/api/v1/song') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'title': 'New Song',
              'artist': 'Artist',
              'songDuration': 200,
              'elapsedSeconds': 0,
              'isPaused': true,
            }));
        } else if (req.uri.path == '/api/v1/play') {
          playCalled = true;
          req.response.statusCode = HttpStatus.noContent;
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );
      addTearDown(api.dispose);

      await api.playNow(
        'new-song-id',
        pollInterval: const Duration(milliseconds: 20),
        pollTimeout: const Duration(seconds: 2),
      );

      expect(patchedIndex, 1);
      expect(playCalled, isTrue);
    });

    test('playNow jumps directly when videoId is already in the queue',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      var postQueueCalled = false;
      int? patchedIndex;

      server.listen((req) async {
        if (req.uri.path.startsWith('/auth/')) {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'accessToken': 'tok'}));
        } else if (req.uri.path == '/api/v1/queue' && req.method == 'POST') {
          postQueueCalled = true;
          req.response.statusCode = HttpStatus.noContent;
        } else if (req.uri.path == '/api/v1/queue' && req.method == 'GET') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'items': [
                {
                  'playlistPanelVideoRenderer': {
                    'videoId': 'curr-0',
                    'selected': true,
                  },
                },
                {
                  'playlistPanelVideoRenderer': {
                    'videoId': 'already-in-queue',
                    'selected': false,
                  },
                },
              ],
            }));
        } else if (req.uri.path == '/api/v1/queue' && req.method == 'PATCH') {
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
          patchedIndex = body['index'] as int?;
          req.response.statusCode = HttpStatus.noContent;
        } else if (req.uri.path == '/api/v1/song') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'title': 'Existing',
              'artist': 'Artist',
              'songDuration': 180,
              'elapsedSeconds': 0,
              'isPaused': false,
            }));
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );
      addTearDown(api.dispose);

      await api.playNow('already-in-queue');
      expect(postQueueCalled, isFalse);
      expect(patchedIndex, 1);
    });

    test('WebSocket clears stale token on 1008 close and re-authenticates on reconnect',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      var authCount = 0;
      final receivedWsTokens = <String?>[];

      server.listen((req) async {
        if (req.uri.path == '/auth/bahadir') {
          authCount++;
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'accessToken': 'token-v$authCount'}));
          await req.response.close();
        } else if (req.uri.path == '/api/v1/ws') {
          final token = req.uri.queryParameters['token'];
          receivedWsTokens.add(token);
          final ws = await WebSocketTransformer.upgrade(req);
          if (token == 'token-v1') {
            // Simulate stale JWT rejected by restarted Pear Desktop server
            await ws.close(1008, 'Unauthorized');
            return;
          }
          ws.add(jsonEncode({
            'type': 'PLAYER_INFO',
            'song': {
              'title': 'Reconnected Track',
              'artist': 'Artist',
              'videoId': 'vid-reconn',
              'url': 'https://music.youtube.com/watch?v=vid-reconn',
              'songDuration': 210,
              'elapsedSeconds': 5,
              'isPaused': false,
            },
            'isPlaying': true,
            'position': 5,
          }));
        } else if (req.uri.path == '/api/v1/song') {
          req.response.statusCode = HttpStatus.noContent;
          await req.response.close();
        } else {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        }
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );
      addTearDown(api.dispose);

      final reconnected = await api.statusStream().firstWhere(
            (s) => s.track.title == 'Reconnected Track',
          ).timeout(const Duration(seconds: 6));

      expect(authCount, greaterThanOrEqualTo(2));
      expect(receivedWsTokens, containsAllInOrder(['token-v1', 'token-v2']));
      expect(reconnected.track.videoId, 'vid-reconn');
      expect(
        reconnected.track.url,
        'https://music.youtube.com/watch?v=vid-reconn',
      );
    });

    test('WS merge preserves videoId/url on same track and does not leak to next track',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((req) async {
        if (req.uri.path.startsWith('/auth/')) {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({'accessToken': 'tok'}));
          await req.response.close();
        } else if (req.uri.path == '/api/v1/ws') {
          final ws = await WebSocketTransformer.upgrade(req);
          ws.add(jsonEncode({
            'type': 'PLAYER_INFO',
            'song': {
              'title': 'Track A',
              'artist': 'Artist A',
              'album': 'Album A',
              'videoId': 'vid-A',
              'url': 'https://music.youtube.com/watch?v=vid-A',
              'songDuration': 200,
              'elapsedSeconds': 10,
              'isPaused': false,
            },
            'isPlaying': true,
            'position': 10,
          }));
          await Future.delayed(const Duration(milliseconds: 50));
          // Same track partial update without videoId/url
          ws.add(jsonEncode({
            'type': 'VIDEO_CHANGED',
            'title': 'Track A',
            'artist': 'Artist A',
            'songDuration': 200,
            'elapsedSeconds': 20,
          }));
          await Future.delayed(const Duration(milliseconds: 50));
          // Brand new track without album or url
          ws.add(jsonEncode({
            'type': 'VIDEO_CHANGED',
            'title': 'Track B',
            'artist': 'Artist B',
            'videoId': 'vid-B',
            'songDuration': 150,
          }));
        } else if (req.uri.path == '/api/v1/song') {
          req.response.statusCode = HttpStatus.noContent;
          await req.response.close();
        } else {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        }
      });

      final api = MusicApiService(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );
      addTearDown(api.dispose);

      final events = <MediaStatusModel>[];
      final sub = api.statusStream().listen(events.add);
      addTearDown(sub.cancel);

      await api.statusStream().firstWhere((s) => s.track.title == 'Track B')
          .timeout(const Duration(seconds: 4));

      final trackAUpdated = events.lastWhere((e) => e.track.title == 'Track A');
      final trackB = events.lastWhere((e) => e.track.title == 'Track B');

      expect(trackAUpdated.track.videoId, 'vid-A');
      expect(trackAUpdated.track.url, 'https://music.youtube.com/watch?v=vid-A');
      expect(trackB.track.videoId, 'vid-B');
      expect(trackB.track.url, isNull);
      expect(trackB.track.album, isEmpty);
      expect(trackB.positionMs, 0);
    });
  });

  group('Models & Validators', () {
    test('ShareHelper.buildTrackUrl prefers direct url, then videoId, then search',
        () {
      const withUrl = Track(
        title: 'Instant Crush',
        artist: 'Daft Punk',
        album: 'RAM',
        durationMs: 337000,
        videoId: 'a5uQMwRMHcs',
        url: 'https://music.youtube.com/watch?v=a5uQMwRMHcs&list=RDAMVM',
      );
      expect(
        ShareHelper.buildTrackUrl(withUrl),
        'https://music.youtube.com/watch?v=a5uQMwRMHcs&list=RDAMVM',
      );

      const withVideoIdOnly = Track(
        title: 'Instant Crush',
        artist: 'Daft Punk',
        album: 'RAM',
        durationMs: 337000,
        videoId: 'a5uQMwRMHcs',
      );
      expect(
        ShareHelper.buildTrackUrl(withVideoIdOnly),
        'https://music.youtube.com/watch?v=a5uQMwRMHcs',
      );

      const fallbackOnly = Track(
        title: 'Instant Crush',
        artist: 'Daft Punk',
        album: 'RAM',
        durationMs: 337000,
      );
      expect(
        ShareHelper.buildTrackUrl(fallbackOnly),
        'https://music.youtube.com/search?q=Instant%20Crush%20Daft%20Punk',
      );
    });
    test('MediaStatusModel handles long >1000s mixes accurately in seconds', () {
      final model = MediaStatusModel.fromJson({
        'type': 'PLAYER_INFO',
        'song': {
          'title': '1-Hour Deep House Mix',
          'artist': 'DJ Mix',
          'songDuration': 3600,
          'elapsedSeconds': 1500,
          'isPaused': false,
        },
        'isPlaying': true,
        'position': 1500,
      });

      expect(model.track.durationMs, 3600000);
      expect(model.positionMs, 1500000);
      expect(model.elapsedSeconds, 1500);
      expect(model.totalSeconds, 3600);
    });

    test('MediaStatusModel parses Pear Desktop song payload accurately', () {
      final model = MediaStatusModel.fromJson({
        'title': 'Instant Crush',
        'artist': 'Daft Punk',
        'album': 'RAM',
        'songDuration': 337,
        'elapsedSeconds': 100,
        'isPaused': false,
      });

      expect(model.track.title, 'Instant Crush');
      expect(model.track.artist, 'Daft Punk');
      expect(model.track.durationMs, 337000);
      expect(model.positionMs, 100000);
      expect(model.state, PlaybackState.playing);
      expect(model.elapsedSeconds, 100);
      expect(model.totalSeconds, 337);
    });

    test('ConnectionValidators checks IPv4, hostnames, ports, and auth IDs', () {
      expect(ConnectionValidators.validateHost('192.168.1.48'), isNull);
      expect(ConnectionValidators.validateHost('my-pc.local'), isNull);
      expect(ConnectionValidators.validateHost('999.1.1.1'), isNotNull);
      expect(ConnectionValidators.validateHost(''), isNotNull);

      expect(ConnectionValidators.validatePort('8877'), isNull);
      expect(ConnectionValidators.validatePort('26538'), isNull);
      expect(ConnectionValidators.validatePort('0'), isNotNull);
      expect(ConnectionValidators.validatePort('70000'), isNotNull);

      expect(ConnectionValidators.validateAuthId('bahadir'), isNull);
      expect(ConnectionValidators.validateAuthId('ab'), isNotNull);
    });
  });
}
