import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/media_status_model.dart';
import '../../data/services/music_api_service.dart';
import '../../data/services/widget_sync_service.dart';
import '../../domain/entities/media_status.dart';
import '../../providers/music_providers.dart';
import '../utils/share_helper.dart';
import '../utils/theme_config.dart';
import '../widgets/animated_gradient_background.dart';
import '../widgets/network_scanner_sheet.dart';
import '../widgets/waveform_progress_bar.dart';
import 'queue_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'story_preview_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  MediaStatus? _lastValidStatus;
  final ValueNotifier<int> _positionMsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<double?> _scrubProgressNotifier = ValueNotifier<double?>(null);
  int _errorCount = 0;
  bool _timedOut = false;
  bool _isLiked = false;
  bool _isDisliked = false;
  String? _currentTrackId;
  Timer? _connectionTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startConnectionTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final existing = ref.read(statusStreamProvider);
      if (existing.hasValue) {
        _handleStatusUpdate(existing);
      }
      Future.wait([
        _syncVolume(),
        _syncShuffle(),
        _syncRepeatMode(),
      ]);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectionTimer?.cancel();
    _positionMsNotifier.dispose();
    _scrubProgressNotifier.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Future.wait([
        ref.read(musicApiServiceProvider).refreshStatus(),
        _syncVolume(),
        _syncShuffle(),
        _syncRepeatMode(),
      ]);
    }
  }

  void _pushWidgetSync(MediaStatus? status, {required bool isConnected}) {
    final config = ref.read(musicConfigProvider);
    WidgetSyncService.instance.syncStatus(
      status: status,
      isConnected: isConnected,
      host: config.host,
      port: config.port,
      authId: config.authId,
    );
  }

  void _startConnectionTimer() {
    _connectionTimer?.cancel();
    _timedOut = false;
    _connectionTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || _lastValidStatus != null) return;
      setState(() => _timedOut = true);
      _pushWidgetSync(null, isConnected: false);
      ref.read(discoveryProvider.notifier).triggerAutoDiscoveryIfNeeded();
    });
  }

  Future<void> _syncVolume() async {
    final vol = await ref.read(musicApiServiceProvider).getVolume();
    if (!mounted || vol == null) return;
    ref.read(volumeProvider.notifier).state = vol.volume;
    ref.read(isMutedProvider.notifier).state = vol.isMuted;
  }

  Future<void> _syncShuffle() async {
    final shuffle = await ref.read(musicApiServiceProvider).getShuffleState();
    if (!mounted || shuffle == null) return;
    ref.read(shuffleProvider.notifier).state = shuffle;
  }

  Future<void> _syncRepeatMode() async {
    final mode = await ref.read(musicApiServiceProvider).getRepeatMode();
    if (!mounted || mode == null) return;
    ref.read(repeatModeProvider.notifier).state = mode;
  }

  Future<void> _syncLikeState(String trackId) async {
    final state = await ref.read(musicApiServiceProvider).getLikeState();
    if (!mounted || _currentTrackId != trackId) return;
    setState(() {
      _isLiked = state == 'LIKE';
      _isDisliked = state == 'DISLIKE';
    });
  }

  Future<void> _toggleReaction({required bool isLike}) async {
    final trackId = _currentTrackId;
    HapticFeedback.lightImpact();
    setState(() {
      if (isLike) {
        _isLiked = !_isLiked;
        if (_isLiked) _isDisliked = false;
      } else {
        _isDisliked = !_isDisliked;
        if (_isDisliked) _isLiked = false;
      }
    });
    await _runAction(
      () => isLike
          ? ref.read(musicApiServiceProvider).like()
          : ref.read(musicApiServiceProvider).dislike(),
    );
    if (trackId == null || !mounted) return;
    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted || _currentTrackId != trackId) return;
    await _syncLikeState(trackId);
  }

  Future<void> _runAction(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Errors are surfaced via connection status stream / reconnect flow.
    }
  }

  void _handleStatusUpdate(AsyncValue<MediaStatusModel> next) {
    next.when(
      data: (status) {
        final hasTrackData = status.track.title.isNotEmpty ||
            status.track.artist.isNotEmpty ||
            status.track.durationMs > 0;

        MediaStatus resolved;
        if (hasTrackData) {
          resolved = status;
        } else if (_lastValidStatus != null) {
          resolved = MediaStatus(
            track: _lastValidStatus!.track,
            state: status.state,
            positionMs: status.positionMs > 0
                ? status.positionMs
                : _lastValidStatus!.positionMs,
          );
        } else {
          resolved = status;
        }

        final newTrackId =
            (resolved.track.videoId != null && resolved.track.videoId!.isNotEmpty)
                ? resolved.track.videoId!
                : '${resolved.track.title}_${resolved.track.artist}';
        final trackChanged = _currentTrackId != newTrackId;

        final prev = _lastValidStatus;
        final onlyPositionChanged = prev != null &&
            !trackChanged &&
            prev.state == resolved.state &&
            prev.track.title == resolved.track.title &&
            prev.track.artist == resolved.track.artist &&
            prev.track.albumArtUrl == resolved.track.albumArtUrl &&
            prev.track.durationMs == resolved.track.durationMs &&
            prev.track.videoId == resolved.track.videoId &&
            prev.track.url == resolved.track.url &&
            _errorCount == 0 &&
            !_timedOut;

        _connectionTimer?.cancel();
        _lastValidStatus = resolved;
        _positionMsNotifier.value = resolved.positionMs;

        if (!onlyPositionChanged && mounted) {
          if (trackChanged) {
            _scrubProgressNotifier.value = null;
          }
          setState(() {
            _errorCount = 0;
            _timedOut = false;
            if (trackChanged) {
              _currentTrackId = newTrackId;
              _isLiked = false;
              _isDisliked = false;
            }
          });
          _pushWidgetSync(resolved, isConnected: true);
        }

        if (ref.read(discoveryProvider).autoAttempted) {
          ref.read(discoveryProvider.notifier).resetAutoAttempt();
        }

        if (trackChanged && resolved.track.title.isNotEmpty) {
          _syncLikeState(newTrackId);
        }
      },
      error: (_, __) {
        if (!mounted) return;
        setState(() => _errorCount++);
        if (_lastValidStatus == null && _errorCount >= 2) {
          _pushWidgetSync(null, isConnected: false);
          ref.read(discoveryProvider.notifier).triggerAutoDiscoveryIfNeeded();
        }
      },
      loading: () {},
    );
  }

  String _formatTime(int seconds) {
    if (seconds < 0) seconds = 0;
    final minutes = seconds ~/ 60;
    final remaining = seconds % 60;
    return '$minutes:${remaining.toString().padLeft(2, '0')}';
  }

  String _formatRemainingTimer(Duration remaining) {
    final hours = remaining.inHours;
    final mins = remaining.inMinutes.remainder(60);
    final secs = remaining.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours}h ${mins.toString().padLeft(2, '0')}m';
    }
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  void _manualReconnect() {
    setState(() {
      _errorCount = 0;
      _timedOut = false;
    });
    _startConnectionTimer();
    ref.read(discoveryProvider.notifier).resetAutoAttempt();
    ref.invalidate(statusStreamProvider);
  }

  void _openNetworkScanner(ThemeConfig theme) {
    final l10n = AppLocalizations.of(context)!;
    showNetworkScannerSheet(
      context,
      theme: theme,
      onSelected: (server) {
        if (!mounted) return;
        setState(() {
          _lastValidStatus = null;
          _errorCount = 0;
          _timedOut = false;
        });
        _startConnectionTimer();
        ScaffoldMessenger.of(context).showSnackBar(
          theme.buildSnackBar(
            message: l10n.connectedTo(server.address),
            icon: Icons.check_circle_rounded,
            isSuccess: true,
          ),
        );
      },
    );
  }

  void _showVolumeSheet(BuildContext context, ThemeConfig theme) {
    _syncVolume();
    final l10n = AppLocalizations.of(context)!;
    bool volumeNotApplied = false;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => Consumer(
          builder: (ctx, ref, _) {
            final volumeValue = ref.watch(volumeProvider);
            final isMuted = ref.watch(isMutedProvider);

            Future<void> applyVolume(double nextVol) async {
              final clamped = nextVol.round().clamp(0, 100).toDouble();
              ref.read(volumeProvider.notifier).state = clamped;
              if (clamped > 0 && isMuted) {
                ref.read(isMutedProvider.notifier).state = false;
              }
              try {
                final res = await ref
                    .read(musicApiServiceProvider)
                    .setVolumeVerified(clamped);
                if (!sheetCtx.mounted) return;
                ref.read(volumeProvider.notifier).state = res.actualVolume;
                ref.read(isMutedProvider.notifier).state = res.isMuted;
                setSheetState(() => volumeNotApplied = !res.applied);
              } catch (_) {}
            }

            return SafeArea(
              top: false,
              child: Container(
                decoration: BoxDecoration(
                  color: theme.overlayBackgroundColor,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(28)),
                  border: Border(top: BorderSide(color: theme.cardBorderColor)),
                ),
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.textSecondaryColor.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l10n.volume,
                          style: theme.displayStyle(fontSize: 18),
                        ),
                        Text(
                          isMuted ? l10n.mute : '${volumeValue.round()}%',
                          style: theme.tabularStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: isMuted
                                ? theme.textSecondaryColor
                                : theme.primaryColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Icon(
                          isMuted || volumeValue == 0
                              ? Icons.volume_off_rounded
                              : Icons.volume_down_rounded,
                          color: theme.textSecondaryColor,
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SliderTheme(
                            data: SliderThemeData(
                              trackHeight: 5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 8,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 16,
                              ),
                              activeTrackColor: isMuted
                                  ? theme.textSecondaryColor
                                  : theme.primaryColor,
                              inactiveTrackColor: theme.textSecondaryColor
                                  .withValues(alpha: 0.2),
                              thumbColor: theme.textPrimaryColor,
                            ),
                            child: Slider(
                              value: volumeValue.clamp(0.0, 100.0),
                              min: 0,
                              max: 100,
                              onChanged: (value) {
                                ref.read(volumeProvider.notifier).state = value;
                              },
                              onChangeEnd: applyVolume,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.volume_up_rounded,
                          color: theme.textSecondaryColor,
                          size: 22,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              applyVolume(volumeValue - 5);
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: theme.textPrimaryColor,
                              side: BorderSide(color: theme.cardBorderColor),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              '-5%',
                              style: theme.tabularStyle(
                                fontSize: 13,
                                color: theme.textPrimaryColor,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            onPressed: () async {
                              HapticFeedback.lightImpact();
                              try {
                                final res = await ref
                                    .read(musicApiServiceProvider)
                                    .toggleMuteVerified();
                                if (!sheetCtx.mounted) return;
                                ref.read(volumeProvider.notifier).state =
                                    res.actualVolume;
                                ref.read(isMutedProvider.notifier).state =
                                    res.isMuted;
                                setSheetState(
                                    () => volumeNotApplied = !res.applied);
                              } catch (_) {}
                            },
                            icon: Icon(
                              isMuted
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_off_rounded,
                              size: 18,
                            ),
                            label: Text(isMuted ? l10n.unmute : l10n.mute),
                            style: FilledButton.styleFrom(
                              backgroundColor: isMuted
                                  ? theme.primaryColor
                                  : theme.inputFillColor,
                              foregroundColor: isMuted
                                  ? theme.onPrimaryColor
                                  : theme.textPrimaryColor,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              applyVolume(volumeValue + 5);
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: theme.textPrimaryColor,
                              side: BorderSide(color: theme.cardBorderColor),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              '+5%',
                              style: theme.tabularStyle(
                                fontSize: 13,
                                color: theme.textPrimaryColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (volumeNotApplied) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: theme.warningColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: theme.warningColor.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: theme.warningColor,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.volumeNotSupported,
                                style: theme.bodyStyle(
                                  fontSize: 12,
                                  color: theme.warningColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _showShareMenu(ThemeConfig theme, MediaStatus status) {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: theme.overlayBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: theme.cardBorderColor)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: theme.textSecondaryColor.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.primaryColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.share_rounded, color: theme.primaryColor),
                ),
                title: Text(
                  l10n.share,
                  style: theme.bodyStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${status.track.title} — ${status.track.artist}',
                  style: theme.bodyStyle(
                    fontSize: 12,
                    color: theme.textSecondaryColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  ShareHelper.shareTrack(
                    status.track,
                    l10n.shareText(status.track.title, status.track.artist),
                  );
                },
              ),
              const SizedBox(height: 6),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.secondaryColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.auto_awesome_mosaic_rounded,
                    color: theme.secondaryColor,
                  ),
                ),
                title: Text(
                  l10n.shareStory,
                  style: theme.bodyStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          StoryPreviewScreen(track: status.track, theme: theme),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentTheme = ref.watch(themeProvider);
    final theme = ThemeConfig(currentTheme);
    final isScanning = ref.watch(discoveryProvider.select((d) => d.isScanning));
    final l10n = AppLocalizations.of(context)!;

    ref.listen<AsyncValue<MediaStatusModel>>(
      statusStreamProvider,
      (_, next) => _handleStatusUpdate(next),
    );

    ref.listen<AsyncValue<PlayerMetaUpdate>>(
      playerMetaStreamProvider,
      (_, next) {
        next.whenData((meta) {
          if (meta.volume != null) {
            ref.read(volumeProvider.notifier).state = meta.volume!;
          }
          if (meta.isMuted != null) {
            ref.read(isMutedProvider.notifier).state = meta.isMuted!;
          }
          if (meta.repeatMode != null) {
            ref.read(repeatModeProvider.notifier).state = meta.repeatMode!;
          }
          if (meta.shuffle != null) {
            ref.read(shuffleProvider.notifier).state = meta.shuffle!;
          }
        });
      },
    );

    ref.listen<DiscoveryState>(discoveryProvider, (prev, next) {
      final server = next.autoConnectedServer;
      if (server != null && prev?.autoConnectedServer != server) {
        _positionMsNotifier.value = 0;
        _scrubProgressNotifier.value = null;
        setState(() {
          _lastValidStatus = null;
          _errorCount = 0;
          _timedOut = false;
        });
        _startConnectionTimer();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            theme.buildSnackBar(
              message: l10n.autoDiscovered(server.address),
              icon: Icons.radar_rounded,
              isSuccess: true,
            ),
          );
        }
      }
    });

    ref.listen<({String host, int port, String authId})>(
      musicConfigProvider,
      (prev, next) {
        if (prev != null && prev != next && mounted) {
          _positionMsNotifier.value = 0;
          _scrubProgressNotifier.value = null;
          setState(() {
            _lastValidStatus = null;
            _currentTrackId = null;
            _errorCount = 0;
            _timedOut = false;
            _isLiked = false;
            _isDisliked = false;
          });
          _startConnectionTimer();
          _pushWidgetSync(null, isConnected: false);
          Future.wait([
            _syncVolume(),
            _syncShuffle(),
            _syncRepeatMode(),
          ]);
        }
      },
    );

    final shouldShowError =
        _lastValidStatus == null && (_timedOut || _errorCount > 2);
    final effectiveStatus = shouldShowError
        ? null
        : (_lastValidStatus ?? ref.read(statusStreamProvider).valueOrNull);
    final isPlaying = effectiveStatus?.state == PlaybackState.playing;
    final hasTrack = effectiveStatus != null &&
        (effectiveStatus.track.title.isNotEmpty ||
            effectiveStatus.track.artist.isNotEmpty);

    return Scaffold(
      body: Stack(
        children: [
          AnimatedGradientBackground(
            isPlaying: isPlaying,
            colors: theme.backgroundGradient,
          ),
          if (theme.useAlbumArtBlur &&
              effectiveStatus != null &&
              effectiveStatus.track.albumArtUrl != null)
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 600),
                  child: Stack(
                    key: ValueKey(effectiveStatus.track.albumArtUrl),
                    fit: StackFit.expand,
                    children: [
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 36, sigmaY: 36),
                        child: Image.network(
                          effectiveStatus.track.albumArtUrl!,
                          cacheWidth: 160,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.62),
                              Colors.black.withValues(alpha: 0.80),
                              Colors.black.withValues(alpha: 0.92),
                            ],
                            stops: const [0.0, 0.55, 1.0],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          SafeArea(
            child: Column(
              children: [
                _buildTopBar(
                  theme: theme,
                  isConnected: effectiveStatus != null,
                  isScanning: isScanning,
                ),
                Expanded(
                  child: _buildBody(
                    effectiveStatus: effectiveStatus,
                    hasTrack: hasTrack,
                    shouldShowError: shouldShowError,
                    isScanning: isScanning,
                    theme: theme,
                    l10n: l10n,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar({
    required ThemeConfig theme,
    required bool isConnected,
    required bool isScanning,
  }) {
    final config = ref.watch(musicConfigProvider);

    final statusDotColor = isConnected
        ? theme.successColor
        : (isScanning ? theme.warningColor : theme.errorColor);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
      child: Row(
        children: [
          // Interactive Connection Status Pill (tapping opens LAN scanner)
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => _openNetworkScanner(theme),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: theme.cardColor,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: theme.cardBorderColor),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: statusDotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                '${config.host}:${config.port}',
                                style: theme.tabularStyle(
                                  fontSize: 12,
                                  color: theme.textPrimaryColor,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: theme.textSecondaryColor,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Consumer(
                  builder: (context, ref, _) {
                    final sleepTimer = ref.watch(sleepTimerProvider);
                    if (!sleepTimer.isActive) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: GestureDetector(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const SettingsScreen(),
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: theme.primaryColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: theme.primaryColor.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.bedtime_rounded,
                                size: 14,
                                color: theme.primaryColor,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _formatRemainingTimer(sleepTimer.remaining),
                                style: theme.tabularStyle(
                                  fontSize: 11.5,
                                  color: theme.primaryColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _TopIconButton(
            icon: Icons.search_rounded,
            theme: theme,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SearchScreen()),
            ),
          ),
          const SizedBox(width: 8),
          _TopIconButton(
            icon: Icons.queue_music_rounded,
            theme: theme,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const QueueScreen()),
            ),
          ),
          const SizedBox(width: 8),
          _TopIconButton(
            icon: Icons.tune_rounded,
            theme: theme,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody({
    required MediaStatus? effectiveStatus,
    required bool hasTrack,
    required bool shouldShowError,
    required bool isScanning,
    required ThemeConfig theme,
    required AppLocalizations l10n,
  }) {
    if (effectiveStatus == null && shouldShowError) {
      return _buildErrorState(theme, l10n, isScanning);
    }
    if (effectiveStatus == null) {
      return _buildLoadingState(theme, l10n, isScanning);
    }
    if (!hasTrack) {
      return _buildIdleState(theme, l10n);
    }
    return _buildPlayerContent(effectiveStatus, theme, l10n);
  }

  Widget _buildLoadingState(
    ThemeConfig theme,
    AppLocalizations l10n,
    bool isScanning,
  ) {
    final config = ref.watch(musicConfigProvider);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation(theme.primaryColor),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              isScanning ? l10n.scanningNetwork : l10n.connecting,
              style: theme.displayStyle(fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(
              '${config.host}:${config.port}',
              style: theme.tabularStyle(
                fontSize: 13,
                color: theme.textSecondaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIdleState(ThemeConfig theme, AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 360),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: theme.cardBorderColor),
            boxShadow: theme.cardShadow,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: theme.primaryColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.headphones_rounded,
                  size: 32,
                  color: theme.primaryColor,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                l10n.idleTitle,
                style: theme.displayStyle(fontSize: 20),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.idleSubtitle,
                style: theme.bodyStyle(
                  fontSize: 13.5,
                  color: theme.textSecondaryColor,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SearchScreen()),
                  ),
                  icon: const Icon(Icons.search_rounded, size: 18),
                  label: Text(l10n.search),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.primaryColor,
                    foregroundColor: theme.onPrimaryColor,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(
    ThemeConfig theme,
    AppLocalizations l10n,
    bool isScanning,
  ) {
    final config = ref.watch(musicConfigProvider);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: theme.cardBorderColor),
            boxShadow: theme.cardShadow,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: (isScanning ? theme.primaryColor : theme.errorColor)
                      .withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isScanning ? Icons.radar_rounded : Icons.wifi_off_rounded,
                  size: 30,
                  color: isScanning ? theme.primaryColor : theme.errorColor,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                isScanning ? l10n.scanningNetwork : l10n.connectionLost,
                style: theme.displayStyle(fontSize: 21),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                '${l10n.checkConnection}\n(${config.host}:${config.port})',
                style: theme.bodyStyle(
                  fontSize: 13,
                  color: theme.textSecondaryColor,
                  height: 1.45,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),

              // Embedded LAN Discovery panel so user sees live auto-scan & servers immediately
              NetworkDiscoveryPanel(
                theme: theme,
                onServerConnected: (server) {
                  if (!mounted) return;
                  setState(() {
                    _lastValidStatus = null;
                    _errorCount = 0;
                    _timedOut = false;
                  });
                  _startConnectionTimer();
                  ScaffoldMessenger.of(context).showSnackBar(
                    theme.buildSnackBar(
                      message: l10n.connectedTo(server.address),
                      icon: Icons.check_circle_rounded,
                      isSuccess: true,
                    ),
                  );
                },
              ),

              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _manualReconnect,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(l10n.reconnect),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.textPrimaryColor,
                        side: BorderSide(color: theme.cardBorderColor),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const SettingsScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(l10n.settings),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.textPrimaryColor,
                        side: BorderSide(color: theme.cardBorderColor),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerContent(
    MediaStatus status,
    ThemeConfig theme,
    AppLocalizations l10n,
  ) {
    final isPlaying = status.state == PlaybackState.playing;
    final volumeValue = ref.watch(volumeProvider);
    final isMuted = ref.watch(isMutedProvider);
    final isShuffle = ref.watch(shuffleProvider);
    final repeatMode = ref.watch(repeatModeProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxArtByWidth = constraints.maxWidth - 48;
        final availableForArt = constraints.maxHeight - 332;
        final artSize =
            math.min(maxArtByWidth, availableForArt).clamp(132.0, 300.0);
        final compact = constraints.maxHeight < 580;

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(24, compact ? 4 : 8, 24, compact ? 12 : 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, constraints.maxHeight - (compact ? 16 : 28)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                SizedBox(height: compact ? 4 : 10),
                // Responsive hero album art with tactile play/pause scale
                AnimatedScale(
                  scale: isPlaying ? 1.0 : 0.94,
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    width: artSize,
                    height: artSize,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isPlaying ? 0.46 : 0.24,
                          ),
                          blurRadius: isPlaying ? 40 : 20,
                          offset: Offset(0, isPlaying ? 18 : 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 420),
                        child: status.track.albumArtUrl != null
                            ? Image.network(
                                status.track.albumArtUrl!,
                                key: ValueKey(status.track.albumArtUrl),
                                cacheWidth: 720,
                                fit: BoxFit.cover,
                                width: artSize,
                                height: artSize,
                                errorBuilder: (_, __, ___) =>
                                    _buildPlaceholderArt(theme, artSize),
                              )
                            : _buildPlaceholderArt(theme, artSize),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: compact ? 14 : 24),

                // Track title, artist, and inline reactions / share
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            status.track.title,
                            style: theme.displayStyle(
                              fontSize: compact ? 20 : 22,
                              fontWeight: FontWeight.w700,
                              height: 1.18,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (status.track.artist.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              status.track.artist,
                              style: theme.bodyStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: theme.textSecondaryColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: l10n.share,
                      onPressed: () => _showShareMenu(theme, status),
                      icon: Icon(
                        Icons.ios_share_rounded,
                        color: theme.textSecondaryColor,
                        size: 20,
                      ),
                      constraints:
                          const BoxConstraints(minWidth: 38, minHeight: 38),
                      padding: EdgeInsets.zero,
                    ),
                    IconButton(
                      onPressed: () => _toggleReaction(isLike: false),
                      icon: Icon(
                        _isDisliked
                            ? Icons.thumb_down_rounded
                            : Icons.thumb_down_outlined,
                        color: _isDisliked
                            ? theme.errorColor
                            : theme.textSecondaryColor,
                        size: 20,
                      ),
                      constraints:
                          const BoxConstraints(minWidth: 38, minHeight: 38),
                      padding: EdgeInsets.zero,
                    ),
                    IconButton(
                      onPressed: () => _toggleReaction(isLike: true),
                      icon: Icon(
                        _isLiked
                            ? Icons.thumb_up_rounded
                            : Icons.thumb_up_outlined,
                        color: _isLiked
                            ? theme.primaryColor
                            : theme.textSecondaryColor,
                        size: 20,
                      ),
                      constraints:
                          const BoxConstraints(minWidth: 38, minHeight: 38),
                      padding: EdgeInsets.zero,
                    ),
                  ],
                ),
                SizedBox(height: compact ? 10 : 16),

                // Tactile waveform scrubber + tabular timecodes (isolated from
                // full-screen rebuilds so 1s ticks and 120Hz scrubs only repaint here)
                ValueListenableBuilder<int>(
                  valueListenable: _positionMsNotifier,
                  builder: (context, livePosMs, _) {
                    final durationMs = status.track.durationMs;
                    final effectivePosMs =
                        livePosMs > 0 || _lastValidStatus != null
                            ? livePosMs
                            : status.positionMs;
                    final progress = durationMs <= 0
                        ? 0.0
                        : (effectivePosMs / durationMs).clamp(0.0, 1.0);
                    final liveElapsedSeconds = (() {
                      if (effectivePosMs <= 0) return 0;
                      final elapsed = effectivePosMs ~/ 1000;
                      final total = status.totalSeconds;
                      if (total > 0 && elapsed > total) return total;
                      return elapsed;
                    })();

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        WaveformProgressBar(
                          progress: progress,
                          isPlaying: isPlaying,
                          activeColor: theme.primaryColor,
                          inactiveColor:
                              theme.textSecondaryColor.withValues(alpha: 0.22),
                          height: compact ? 30 : 36,
                          onDragProgressChanged: (pct) {
                            _scrubProgressNotifier.value = pct;
                          },
                          onSeek: (percentage) {
                            final posMs = (durationMs * percentage).round();
                            _positionMsNotifier.value = posMs;
                            _runAction(
                              () => ref
                                  .read(musicApiServiceProvider)
                                  .seekTo(posMs),
                            );
                          },
                        ),
                        const SizedBox(height: 4),
                        ValueListenableBuilder<double?>(
                          valueListenable: _scrubProgressNotifier,
                          builder: (context, scrubPct, _) {
                            final displayedSeconds = scrubPct != null
                                ? ((durationMs * scrubPct) / 1000).round()
                                : liveElapsedSeconds;
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _formatTime(displayedSeconds),
                                  style: theme.tabularStyle(
                                    fontSize: 12,
                                    color: scrubPct != null
                                        ? theme.primaryColor
                                        : theme.textSecondaryColor,
                                  ),
                                ),
                                Text(
                                  _formatTime(status.totalSeconds),
                                  style: theme.tabularStyle(
                                    fontSize: 12,
                                    color: theme.textSecondaryColor,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    );
                  },
                ),
                SizedBox(height: compact ? 12 : 18),

                // Primary transport deck
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: compact ? 10 : 14,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(color: theme.cardBorderColor),
                    boxShadow: theme.cardShadow,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        tooltip: l10n.shuffle,
                        onPressed: () async {
                          HapticFeedback.selectionClick();
                          ref.read(shuffleProvider.notifier).state = !isShuffle;
                          await _runAction(
                            () => ref
                                .read(musicApiServiceProvider)
                                .toggleShuffle(),
                          );
                          await Future.delayed(
                            const Duration(milliseconds: 300),
                          );
                          if (mounted) _syncShuffle();
                        },
                        icon: Icon(
                          Icons.shuffle_rounded,
                          color: isShuffle
                              ? theme.primaryColor
                              : theme.textSecondaryColor,
                          size: 22,
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          _runAction(
                            () => ref
                                .read(musicApiServiceProvider)
                                .sendControl('previous'),
                          );
                        },
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          color: theme.textPrimaryColor,
                          size: 32,
                        ),
                      ),
                      Material(
                        color: theme.playButtonBg,
                        shape: const CircleBorder(),
                        elevation: 4,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            final action = isPlaying ? 'pause' : 'play';
                            _runAction(
                              () => ref
                                  .read(musicApiServiceProvider)
                                  .sendControl(action),
                            );
                          },
                          child: SizedBox(
                            width: compact ? 60 : 68,
                            height: compact ? 60 : 68,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                key: ValueKey(isPlaying),
                                color: theme.playButtonFg,
                                size: compact ? 32 : 36,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          _runAction(
                            () => ref
                                .read(musicApiServiceProvider)
                                .sendControl('next'),
                          );
                        },
                        icon: Icon(
                          Icons.skip_next_rounded,
                          color: theme.textPrimaryColor,
                          size: 32,
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.volume,
                        onPressed: () => _showVolumeSheet(context, theme),
                        icon: Icon(
                          isMuted || volumeValue == 0
                              ? Icons.volume_off_rounded
                              : (volumeValue < 50
                                  ? Icons.volume_down_rounded
                                  : Icons.volume_up_rounded),
                          color: isMuted
                              ? theme.errorColor
                              : theme.textSecondaryColor,
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: compact ? 8 : 12),

                // Subtle utility strip: -10s / volume / repeat / +10s
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _MiniChipButton(
                      icon: Icons.replay_10_rounded,
                      label: '-10s',
                      theme: theme,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _runAction(
                          () => ref.read(musicApiServiceProvider).goBack(10),
                        );
                      },
                    ),
                    _MiniChipButton(
                      icon: isMuted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      label: isMuted ? l10n.mute : '${volumeValue.round()}%',
                      theme: theme,
                      onTap: () => _showVolumeSheet(context, theme),
                    ),
                    _MiniChipButton(
                      icon: repeatMode == 'ONE'
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      label: repeatMode == 'ONE' ? '1' : l10n.repeat,
                      isActive: repeatMode != 'NONE',
                      theme: theme,
                      onTap: () async {
                        HapticFeedback.selectionClick();
                        final nextMode = switch (repeatMode) {
                          'NONE' => 'ALL',
                          'ALL' => 'ONE',
                          _ => 'NONE',
                        };
                        ref.read(repeatModeProvider.notifier).state = nextMode;
                        await _runAction(
                          () => ref
                              .read(musicApiServiceProvider)
                              .switchRepeat(iteration: 1),
                        );
                        _syncRepeatMode();
                      },
                    ),
                    _MiniChipButton(
                      icon: Icons.forward_10_rounded,
                      label: '+10s',
                      theme: theme,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _runAction(
                          () => ref.read(musicApiServiceProvider).goForward(10),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlaceholderArt(ThemeConfig theme, double size) {
    return Container(
      width: size,
      height: size,
      color: theme.surfaceColor,
      child: Icon(
        Icons.music_note_rounded,
        size: size * 0.34,
        color: theme.primaryColor.withValues(alpha: 0.45),
      ),
    );
  }
}

class _TopIconButton extends StatelessWidget {
  final IconData icon;
  final ThemeConfig theme;
  final VoidCallback onPressed;

  const _TopIconButton({
    required this.icon,
    required this.theme,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: theme.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.cardBorderColor),
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: theme.textPrimaryColor, size: 20),
        ),
      ),
    );
  }
}

class _MiniChipButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final ThemeConfig theme;
  final bool isActive;
  final VoidCallback onTap;

  const _MiniChipButton({
    required this.icon,
    required this.label,
    required this.theme,
    this.isActive = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = isActive ? theme.primaryColor : theme.textSecondaryColor;
    return Material(
      color: isActive
          ? theme.primaryColor.withValues(alpha: 0.12)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: theme.tabularStyle(
                  fontSize: 12,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
