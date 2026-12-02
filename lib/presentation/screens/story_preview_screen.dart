import 'dart:io';
import 'dart:ui' as ui;

import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/entities/track.dart';
import '../utils/theme_config.dart';

class StoryPreviewScreen extends StatefulWidget {
  final Track track;
  final ThemeConfig theme;

  const StoryPreviewScreen({
    super.key,
    required this.track,
    required this.theme,
  });

  @override
  State<StoryPreviewScreen> createState() => _StoryPreviewScreenState();
}

class _StoryPreviewScreenState extends State<StoryPreviewScreen> {
  final GlobalKey _repaintBoundaryKey = GlobalKey();
  bool _isSharing = false;

  Future<void> _shareStory(AppLocalizations l10n) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);

    try {
      final renderObj = _repaintBoundaryKey.currentContext?.findRenderObject();
      if (renderObj is! RenderRepaintBoundary) {
        throw StateError('Story preview is not ready');
      }
      final image = await renderObj.toImage(pixelRatio: 3.0);
      final byteData = await () async {
        try {
          return await image.toByteData(format: ui.ImageByteFormat.png);
        } finally {
          image.dispose();
        }
      }();
      if (byteData == null) {
        throw StateError('Failed to encode story PNG');
      }
      final pngBytes = byteData.buffer.asUint8List();

      final directory = await getTemporaryDirectory();
      final filePath =
          '${directory.path}/story_${DateTime.now().millisecondsSinceEpoch}.png';
      final file = File(filePath);
      await file.writeAsBytes(pngBytes);

      await Share.shareXFiles(
        [XFile(filePath)],
        text: '${widget.track.title} - ${widget.track.artist}',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          widget.theme.buildSnackBar(
            message: l10n.failedToShare,
            icon: Icons.error_outline_rounded,
            isError: true,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = widget.theme;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0E),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          l10n.storyPreview,
          style: theme.displayStyle(fontSize: 18, color: Colors.white),
        ),
        centerTitle: true,
        actions: [
          if (_isSharing)
            Padding(
              padding: const EdgeInsets.all(14),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(theme.primaryColor),
                ),
              ),
            )
          else
            TextButton.icon(
              onPressed: () => _shareStory(l10n),
              icon: Icon(
                Icons.ios_share_rounded,
                color: theme.primaryColor,
                size: 18,
              ),
              label: Text(
                l10n.share,
                style: theme.bodyStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: theme.primaryColor,
                ),
              ),
            ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: RepaintBoundary(
              key: _repaintBoundaryKey,
              child: _buildStoryTemplate(theme),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStoryTemplate(ThemeConfig theme) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.track.albumArtUrl != null)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Image.network(
                widget.track.albumArtUrl!,
                cacheWidth: 160,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _fallbackBg(theme),
              ),
            )
          else
            _fallbackBg(theme),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.45),
                  Colors.black.withValues(alpha: 0.72),
                  Colors.black.withValues(alpha: 0.88),
                ],
                stops: const [0.0, 0.55, 1.0],
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final artSize = (constraints.maxWidth * 0.62).clamp(110.0, 196.0);
              return Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Spacer(flex: 3),
                    Container(
                      width: artSize,
                      height: artSize,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.5),
                            blurRadius: 32,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: widget.track.albumArtUrl != null
                            ? Image.network(
                                widget.track.albumArtUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    _artFallback(theme),
                              )
                            : _artFallback(theme),
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (widget.track.title.isNotEmpty)
                      Text(
                        widget.track.title,
                        style: theme.displayStyle(
                          fontSize: 22,
                          color: Colors.white,
                          height: 1.2,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 8),
                    if (widget.track.artist.isNotEmpty)
                      Text(
                        widget.track.artist,
                        style: theme.bodyStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withValues(alpha: 0.78),
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const Spacer(flex: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 9),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.music_note_rounded,
                            color: theme.primaryColor,
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'YouTube Music',
                            style: theme.bodyStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.88),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _fallbackBg(ThemeConfig theme) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: theme.backgroundGradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
    );
  }

  Widget _artFallback(ThemeConfig theme) {
    return Container(
      color: const Color(0xFF1A1A22),
      child: Icon(
        Icons.music_note_rounded,
        size: 72,
        color: theme.primaryColor.withValues(alpha: 0.55),
      ),
    );
  }
}
