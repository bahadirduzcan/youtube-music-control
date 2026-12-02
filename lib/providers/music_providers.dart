import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models/media_status_model.dart';
import '../data/services/music_api_service.dart';
import '../data/services/network_discovery_service.dart';
import '../data/services/settings_service.dart';
import '../domain/entities/app_theme.dart';
import '../domain/entities/connection_config.dart';
import '../domain/entities/discovered_server.dart';

// Preloaded SharedPreferences injected from main() for zero-flash cold start
final preloadedSharedPreferencesProvider = Provider<SharedPreferences?>((ref) {
  return null;
});

// Locale provider (synchronously initialized from preloaded prefs when available)
final localeProvider = StateProvider<Locale?>((ref) {
  final preloaded = ref.read(preloadedSharedPreferencesProvider);
  return preloaded != null ? SettingsService(preloaded).loadLocale() : null;
});

// SharedPreferences provider (instant when preloaded, async fallback in tests)
final sharedPreferencesProvider =
    FutureProvider<SharedPreferences>((ref) async {
  final preloaded = ref.watch(preloadedSharedPreferencesProvider);
  if (preloaded != null) return preloaded;
  return await SharedPreferences.getInstance();
});

// Settings service provider
final settingsServiceProvider = Provider<SettingsService>((ref) {
  final prefsAsync = ref.watch(sharedPreferencesProvider);
  return prefsAsync.when(
    data: (prefs) => SettingsService(prefs),
    loading: () => throw StateError('SharedPreferences not yet initialized'),
    error: (err, stack) => throw StateError('SharedPreferences failed: $err'),
  );
});

// Theme provider (synchronously initialized from preloaded prefs when available)
final themeProvider = StateProvider<AppTheme>((ref) {
  final preloaded = ref.read(preloadedSharedPreferencesProvider);
  return preloaded != null
      ? SettingsService(preloaded).loadTheme()
      : AppTheme.dark;
});

// Persisted config provider (loads from SharedPreferences)
final persistedConfigProvider = FutureProvider<ConnectionConfig>((ref) async {
  final prefs = await ref.watch(sharedPreferencesProvider.future);
  return SettingsService(prefs).loadConfigSync();
});

// Runtime mutable config provider (for live updates)
final runtimeConfigProvider = StateProvider<ConnectionConfig?>((ref) => null);

// Configuration provider (synchronously resolves preloaded prefs on frame 1)
final musicConfigProvider =
    Provider<({String host, int port, String authId})>((ref) {
  final runtimeConfig = ref.watch(runtimeConfigProvider);
  if (runtimeConfig != null) {
    return runtimeConfig.toRecord();
  }

  final preloaded = ref.watch(preloadedSharedPreferencesProvider);
  if (preloaded != null) {
    return SettingsService(preloaded).loadConfigSync().toRecord();
  }

  final persistedAsync = ref.watch(persistedConfigProvider);
  return persistedAsync.when(
    data: (config) => config.toRecord(),
    loading: () => ConnectionConfig.defaults().toRecord(),
    error: (_, __) => ConnectionConfig.defaults().toRecord(),
  );
});

// API Service instance provider
final musicApiServiceProvider = Provider<MusicApiService>((ref) {
  final config = ref.watch(musicConfigProvider);
  final service = MusicApiService(
    host: config.host,
    port: config.port,
    authId: config.authId,
  );

  ref.onDispose(() {
    service.dispose();
  });

  return service;
});

// Real-time status stream provider
final statusStreamProvider = StreamProvider<MediaStatusModel>((ref) {
  final service = ref.watch(musicApiServiceProvider);
  return service.statusStream();
});

// Real-time auxiliary player metadata pushed over WebSocket (volume/mute/repeat/shuffle)
final playerMetaStreamProvider = StreamProvider<PlayerMetaUpdate>((ref) {
  final service = ref.watch(musicApiServiceProvider);
  return service.metaStream;
});

// One-time status fetch provider
final statusProvider = FutureProvider<MediaStatusModel>((ref) async {
  final service = ref.watch(musicApiServiceProvider);
  return service.getStatus();
});

// Local volume & playback auxiliary state
final volumeProvider = StateProvider<double>((ref) => 25);
final isMutedProvider = StateProvider<bool>((ref) => false);
final shuffleProvider = StateProvider<bool>((ref) => false);
final repeatModeProvider = StateProvider<String>((ref) => 'NONE');

