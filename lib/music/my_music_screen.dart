import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'local_library.dart';
import 'models.dart';
import 'music_player_service.dart';
import 'music_prefs.dart';
import 'music_widgets.dart';

/// "My Music": songs the user imported themselves, kept in a persistent
/// on-device library.
class MyMusicScreen extends StatefulWidget {
  const MyMusicScreen({super.key, this.startImport = false});

  /// Opens the Android file picker as soon as the screen appears.
  final bool startImport;

  @override
  State<MyMusicScreen> createState() => _MyMusicScreenState();
}

class _MyMusicScreenState extends State<MyMusicScreen> {
  final TextEditingController _search = TextEditingController();
  LibrarySort _sort = LibrarySort.added;
  bool _favoritesOnly = false;
  bool _searching = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    LocalLibrary.instance.init();
    MusicPrefs.instance.init();
    if (widget.startImport) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _import());
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ import
  Future<void> _import() async {
    if (_importing) return;
    List<PlatformFile> picked;
    try {
      // Android's own file picker: no storage permission is needed.
      picked = await FilePicker.pickFiles(type: FileType.audio);
    } catch (_) {
      if (mounted) showTSnack(context, 'Could not open the file picker.', error: true);
      return;
    }
    final paths = [for (final f in picked) if (f.path != null) f.path!];
    if (paths.isEmpty || !mounted) return;

    setState(() => _importing = true);
    final progress = ValueNotifier<String>('Importing 1 of ${paths.length}…');
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: ctx.tc.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          content: Row(
            children: [
              const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
              const SizedBox(width: 18),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: progress,
                  builder: (_, v, __) => Text(v, style: txt(ctx, size: 14)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    ImportResult result;
    try {
      result = await LocalLibrary.instance.importFiles(
        paths,
        onProgress: (done, total) => progress.value = 'Importing $done of $total…',
      );
    } catch (_) {
      result = ImportResult()..failed = paths.length;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    setState(() => _importing = false);
    progress.dispose();
    showTSnack(context, result.summary, error: result.added == 0 && result.failed > 0);
  }

  // ------------------------------------------------------------ playback
  List<MusicTrack> _tracks(List<LocalTrack> list) =>
      [for (final t in list) LocalLibrary.instance.trackOf(t)];

  void _play(List<LocalTrack> list, int i) {
    MusicPlayerService.instance.playQueue(_tracks(list), i);
  }

  void _shuffle(List<LocalTrack> list) {
    if (list.isEmpty) return;
    MusicPlayerService.instance
        .playQueue(_tracks(list), math.Random().nextInt(list.length), shuffle: true);
  }

  Future<void> _remove(LocalTrack t) async {
    final ok = await confirmDialog(
      context,
      title: 'Remove from library?',
      message: 'This removes “${t.title}” from Tracify and frees the space used by its '
          'imported copy. The original file on your phone is not touched.',
      confirm: 'Remove',
    );
    if (!ok) return;
    await MusicPlayerService.instance.purge(t.id);
    await LocalLibrary.instance.remove(t.id);
    if (mounted) showTSnack(context, 'Removed from your library');
  }

  void _details(LocalTrack t) {
    final lib = LocalLibrary.instance;
    showTSheet<void>(context, (ctx) {
      final c = ctx.tc;
      Widget row(String k, String v) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 96, child: Text(k, style: txt(ctx, size: 13, color: c.muted))),
                Expanded(child: Text(v, style: txt(ctx, size: 13, weight: FontWeight.w600))),
              ],
            ),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Artwork(url: lib.artPathOf(t), size: 64, radius: 14),
              const SizedBox(width: 14),
              Expanded(
                child: Text(t.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: txt(ctx, size: 18, weight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          row('Artist', t.artist.isEmpty ? 'Unknown artist' : t.artist),
          if (t.album.isNotEmpty) row('Album', t.album),
          row('Length', t.durationMs > 0 ? fmtDuration((t.durationMs / 1000).round()) : 'Unknown'),
          row('Format', t.extension.isEmpty ? 'Audio' : t.extension),
          row('Size', fmtBytes(t.sizeBytes)),
          row('Original file', t.sourceName),
          row('Played', '${t.playCount} time${t.playCount == 1 ? '' : 's'}'),
        ],
      );
    });
  }

  // ------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final lib = LocalLibrary.instance;
    final c = context.tc;
    return AnimatedBuilder(
      animation: Listenable.merge([lib, MusicPrefs.instance, MusicPlayerService.instance]),
      builder: (context, _) {
        final list = lib.sorted(_sort, query: _search.text, favoritesOnly: _favoritesOnly);
        final totalMs = lib.items.fold<int>(0, (a, t) => a + t.durationMs);
        final empty = lib.items.isEmpty;
        return Scaffold(
          appBar: AppBar(
            title: _searching
                ? TextField(
                    controller: _search,
                    autofocus: true,
                    onChanged: (_) => setState(() {}),
                    style: txt(context, size: 16),
                    decoration: InputDecoration(
                      hintText: 'Search your music',
                      hintStyle: TextStyle(color: c.muted),
                      border: InputBorder.none,
                    ),
                  )
                : const Text('My Music'),
            actions: [
              if (!empty)
                IconButton(
                  tooltip: _searching ? 'Close search' : 'Search',
                  icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
                  onPressed: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) _search.clear();
                  }),
                ),
            ],
          ),
          // The one and only import button: a big call to action when the
          // library is empty, a floating button once there are songs.
          floatingActionButton: empty
              ? null
              : FloatingActionButton.extended(
                  onPressed: _importing ? null : _import,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Import', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
          bottomNavigationBar: const MiniPlayer(),
          body: empty
              ? _empty(context)
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: list.length + 1,
                  itemBuilder: (context, i) {
                    if (i == 0) return _header(context, list, totalMs);
                    return Column(
                      children: [
                        _tile(context, list, i - 1),
                        if (i < list.length)
                          Divider(height: 1, indent: 84, endIndent: 16, color: c.border),
                      ],
                    );
                  },
                ),
        );
      },
    );
  }

  Widget _empty(BuildContext context) {
    final c = context.tc;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 8, 28, 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(color: c.primarySoft, shape: BoxShape.circle),
              child: Icon(Icons.library_music_rounded, size: 52, color: c.accent),
            ),
            const SizedBox(height: 24),
            Text('Bring your own music',
                textAlign: TextAlign.center,
                style: txt(context, size: 22, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              'Add songs you own. They are stored privately on this phone, and your original files are never changed.',
              textAlign: TextAlign.center,
              style: txt(context, size: 14, color: c.muted, height: 1.45),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _importing ? null : _import,
              style: FilledButton.styleFrom(minimumSize: const Size(220, 56)),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Choose songs'),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final f in const ['MP3', 'M4A', 'FLAC', 'WAV', 'OGG'])
                  StatusChip(label: f, color: c.muted),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, List<LocalTrack> list, int totalMs) {
    final c = context.tc;
    final minutes = (totalMs / 60000).round();
    final count = LocalLibrary.instance.items.length;
    final length = minutes <= 0
        ? ''
        : (minutes >= 60 ? ' · ${minutes ~/ 60} h ${minutes % 60} min' : ' · $minutes min');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconBadge(icon: Icons.library_music_rounded, color: c.accent, size: 48),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Your library',
                              style: txt(context, size: 17, weight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text('$count song${count == 1 ? '' : 's'}$length',
                              style: txt(context, size: 13, color: c.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: list.isEmpty ? null : () => _play(list, 0),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Play'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: list.isEmpty ? null : () => _shuffle(list),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                          foregroundColor: c.accent,
                          side: BorderSide(color: c.border),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.shuffle_rounded),
                        label: const Text('Shuffle'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: !_favoritesOnly,
                onSelected: (_) => setState(() => _favoritesOnly = false),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.favorite_rounded, size: 16),
                label: const Text('Favorites'),
                selected: _favoritesOnly,
                onSelected: (_) => setState(() => _favoritesOnly = true),
              ),
              PopupMenuButton<LibrarySort>(
                tooltip: 'Sort',
                initialValue: _sort,
                onSelected: (s) => setState(() => _sort = s),
                itemBuilder: (_) => [
                  for (final s in LibrarySort.values)
                    CheckedPopupMenuItem<LibrarySort>(
                      value: s,
                      checked: s == _sort,
                      child: Text(s.label),
                    ),
                ],
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sort_rounded, size: 18, color: c.muted),
                      const SizedBox(width: 6),
                      Text(_sort.label, style: txt(context, size: 12, color: c.muted)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  _favoritesOnly ? 'No favorites yet.' : 'No songs match your search.',
                  style: txt(context, size: 14, color: c.muted),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, List<LocalTrack> list, int i) {
    final c = context.tc;
    final lib = LocalLibrary.instance;
    final t = list[i];
    final track = lib.trackOf(t);
    final svc = MusicPlayerService.instance;
    final current = svc.current?.id == t.id;
    final fav = MusicPrefs.instance.isFavorite(t.id);
    final problem = lib.missing.contains(t.id)
        ? 'File is missing. Remove it from the library.'
        : (lib.broken.contains(t.id) ? 'This file can’t be played.' : null);
    final meta = [
      t.artist.isEmpty ? 'Unknown artist' : t.artist,
      if (t.durationMs > 0) fmtDuration((t.durationMs / 1000).round()),
    ].join(' · ');
    return InkWell(
      onTap: () => _play(list, i),
      onLongPress: () => _menu(track, t),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Stack(
              children: [
                Artwork(url: track.image, size: 56, radius: 14),
                if (current)
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: ColoredBox(
                        color: Colors.black54,
                        child: Icon(
                          svc.playing ? Icons.equalizer_rounded : Icons.pause_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: txt(context,
                        size: 15, weight: FontWeight.w700, color: current ? c.accent : null),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    problem ?? meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: txt(context, size: 12, color: problem != null ? c.orange : c.muted),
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
              onPressed: () => _menu(track, t),
              icon: Icon(Icons.more_vert_rounded, color: c.muted),
            ),
          ],
        ),
      ),
    );
  }

  void _menu(MusicTrack track, LocalTrack t) {
    showTrackActions(
      context,
      track,
      extra: [
        TrackAction(Icons.info_outline_rounded, 'Details', () => _details(t)),
        TrackAction(Icons.delete_outline_rounded, 'Remove from library', () => _remove(t),
            danger: true),
      ],
    );
  }
}