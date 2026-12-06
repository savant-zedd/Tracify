import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'local_library.dart';
import 'models.dart';
import 'music_player_service.dart';
import 'music_prefs.dart';
import 'music_widgets.dart';

/// Drops imported songs that were removed from the library.
List<MusicTrack> visibleTracks(List<MusicTrack> list) => [
      for (final t in list)
        if (!t.isLocal || LocalLibrary.instance.byId(t.id) != null) t,
    ];

/// A compact song row used on the hub and in Favorites / Recently played.
class MusicTrackRow extends StatelessWidget {
  const MusicTrackRow({super.key, required this.track, required this.onPlay});
  final MusicTrack track;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return AnimatedBuilder(
      animation: Listenable.merge([MusicPlayerService.instance, MusicPrefs.instance]),
      builder: (context, _) {
        final current = MusicPlayerService.instance.current?.id == track.id;
        final fav = MusicPrefs.instance.isFavorite(track.id);
        final meta = [
          track.artistName,
          if (track.duration > 0) fmtDuration(track.duration),
          track.isLocal ? 'My Music' : 'Jamendo',
        ].where((e) => e.isNotEmpty).join(' · ');
        return InkWell(
          onTap: onPlay,
          onLongPress: () => showTrackActions(context, track),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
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
                            size: 15, weight: FontWeight.w700, color: current ? c.accent : null),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: txt(context, size: 12, color: c.muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: fav ? 'Remove from favorites' : 'Add to favorites',
                  onPressed: () => MusicPrefs.instance.toggleFavorite(track),
                  icon: Icon(
                    fav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: fav ? c.accent : c.muted,
                  ),
                ),
                IconButton(
                  tooltip: 'More options',
                  onPressed: () => showTrackActions(context, track),
                  icon: Icon(Icons.more_vert_rounded, color: c.muted),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
