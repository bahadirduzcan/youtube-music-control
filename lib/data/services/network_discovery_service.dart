import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/entities/discovered_server.dart';

/// Token used to cancel an ongoing LAN discovery scan.
class DiscoveryCancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}

/// Discovers Pear Desktop / YouTube Music HTTP API servers on the local network.
class NetworkDiscoveryService {
  /// Common ports used by Pear Desktop / YouTube Music API Server.
  /// 26538 is Pear Desktop's official default API Server port; 8877 is a common custom port.
  static const List<int> defaultPrimaryPorts = [26538, 8877];
  static const List<int> defaultExtendedPorts = [26539, 9863];

  final http.Client? _injectedClient;
  final Duration tcpTimeout;
  final Duration httpTimeout;
  final int maxConcurrency;

  NetworkDiscoveryService({
    http.Client? httpClient,
    this.tcpTimeout = const Duration(milliseconds: 250),
    this.httpTimeout = const Duration(milliseconds: 1000),
    this.maxConcurrency = 64,
  }) : _injectedClient = httpClient;

  /// Builds a deduplicated priority-ordered list of ports to scan.
  static List<int> buildPortList({
    int? preferredPort,
    List<int> extraPorts = const [],
    bool includeExtended = true,
  }) {
    final result = <int>[];
    void addPort(int? p) {
      if (p != null && p >= 1 && p <= 65535 && !result.contains(p)) {
        result.add(p);
      }
    }

    addPort(preferredPort);
    for (final p in defaultPrimaryPorts) {
      addPort(p);
    }
    for (final p in extraPorts) {
      addPort(p);
    }
    if (includeExtended) {
      for (final p in defaultExtendedPorts) {
        addPort(p);
      }
    }
    return result;
  }

