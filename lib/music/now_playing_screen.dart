import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'external_links.dart';
import 'models.dart';
import 'music_player_service.dart';
import 'music_prefs.dart';
import 'music_widgets.dart';

/// Slides the Now Playing screen up from the bottom.
void openNowPlaying(BuildContext context) {
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => const NowPlayingScreen(),
      transitionsBuilder: (_, anim, __, child) => SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
            .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
}

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = MusicPlayerService.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([p, MusicPrefs.instance]),
      builder: (context, _) {
        final t = p.current;
        final c = context.tc;
        return Scaffold(
          appBar: AppBar(
            centerTitle: true,
            leading: IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
              onPressed: () => Navigator.maybePop(context),
            ),
            title: Text('Now Playing', style: txt(context, size: 16, weight: FontWeight.w700)),
            actions: [
              IconButton(
                tooltip: 'Queue',
                icon: const Icon(Icons.queue_music_rounded),
                onPressed: t == null ? null : () => showQueueSheet(context),
              ),
            ],
          ),
          body: t == null
              ? const EmptyState(
                  icon: Icons.music_off_rounded,
                  title: 'Nothing playing',
                  message: 'Pick a song from Jamendo or My Music to start listening.',
                )
              : SafeArea(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final art = math
                          .min(box.maxWidth - 48, box.maxHeight * 0.40)
                          .clamp(150.0, 420.0)
                          .toDouble();
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                            child: Column(
                              children: [
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 300),
                                  child: KeyedSubtree(
                                    key: ValueKey(t.id),
                                    child: Artwork(url: t.image, size: art, radius: 28),
                                  ),
                                ),
                                const SizedBox(height: 24),
                                _titleRow(context, p, t),
                                const SizedBox(height: 6),
                                _sourceRow(context, t),
                                const SizedBox(height: 18),
                                _SeekBar(service: p, track: t),
                                const SizedBox(height: 10),
                                _controls(context, p),
                                const SizedBox(height: 14),
                                if (p.error != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Text(
                                      p.error!,
                                      textAlign: TextAlign.center,
                                      style: txt(context, size: 13, color: c.orange),
                                    ),
                                  ),
                                TextButton.icon(
                                  onPressed: () => showQueueSheet(context),
                                  icon: const Icon(Icons.queue_music_rounded),
                                  label: Text(
                                    p.queue.length - p.index - 1 > 0
                                        ? 'Up next · ${p.queue.length - p.index - 1}'
                                        : 'Queue',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
        );
      },
    );
  }

  Widget _titleRow(BuildContext context, MusicPlayerService p, MusicTrack t) {
    final c = context.tc;
    final fav = MusicPrefs.instance.isFavorite(t.id);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: txt(context, size: 22, weight: FontWeight.w700, height: 1.2),
              ),
              const SizedBox(height: 4),
              Text(
                t.albumName.isEmpty ? t.artistName : '${t.artistName} · ${t.albumName}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: txt(context, size: 14, color: c.muted),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: fav ? 'Remove from favorites' : 'Add to favorites',
          iconSize: 28,
          onPressed: () => MusicPrefs.instance.toggleFavorite(t),
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Icon(
              fav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              key: ValueKey(fav),
              color: fav ? c.accent : c.muted,
            ),
          ),
        ),
      ],
    );
  }

  /// Where the song comes from. Jamendo tracks always show their license and
  /// a link back to the artist's page.
  Widget _sourceRow(BuildContext context, MusicTrack t) {
    final c = context.tc;
    if (t.isLocal) {
      return Align(
        alignment: Alignment.centerLeft,
        child: StatusChip(label: 'My Music', color: c.accent),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          StatusChip(label: 'Jamendo', color: c.accent),
          if (t.licenseLabel.isNotEmpty)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: t.licenseUrl.isEmpty ? null : () => openExternalWithFeedback(context, t.licenseUrl),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text(
                  t.licenseLabel,
                  style: txt(context, size: 12, color: c.muted).copyWith(
                    decoration: t.licenseUrl.isEmpty ? null : TextDecoration.underline,
                  ),
                ),
              ),
            ),
          if (t.shareUrl.isNotEmpty)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => openExternalWithFeedback(context, t.shareUrl),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text(
                  'View on Jamendo',
                  style: txt(context, size: 12, color: c.muted)
                      .copyWith(decoration: TextDecoration.underline),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, MusicPlayerService p) {
    final c = context.tc;
    final loop = p.loopMode;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _ToggleIcon(
          icon: Icons.shuffle_rounded,
          active: p.shuffleOn,
          tooltip: p.shuffleOn ? 'Shuffle on' : 'Shuffle off',
          onTap: () => p.setShuffle(!p.shuffleOn),
        ),
        IconButton(
          tooltip: 'Previous',
          iconSize: 38,
          color: c.text,
          onPressed: p.previous,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        const PlayPauseButton(size: 40, filled: true),
        IconButton(
          tooltip: 'Next',
          iconSize: 38,
          color: c.text,
          onPressed: p.player.hasNext ? p.next : null,
          icon: const Icon(Icons.skip_next_rounded),
        ),
        _ToggleIcon(
          icon: loop == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
          active: loop != LoopMode.off,
          tooltip: loop == LoopMode.off
              ? 'Repeat off'
              : (loop == LoopMode.all ? 'Repeat all' : 'Repeat one'),
          onTap: p.cycleRepeat,
        ),
      ],
    );
  }
}

