import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/music_providers.dart';
import '../utils/theme_config.dart';

class QueueScreen extends ConsumerStatefulWidget {
  const QueueScreen({super.key});

  @override
  ConsumerState<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends ConsumerState<QueueScreen> {
  final ScrollController _scrollController = ScrollController();
  Map<String, dynamic>? _queueData;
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
    if (showSpinner || _queueData == null) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final queueInfo = await ref.read(musicApiServiceProvider).getQueue();
      if (!mounted) return;
      setState(() {
        _queueData = queueInfo;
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
    final items = _parseQueueItems();
    final selectedPos = items.indexWhere((item) => item['selected'] == true);
    if (selectedPos <= 2) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      const estimatedItemExtent = 78.0;
      final targetOffset = ((selectedPos - 1) * estimatedItemExtent)
          .clamp(0.0, _scrollController.position.maxScrollExtent);
      _scrollController.jumpTo(targetOffset);
    });
  }

  List<Map<String, dynamic>> _parseQueueItems() {
    final queueItems = <Map<String, dynamic>>[];
    if (_queueData == null || !_queueData!.containsKey('items')) {
      return queueItems;
    }
    try {
      final items = _queueData!['items'];
      if (items is! List) return queueItems;
      for (int i = 0; i < items.length; i++) {
        final item = items[i];
        if (item is! Map) continue;
        Map<String, dynamic>? renderer;
        if (item.containsKey('playlistPanelVideoWrapperRenderer') &&
            item['playlistPanelVideoWrapperRenderer'] is Map) {
          final wrapper = item['playlistPanelVideoWrapperRenderer'] as Map;
          if (wrapper['primaryRenderer'] is Map) {
            final primary = wrapper['primaryRenderer'] as Map;
            if (primary['playlistPanelVideoRenderer'] is Map) {
              renderer = Map<String, dynamic>.from(
                primary['playlistPanelVideoRenderer'] as Map,
              );
            }
          }
        } else if (item['playlistPanelVideoRenderer'] is Map) {
          renderer = Map<String, dynamic>.from(
            item['playlistPanelVideoRenderer'] as Map,
          );
        }
        if (renderer != null) {
          renderer['_queueIndex'] = i;
          queueItems.add(renderer);
        }
      }
    } catch (_) {
      return const [];
    }
    return queueItems;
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
      await Future.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      await api.refreshStatus();
      if (!mounted) return;
      await _loadQueue(showSpinner: false);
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

    final queueItems = _parseQueueItems();
    if (queueItems.isEmpty) {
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
        itemCount: queueItems.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) =>
            _buildQueueItem(queueItems[index], index, theme, l10n),
      ),
    );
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
      await Future.delayed(const Duration(milliseconds: 250));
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

  Widget _buildQueueItem(
    Map<String, dynamic> item,
    int index,
    ThemeConfig theme,
    AppLocalizations l10n,
  ) {
    String? title;
    String? artist;
    String? thumbnail;
    String? duration;
    final isSelected = item['selected'] == true;
    final queueIndex = item['_queueIndex'] as int? ?? index;

    try {
      if (item['title'] is Map) {
        final runs = (item['title'] as Map)['runs'];
        if (runs is List && runs.isNotEmpty) {
          title = runs
              .whereType<Map>()
              .map((r) => r['text']?.toString() ?? '')
              .join('')
              .trim();
        }
      }
      if (item['longBylineText'] is Map) {
        final runs = (item['longBylineText'] as Map)['runs'];
        if (runs is List && runs.isNotEmpty) {
          final joined = runs
              .whereType<Map>()
              .map((r) => r['text']?.toString() ?? '')
              .join('');
          artist = joined.split(' • ').first.trim();
        }
      }
      if (item['thumbnail'] is Map) {
        final thumbs = (item['thumbnail'] as Map)['thumbnails'];
        if (thumbs is List && thumbs.isNotEmpty && thumbs.last is Map) {
          thumbnail = (thumbs.last as Map)['url']?.toString();
        }
      }
      if (item['lengthText'] is Map) {
        final runs = (item['lengthText'] as Map)['runs'];
        if (runs is List && runs.isNotEmpty && runs[0] is Map) {
          duration = runs[0]['text']?.toString();
        }
      }
    } catch (_) {}

    if (title == null || title.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    final isSwitchingThis = _switchingIndex == queueIndex;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: (isSelected || _switchingIndex != null)
            ? null
            : () => _onQueueItemTap(queueIndex, theme, l10n),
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
                child: (thumbnail != null && thumbnail.isNotEmpty)
                    ? Image.network(
                        thumbnail,
                        width: 48,
                        height: 48,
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
                      title,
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
                    if (artist != null && artist.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        artist,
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
              if (duration != null && duration.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  duration,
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
                  onPressed: () => _onQueueItemRemove(queueIndex, theme, l10n),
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
