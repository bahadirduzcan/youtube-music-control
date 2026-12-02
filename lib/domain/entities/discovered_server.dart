import 'package:flutter/foundation.dart';

/// Represents a discovered Pear Desktop / YouTube Music API server on the LAN.
@immutable
class DiscoveredServer {
  final String host;
  final int port;
  final int latencyMs;
  final bool requiresAuth;
  final String? currentTrackTitle;
  final String? currentTrackArtist;

  const DiscoveredServer({
    required this.host,
    required this.port,
    required this.latencyMs,
    this.requiresAuth = false,
    this.currentTrackTitle,
    this.currentTrackArtist,
  });

  String get address => '$host:$port';

  bool get hasTrackInfo =>
      (currentTrackTitle != null && currentTrackTitle!.isNotEmpty) ||
      (currentTrackArtist != null && currentTrackArtist!.isNotEmpty);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredServer &&
          runtimeType == other.runtimeType &&
          host == other.host &&
          port == other.port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() =>
      'DiscoveredServer($host:$port, ${latencyMs}ms, auth=$requiresAuth)';
}

/// Snapshot emitted during LAN discovery.
@immutable
class DiscoveryProgress {
  final int scannedTargets;
  final int totalTargets;
  final List<String> subnets;
  final List<DiscoveredServer> foundServers;
  final bool isDone;

  const DiscoveryProgress({
    required this.scannedTargets,
    required this.totalTargets,
    required this.subnets,
    required this.foundServers,
    this.isDone = false,
  });

  double get fraction =>
      totalTargets <= 0 ? 0.0 : (scannedTargets / totalTargets).clamp(0.0, 1.0);
}