class _ToggleIcon extends StatelessWidget {
  const _ToggleIcon({
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return IconButton(
      tooltip: tooltip,
      iconSize: 26,
      onPressed: onTap,
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: active ? c.primarySoft : Colors.transparent,
      ),
      icon: Icon(icon, color: active ? c.accent : c.muted),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.service, required this.track});
  final MusicPlayerService service;
  final MusicTrack track;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag; // milliseconds while the thumb is being dragged

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final player = widget.service.player;
    return StreamBuilder<Duration?>(
      stream: player.durationStream,
      initialData: player.duration,
      builder: (context, durSnap) {
        final total = durSnap.data ?? Duration(seconds: widget.track.duration);
        final totalMs = total.inMilliseconds.toDouble();
        return StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, posSnap) {
            final pos = posSnap.data ?? Duration.zero;
            final posMs = (_drag ?? pos.inMilliseconds.toDouble());
            final value = totalMs > 0 ? posMs.clamp(0.0, totalMs).toDouble() : 0.0;
            return Column(
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
                    activeTrackColor: c.primary,
                    inactiveTrackColor: c.border,
                    thumbColor: c.accent,
                    overlayColor: c.primary.withValues(alpha: 0.16),
                  ),
                  child: Slider(
                    value: value,
                    min: 0,
                    max: totalMs > 0 ? totalMs : 1,
                    semanticFormatterCallback: (v) =>
                        '${fmtDuration((v / 1000).round())} of ${fmtDuration(total.inSeconds)}',
                    onChanged: totalMs > 0 ? (v) => setState(() => _drag = v) : null,
                    onChangeEnd: (v) {
                      widget.service.seek(Duration(milliseconds: v.round()));
                      setState(() => _drag = null);
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        fmtDuration((value / 1000).round()),
                        style: txt(context, size: 12, color: c.muted),
                      ),
                      Text(
                        totalMs > 0 ? fmtDuration(total.inSeconds) : '--:--',
                        style: txt(context, size: 12, color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

// ---------------------------------------------------------------- queue
Future<void> showQueueSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.tc.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => _QueueSheet(scroll: scroll),
    ),
  );
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet({required this.scroll});
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final p = MusicPlayerService.instance;
    final c = context.tc;
    return AnimatedBuilder(
      animation: p,
      builder: (context, _) {
        final upcoming = p.queue.length - p.index - 1;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Queue · ${p.queue.length}',
                        style: txt(context, size: 18, weight: FontWeight.w700)),
                  ),
                  if (upcoming > 0)
                    TextButton(onPressed: p.clearUpcoming, child: const Text('Clear upcoming')),
                ],
              ),
            ),
            if (p.shuffleOn)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Shuffle is on, so songs play in a random order.',
                    style: txt(context, size: 12, color: c.muted),
                  ),
                ),
              ),
            Expanded(
              child: ReorderableListView.builder(
                scrollController: scroll,
                buildDefaultDragHandles: false,
                itemCount: p.queue.length,
                onReorder: (oldI, newI) {
                  if (newI > oldI) newI--;
                  p.moveInQueue(oldI, newI);
                },
                itemBuilder: (context, i) {
                  final t = p.queue[i];
                  final isCurrent = i == p.index;
                  return Material(
                    key: ValueKey('queue_${i}_${t.id}'),
                    color: Colors.transparent,
                    child: ListTile(
                      minTileHeight: 60,
                      contentPadding: const EdgeInsets.only(left: 20, right: 4),
                      leading: Artwork(url: t.image, size: 44, radius: 10),
                      title: Text(
                        t.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: txt(context,
                            size: 14,
                            weight: FontWeight.w700,
                            color: isCurrent ? c.accent : null),
                      ),
                      subtitle: Text(
                        t.artistName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: txt(context, size: 12, color: c.muted),
                      ),
                      onTap: () => p.jumpTo(i),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isCurrent)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Icon(Icons.equalizer_rounded, color: c.accent),
                            )
                          else
                            IconButton(
                              tooltip: 'Remove from queue',
                              onPressed: () => p.removeFromQueue(i),
                              icon: Icon(Icons.close_rounded, color: c.muted),
                            ),
                          ReorderableDragStartListener(
                            index: i,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Icon(Icons.drag_handle_rounded, color: c.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
