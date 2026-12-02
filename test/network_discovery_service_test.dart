import 'dart:convert';
import 'dart:io';

import 'package:controlapp/data/services/network_discovery_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NetworkDiscoveryService static helpers', () {
    test('buildPortList preserves priority and deduplicates ports', () {
      final ports = NetworkDiscoveryService.buildPortList(
        preferredPort: 9999,
        extraPorts: const [8877, 12345, 0, 70000],
      );
      expect(ports, [9999, 26538, 8877, 12345, 26539, 9863]);
    });

    test('isPrivateIpv4 and subnetPrefixOf validate RFC1918 ranges', () {
      expect(NetworkDiscoveryService.isPrivateIpv4('192.168.1.48'), isTrue);
      expect(NetworkDiscoveryService.isPrivateIpv4('10.0.0.5'), isTrue);
      expect(NetworkDiscoveryService.isPrivateIpv4('172.16.0.1'), isTrue);
      expect(NetworkDiscoveryService.isPrivateIpv4('172.31.255.254'), isTrue);

      expect(NetworkDiscoveryService.isPrivateIpv4('172.32.0.1'), isFalse);
      expect(NetworkDiscoveryService.isPrivateIpv4('8.8.8.8'), isFalse);
      expect(NetworkDiscoveryService.isPrivateIpv4('169.254.1.2'), isFalse);
      expect(NetworkDiscoveryService.isPrivateIpv4('not-an-ip'), isFalse);

      expect(
        NetworkDiscoveryService.subnetPrefixOf('192.168.1.48'),
        '192.168.1',
      );
      expect(NetworkDiscoveryService.subnetPrefixOf('8.8.8.8'), isNull);
    });
  });

  group('NetworkDiscoveryService live local probes', () {
    test('discovers no-auth Pear Desktop server and extracts track info',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((req) {
        if (req.uri.path == '/api/v1/song') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'title': 'Midnight City',
              'artist': 'M83',
              'songDuration': 243,
              'isPaused': false,
            }));
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        req.response.close();
      });

      final discovery = NetworkDiscoveryService();
      final results = await discovery.discoverServers(
        hostsOverride: const ['127.0.0.1'],
        portsOverride: [server.port],
      );

      expect(results, hasLength(1));
      expect(results.first.host, '127.0.0.1');
      expect(results.first.port, server.port);
      expect(results.first.requiresAuth, isFalse);
      expect(results.first.currentTrackTitle, 'Midnight City');
      expect(results.first.currentTrackArtist, 'M83');
    });

    test('discovers idle Pear Desktop server returning 204 + swagger', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((req) {
        if (req.uri.path == '/api/v1/song') {
          req.response.statusCode = HttpStatus.noContent;
        } else if (req.uri.path == '/swagger/json') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write(jsonEncode({
              'info': {'title': 'YouTube Music API'},
              'paths': {'/api/v1/song': {}},
            }));
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        req.response.close();
      });

      final discovery = NetworkDiscoveryService();
      final found = await discovery.probeServer(
        host: '127.0.0.1',
        port: server.port,
      );

      expect(found, isNotNull);
      expect(found!.requiresAuth, isFalse);
      expect(found.hasTrackInfo, isFalse);
    });

    test('discovers auth-protected Pear Desktop via /doc without spamming /auth',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      var authEndpointHit = false;

      server.listen((req) {
        if (req.uri.path == '/api/v1/song') {
          req.response.statusCode = HttpStatus.unauthorized;
        } else if (req.uri.path == '/doc') {
          req.response
            ..statusCode = HttpStatus.ok
            ..write('{"openapi":"3.1.0","info":{"title":"YouTube Music API Server"}}');
        } else if (req.uri.path.startsWith('/auth/')) {
          authEndpointHit = true;
          req.response.statusCode = HttpStatus.ok;
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        req.response.close();
      });

      final discovery = NetworkDiscoveryService();
      final found = await discovery.probeServer(
        host: '127.0.0.1',
        port: server.port,
        authId: 'bahadir',
      );

      expect(found, isNotNull);
      expect(found!.requiresAuth, isTrue);
      expect(authEndpointHit, isFalse);
    });

    test('rejects unrelated HTTP servers (zero false positives)', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((req) {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.html
          ..write('<html><body>Welcome to nginx!</body></html>');
        req.response.close();
      });

      final discovery = NetworkDiscoveryService();
      final found = await discovery.probeServer(
        host: '127.0.0.1',
        port: server.port,
      );

      expect(found, isNull);
    });

    test('respects DiscoveryCancelToken immediately', () async {
      final token = DiscoveryCancelToken()..cancel();
      final discovery = NetworkDiscoveryService();
      final results = await discovery.discoverServers(
        hostsOverride: const ['127.0.0.1'],
        portsOverride: const [8877, 26538],
        cancelToken: token,
      );
      expect(results, isEmpty);
    });

    test('stopOnFirstFound returns immediately once a server is discovered',
        () async {
      final server1 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final server2 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server1.close);
      addTearDown(server2.close);

      for (final s in [server1, server2]) {
        s.listen((req) {
          if (req.uri.path == '/api/v1/song') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write(jsonEncode({'title': 'Fast Song', 'artist': 'Artist'}));
          } else {
            req.response.statusCode = HttpStatus.notFound;
          }
          req.response.close();
        });
      }

      final discovery = NetworkDiscoveryService(maxConcurrency: 1);
      final results = await discovery.discoverServers(
        hostsOverride: const ['127.0.0.1'],
        portsOverride: [server1.port, server2.port],
        stopOnFirstFound: true,
      );

      expect(results, hasLength(1));
      expect(results.first.port, server1.port);
    });
  });
}
