import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'download_manager.dart';
import 'models.dart';
import 'music_player_service.dart';
import 'music_prefs.dart';
import 'now_playing_screen.dart';

class Artwork extends StatelessWidget {
  const Artwork({super.key, required this.url, this.size = 52, this.radius = 12});

  /// An https URL (Jamendo) or an absolute file path (imported songs).
  final String url;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final placeholder = Container(
      width: size,
      height: size,
      color: c.cardAlt,
      child: Icon(Icons.music_note_rounded, color: c.muted, size: size * 0.45),
    );
    final px = (size * MediaQuery.of(context).devicePixelRatio).round();
    Widget image;
    if (url.isEmpty) {
      image = placeholder;
    } else if (url.startsWith('/')) {
      image = Image.file(
        File(url),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: px,
        errorBuilder: (_, __, ___) => placeholder,
      );
    } else {
      image = Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder, // offline: no artwork
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: image);
  }
}

/// One song row: artwork, title, artist · length · license, and a download
/// control that reflects the real download state.
class TrackTile extends StatelessWidget {
  const TrackTile({super.key, required this.track, required this.onPlay});
  final MusicTrack track;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final player = MusicPlayerService.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([DownloadManager.instance, player]),
      builder: (context, _) {
        final it = DownloadManager.instance.items[track.id];
        final isCurrent = player.current?.id == track.id;
        final meta = [
          track.artistName,
          if (track.duration > 0) fmtDuration(track.duration),
          if (track.licenseLabel.isNotEmpty) track.licenseLabel,
        ].where((e) => e.isNotEmpty).join(' · ');
        return InkWell(
          onTap: onPlay,
          onLongPress: () => showTrackActions(context, track),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Artwork(url: track.image),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: txt(context,
                            size: 15,
                            weight: FontWeight.w700,
                            color: isCurrent ? c.accent : null),
                      ),
                      const SizedBox(height: 2),
                      Text(meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: txt(context, size: 12, color: c.muted)),
                      if (it != null && it.state != DlState.completed && it.error != null)
                        Text(it.error!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: txt(context, size: 11, color: c.orange)),
                    ],
                  ),
                ),
                DownloadButton(track: track, item: it),
              ],
            ),
          ),
        );
      },
    );
  }
}

class DownloadButton extends StatelessWidget {
  const DownloadButton({super.key, required this.track, required this.item});
  final MusicTrack track;
  final DownloadItem? item;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final it = item;
    Widget icon;
    VoidCallback? onTap;
    String tip;

    if (it == null) {
      if (!track.canDownload) {
        icon = Icon(Icons.lock_outline_rounded, color: c.muted);
        tip = 'Download not permitted';
        onTap = () => showTSnack(
            context, 'The artist has not allowed downloads for this track. You can still stream it.');
      } else {
        icon = Icon(Icons.download_rounded, color: c.accent);
        tip = 'Download';
        onTap = () async {
          await DownloadManager.instance.download(track);
          if (context.mounted && DownloadManager.instance.wifiOnly) {
            final item = DownloadManager.instance.items[track.id];
            if (item?.state == DlState.paused && item?.error != null) {
              showTSnack(context, item!.error!);
            }
          }
        };
      }
    } else {
      tip = 'Download options';
      onTap = () => showDownloadActions(context, it);
      switch (it.state) {
        case DlState.completed:
          icon = Icon(Icons.check_circle_rounded, color: c.green);
        case DlState.downloading:
          icon = SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              value: it.progress > 0 ? it.progress : null,
              strokeWidth: 3,
            ),
          );
        case DlState.queued:
          icon = Icon(Icons.hourglass_top_rounded, color: c.muted);
        case DlState.paused:
          icon = Icon(Icons.pause_circle_outline_rounded, color: c.orange);
        case DlState.failed:
          icon = Icon(Icons.error_outline_rounded, color: c.red);
        case DlState.unavailable:
          icon = Icon(Icons.block_rounded, color: c.red);
      }
    }
    return IconButton(tooltip: tip, onPressed: onTap, icon: icon);
  }
}