  /// Returns true if [ip] is an RFC1918 private IPv4 address.
  static bool isPrivateIpv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final octets = parts.map(int.tryParse).toList();
    if (octets.any((o) => o == null || o < 0 || o > 255)) return false;
    final a = octets[0]!;
    final b = octets[1]!;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    return false;
  }

  /// Extracts the `/24` prefix (e.g., `192.168.1`) from an IPv4 address.
  static String? subnetPrefixOf(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    if (!isPrivateIpv4(ip)) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}';
  }

  /// Discovers active local private `/24` subnets on the current device.
  /// Wi-Fi / primary LAN interfaces are ordered first.
  Future<({List<String> subnets, Set<String> ownAddresses})>
      discoverLocalSubnets() async {
    final preferredSubnets = <String>[];
    final otherSubnets = <String>[];
    final ownAddresses = <String>{};

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      for (final iface in interfaces) {
        final nameLower = iface.name.toLowerCase();
        // Skip VPN, virtual bridge, and mobile cellular interfaces (rmnet/ccmni/pdp/wwan)
        final isVirtualOrCellular = nameLower.startsWith('utun') ||
            nameLower.startsWith('tun') ||
            nameLower.startsWith('tap') ||
            nameLower.startsWith('wg') ||
            nameLower.startsWith('ppp') ||
            nameLower.startsWith('ipsec') ||
            nameLower.startsWith('tailscale') ||
            nameLower.startsWith('rmnet') ||
            nameLower.startsWith('v4-rmnet') ||
            nameLower.startsWith('ccmni') ||
            nameLower.startsWith('pdp') ||
            nameLower.startsWith('wwan') ||
            nameLower.startsWith('clat') ||
            nameLower.startsWith('dummy') ||
            nameLower.startsWith('docker') ||
            nameLower.startsWith('br-') ||
            nameLower.startsWith('veth') ||
            nameLower.startsWith('awdl') ||
            nameLower.startsWith('llw');

        final isPrimaryLan = nameLower.startsWith('en') ||
            nameLower.startsWith('wlan') ||
            nameLower.startsWith('wl') ||
            nameLower.startsWith('eth') ||
            nameLower.contains('wi-fi') ||
            nameLower.contains('wifi');

        for (final addr in iface.addresses) {
          final ip = addr.address;
          final prefix = subnetPrefixOf(ip);
          if (prefix == null) continue;
          ownAddresses.add(ip);

          if (isPrimaryLan && !isVirtualOrCellular) {
            if (!preferredSubnets.contains(prefix)) {
              preferredSubnets.add(prefix);
            }
          } else if (!isVirtualOrCellular) {
            if (!otherSubnets.contains(prefix) &&
                !preferredSubnets.contains(prefix)) {
              otherSubnets.add(prefix);
            }
          }
        }
      }
    } catch (_) {
      // Fall through with empty list
    }

    // Prefer real Wi-Fi/Ethernet subnets exclusively when available so scanning
    // stays fast (~2s) and never wastes time on secondary virtual interfaces.
    final merged =
        preferredSubnets.isNotEmpty ? preferredSubnets : otherSubnets;
    return (subnets: merged, ownAddresses: ownAddresses);
  }

  /// Scans the local network for Pear Desktop / YouTube Music API servers.
  ///
  /// 1. Priority phase probes [preferredHost] (and `127.0.0.1` on desktop) on
  ///    all candidate ports so a port change on the same PC is found instantly.
  /// 2. Subnet phase scans all 254 IPs on detected local `/24` subnets across
  ///    primary ports, then extended ports if nothing was found yet.
  Future<List<DiscoveredServer>> discoverServers({
    String? preferredHost,
    int? preferredPort,
    String? authId,
    List<int> extraPorts = const [],
    List<String>? hostsOverride,
    List<int>? portsOverride,
    bool includeExtendedPorts = true,
    bool stopOnFirstFound = false,
    DiscoveryCancelToken? cancelToken,
    void Function(DiscoveryProgress progress)? onProgress,
  }) async {
    final client = _injectedClient ?? http.Client();
    final ownsClient = _injectedClient == null;
    final found = <DiscoveredServer>[];
    final foundKeys = <String>{};

    try {
      final allPorts = portsOverride != null && portsOverride.isNotEmpty
          ? portsOverride
          : buildPortList(
              preferredPort: preferredPort,
              extraPorts: extraPorts,
              includeExtended: includeExtendedPorts,
            );

      final primaryPorts = portsOverride != null && portsOverride.isNotEmpty
          ? portsOverride
          : buildPortList(
              preferredPort: preferredPort,
              extraPorts: extraPorts,
              includeExtended: false,
            );

      final extendedPorts =
          allPorts.where((p) => !primaryPorts.contains(p)).toList();

      List<String> subnets = [];
      final priorityTargets = <({String host, int port})>[];
      final subnetTargets = <({String host, int port})>[];
      final extendedTargets = <({String host, int port})>[];
      final seenTargets = <String>{};

      void addTarget(
        List<({String host, int port})> bucket,
        String host,
        int port,
      ) {
        final key = '$host:$port';
        if (seenTargets.add(key)) {
          bucket.add((host: host, port: port));
        }
      }

      if (hostsOverride != null) {
        for (final host in hostsOverride) {
          for (final port in allPorts) {
            addTarget(priorityTargets, host, port);
          }
        }
      } else {
        final localInfo = await discoverLocalSubnets();
        subnets = localInfo.subnets;

        // Also include subnet of preferredHost if it's private and not listed
        if (preferredHost != null && preferredHost.isNotEmpty) {
          final prefPrefix = subnetPrefixOf(preferredHost);
          if (prefPrefix != null && !subnets.contains(prefPrefix)) {
            subnets = [...subnets, prefPrefix];
          }
        }

        // Priority 1: preferredHost on ALL ports (fast catch if only port changed)
        if (preferredHost != null && preferredHost.trim().isNotEmpty) {
          for (final port in allPorts) {
            addTarget(priorityTargets, preferredHost.trim(), port);
          }
        }

        // Priority 2: loopback on desktop platforms
        if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
          for (final port in allPorts) {
            addTarget(priorityTargets, '127.0.0.1', port);
          }
        }

        // Phase 2: All hosts in active local /24 subnets on primary ports
        // Cap to at most 2 subnets so scanning stays fast.
        final activeSubnets = subnets.take(2).toList();
        for (final prefix in activeSubnets) {
          for (int i = 1; i <= 254; i++) {
            final ip = '$prefix.$i';
            // Skip mobile device's own IP; keep on desktop where server may run locally
            if (!Platform.isMacOS &&
                !Platform.isWindows &&
                !Platform.isLinux &&
                localInfo.ownAddresses.contains(ip)) {
              continue;
            }
            for (final port in primaryPorts) {
              addTarget(subnetTargets, ip, port);
            }
            for (final port in extendedPorts) {
              addTarget(extendedTargets, ip, port);
            }
          }
        }
      }

      var scanned = 0;
      var total = priorityTargets.length + subnetTargets.length;
      var lastEmitMs = -1000;
      final emitClock = Stopwatch()..start();

      bool shouldStop() =>
          cancelToken?.isCancelled == true ||
          (stopOnFirstFound && found.isNotEmpty);

      void emit({bool done = false, bool force = false}) {
        if (onProgress == null) return;
        final nowMs = emitClock.elapsedMilliseconds;
        if (!done && !force && (nowMs - lastEmitMs) < 80) return;
        lastEmitMs = nowMs;
        onProgress(
          DiscoveryProgress(
            scannedTargets: scanned,
            totalTargets: total,
            subnets: subnets,
            foundServers: List<DiscoveredServer>.unmodifiable(found),
            isDone: done,
          ),
        );
      }

      emit(force: true);

      // Sliding worker pool avoids head-of-line blocking: fast-rejected LAN IPs
      // immediately release their slot instead of waiting on slow/dead timeouts.
      Future<void> runPool(List<({String host, int port})> targets) async {
        if (targets.isEmpty || shouldStop()) return;
        var nextIndex = 0;
        final workerCount = targets.length < maxConcurrency
            ? targets.length
            : maxConcurrency;

        Future<void> worker() async {
          while (!shouldStop()) {
            final idx = nextIndex++;
            if (idx >= targets.length) return;
            final t = targets[idx];
            final server = await probeServer(
              host: t.host,
              port: t.port,
              authId: authId,
              httpClient: client,
              cancelToken: cancelToken,
            );
            var newlyFound = false;
            if (server != null && foundKeys.add(server.address)) {
              found.add(server);
              found.sort((a, b) => a.latencyMs.compareTo(b.latencyMs));
              newlyFound = true;
            }
            scanned++;
            emit(force: newlyFound);
          }
        }

        await Future.wait(List.generate(workerCount, (_) => worker()));
      }

      await runPool(priorityTargets);
      if (!shouldStop()) {
        await runPool(subnetTargets);
      }

      // Only scan extended ports across the subnet if nothing was found on primary ports
      if (found.isEmpty && extendedTargets.isNotEmpty && !shouldStop()) {
        total += extendedTargets.length;
        emit(force: true);
        await runPool(extendedTargets);
      }

      emit(done: true, force: true);
      return List<DiscoveredServer>.unmodifiable(found);
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  /// Probes a single [host]:[port] via TCP and verifies whether it serves
  /// the Pear Desktop / YouTube Music HTTP API.
  Future<DiscoveredServer?> probeServer({
    required String host,
    required int port,
    String? authId,
    http.Client? httpClient,
    DiscoveryCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) return null;

    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: tcpTimeout);
      socket.destroy();
    } catch (_) {
      socket?.destroy();
      return null;
    }

    if (cancelToken?.isCancelled == true) return null;

    final client = httpClient ?? _injectedClient ?? http.Client();
    final ownsClient = httpClient == null && _injectedClient == null;
    final baseUrl = 'http://$host:$port';

    try {
      // Step 1: Non-intrusive probe against /api/v1/song
      final songResp = await client
          .get(Uri.parse('$baseUrl/api/v1/song'))
          .timeout(httpTimeout);

      final latency = sw.elapsedMilliseconds;

      if (songResp.statusCode == 200) {
        final decoded = _tryDecodeMap(songResp.body);
        if (decoded != null && _looksLikeSongPayload(decoded)) {
          return DiscoveredServer(
            host: host,
            port: port,
            latencyMs: latency,
            requiresAuth: false,
            currentTrackTitle: _readString(decoded, ['title', 'Title']),
            currentTrackArtist: _readString(decoded, ['artist', 'Artist']),
          );
        }
      }

      if (songResp.statusCode == 204) {
        // 204 No Content on /api/v1/song is Pear Desktop's idle response;
        // double-check Swagger or /api/v1/volume to avoid false positives.
        if (await _verifyPearFingerprint(client, baseUrl)) {
          return DiscoveredServer(
            host: host,
            port: port,
            latencyMs: latency,
            requiresAuth: false,
          );
        }
      }

      if (songResp.statusCode == 401 || songResp.statusCode == 403) {
        // Auth-protected Pear Desktop server — verify via Swagger first
        // (avoids popping up authorization dialogs on desktop), then optional /auth
        if (await _verifyPearFingerprint(client, baseUrl)) {
          return DiscoveredServer(
            host: host,
            port: port,
            latencyMs: latency,
            requiresAuth: true,
          );
        }

        if (authId != null && authId.trim().isNotEmpty) {
          final authOk = await _verifyAuthEndpoint(client, baseUrl, authId);
          if (authOk) {
            return DiscoveredServer(
              host: host,
              port: port,
              latencyMs: sw.elapsedMilliseconds,
              requiresAuth: true,
            );
          }
        }
      }

      return null;
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  Future<bool> _verifyPearFingerprint(http.Client client, String baseUrl) async {
    // 1. Check Pear Desktop's OpenAPI spec (/doc is the real Pear Desktop route;
    //    keep /swagger/json and /swagger as secondary fallbacks).
    for (final path in ['/doc', '/swagger/json', '/swagger']) {
      try {
        final resp = await client
            .get(Uri.parse('$baseUrl$path'))
            .timeout(httpTimeout);
        if (resp.statusCode == 200) {
          final lower = resp.body.toLowerCase();
          if (lower.contains('youtube music') ||
              lower.contains('/api/v1/song') ||
              lower.contains('pear') ||
              (path == '/swagger' && lower.contains('url: "/doc"'))) {
            return true;
          }
        }
      } catch (_) {}
    }

    // 2. Fallback: verify /api/v1/volume responds like Pear Desktop
    try {
      final volResp = await client
          .get(Uri.parse('$baseUrl/api/v1/volume'))
          .timeout(httpTimeout);
      if (volResp.statusCode == 200) {
        final map = _tryDecodeMap(volResp.body);
        if (map != null &&
            (map.containsKey('state') || map.containsKey('isMuted'))) {
          return true;
        }
      }
      if (volResp.statusCode == 204) {
        return true;
      }
    } catch (_) {}

    return false;
  }

  Future<bool> _verifyAuthEndpoint(
    http.Client client,
    String baseUrl,
    String authId,
  ) async {
    try {
      final resp = await client
          .post(Uri.parse('$baseUrl/auth/${Uri.encodeComponent(authId.trim())}'))
          .timeout(httpTimeout);
      if (resp.statusCode == 200) {
        final map = _tryDecodeMap(resp.body);
        if (map != null && map['accessToken'] is String) {
          return true;
        }
      }
      // Pear Desktop returns 403 when auth confirmation is disabled/rejected
      if (resp.statusCode == 403) {
        final lower = resp.body.toLowerCase();
        if (lower.contains('forbidden') ||
            lower.contains('unauthorized') ||
            lower.contains('auth')) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  static Map<String, dynamic>? _tryDecodeMap(String body) {
    if (body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static bool _looksLikeSongPayload(Map<String, dynamic> map) {
    const knownKeys = {
      'title',
      'Title',
      'artist',
      'Artist',
      'album',
      'Album',
      'videoId',
      'songDuration',
      'SongDuration',
      'durationMs',
      'DurationMs',
      'elapsedSeconds',
      'ElapsedSeconds',
      'isPaused',
      'IsPaused',
      'isPlaying',
      'IsPlaying',
      'imageSrc',
      'ImageSrc',
      'albumArtUrl',
      'song',
      'track',
    };
    return map.keys.any(knownKeys.contains);
  }

  static String? _readString(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }
}
