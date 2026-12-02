import 'dart:async';

import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  List<Map<String, dynamic>> _results = [];
  bool _isLoading = false;
  bool _hasSearched = false;
  String? _lastError;
  String? _playingVideoId;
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
        _results = [];
        _hasSearched = false;
        _isLoading = false;
        _lastError = null;
      });
      return;
    }
    setState(() => _isLoading = true);
    _debounceTimer = Timer(const Duration(milliseconds: 450), () {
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
      final response = await ref.read(musicApiServiceProvider).search(query);
      if (!mounted || reqSeq != _searchSeq) return;
      final items = _parseSearchResults(response);
      setState(() {
        _results = items;
        _isLoading = false;
        _hasSearched = true;
      });
    } catch (e) {
      if (!mounted || reqSeq != _searchSeq) return;
      setState(() {
        _results = [];
        _isLoading = false;
        _hasSearched = true;
        _lastError = e.toString();
      });
    }
  }

  List<Map<String, dynamic>> _parseSearchResults(
      Map<String, dynamic> response) {
    final parsed = <Map<String, dynamic>>[];
    final seenVideoIds = <String>{};

    void addIfPlayable(Map<String, dynamic>? entry) {
      if (entry == null) return;
      final vid = entry['videoId']?.toString().trim();
      final title = entry['title']?.toString().trim();
      if (vid == null || vid.isEmpty || title == null || title.isEmpty) return;
      if (seenVideoIds.add(vid)) {
        parsed.add(entry);
      }
    }

    try {
      final unwrapped = _unwrapRendererItems(response);
      if (unwrapped.isNotEmpty) {
        for (final item in unwrapped) {
          if (item['_isTopResult'] == true) {
            addIfPlayable({
              'title': item['title'] ?? '',
              'artist': item['artist'] ?? '',
              'thumbnail': item['thumbnail'],
              'videoId': item['videoId'],
              'duration': item['duration'],
            });
            continue;
          }
          addIfPlayable(_extractItem(item));
        }
        if (parsed.isNotEmpty) return parsed;
      }

      final allLists = <List<dynamic>>[];
      _collectAllLists(response, allLists, 0);

      List<dynamic>? bestList;
      int bestScore = 0;
      for (final list in allLists) {
        int score = 0;
        for (final item in list) {
          if (item is Map) {
            if (_deepFind(item, 'videoId') != null) score += 10;
            if (item.containsKey('videoId')) score += 10;
            if (item.containsKey('title')) score += 5;
            if (item.containsKey('artist') || item.containsKey('author')) {
              score += 3;
            }
          }
        }
        if (score > bestScore) {
          bestScore = score;
          bestList = list;
        }
      }

      if (bestList != null) {
        for (final item in bestList) {
          if (item is! Map<String, dynamic>) continue;
          addIfPlayable(_extractItem(item));
        }
      }
    } catch (e) {
      debugPrint('Parse error: $e');
    }
    return parsed;
  }

  List<Map<String, dynamic>> _unwrapRendererItems(
      Map<String, dynamic> response) {
    final items = <Map<String, dynamic>>[];

    for (final key in [
      'results',
      'items',
      'content',
      'tracks',
      'songs',
      'videos',
    ]) {
      final val = response[key];
      if (val is List) {
        for (final item in val) {
          if (item is Map<String, dynamic>) items.add(item);
        }
        if (items.isNotEmpty) return items;
      }
    }

    try {
      final tabs = response['contents']?['tabbedSearchResultsRenderer']?['tabs'];
      if (tabs is List) {
        for (final tab in tabs) {
          if (tab is Map && tab['tabRenderer'] is Map) {
            final tabRenderer = tab['tabRenderer'] as Map;
            if (tabRenderer['selected'] == true || tabs.indexOf(tab) == 0) {
              _extractFromSections(tabRenderer['content'], items);
              break;
            }
          }
        }
      }
    } catch (_) {}

    if (items.isEmpty) {
      _extractFromSections(response, items);
    }
    return items;
  }

  void _extractFromSections(
    dynamic json,
    List<Map<String, dynamic>> items, [
    int depth = 0,
  ]) {
    if (depth > 15 || json == null) return;

    if (json is Map<String, dynamic>) {
      if (json.containsKey('musicCardShelfRenderer') &&
          json['musicCardShelfRenderer'] is Map<String, dynamic>) {
        final card = json['musicCardShelfRenderer'] as Map<String, dynamic>;
        final videoId = _deepFind(card['onTap'], 'videoId') ??
            _deepFind(card['title'], 'videoId');
        if (videoId != null) {
          final title = _extractRunsText(card['title']);
          String? artist;
          String? duration;
          if (card['subtitle'] is Map) {
            final runs = (card['subtitle'] as Map)['runs'];
            if (runs is List) {
              final textParts = <String>[];
              for (final run in runs) {
                if (run is Map) textParts.add(run['text']?.toString() ?? '');
              }
              final joined = textParts.join('');
              final parts = joined.split(' • ');
              if (parts.length >= 3) {
                artist = parts[1];
                duration = parts.last;
              } else if (parts.length == 2) {
                artist = parts[1];
              }
            }
          }
          String? thumbnail;
          final thumbRenderer = card['thumbnail'];
          if (thumbRenderer is Map) {
            final musicThumb = thumbRenderer['musicThumbnailRenderer'];
            if (musicThumb is Map && musicThumb['thumbnail'] is Map) {
              final thumbs = (musicThumb['thumbnail'] as Map)['thumbnails'];
              if (thumbs is List && thumbs.isNotEmpty) {
                thumbnail = (thumbs.last as Map)['url']?.toString();
              }
            }
          }
          items.add({
            'videoId': videoId,
            'title': title ?? '',
            'artist': artist ?? '',
            'thumbnail': thumbnail,
            'duration': duration,
            '_isTopResult': true,
          });
        }
        _extractFromSections(card['contents'], items, depth + 1);
      }

      for (final rendererKey in [
        'musicResponsiveListItemRenderer',
        'playlistPanelVideoRenderer',
        'musicTwoRowItemRenderer',
        'musicCardRenderer',
      ]) {
        if (json.containsKey(rendererKey) &&
            json[rendererKey] is Map<String, dynamic>) {
          items.add(json[rendererKey] as Map<String, dynamic>);
        }
      }

      for (final containerKey in [
        'contents',
        'content',
        'items',
        'tabs',
        'tabRenderer',
        'sectionListRenderer',
        'musicShelfRenderer',
        'tabbedSearchResultsRenderer',
        'itemSectionRenderer',
        'gridRenderer',
      ]) {
        if (json.containsKey(containerKey)) {
          _extractFromSections(json[containerKey], items, depth + 1);
        }
      }
    } else if (json is List) {
      for (final item in json) {
        _extractFromSections(item, items, depth + 1);
      }
    }
  }

  void _collectAllLists(dynamic json, List<List<dynamic>> results, int depth) {
    if (depth > 10) return;

    if (json is List && json.isNotEmpty && json.first is Map) {
      results.add(json);
    }
    if (json is Map) {
      for (final value in json.values) {
        _collectAllLists(value, results, depth + 1);
      }
    } else if (json is List) {
      for (final item in json) {
        _collectAllLists(item, results, depth + 1);
      }
    }
  }

  String? _deepFind(dynamic json, String key, [int depth = 0]) {
    if (depth > 8) return null;
    if (json is Map) {
      if (json.containsKey(key) && json[key] != null) {
        return json[key].toString();
      }
      for (final value in json.values) {
        final found = _deepFind(value, key, depth + 1);
        if (found != null) return found;
      }
    } else if (json is List) {
      for (final item in json) {
        final found = _deepFind(item, key, depth + 1);
        if (found != null) return found;
      }
    }
    return null;
  }

  String? _extractRunsText(dynamic data) {
    if (data is String) return data;
    if (data is Map) {
      if (data['runs'] is List) {
        final runs = data['runs'] as List;
        return runs
            .whereType<Map>()
            .map((r) => r['text']?.toString() ?? '')
            .join('');
      }
      if (data['text'] is String) return data['text'] as String;
    }
    return null;
  }

  Map<String, dynamic>? _extractItem(Map<String, dynamic> item) {
    String? title;
    String? artist;
    String? thumbnail;
    String? videoId;
    String? duration;

    try {
      videoId = item['videoId']?.toString() ??
          item['id']?.toString() ??
          (item['playlistItemData'] is Map
              ? (item['playlistItemData'] as Map)['videoId']?.toString()
              : null) ??
          _deepFind(item['overlay'], 'videoId') ??
          _deepFind(item['navigationEndpoint'], 'videoId');

      title = _extractRunsText(item['title']) ??
          (item['name'] is String ? item['name'] as String : null);

      if (title == null && item['flexColumns'] is List) {
        final cols = item['flexColumns'] as List;
        if (cols.isNotEmpty && cols[0] is Map) {
          final renderer =
              (cols[0] as Map)['musicResponsiveListItemFlexColumnRenderer'];
          if (renderer is Map) {
            title = _extractRunsText(renderer['text']);
          }
        }
      }

      artist = (item['artist'] is String ? item['artist'] as String : null) ??
          (item['author'] is String ? item['author'] as String : null) ??
          _extractRunsText(item['longBylineText']) ??
          _extractRunsText(item['shortBylineText']);

      if (artist == null && item['flexColumns'] is List) {
        final cols = item['flexColumns'] as List;
        if (cols.length > 1 && cols[1] is Map) {
          final renderer =
              (cols[1] as Map)['musicResponsiveListItemFlexColumnRenderer'];
          if (renderer is Map && renderer['text'] is Map) {
            final runs = (renderer['text'] as Map)['runs'];
            if (runs is List) {
              final artistRuns = <String>[];
              for (final run in runs) {
                if (run is! Map) continue;
                final nav = run['navigationEndpoint'];
                if (nav is Map && nav['browseEndpoint'] is Map) {
                  final pageType =
                      _deepFind(nav['browseEndpoint'], 'pageType');
                  if (pageType != null &&
                      (pageType.contains('ARTIST') ||
                          pageType.contains('CHANNEL'))) {
                    final t = run['text']?.toString().trim();
                    if (t != null && t.isNotEmpty) artistRuns.add(t);
                  }
                }
              }
              if (artistRuns.isNotEmpty) {
                artist = artistRuns.join(', ');
              }

              final durationPattern = RegExp(r'^\d+:\d{2}(:\d{2})?$');
              // Extract duration from runs first
              for (final run in runs.reversed) {
                if (run is! Map) continue;
                final text = run['text']?.toString().trim() ?? '';
                if (durationPattern.hasMatch(text)) {
                  duration ??= text;
                  break;
                }
              }

              // Fallback: split by ' • ' and pick first token that is neither a
              // media-type label nor a duration/view-count string.
              if (artist == null) {
                const typeLabels = {
                  'şarkı',
                  'song',
                  'video',
                  'albüm',
                  'album',
                  'ep',
                  'single',
                  'tekli',
                  'podcast',
                  'bölüm',
                  'episode',
                };
                final texts = runs
                    .whereType<Map>()
                    .map((r) => r['text']?.toString() ?? '')
                    .toList();
                final parts = texts
                    .join('')
                    .split(' • ')
                    .map((p) => p.trim())
                    .where((p) => p.isNotEmpty)
                    .toList();
                for (final part in parts) {
                  final lower = part.toLowerCase();
                  if (typeLabels.contains(lower)) continue;
                  if (durationPattern.hasMatch(part)) continue;
                  artist = part;
                  break;
                }
              }
            }
          }
        }
      }

      if (artist == null && item['artists'] is List) {
        final artists = item['artists'] as List;
        if (artists.isNotEmpty) {
          artist = artists[0] is String
              ? artists[0] as String
              : (artists[0] is Map
                  ? (artists[0]['name'] ?? artists[0]['text'])?.toString()
                  : null);
        }
      }

      if (item['thumbnail'] is String) {
        thumbnail = item['thumbnail'] as String;
      } else if (item['thumbnail'] is Map) {
        final thumbData = item['thumbnail'] as Map;
        if (thumbData['thumbnails'] is List) {
          final thumbs = thumbData['thumbnails'] as List;
          if (thumbs.isNotEmpty) {
            thumbnail = (thumbs.last as Map)['url']?.toString();
          }
        } else if (thumbData['musicThumbnailRenderer'] is Map) {
          final renderer = thumbData['musicThumbnailRenderer'] as Map;
          if (renderer['thumbnail'] is Map) {
            final innerThumbs = (renderer['thumbnail'] as Map)['thumbnails'];
            if (innerThumbs is List && innerThumbs.isNotEmpty) {
              thumbnail = (innerThumbs.last as Map)['url']?.toString();
            }
          }
        } else {
          thumbnail = thumbData['url']?.toString();
        }
      } else if (item['thumbnails'] is List) {
        final thumbs = item['thumbnails'] as List;
        if (thumbs.isNotEmpty && thumbs.last is Map) {
          thumbnail = (thumbs.last as Map)['url']?.toString();
        }
      }

      duration ??= _extractRunsText(item['lengthText']);
      if (duration == null && item['duration'] is String) {
        duration = item['duration'] as String;
      } else if (duration == null && item['duration_seconds'] is num) {
        final secs = (item['duration_seconds'] as num).toInt();
        duration = '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
      }
      if (duration == null && item['fixedColumns'] is List) {
        final cols = item['fixedColumns'] as List;
        if (cols.isNotEmpty && cols[0] is Map) {
          final renderer =
              (cols[0] as Map)['musicResponsiveListItemFixedColumnRenderer'];
          if (renderer is Map) {
            duration = _extractRunsText(renderer['text']);
          }
        }
      }

      if (title == null || title.trim().isEmpty || videoId == null || videoId.isEmpty) {
        return null;
      }

      return {
        'title': title,
        'artist': artist ?? '',
        'thumbnail': thumbnail,
        'videoId': videoId,
        'duration': duration,
      };
    } catch (_) {
      return null;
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
                      if (q.trim().isNotEmpty) _performSearch(q.trim());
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
    Map<String, dynamic> item,
    ThemeConfig theme,
    AppLocalizations l10n,
  ) {
    final title = item['title'] as String? ?? '';
    final artist = item['artist'] as String? ?? '';
    final thumbnail = item['thumbnail'] as String?;
    final videoId = item['videoId'] as String?;
    final duration = item['duration'] as String?;

    if (title.trim().isEmpty) return const SizedBox.shrink();

    final isPlayingThis = videoId != null && _playingVideoId == videoId;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: (videoId != null && _playingVideoId == null)
            ? () => _playNow(videoId, title, theme)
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
                    child: (thumbnail != null && thumbnail.isNotEmpty)
                        ? Image.network(
                            thumbnail,
                            width: 52,
                            height: 52,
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
                      title,
                      style: theme.bodyStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (artist.trim().isNotEmpty) ...[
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
              if (duration != null && duration.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    duration,
                    style: theme.tabularStyle(
                      fontSize: 12,
                      color: theme.textSecondaryColor,
                    ),
                  ),
                ),
              if (videoId != null)
                IconButton(
                  tooltip: l10n.addToQueue,
                  icon: Icon(
                    Icons.playlist_add_rounded,
                    color: theme.primaryColor,
                    size: 22,
                  ),
                  onPressed: () => _addToQueue(videoId, theme),
                  constraints:
                      const BoxConstraints(minWidth: 38, minHeight: 38),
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