String dlStateLabel(DownloadItem it) {
  switch (it.state) {
    case DlState.completed:
      return 'Downloaded · ${fmtBytes(it.bytes)}';
    case DlState.downloading:
      return it.total > 0
          ? 'Downloading ${(it.progress * 100).round()}% · ${fmtBytes(it.received)} of ${fmtBytes(it.total)}'
          : 'Downloading…';
    case DlState.queued:
      return 'Waiting in queue';
    case DlState.paused:
      return it.error ?? 'Paused · ${fmtBytes(it.received)} saved';
    case DlState.failed:
      return it.error ?? 'Download failed';
    case DlState.unavailable:
      return it.error ?? 'No longer available for download';
  }
}

Future<void> showDownloadActions(BuildContext context, DownloadItem start) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => AnimatedBuilder(
      animation: DownloadManager.instance,
      builder: (ctx, _) {
        final c = ctx.tc;
        final m = DownloadManager.instance;
        final it = m.items[start.track.id];
        if (it == null) {
          return const SizedBox(height: 120, child: Center(child: Text('Removed')));
        }
        Widget action(IconData icon, String label, VoidCallback f, {Color? color}) => ListTile(
              leading: Icon(icon, color: color),
              title: Text(label),
              onTap: () {
                Navigator.pop(ctx);
                f();
              },
            );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.track.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: txt(ctx, size: 17, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(dlStateLabel(it), style: txt(ctx, size: 13, color: c.muted)),
                if (it.state == DlState.downloading || it.state == DlState.paused) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(value: it.progress > 0 ? it.progress : null),
                ],
                const SizedBox(height: 8),
                if (it.state == DlState.downloading)
                  action(Icons.pause_rounded, 'Pause', () => m.pause(it.track.id)),
                if (it.state == DlState.paused)
                  action(Icons.play_arrow_rounded, 'Resume', () => m.resume(it.track.id)),
                if (it.state == DlState.failed)
                  action(Icons.refresh_rounded, 'Retry', () => m.retry(it.track.id)),
                if (it.state != DlState.completed)
                  action(Icons.close_rounded, 'Cancel and remove', () => m.cancel(it.track.id),
                      color: c.red),
                if (it.state == DlState.completed)
                  action(Icons.delete_outline_rounded, 'Delete download',
                      () => confirmDelete(context, 'Delete “${it.track.name}” from this device?',
                          () => m.deleteTrack(it.track.id)),
                      color: c.red),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> confirmDelete(BuildContext context, String message, VoidCallback onYes) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete download?'),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
      ],
    ),
  );
  if (ok == true) onYes();
}

