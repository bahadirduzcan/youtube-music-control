import '../../domain/entities/track.dart';

class TrackModel extends Track {
  const TrackModel({
    required super.title,
    required super.artist,
    required super.album,
    super.albumArtUrl,
    required super.durationMs,
    super.videoId,
    super.url,
  });

  factory TrackModel.fromJson(Map<String, dynamic> json) {
    final int durationMs;
    final msVal = json['durationMs'] ?? json['DurationMs'];
    final secVal = json['songDuration'] ?? json['SongDuration'];

    if (msVal is num && msVal >= 0) {
      durationMs = msVal.round();
    } else if (secVal is num && secVal >= 0) {
      // Pear Desktop's songDuration is always in seconds (even for >1000s mixes).
      durationMs = (secVal * 1000).round();
    } else {
      durationMs = 0;
    }

    final videoId = (json['videoId'] ?? json['VideoId'])?.toString();
    final url = (json['url'] ?? json['Url'])?.toString();

    return TrackModel(
      title: (json['title'] ?? json['Title'])?.toString() ?? '',
      artist: (json['artist'] ?? json['Artist'])?.toString() ?? '',
      album: (json['album'] ?? json['Album'])?.toString() ?? '',
      albumArtUrl: (json['albumArtUrl'] ??
              json['AlbumArtUrl'] ??
              json['imageSrc'] ??
              json['ImageSrc'])
          ?.toString(),
      durationMs: durationMs,
      videoId: videoId != null && videoId.isNotEmpty ? videoId : null,
      url: url != null && url.isNotEmpty ? url : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'artist': artist,
        'album': album,
        'albumArtUrl': albumArtUrl,
        'durationMs': durationMs,
        if (videoId != null) 'videoId': videoId,
        if (url != null) 'url': url,
      };
}