// Control command provider
final controlProvider =
    FutureProvider.family<void, String>((ref, action) async {
  final service = ref.read(musicApiServiceProvider);
  await service.sendControl(action);
});

// Network discovery service provider
final networkDiscoveryServiceProvider = Provider<NetworkDiscoveryService>(
  (ref) => NetworkDiscoveryService(),
);

@immutable
class DiscoveryState {
  final bool isScanning;
  final int scannedTargets;
  final int totalTargets;
  final List<String> subnets;
  final List<DiscoveredServer> servers;
  final bool hasScanned;
  final bool autoAttempted;
  final DiscoveredServer? autoConnectedServer;
  final String? error;

  const DiscoveryState({
    this.isScanning = false,
    this.scannedTargets = 0,
    this.totalTargets = 0,
    this.subnets = const [],
    this.servers = const [],
    this.hasScanned = false,
    this.autoAttempted = false,
    this.autoConnectedServer,
    this.error,
  });

  double get progress =>
      totalTargets <= 0 ? 0.0 : (scannedTargets / totalTargets).clamp(0.0, 1.0);

  DiscoveryState copyWith({
    bool? isScanning,
    int? scannedTargets,
    int? totalTargets,
    List<String>? subnets,
    List<DiscoveredServer>? servers,
    bool? hasScanned,
    bool? autoAttempted,
    DiscoveredServer? autoConnectedServer,
    bool clearAutoConnected = false,
    String? error,
    bool clearError = false,
  }) {
    return DiscoveryState(
      isScanning: isScanning ?? this.isScanning,
      scannedTargets: scannedTargets ?? this.scannedTargets,
      totalTargets: totalTargets ?? this.totalTargets,
      subnets: subnets ?? this.subnets,
      servers: servers ?? this.servers,
      hasScanned: hasScanned ?? this.hasScanned,
      autoAttempted: autoAttempted ?? this.autoAttempted,
      autoConnectedServer: clearAutoConnected
          ? null
          : (autoConnectedServer ?? this.autoConnectedServer),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class DiscoveryNotifier extends StateNotifier<DiscoveryState> {
  final Ref _ref;
  DiscoveryCancelToken? _cancelToken;

  DiscoveryNotifier(this._ref) : super(const DiscoveryState());

  Future<List<DiscoveredServer>> startScan({
    String? preferredHost,
    int? preferredPort,
    String? authId,
    List<int> extraPorts = const [],
    bool autoConnectIfSingle = false,
    bool markAutoAttempted = false,
    bool stopOnFirstFound = false,
  }) async {
    if (state.isScanning) {
      return state.servers;
    }

    _cancelToken?.cancel();
    final token = DiscoveryCancelToken();
    _cancelToken = token;

    final config = _ref.read(musicConfigProvider);
    final effectiveHost = preferredHost ?? config.host;
    final effectivePort = preferredPort ?? config.port;
    final effectiveAuthId = authId ?? config.authId;

    state = state.copyWith(
      isScanning: true,
      scannedTargets: 0,
      totalTargets: 0,
      servers: const [],
      clearError: true,
      clearAutoConnected: true,
      autoAttempted: markAutoAttempted ? true : state.autoAttempted,
    );

    try {
      final service = _ref.read(networkDiscoveryServiceProvider);
      final found = await service.discoverServers(
        preferredHost: effectiveHost,
        preferredPort: effectivePort,
        authId: effectiveAuthId,
        extraPorts: extraPorts,
        stopOnFirstFound: stopOnFirstFound,
        cancelToken: token,
        onProgress: (progress) {
          if (!mounted || token.isCancelled) return;
          state = state.copyWith(
            isScanning: !progress.isDone,
            scannedTargets: progress.scannedTargets,
            totalTargets: progress.totalTargets,
            subnets: progress.subnets,
            servers: progress.foundServers,
            hasScanned: true,
          );
        },
      );

      if (!mounted) return found;

      DiscoveredServer? autoConnected;
      if (!token.isCancelled && autoConnectIfSingle && found.length == 1) {
        final target = found.first;
        await connectToServer(target);
        autoConnected = target;
      }

      if (!mounted) return found;
      state = state.copyWith(
        isScanning: false,
        servers: found,
        hasScanned: true,
        autoConnectedServer: autoConnected,
      );
      return found;
    } catch (e) {
      if (!mounted) return const [];
      state = state.copyWith(
        isScanning: false,
        hasScanned: true,
        error: e.toString(),
      );
      return const [];
    } finally {
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
      }
    }
  }

  /// Triggered automatically when the app cannot reach the configured server.
  /// Stops scanning immediately on first found server for sub-second recovery.
  Future<void> triggerAutoDiscoveryIfNeeded() async {
    if (state.autoAttempted || state.isScanning) return;
    await startScan(
      autoConnectIfSingle: true,
      markAutoAttempted: true,
      stopOnFirstFound: true,
    );
  }

  void resetAutoAttempt() {
    state = state.copyWith(
      autoAttempted: false,
      clearAutoConnected: true,
    );
  }

  void cancelScan() {
    _cancelToken?.cancel();
    _cancelToken = null;
    if (mounted) {
      state = state.copyWith(isScanning: false);
    }
  }

  /// Saves the discovered server's host and port, then reconnects immediately.
  Future<ConnectionConfig> connectToServer(
    DiscoveredServer server, {
    String? authIdOverride,
  }) async {
    cancelScan();
    final current = _ref.read(musicConfigProvider);
    final updated = ConnectionConfig(
      host: server.host,
      port: server.port,
      authId: (authIdOverride != null && authIdOverride.trim().isNotEmpty)
          ? authIdOverride.trim()
          : current.authId,
    );
    await saveAndApplyConnectionConfig(_ref, updated);
    return updated;
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }
}

final discoveryProvider =
    StateNotifierProvider<DiscoveryNotifier, DiscoveryState>((ref) {
  return DiscoveryNotifier(ref);
});

/// Persists [config] safely and reconnects the API/WebSocket providers.
Future<void> saveAndApplyConnectionConfig(
  Ref ref,
  ConnectionConfig config,
) async {
  final prefs = await ref.read(sharedPreferencesProvider.future);
  await SettingsService(prefs).saveConfig(config);
  ref.read(runtimeConfigProvider.notifier).state = config;
  ref.invalidate(musicApiServiceProvider);
  ref.invalidate(statusStreamProvider);
}

/// WidgetRef-friendly helper to save & apply connection config safely.
Future<void> saveAndApplyConnectionConfigFromWidget(
  WidgetRef ref,
  ConnectionConfig config,
) async {
  final prefs = await ref.read(sharedPreferencesProvider.future);
  await SettingsService(prefs).saveConfig(config);
  ref.read(runtimeConfigProvider.notifier).state = config;
  ref.invalidate(musicApiServiceProvider);
  ref.invalidate(statusStreamProvider);
}

// Sleep timer state
class SleepTimerState {
  final DateTime? endTime;
  const SleepTimerState({this.endTime});

  bool get isActive => endTime != null && DateTime.now().isBefore(endTime!);

  Duration get remaining {
    if (!isActive) return Duration.zero;
    final diff = endTime!.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }
}

class SleepTimerNotifier extends StateNotifier<SleepTimerState> {
  final Ref ref;
  Timer? _fireTimer;
  Timer? _tickTimer;

  SleepTimerNotifier(this.ref) : super(const SleepTimerState());

  void start(Duration duration) {
    cancel();
    final end = DateTime.now().add(duration);
    state = SleepTimerState(endTime: end);

    _fireTimer = Timer(duration, _onTimerFired);
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_fireTimer == null) return;
      state = SleepTimerState(endTime: end);
    });
  }

  void cancel() {
    _fireTimer?.cancel();
    _fireTimer = null;
    _tickTimer?.cancel();
    _tickTimer = null;
    if (mounted) {
      state = const SleepTimerState();
    }
  }

  Future<void> _onTimerFired() async {
    for (int i = 0; i < 3; i++) {
      if (!mounted) return;
      try {
        await ref.read(musicApiServiceProvider).sendControl('pause');
        break;
      } catch (_) {
        if (i < 2) await Future.delayed(const Duration(seconds: 1));
      }
    }
    if (mounted) {
      cancel();
    }
  }

  @override
  void dispose() {
    _fireTimer?.cancel();
    _tickTimer?.cancel();
    super.dispose();
  }
}

final sleepTimerProvider =
    StateNotifierProvider<SleepTimerNotifier, SleepTimerState>((ref) {
  return SleepTimerNotifier(ref);
});
