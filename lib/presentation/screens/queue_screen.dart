import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/parsers/ytm_parsers.dart';
import '../../providers/music_providers.dart';
import '../utils/theme_config.dart';

class QueueScreen extends ConsumerStatefulWidget {
  const QueueScreen({super.key});

  @override
  ConsumerState<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends ConsumerState<QueueScreen> {
  final ScrollController _scrollController = ScrollController();
  List<QueueTrackItem> _items = const [];
  bool _hasLoadedOnce = false;
  bool _isLoading = true;
  bool _hasAutoScrolled = false;
  int? _switchingIndex;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadQueue({bool showSpinner = true}) async {
    if (showSpinner || !_hasLoadedOnce) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final parsed = await ref.read(musicApiServiceProvider).getQueueItems();
      if (!mounted) return;
      setState(() {
        _items = parsed;
        _hasLoadedOnce = true;
        _isLoading = false;
        _error = null;
      });
      if (!_hasAutoScrolled) {
        _hasAutoScrolled = true;
        _scrollToSelectedItem();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  void _scrollToSelectedItem() {
    final selectedPos = _items.indexWhere((item) => item.isSelected);
    if (selectedPos <= 2) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      const estimatedItemExtent = 78.0;
      final targetOffset = ((selectedPos - 1) * estimatedItemExtent)
          .clamp(0.0, _scrollController.position.maxScrollExtent);
      _scrollController.jumpTo(targetOffset);
    });
  }

  Future<void> _onQueueItemTap(
    int queueIndex,
    ThemeConfig theme,
    AppLocalizations l10n,
  ) async {
    if (_switchingIndex != null) return;
    HapticFeedback.selectionClick();
    setState(() => _switchingIndex = queueIndex);
    try {
      final api = ref.read(musicApiServiceProvider);
      await api.setQueueIndex(queueIndex);
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      await Future.wait([
        api.refreshStatus(),
        _loadQueue(showSpinner: false),
      ]);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          theme.buildSnackBar(
            message: l10n.failedToPlaySong,
            icon: Icons.error_outline_rounded,
            isError: true,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _switchingIndex = null);
      }
    }
  }

  Future<void> _onQueueItemRemove(
    int queueIndex,
    ThemeConfig theme,
    AppLocalizations l10n,
  ) async {
    HapticFeedback.selectionClick();
    try {
      await ref.read(musicApiServiceProvider).removeFromQueue(queueIndex);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        theme.buildSnackBar(
          message: l10n.removedFromQueue,
          icon: Icons.check_circle_rounded,
          duration: const Duration(seconds: 2),
        ),
      );
      await Future.delayed(const Duration(milliseconds: 220));
      if (mounted) {
        _loadQueue(showSpinner: false);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          theme.buildSnackBar(
            message: l10n.queueError,
            icon: Icons.error_outline_rounded,
            isError: true,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentTheme = ref.watch(themeProvider);
    final theme = ThemeConfig(currentTheme);
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: theme.backgroundGradient,
            stops: const [0.0, 0.35, 0.7, 1.0],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(theme, l10n),
              Expanded(child: _buildContent(theme, l10n)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeConfig theme, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back_rounded, color: theme.textPrimaryColor),
            onPressed: () => Navigator.pop(context),
          ),
          const SizedBox(width: 4),
          Text(
            l10n.upNext,
            style: theme.displayStyle(fontSize: 21),
          ),
          const Spacer(),
          IconButton(
            icon: Icon(Icons.refresh_rounded, color: theme.textSecondaryColor),
            onPressed: _isLoading ? null : _loadQueue,
          ),
        ],
      ),
    );
  }

  Widget _buildContent(ThemeConfig theme, AppLocalizations l10n) {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.8,
          valueColor: AlwaysStoppedAnimation(theme.primaryColor),
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: theme.cardColor,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: theme.cardBorderColor),
              boxShadow: theme.cardShadow,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: theme.errorColor,
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.queueError,
                  style: theme.displayStyle(fontSize: 18),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: theme.bodyStyle(
                    fontSize: 12.5,
                    color: theme.textSecondaryColor,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _loadQueue,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(l10n.retry),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.primaryColor,
                    foregroundColor: theme.onPrimaryColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_music_rounded,
              size: 56,
              color: theme.textSecondaryColor.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.queueEmpty,
              style: theme.bodyStyle(
                fontSize: 16,
                color: theme.textSecondaryColor,
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: theme.primaryColor,
      backgroundColor: theme.overlayBackgroundColor,
      onRefresh: () => _loadQueue(showSpinner: false),
      child: ListView.separated(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) =>
            _buildQueueItem(_items[index], index, theme, l10n),
      ),
    );
  }

  Widget _buildQueueItem(
    QueueTrackItem item,
    int index,
    ThemeConfig theme,
    AppLocalizations l10n,
  ) {
    final isSelected = item.isSelected;
    final isSwitchingThis = _switchingIndex == item.queueIndex;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: (isSelected || _switchingIndex != null)
            ? null
            : () => _onQueueItemTap(item.queueIndex, theme, l10n),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: (isSelected || isSwitchingThis)
                ? theme.primaryColor.withValues(alpha: 0.12)
                : theme.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: (isSelected || isSwitchingThis)
                  ? theme.primaryColor.withValues(alpha: 0.45)
                  : theme.cardBorderColor,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Center(
                  child: isSwitchingThis
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation(theme.primaryColor),
                          ),
                        )
                      : isSelected
                          ? Icon(
                              Icons.graphic_eq_rounded,
                              color: theme.primaryColor,
                              size: 18,
                            )
                          : Text(
                              '${index + 1}',
                              style: theme.tabularStyle(
                                fontSize: 12,
                                color: theme.textSecondaryColor,
                              ),
                            ),
                ),
              ),
              const SizedBox(width: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: (item.thumbnail != null && item.thumbnail!.isNotEmpty)
                    ? Image.network(
                        item.thumbnail!,
                        width: 48,
                        height: 48,
                        cacheWidth: 144,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            _buildPlaceholderImage(theme),
                      )
                    : _buildPlaceholderImage(theme),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      style: theme.bodyStyle(
                        fontSize: 14.5,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w600,
                        color: isSelected
                            ? theme.primaryColor
                            : theme.textPrimaryColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (item.artist.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.artist,
                        style: theme.bodyStyle(
                          fontSize: 12.5,
                          color: theme.textSecondaryColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (item.duration != null && item.duration!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  item.duration!,
                  style: theme.tabularStyle(
                    fontSize: 12,
                    color: theme.textSecondaryColor,
                  ),
                ),
              ],
              if (!isSelected)
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: theme.textSecondaryColor.withValues(alpha: 0.7),
                  ),
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                  onPressed: () =>
                      _onQueueItemRemove(item.queueIndex, theme, l10n),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholderImage(ThemeConfig theme) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: theme.inputFillColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        Icons.music_note_rounded,
        color: theme.primaryColor.withValues(alpha: 0.5),
        size: 20,
      ),
    );
  }
}
