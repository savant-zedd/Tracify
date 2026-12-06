import 'package:flutter/material.dart';
import '../widgets/common.dart';
import 'local_library.dart';
import 'music_player_service.dart';
import 'music_prefs.dart';
import 'music_widgets.dart';
import 'track_rows.dart';

enum SavedKind { favorites, recents }

/// Favorites or Recently played, across Jamendo and imported songs.
class SavedTracksScreen extends StatelessWidget {
  const SavedTracksScreen({super.key, required this.kind});
  final SavedKind kind;

  @override
  Widget build(BuildContext context) {
    final prefs = MusicPrefs.instance;
    final isFav = kind == SavedKind.favorites;
    return AnimatedBuilder(
      animation: Listenable.merge([prefs, LocalLibrary.instance]),
      builder: (context, _) {
        final list = visibleTracks(isFav ? prefs.favorites : prefs.recents);
        return Scaffold(
          appBar: AppBar(
            title: Text(isFav ? 'Favorites' : 'Recently played'),
            actions: [
              if (!isFav && list.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    final ok = await confirmDialog(
                      context,
                      title: 'Clear history?',
                      message: 'This only clears the list of recently played songs.',
                      confirm: 'Clear',
                      danger: false,
                    );
                    if (ok) prefs.clearRecents();
                  },
                  child: const Text('Clear'),
                ),
            ],
          ),
          bottomNavigationBar: const MiniPlayer(),
          body: list.isEmpty
              ? EmptyState(
                  icon: isFav ? Icons.favorite_border_rounded : Icons.history_rounded,
                  title: isFav ? 'No favorites yet' : 'Nothing played yet',
                  message: isFav
                      ? 'Tap the heart on any song to keep it here.'
                      : 'Songs you listen to will show up here.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final t = list[i];
                    // Jamendo songs keep their license label and download control.
                    if (!t.isLocal) {
                      return TrackTile(
                        track: t,
                        onPlay: () => MusicPlayerService.instance.playQueue(list, i),
                      );
                    }
                    return MusicTrackRow(
                      track: t,
                      onPlay: () => MusicPlayerService.instance.playQueue(list, i),
                    );
                  },
                ),
        );
      },
    );
  }
}
