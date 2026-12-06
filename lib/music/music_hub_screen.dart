import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'download_manager.dart';
import 'external_links.dart';
import 'local_library.dart';
import 'models.dart';
import 'music_library_screen.dart';
import 'music_player_service.dart';
import 'music_prefs.dart';
import 'music_widgets.dart';
import 'my_music_screen.dart';
import 'saved_tracks_screen.dart';
import 'track_rows.dart';

/// The Music Hub: a calm start page. Pick Jamendo or your own music; recently
/// played and favorites are one tap away. Nothing else competes for attention.
class MusicHubScreen extends StatefulWidget {
  const MusicHubScreen({super.key});

  @override
  State<MusicHubScreen> createState() => _MusicHubScreenState();
}

class _MusicHubScreenState extends State<MusicHubScreen> {
  @override
  void initState() {
    super.initState();
    DownloadManager.instance.init();
    LocalLibrary.instance.init();
    MusicPrefs.instance.init();
    MusicPlayerService.instance.restore(); // paused, never auto-plays
  }

  void _push(Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _openExternal() async {
    final ok = await confirmDialog(
      context,
      title: 'Open external website?',
      message: 'Spotriff (spotriff.com) is a free online tool for downloading music using Spotify links. '
          'Users can paste a song, album, or playlist link into the website. '
          'It processes the link and provides an MP3 download option. '
          'It does not require a Spotify Premium subscription or account. '
          'Spotriff is an optional external extension and is not part of Tracify itself.',
      confirm: 'Open',
      danger: false,
    );
    if (ok && mounted) await openExternalWithFeedback(context, 'https://www.spotriff.com/en');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return AnimatedBuilder(
      animation: Listenable.merge([LocalLibrary.instance, MusicPrefs.instance]),
      builder: (context, _) {
        final songs = LocalLibrary.instance.items.length;
        final recents = visibleTracks(MusicPrefs.instance.recents);
        final favorites = visibleTracks(MusicPrefs.instance.favorites);
        return Scaffold(
          appBar: AppBar(title: const Text('Music')),
          bottomNavigationBar: const MiniPlayer(),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _externalTile(context),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                child: Text(
                  'What would you like to play?',
                  style: txt(context, size: 20, weight: FontWeight.w700),
                ),
              ),
              _choice(
                context,
                icon: Icons.cloud_queue_rounded,
                color: c.blue,
                title: 'Jamendo',
                subtitle: 'Stream free music from independent artists',
                onTap: () => _push(const MusicLibraryScreen()),
              ),
              const SizedBox(height: 12),
              _choice(
                context,
                icon: Icons.library_music_rounded,
                color: c.accent,
                title: 'My Music',
                subtitle: songs == 0
                    ? 'Add songs from your phone'
                    : '$songs song${songs == 1 ? '' : 's'} on this phone',
                onTap: () => _push(const MyMusicScreen()),
              ),
              if (recents.isNotEmpty) ...[
                const SizedBox(height: 28),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SectionTitle(
                    'Recently played',
                    action: 'See all',
                    onAction: () => _push(const SavedTracksScreen(kind: SavedKind.recents)),
                  ),
                ),
                const SizedBox(height: 12),
                _recentRow(context, recents),
              ],
              if (favorites.isNotEmpty) ...[
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: TCard(
                    onTap: () => _push(const SavedTracksScreen(kind: SavedKind.favorites)),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Icon(Icons.favorite_rounded, color: c.accent),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text('Favorites',
                              style: txt(context, size: 15, weight: FontWeight.w700)),
                        ),
                        Text('${favorites.length}', style: txt(context, size: 13, color: c.muted)),
                        const SizedBox(width: 6),
                        Icon(Icons.chevron_right_rounded, color: c.muted),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// A quiet, clearly labelled shortcut to a third-party website. It sits at
  /// the top so it is easy to find, but stays visually secondary.
  Widget _externalTile(BuildContext context) {
    final c = context.tc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Semantics(
        button: true,
        label: 'Spotriff, external website. Opens in your browser.',
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _openExternal,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: c.cardAlt,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Icon(Icons.open_in_new_rounded, size: 20, color: c.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Spotriff', style: txt(context, size: 14, weight: FontWeight.w700)),
                          StatusChip(label: 'External website', color: c.muted),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Opens in your browser. Not part of Tracify.',
                        style: txt(context, size: 11, color: c.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _choice(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final c = context.tc;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: TCard(
        onTap: onTap,
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            IconBadge(icon: icon, color: color, size: 52),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: txt(context, size: 18, weight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(subtitle, style: txt(context, size: 13, color: c.muted, height: 1.35)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.muted),
          ],
        ),
      ),
    );
  }

  Widget _recentRow(BuildContext context, List<MusicTrack> recents) {
    final c = context.tc;
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: recents.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final t = recents[i];
          return SizedBox(
            width: 132,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => MusicPlayerService.instance.playQueue(recents, i),
              onLongPress: () => showTrackActions(context, t),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Artwork(url: t.image, size: 132, radius: 16),
                  const SizedBox(height: 8),
                  Text(t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: txt(context, size: 13, weight: FontWeight.w700)),
                  Text(t.artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: txt(context, size: 12, color: c.muted)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}