# Tracify Music Hub: what changed and how to test it

## New files (lib/music)
- music_hub_screen.dart: the hub (sources, recently played, library preview, Jamendo discovery, external link)
- my_music_screen.dart: imported library (import, search, sort, favorites, details, remove)
- now_playing_screen.dart: full player + queue sheet (reorder / remove / jump)
- local_library.dart: persistent library (metadata + artwork, app-private copies)
- music_prefs.dart: favorites, recently played, saved playback state
- saved_tracks_screen.dart, track_rows.dart, external_links.dart

## Changed files
- music_player_service.dart: now plays a real playlist with a media session (shuffle, repeat, queue editing, state restore). The public methods the Jamendo screens use (playQueue, toggle, next, previous, stop, current, playing, player) are unchanged.
- music_widgets.dart: Artwork shows local files, MiniPlayer opens Now Playing, long-press menu on Jamendo tracks.
- models.dart: MusicTrack gets an optional `localPath`.
- music_library_screen.dart: only the title is now "Jamendo".
- home_screen.dart: the two music entry points open the hub.
- main.dart: JustAudioBackground.init(...)
- pubspec.yaml: just_audio_background, audio_metadata_reader, url_launcher
- AndroidManifest.xml: media service + button receiver, foreground-service permissions, https query
- MainActivity.kt: extends AudioServiceActivity

## Device test checklist
1. flutter clean && flutter pub get && flutter run
2. Jamendo: Music > Jamendo > play a track; long-press for Play next / Add to queue / Favorite; download one (if allowed).
3. Import: Music > My Music > Import music, pick several files (try .mp3, .m4a, .flac, .wav). Check titles, artist, artwork, duplicates message.
4. Kill and reopen the app: library, favorites, recents and the last queue (paused) should still be there.
5. Playback: play/pause, previous/next, seek bar, shuffle, repeat (off/all/one), queue reorder/remove.
6. Notification: start a song, press Home, pull down the shade: title, artist, artwork, progress, previous/play/next. Lock the phone: controls on the lock screen. Switch Jamendo -> local and watch it update.
7. Interruptions: start a phone call or another audio app (should pause), unplug headphones (should pause), press a Bluetooth/headset play button.
8. Delete an imported file from the library: original file in your phone storage must still exist.
9. Spotriff tile: shows a confirmation, then opens in the browser.
