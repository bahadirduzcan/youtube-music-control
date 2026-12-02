import 'dart:convert';
import 'dart:isolate';

/// Parsed playable search result item extracted from Pear Desktop / Innertube JSON.
class SearchTrackItem {
  final String videoId;
  final String title;
  final String artist;
  final String? thumbnail;
  final String? duration;

  const SearchTrackItem({
    required this.videoId,
    required this.title,
    required this.artist,
    this.thumbnail,
    this.duration,
  });
}

/// Parsed queue item extracted from Pear Desktop `/api/v1/queue` JSON.
class QueueTrackItem {
  final int queueIndex;
  final String? videoId;
  final String title;
  final String artist;
  final String? thumbnail;
  final String? duration;
  final bool isSelected;

  const QueueTrackItem({
    required this.queueIndex,
    this.videoId,
    required this.title,
    required this.artist,
    this.thumbnail,
    this.duration,
    required this.isSelected,
  });
}

const int _isolateThresholdBytes = 8192;

final RegExp _durationPattern = RegExp(r'^\d+:\d{2}(:\d{2})?$');

const Set<String> _mediaTypeLabels = {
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

/// Decodes and parses a raw `/api/v1/search` JSON response off the UI thread
/// whenever the payload exceeds [_isolateThresholdBytes].
Future<List<SearchTrackItem>> parseSearchBodyAsync(String rawBody) {
  if (rawBody.length < _isolateThresholdBytes) {
    return Future<List<SearchTrackItem>>.value(parseSearchBody(rawBody));
  }
  return Isolate.run(() => parseSearchBody(rawBody));
}

/// Decodes and parses a raw `/api/v1/queue` JSON response off the UI thread
/// whenever the payload exceeds [_isolateThresholdBytes].
Future<List<QueueTrackItem>> parseQueueBodyAsync(String rawBody) {
  if (rawBody.length < _isolateThresholdBytes) {
    return Future<List<QueueTrackItem>>.value(parseQueueBody(rawBody));
  }
  return Isolate.run(() => parseQueueBody(rawBody));
}

/// Synchronously decodes and parses a raw `/api/v1/search` JSON string.
List<SearchTrackItem> parseSearchBody(String rawBody) {
  if (rawBody.trim().isEmpty) return const [];
  final decoded = jsonDecode(rawBody);
  if (decoded is! Map) return const [];
  return parseSearchResponseMap(Map<String, dynamic>.from(decoded));
}

/// Synchronously decodes and parses a raw `/api/v1/queue` JSON string.
List<QueueTrackItem> parseQueueBody(String rawBody) {
  if (rawBody.trim().isEmpty) return const [];
  final decoded = jsonDecode(rawBody);
  if (decoded is! Map) return const [];
  return parseQueueResponseMap(Map<String, dynamic>.from(decoded));
}

/// Parses Pear Desktop `/api/v1/queue` JSON map into typed queue entries.
List<QueueTrackItem> parseQueueResponseMap(Map<String, dynamic>? queueData) {
  if (queueData == null || queueData['items'] is! List) {
    return const [];
  }

  final items = queueData['items'] as List;
  final result = <QueueTrackItem>[];

  for (int i = 0; i < items.length; i++) {
    final item = items[i];
    if (item is! Map) continue;

    Map? renderer;
    final wrapper = item['playlistPanelVideoWrapperRenderer'];
    if (wrapper is Map && wrapper['primaryRenderer'] is Map) {
      final primary = wrapper['primaryRenderer'] as Map;
      if (primary['playlistPanelVideoRenderer'] is Map) {
        renderer = primary['playlistPanelVideoRenderer'] as Map;
      }
    } else if (item['playlistPanelVideoRenderer'] is Map) {
      renderer = item['playlistPanelVideoRenderer'] as Map;
    }

    if (renderer == null) continue;

    final title = _extractRunsText(renderer['title'])?.trim();
    if (title == null || title.isEmpty) continue;

    String artist = '';
    final byline = _extractRunsText(renderer['longBylineText']) ??
        _extractRunsText(renderer['shortBylineText']);
    if (byline != null && byline.isNotEmpty) {
      artist = byline.split(' • ').first.trim();
    }

    String? thumbnail;
    final thumbMap = renderer['thumbnail'];
    if (thumbMap is Map) {
      final thumbs = thumbMap['thumbnails'];
      if (thumbs is List && thumbs.isNotEmpty && thumbs.last is Map) {
        thumbnail = (thumbs.last as Map)['url']?.toString();
      }
    }

    final duration = _extractRunsText(renderer['lengthText'])?.trim();

    result.add(
      QueueTrackItem(
        queueIndex: i,
        videoId: renderer['videoId']?.toString(),
        title: title,
        artist: artist,
        thumbnail: thumbnail,
        duration: (duration != null && duration.isNotEmpty) ? duration : null,
        isSelected: renderer['selected'] == true,
      ),
    );
  }

  return result;
}

/// Parses Pear Desktop / YouTube Music Innertube `/api/v1/search` response map
/// into deduplicated playable track items.
List<SearchTrackItem> parseSearchResponseMap(Map<String, dynamic> response) {
  final parsed = <SearchTrackItem>[];
  final seenVideoIds = <String>{};

  void addIfPlayable(SearchTrackItem? entry) {
    if (entry == null) return;
    if (entry.videoId.isEmpty || entry.title.isEmpty) return;
    if (seenVideoIds.add(entry.videoId)) {
      parsed.add(entry);
    }
  }

  try {
    final unwrapped = _unwrapRendererItems(response);
    if (unwrapped.isNotEmpty) {
      for (final item in unwrapped) {
        if (item['_isTopResult'] == true) {
          final vid = item['videoId']?.toString().trim() ?? '';
          final title = item['title']?.toString().trim() ?? '';
          if (vid.isNotEmpty && title.isNotEmpty) {
            addIfPlayable(
              SearchTrackItem(
                videoId: vid,
                title: title,
                artist: item['artist']?.toString().trim() ?? '',
                thumbnail: item['thumbnail']?.toString(),
                duration: item['duration']?.toString(),
              ),
            );
          }
          continue;
        }
        addIfPlayable(_extractSearchItem(item));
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
        if (item is! Map) continue;
        addIfPlayable(_extractSearchItem(Map<String, dynamic>.from(item)));
      }
    }
  } catch (_) {}

  return parsed;
}

List<Map<String, dynamic>> _unwrapRendererItems(Map<String, dynamic> response) {
  final items = <Map<String, dynamic>>[];

  for (final key in const [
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
        if (item is Map) items.add(Map<String, dynamic>.from(item));
      }
      if (items.isNotEmpty) return items;
    }
  }

  try {
    final tabs = response['contents']?['tabbedSearchResultsRenderer']?['tabs'];
    if (tabs is List) {
      for (int i = 0; i < tabs.length; i++) {
        final tab = tabs[i];
        if (tab is Map && tab['tabRenderer'] is Map) {
          final tabRenderer = tab['tabRenderer'] as Map;
          if (tabRenderer['selected'] == true || i == 0) {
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
  String? fallbackArtist,
]) {
  if (depth > 15 || json == null) return;

  if (json is Map) {
    final cardRaw = json['musicCardShelfRenderer'];
    if (cardRaw is Map) {
      final videoId = _deepFind(cardRaw['onTap'], 'videoId') ??
          _deepFind(cardRaw['title'], 'videoId');
      if (videoId != null) {
        final title = _extractRunsText(cardRaw['title']);
        String? artist;
        String? duration;
        final subtitle = cardRaw['subtitle'];
        if (subtitle is Map && subtitle['runs'] is List) {
          final joined = _extractRunsText(subtitle) ?? '';
          final parts = joined.split(' • ');
          if (parts.length >= 3) {
            artist = parts[1];
            duration = parts.last;
          } else if (parts.length == 2) {
            artist = parts[1];
          }
        }
        String? thumbnail;
        final thumbRenderer = cardRaw['thumbnail'];
        if (thumbRenderer is Map) {
          final musicThumb = thumbRenderer['musicThumbnailRenderer'];
          if (musicThumb is Map && musicThumb['thumbnail'] is Map) {
            final thumbs = (musicThumb['thumbnail'] as Map)['thumbnails'];
            if (thumbs is List && thumbs.isNotEmpty && thumbs.last is Map) {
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
      // When the top card is an Artist (no videoId), songs nested inside
      // cardRaw['contents'] omit the artist name in their flexColumns because
      // it is implied by the card header — pass the card title as fallback.
      final cardPageType = _deepFind(cardRaw['title'], 'pageType') ?? '';
      final cardArtistFallback =
          (videoId == null && cardPageType.contains('ARTIST'))
              ? _extractRunsText(cardRaw['title'])?.trim()
              : null;
      _extractFromSections(
        cardRaw['contents'],
        items,
        depth + 1,
        cardArtistFallback ?? fallbackArtist,
      );
    }

    for (final rendererKey in const [
      'musicResponsiveListItemRenderer',
      'playlistPanelVideoRenderer',
      'musicTwoRowItemRenderer',
      'musicCardRenderer',
    ]) {
      final candidate = json[rendererKey];
      if (candidate is Map) {
        final map = Map<String, dynamic>.from(candidate);
        if (fallbackArtist != null && fallbackArtist.isNotEmpty) {
          map['_fallbackArtist'] = fallbackArtist;
        }
        items.add(map);
      }
    }

    for (final containerKey in const [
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
        _extractFromSections(
          json[containerKey],
          items,
          depth + 1,
          fallbackArtist,
        );
      }
    }
  } else if (json is List) {
    for (final item in json) {
      _extractFromSections(
        item,
        items,
        depth + 1,
        fallbackArtist,
      );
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
    final runs = data['runs'];
    if (runs is List) {
      final buf = StringBuffer();
      for (final r in runs) {
        if (r is Map && r['text'] != null) {
          buf.write(r['text']);
        }
      }
      return buf.toString();
    }
    if (data['text'] is String) return data['text'] as String;
  }
  return null;
}

SearchTrackItem? _extractSearchItem(Map<String, dynamic> item) {
  try {
    final videoId = (item['videoId']?.toString() ??
            item['id']?.toString() ??
            (item['playlistItemData'] is Map
                ? (item['playlistItemData'] as Map)['videoId']?.toString()
                : null) ??
            _deepFind(item['overlay'], 'videoId') ??
            _deepFind(item['navigationEndpoint'], 'videoId'))
        ?.trim();

    String? title = _extractRunsText(item['title']) ??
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

    String? artist =
        (item['artist'] is String ? item['artist'] as String : null) ??
            (item['author'] is String ? item['author'] as String : null) ??
            _extractRunsText(item['longBylineText']) ??
            _extractRunsText(item['shortBylineText']);

    String? duration;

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
                final pageType = _deepFind(nav['browseEndpoint'], 'pageType');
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

            for (final run in runs.reversed) {
              if (run is! Map) continue;
              final text = run['text']?.toString().trim() ?? '';
              if (_durationPattern.hasMatch(text)) {
                duration ??= text;
                break;
              }
            }

            if (artist == null) {
              final buf = StringBuffer();
              for (final r in runs) {
                if (r is Map && r['text'] != null) buf.write(r['text']);
              }
              for (final rawPart in buf.toString().split(' • ')) {
                final part = rawPart.trim();
                if (part.isEmpty) continue;
                if (_mediaTypeLabels.contains(part.toLowerCase())) continue;
                if (_durationPattern.hasMatch(part)) continue;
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

    String? thumbnail;
    if (item['thumbnail'] is String) {
      thumbnail = item['thumbnail'] as String;
    } else if (item['thumbnail'] is Map) {
      final thumbData = item['thumbnail'] as Map;
      if (thumbData['thumbnails'] is List) {
        final thumbs = thumbData['thumbnails'] as List;
        if (thumbs.isNotEmpty && thumbs.last is Map) {
          thumbnail = (thumbs.last as Map)['url']?.toString();
        }
      } else if (thumbData['musicThumbnailRenderer'] is Map) {
        final renderer = thumbData['musicThumbnailRenderer'] as Map;
        if (renderer['thumbnail'] is Map) {
          final innerThumbs = (renderer['thumbnail'] as Map)['thumbnails'];
          if (innerThumbs is List &&
              innerThumbs.isNotEmpty &&
              innerThumbs.last is Map) {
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

    final cleanTitle = title?.trim() ?? '';
    if (cleanTitle.isEmpty || videoId == null || videoId.isEmpty) {
      return null;
    }

    final resolvedArtist =
        (artist != null && artist.trim().isNotEmpty)
            ? artist.trim()
            : (item['_fallbackArtist'] is String
                ? (item['_fallbackArtist'] as String).trim()
                : '');

    return SearchTrackItem(
      videoId: videoId,
      title: cleanTitle,
      artist: resolvedArtist,
      thumbnail: thumbnail,
      duration: duration,
    );
  } catch (_) {
    return null;
  }
}
