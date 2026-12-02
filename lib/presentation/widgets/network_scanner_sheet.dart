import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/discovered_server.dart';
import '../../providers/music_providers.dart';
import '../utils/theme_config.dart';

/// Opens a modal bottom sheet to discover and connect to Pear Desktop servers
/// on the local network.
Future<void> showNetworkScannerSheet(
  BuildContext context, {
  required ThemeConfig theme,
  int? extraPort,
  void Function(DiscoveredServer server)? onSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return _NetworkScannerBottomSheet(
        theme: theme,
        extraPort: extraPort,
        onSelected: onSelected,
      );
    },
  );
}

class _NetworkScannerBottomSheet extends ConsumerStatefulWidget {
  final ThemeConfig theme;
  final int? extraPort;
  final void Function(DiscoveredServer server)? onSelected;

  const _NetworkScannerBottomSheet({
    required this.theme,
    this.extraPort,
    this.onSelected,
  });

  @override
  ConsumerState<_NetworkScannerBottomSheet> createState() =>
      _NetworkScannerBottomSheetState();
}

class _NetworkScannerBottomSheetState
    extends ConsumerState<_NetworkScannerBottomSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = ref.read(discoveryProvider);
      if (!state.isScanning && state.servers.isEmpty) {
        ref.read(discoveryProvider.notifier).startScan(
              extraPorts: widget.extraPort != null ? [widget.extraPort!] : [],
            );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = widget.theme;
    final maxHeight = MediaQuery.of(context).size.height * 0.72;

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: theme.overlayBackgroundColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(color: theme.cardBorderColor),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.textSecondaryColor.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: theme.primaryColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.radar_rounded,
                    color: theme.primaryColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.networkScannerTitle,
                        style: theme.displayStyle(fontSize: 18),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.networkScannerSubtitle,
                        style: theme.bodyStyle(
                          fontSize: 12,
                          color: theme.textSecondaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Flexible(
              child: SingleChildScrollView(
                child: NetworkDiscoveryPanel(
                  theme: theme,
                  extraPort: widget.extraPort,
                  onServerConnected: (server) {
                    widget.onSelected?.call(server);
                    if (mounted) {
                      Navigator.of(context).pop();
                    }
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Embeddable LAN discovery panel used in both SettingsScreen and the
/// HomeScreen network scanner modal.
class NetworkDiscoveryPanel extends ConsumerWidget {
  final ThemeConfig theme;
  final int? extraPort;
  final void Function(DiscoveredServer server)? onServerConnected;

  const NetworkDiscoveryPanel({
    super.key,
    required this.theme,
    this.extraPort,
    this.onServerConnected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final discovery = ref.watch(discoveryProvider);
    final currentConfig = ref.watch(musicConfigProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Scan / Stop action button
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  final notifier = ref.read(discoveryProvider.notifier);
                  if (discovery.isScanning) {
                    notifier.cancelScan();
                  } else {
                    notifier.startScan(
                      extraPorts: extraPort != null ? [extraPort!] : const [],
                    );
                  }
                },
                icon: discovery.isScanning
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(
                            theme.onPrimaryColor,
                          ),
                        ),
                      )
                    : const Icon(Icons.radar_rounded, size: 18),
                label: Text(
                  discovery.isScanning ? l10n.stopScan : l10n.scanNetwork,
                  style: theme.bodyStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: theme.onPrimaryColor,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.primaryColor,
                  foregroundColor: theme.onPrimaryColor,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ),

        // Scanning progress indicator
        if (discovery.isScanning) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  discovery.subnets.isNotEmpty
                      ? '${l10n.scanningNetwork} (${discovery.subnets.map((s) => '$s.*').join(', ')})'
                      : l10n.scanningNetwork,
                  style: theme.bodyStyle(
                    fontSize: 12,
                    color: theme.textSecondaryColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (discovery.totalTargets > 0) ...[
                const SizedBox(width: 8),
                Text(
                  '${(discovery.progress * 100).round()}%',
                  style: theme.tabularStyle(
                    fontSize: 12,
                    color: theme.primaryColor,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: discovery.totalTargets > 0 ? discovery.progress : null,
              minHeight: 4,
              backgroundColor: theme.inputFillColor,
              valueColor: AlwaysStoppedAnimation(theme.primaryColor),
            ),
          ),
        ],

        // Results list
        if (discovery.servers.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            l10n.serversFound(discovery.servers.length),
            style: theme.bodyStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: theme.textSecondaryColor,
            ),
          ),
          const SizedBox(height: 8),
          ...discovery.servers.map((server) {
            final isCurrent = server.host == currentConfig.host &&
                server.port == currentConfig.port;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _DiscoveredServerTile(
                server: server,
                isCurrent: isCurrent,
                theme: theme,
                l10n: l10n,
                onTap: () async {
                  try {
                    await ref
                        .read(discoveryProvider.notifier)
                        .connectToServer(server);
                    if (!context.mounted) return;
                    onServerConnected?.call(server);
                  } catch (_) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      theme.buildSnackBar(
                        message: l10n.connectionFailed,
                        icon: Icons.error_outline_rounded,
                        isError: true,
                      ),
                    );
                  }
                },
              ),
            );
          }),
        ] else if (discovery.hasScanned && !discovery.isScanning) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: theme.inputFillColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.cardBorderColor),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.wifi_find_rounded,
                  size: 18,
                  color: theme.textSecondaryColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    discovery.error ?? l10n.noServersFound,
                    style: theme.bodyStyle(
                      fontSize: 12.5,
                      color: theme.textSecondaryColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _DiscoveredServerTile extends StatelessWidget {
  final DiscoveredServer server;
  final bool isCurrent;
  final ThemeConfig theme;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  const _DiscoveredServerTile({
    required this.server,
    required this.isCurrent,
    required this.theme,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isCurrent
                ? theme.primaryColor.withValues(alpha: 0.10)
                : theme.inputFillColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isCurrent
                  ? theme.primaryColor.withValues(alpha: 0.5)
                  : theme.cardBorderColor,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: (isCurrent ? theme.successColor : theme.primaryColor)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.computer_rounded,
                  size: 20,
                  color: isCurrent ? theme.successColor : theme.primaryColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      server.address,
                      style: theme.tabularStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: theme.textPrimaryColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      server.hasTrackInfo
                          ? '${server.currentTrackTitle ?? ''}'
                              '${(server.currentTrackArtist?.isNotEmpty ?? false) ? ' · ${server.currentTrackArtist}' : ''}'
                          : '${server.latencyMs} ms · ${server.requiresAuth ? l10n.authRequired : l10n.ready}',
                      style: theme.bodyStyle(
                        fontSize: 12,
                        color: theme.textSecondaryColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isCurrent
                      ? theme.successColor.withValues(alpha: 0.16)
                      : theme.primaryColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isCurrent ? l10n.connected : l10n.tapToConnect,
                  style: theme.bodyStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isCurrent
                        ? theme.successColor
                        : theme.onPrimaryColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
