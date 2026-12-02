import 'package:share_plus/share_plus.dart';

import '../../domain/entities/track.dart';

class ShareHelper {
  static String buildTrackUrl(Track track) {
    if (track.url != null && track.url!.startsWith('http')) {
      return track.url!;
    }
    if (track.videoId != null && track.videoId!.isNotEmpty) {
      return 'https://music.youtube.com/watch?v=${Uri.encodeQueryComponent(track.videoId!)}';
    }
    return 'https://music.youtube.com/search?q=${Uri.encodeComponent('${track.title} ${track.artist}'.trim())}';
  }

  static Future<void> shareTrack(Track track, String shareText) async {
    final url = buildTrackUrl(track);
    await Share.share('$shareText\n$url');
  }
}
