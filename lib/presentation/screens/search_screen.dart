import 'dart:async';

import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/parsers/ytm_parsers.dart';
import '../../providers/music_providers.dart';
import '../utils/theme_config.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _debounceTimer;
  List<SearchTrackItem> _results = const [];
  bool _isLoading = false;
  bool _hasSearched = false;
  String? _lastError;
  String? _playingVideoId;
  final Set<String> _addingToQueueIds = {};
  int _searchSeq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    if (query.trim().isEmpty) {
      _searchSeq++;
      setState(() {
        _results = const [];
        _hasSearched = false;
        _isLoading = false;
        _lastError = null;
      });
      return;
    }
    setState(() => _isLoading = true);
    _debounceTimer = Timer(const Duration(milliseconds: 400), () {
      _performSearch(query.trim());
    });
  }

  Future<void> _performSearch(String query) async {
    _debounceTimer?.cancel();
    if (!mounted) return;
    final reqSeq = ++_searchSeq;
    setState(() {
      _isLoading = true;
      _lastError = null;
    });

    try {
      final items =
          await ref.read(musicApiServiceProvider).searchTracks(query);
      if (!mounted || reqSeq != _searchSeq) return;
      setState(() {
        _results = items;
        _isLoading = false;
        _hasSearched = true;
      });
    } catch (e) {
      if (!mounted || reqSeq != _searchSeq) return;
      setState(() {
        _results = const [];
        _isLoading = false;
        _hasSearched = true;
        _lastError = e.toString();
      });
    }
  }

  Future<void> _playNow(String videoId, String title, ThemeConfig theme) async {
    if (_playingVideoId != null) return;
    HapticFeedback.lightImpact();
    setState(() => _playingVideoId = videoId);

    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      theme.buildSnackBar(
        message: '${l10n.playing}: $title',
        icon: Icons.play_arrow_rounded,
        duration: const Duration(seconds: 3),
      ),
    );

    try {
      await ref.read(musicApiServiceProvider).playNow(videoId);
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _playingVideoId = null);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        theme.buildSnackBar(
          message: e.toString(),
          icon: Icons.error_outline_rounded,
          isError: true,
        ),
      );
    }
  }

  Future<void> _addToQueue(String videoId, ThemeConfig theme) async {
    if (!_addingToQueueIds.add(videoId)) return;
    HapticFeedback.selectionClick();
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref.read(musicApiServiceProvider).addToQueue(videoId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        theme.buildSnackBar(
          message: l10n.addedToQueue,
          icon: Icons.playlist_add_check_rounded,
          isSuccess: true,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        theme.buildSnackBar(
          message: e.toString(),
          icon: Icons.error_outline_rounded,
          isError: true,
        ),
      );
    } finally {
      _addingToQueueIds.remove(videoId);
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
              _buildSearchBar(theme, l10n),
              Expanded(child: _buildContent(theme, l10n)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(ThemeConfig theme, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back_rounded, color: theme.textPrimaryColor),
            onPressed: () => Navigator.pop(context),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchController,
              builder: (context, value, _) {
                return Container(
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.cardBorderColor),
                  ),
                  child: TextField(
                    controller: _searchController,
                    focusNode: _focusNode,
                    onChanged: _onSearchChanged,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (q) {
                      final trimmed = q.trim();
                      if (trimmed.isNotEmpty) _performSearch(trimmed);
                    },
                    style: theme.bodyStyle(fontSize: 15),
                    decoration: InputDecoration(
                      hintText: l10n.searchHint,
                      hintStyle: theme.bodyStyle(
                        fontSize: 15,
                        color: theme.textSecondaryColor,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: theme.primaryColor,
                        size: 20,
                      ),
                      suffixIcon: value.text.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                color: theme.textSecondaryColor,
                                size: 20,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                _onSearchChanged('');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                    ),
                  ),
                );
              },
            ),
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

    if (_hasSearched && _results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 54,
                color: theme.textSecondaryColor.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 14),
              Text(
                _lastError ?? l10n.searchEmpty,
                style: theme.bodyStyle(
                  fontSize: 14.5,
                  color: theme.textSecondaryColor,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (!_hasSearched) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 56,
              color: theme.primaryColor.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.searchHint,
              style: theme.bodyStyle(
                fontSize: 15,
                color: theme.textSecondaryColor,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: _results.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) =>
          _buildResultItem(_results[index], theme, l10n),
    );
  }

  Widget _buildResultItem(
    SearchTrackItem item,
    ThemeConfig theme,
    AppLocalizations l10n,
  ) {
    final isPlayingThis = _playingVideoId == item.videoId;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _playingVideoId == null
            ? () => _playNow(item.videoId, item.title, theme)
            : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isPlayingThis
                ? theme.primaryColor.withValues(alpha: 0.12)
                : theme.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isPlayingThis
                  ? theme.primaryColor.withValues(alpha: 0.5)
                  : theme.cardBorderColor,
            ),
          ),
          child: Row(
            children: [
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: (item.thumbnail != null &&
                            item.thumbnail!.isNotEmpty)
                        ? Image.network(
                            item.thumbnail!,
                            width: 52,
                            height: 52,
                            cacheWidth: 160,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                _buildPlaceholder(theme),
                          )
                        : _buildPlaceholder(theme),
                  ),
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: Colors.black.withValues(alpha: 0.35),
                      ),
                      child: Center(
                        child: isPlayingThis
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  valueColor: AlwaysStoppedAnimation(
                                    theme.primaryColor,
                                  ),
                                ),
                              )
                            : const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: theme.bodyStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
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
              if (item.duration != null && item.duration!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    item.duration!,
                    style: theme.tabularStyle(
                      fontSize: 12,
                      color: theme.textSecondaryColor,
                    ),
                  ),
                ),
              IconButton(
                tooltip: l10n.addToQueue,
                icon: Icon(
                  Icons.playlist_add_rounded,
                  color: theme.primaryColor,
                  size: 22,
                ),
                onPressed: () => _addToQueue(item.videoId, theme),
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(ThemeConfig theme) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: theme.inputFillColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        Icons.music_note_rounded,
        color: theme.primaryColor.withValues(alpha: 0.5),
        size: 24,
      ),
    );
  }
}