/// One extra entry in the track actions sheet.
class TrackAction {
  const TrackAction(this.icon, this.label, this.onTap, {this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
}

/// Long-press / overflow menu shared by Jamendo and imported songs.
Future<void> showTrackActions(
  BuildContext context,
  MusicTrack t, {
  List<TrackAction> extra = const [],
}) {
  final messenger = context;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final c = ctx.tc;
      final svc = MusicPlayerService.instance;
      return AnimatedBuilder(
        animation: MusicPrefs.instance,
        builder: (ctx, _) {
          final fav = MusicPrefs.instance.isFavorite(t.id);
          Widget act(IconData icon, String label, VoidCallback f, {Color? color}) => ListTile(
                minTileHeight: 52,
                leading: Icon(icon, color: color),
                title: Text(label, style: color == null ? null : TextStyle(color: color)),
                onTap: () {
                  Navigator.pop(ctx);
                  f();
                },
              );
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Row(
                      children: [
                        Artwork(url: t.image, size: 48, radius: 10),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: txt(ctx, size: 16, weight: FontWeight.w700)),
                              Text(t.artistName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: txt(ctx, size: 13, color: c.muted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  act(Icons.playlist_play_rounded, 'Play next', () async {
                    await svc.enqueue(t, playNext: true);
                    if (messenger.mounted) showTSnack(messenger, 'Will play next');
                  }),
                  act(Icons.queue_music_rounded, 'Add to queue', () async {
                    await svc.enqueue(t);
                    if (messenger.mounted) showTSnack(messenger, 'Added to queue');
                  }),
                  act(
                    fav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    fav ? 'Remove from favorites' : 'Add to favorites',
                    () => MusicPrefs.instance.toggleFavorite(t),
                    color: fav ? c.accent : null,
                  ),
                  for (final a in extra)
                    act(a.icon, a.label, a.onTap, color: a.danger ? c.red : null),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Mini player pinned to the bottom of every music screen. Tap it to open
/// the full Now Playing screen.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final p = MusicPlayerService.instance;
    return AnimatedBuilder(
      animation: p,
      builder: (context, _) {
        final t = p.current;
        final c = context.tc;
        if (t == null) return const SizedBox.shrink();
        final narrow = MediaQuery.of(context).size.width < 360;
        return SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.cardAlt,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.border),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => openNowPlaying(context),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 4, 4),
                      child: Row(
                        children: [
                          Semantics(
                            label: 'Open Now Playing',
                            child: Artwork(url: t.image, size: 44, radius: 10),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: txt(context, size: 14, weight: FontWeight.w700)),
                                Text(p.error ?? t.artistName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: txt(context,
                                        size: 12, color: p.error != null ? c.orange : c.muted)),
                              ],
                            ),
                          ),
                          if (!narrow)
                            IconButton(
                              tooltip: 'Previous',
                              onPressed: p.previous,
                              icon: const Icon(Icons.skip_previous_rounded),
                            ),
                          const PlayPauseButton(size: 38),
                          IconButton(
                            tooltip: 'Next',
                            onPressed: p.player.hasNext ? p.next : null,
                            icon: const Icon(Icons.skip_next_rounded),
                          ),
                          IconButton(
                            tooltip: 'Close player',
                            onPressed: p.stop,
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    StreamBuilder<Duration>(
                      stream: p.player.positionStream,
                      builder: (context, snap) {
                        final pos = snap.data ?? Duration.zero;
                        final dur = p.player.duration ?? Duration(seconds: t.duration);
                        final v = dur.inMilliseconds > 0
                            ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
                            : 0.0;
                        return LinearProgressIndicator(
                          value: v,
                          minHeight: 3,
                          backgroundColor: c.border,
                          valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Play / pause that shows a spinner while the track is loading or buffering.
class PlayPauseButton extends StatelessWidget {
  const PlayPauseButton({super.key, this.size = 38, this.filled = false});
  final double size;

  /// Draws a filled circle behind the icon (used on the Now Playing screen).
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final p = MusicPlayerService.instance;
    final c = context.tc;
    return StreamBuilder<PlayerState>(
      stream: p.player.playerStateStream,
      builder: (context, snap) {
        final st = snap.data;
        final busy = st != null &&
            p.playing &&
            (st.processingState == ProcessingState.loading ||
                st.processingState == ProcessingState.buffering);
        final playing = p.playing;
        final iconColor = filled ? c.onPrimary : c.accent;
        return Semantics(
          button: true,
          label: playing ? 'Pause' : 'Play',
          child: Material(
            color: filled ? c.primary : Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: p.toggle,
              child: SizedBox(
                width: filled ? size + 24 : size + 10,
                height: filled ? size + 24 : size + 10,
                child: Center(
                  child: busy
                      ? SizedBox(
                          width: size * 0.6,
                          height: size * 0.6,
                          child: CircularProgressIndicator(strokeWidth: 3, color: iconColor),
                        )
                      : Icon(
                          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          size: filled ? size : size * 0.95,
                          color: iconColor,
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Generic paginator used for infinite scrolling.
class Paged<T> {
  Paged(this.loader, {this.pageSize = 20});
  final Future<List<T>> Function(int offset, int limit) loader;
  final int pageSize;
  final List<T> items = [];
  bool loading = false;
  bool hasMore = true;
  String? error;

  Future<void> loadMore(VoidCallback changed) async {
    if (loading || !hasMore) return;
    loading = true;
    error = null;
    changed();
    try {
      final page = await loader(items.length, pageSize);
      items.addAll(page);
      if (page.length < pageSize) hasMore = false;
    } catch (e) {
      error = '$e';
    }
    loading = false;
    changed();
  }

  void reset() {
    items.clear();
    hasMore = true;
    error = null;
    loading = false;
  }
}
