import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'collection_screen.dart';
import 'download_manager.dart';
import 'jamendo_api.dart';
import 'models.dart';
import 'music_config.dart';
import 'music_player_service.dart';
import 'music_widgets.dart';
import 'offline_library_screen.dart';
import 'track_list_screen.dart';

const List<String> kGenres = [
  'pop', 'rock', 'electronic', 'hiphop', 'jazz', 'classical', 'ambient',
  'lounge', 'chillout', 'instrumental', 'folk', 'indie', 'metal', 'soundtrack',
  'world', 'reggae', 'blues', 'country',
];

/// Entry point: push this from your existing music UI.
class MusicLibraryScreen extends StatefulWidget {
  const MusicLibraryScreen({super.key});
  @override
  State<MusicLibraryScreen> createState() => _MusicLibraryScreenState();
}

class _MusicLibraryScreenState extends State<MusicLibraryScreen> {
  @override
  void initState() {
    super.initState();
    DownloadManager.instance.init();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Jamendo'),
          actions: [
            IconButton(
              tooltip: 'My offline library',
              icon: const Icon(Icons.download_done_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const OfflineLibraryScreen()),
              ),
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Discover'), Tab(text: 'Search')]),
        ),
        bottomNavigationBar: const MiniPlayer(),
        body: SafeArea(
          child: !MusicConfig.configured
              ? const _NotConfigured()
              : const TabBarView(children: [_DiscoverTab(), _SearchTab()]),
        ),
      ),
    );
  }
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured();
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.key_rounded, size: 44, color: c.muted),
            const SizedBox(height: 12),
            Text('Jamendo client id needed',
                style: txt(context, size: 18, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              'Create a free app at devportal.jamendo.com and paste its client id into lib/music/music_config.dart.',
              textAlign: TextAlign.center,
              style: txt(context, size: 14, color: c.muted, height: 1.45),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const OfflineLibraryScreen()),
              ),
              icon: const Icon(Icons.download_done_rounded),
              label: const Text('Open offline library'),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Discover

class _HomeData {
  List<MusicTrack>? newReleases, trending, popular, recent;
  List<MusicPlaylist> study = [];
  String? error;
  bool get empty =>
      newReleases == null && trending == null && popular == null && recent == null && study.isEmpty;
}

class _DiscoverTab extends StatefulWidget {
  const _DiscoverTab();
  @override
  State<_DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends State<_DiscoverTab> with AutomaticKeepAliveClientMixin {
  late Future<_HomeData> _future = _load();

  @override
  bool get wantKeepAlive => true;

  Future<_HomeData> _load() async {
    final api = JamendoApi.instance;
    final d = _HomeData();
    Future<T?> safe<T>(Future<T> f) async {
      try {
        return await f;
      } catch (e) {
        d.error ??= friendlyError(e);
        return null;
      }
    }

    final r = await Future.wait<Object?>([
      safe(api.tracks(order: 'releasedate_desc', limit: 5)),
      safe(api.tracks(order: 'popularity_week_desc', limit: 5)),
      safe(api.tracks(order: 'popularity_total_desc', limit: 5)),
      safe(api.tracks(order: 'id_desc', limit: 5)),
      safe(api.playlists(search: 'study', limit: 5)),
      safe(api.playlists(search: 'focus', limit: 5)),
    ]);
    d.newReleases = r[0] as List<MusicTrack>?;
    d.trending = r[1] as List<MusicTrack>?;
    d.popular = r[2] as List<MusicTrack>?;
    d.recent = r[3] as List<MusicTrack>?;
    final seen = <String>{};
    for (final x in [r[4], r[5]]) {
      for (final p in (x as List<MusicPlaylist>? ?? const <MusicPlaylist>[])) {
        if (seen.add(p.id)) d.study.add(p);
      }
    }
    return d;
  }

  Future<void> _refresh() async {
    JamendoApi.instance.clearCache();
    setState(() => _future = _load());
    await _future;
  }

  void _openList(String title, Future<List<MusicTrack>> Function(int, int) loader) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TrackListScreen(title: title, loader: loader)),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.tc;
    final api = JamendoApi.instance;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<_HomeData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snap.data;
          if (d == null || d.empty) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 80),
                Icon(Icons.cloud_off_rounded, size: 44, color: c.muted),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Text(
                    '${d?.error ?? 'Could not load music.'}\nPull down to retry, or play what you downloaded.',
                    textAlign: TextAlign.center,
                    style: txt(context, size: 14, color: c.muted, height: 1.45),
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const OfflineLibraryScreen()),
                    ),
                    icon: const Icon(Icons.download_done_rounded),
                    label: const Text('Open offline library'),
                  ),
                ),
              ],
            );
          }
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _section('New Releases', d.newReleases, () => _openList('New Releases',
                  (o, l) => api.tracks(order: 'releasedate_desc', offset: o, limit: l))),
              _section('Trending This Week', d.trending, () => _openList('Trending',
                  (o, l) => api.tracks(order: 'popularity_week_desc', offset: o, limit: l))),
              _section('Popular All-Time', d.popular, () => _openList('Popular',
                  (o, l) => api.tracks(order: 'popularity_total_desc', offset: o, limit: l))),
              _section('Recently Added', d.recent, () => _openList('Recently Added',
                  (o, l) => api.tracks(order: 'id_desc', offset: o, limit: l))),
              if (d.study.isNotEmpty) ...[
                _header('Study & Focus Playlists', null),
                for (final p in d.study)
                  ListTile(
                    leading: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                          color: c.cardAlt, borderRadius: BorderRadius.circular(12)),
                      child: Icon(Icons.queue_music_rounded, color: c.accent),
                    ),
                    title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: p.userName.isEmpty
                        ? null
                        : Text('by ${p.userName}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CollectionScreen(kind: 'playlist', id: p.id, name: p.name),
                      ),
                    ),
                  ),
              ],
              _header('Browse by Genre', null),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final g in kGenres)
                      ActionChip(
                        label: Text(g),
                        onPressed: () => _openList(
                          g,
                          (o, l) => api.tracks(
                              tags: g, order: 'popularity_month_desc', offset: o, limit: l),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                child: Text(
                  'Music provided by Jamendo. Each track is shared under its own Creative Commons license (shown on every song).',
                  textAlign: TextAlign.center,
                  style: txt(context, size: 11, color: c.muted, height: 1.4),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _header(String title, VoidCallback? onSeeAll) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: txt(context, size: 17, weight: FontWeight.w800)),
            ),
            if (onSeeAll != null) TextButton(onPressed: onSeeAll, child: const Text('See all')),
          ],
        ),
      );

  Widget _section(String title, List<MusicTrack>? tracks, VoidCallback onSeeAll) {
    if (tracks == null || tracks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(title, onSeeAll),
        for (var i = 0; i < tracks.length; i++)
          TrackTile(
            track: tracks[i],
            onPlay: () => MusicPlayerService.instance.playQueue(tracks, i),
          ),
      ],
    );
  }
}

// -------------------------------------------------------------------- Search

class _SearchTab extends StatefulWidget {
  const _SearchTab();
  @override
  State<_SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<_SearchTab> with AutomaticKeepAliveClientMixin {
  final TextEditingController _q = TextEditingController();
  final TextEditingController _artist = TextEditingController();
  final ScrollController _sc = ScrollController();
  static const List<String> _types = ['Songs', 'Albums', 'Artists', 'Playlists'];
  static const List<String> _dates = ['Any time', 'Past week', 'Past month', 'Past year'];
  static const List<int> _days = [0, 7, 30, 365];
  int _type = 0;
  int _date = 0;
  String? _genre;
  Paged<Object>? _p;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _sc.addListener(() {
      final p = _p;
      if (p != null && _sc.position.pixels > _sc.position.maxScrollExtent - 400) {
        p.loadMore(_changed);
      }
    });
  }

  @override
  void dispose() {
    _q.dispose();
    _artist.dispose();
    _sc.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<List<Object>> _fetch(int o, int l, String q, String artist) async {
    final api = JamendoApi.instance;
    switch (_type) {
      case 0:
        return List<Object>.from(await api.tracks(
          search: q,
          artistName: artist,
          tags: _genre,
          dateBetween: _date == 0 ? null : JamendoApi.dateWindow(_days[_date]),
          order: q.isEmpty ? (_date > 0 ? 'releasedate_desc' : 'popularity_month_desc') : null,
          offset: o,
          limit: l,
        ));
      case 1:
        return List<Object>.from(await api.albums(search: q, offset: o, limit: l));
      case 2:
        return List<Object>.from(await api.artists(search: q, offset: o, limit: l));
      default:
        return List<Object>.from(await api.playlists(search: q, offset: o, limit: l));
    }
  }

  void _run() {
    FocusScope.of(context).unfocus();
    final q = _q.text.trim();
    final artist = _artist.text.trim();
    final hasFilter = artist.isNotEmpty || _genre != null || _date > 0;
    if (q.isEmpty && !(hasFilter && _type == 0)) {
      showTSnack(context, 'Type something to search for.');
      return;
    }
    final p = Paged<Object>((o, l) => _fetch(o, l, q, artist));
    setState(() => _p = p);
    p.loadMore(_changed);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.tc;
    final p = _p;
    final tracks = p == null || _type != 0 ? <MusicTrack>[] : p.items.whereType<MusicTrack>().toList();
    return ListView(
      controller: _sc,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _q,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _run(),
            decoration: tInput(context, label: 'Search ${_types[_type].toLowerCase()}')
                .copyWith(
              suffixIcon: IconButton(icon: const Icon(Icons.search_rounded), onPressed: _run),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (var i = 0; i < _types.length; i++)
                ChoiceChip(
                  label: Text(_types[i]),
                  selected: _type == i,
                  onSelected: (_) => setState(() {
                    _type = i;
                    _p = null;
                  }),
                ),
            ],
          ),
        ),
        if (_type == 0)
          ExpansionTile(
            title: Text(
              'Filters'
              '${_genre != null || _date > 0 || _artist.text.isNotEmpty ? ' (active)' : ''}',
              style: txt(context, size: 14, weight: FontWeight.w700),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _artist,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _run(),
                decoration: tInput(context, label: 'Artist name'),
              ),
              const SizedBox(height: 12),
              Text('Genre', style: txt(context, size: 12, color: c.muted, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    label: const Text('Any'),
                    selected: _genre == null,
                    onSelected: (_) => setState(() => _genre = null),
                  ),
                  for (final g in kGenres)
                    ChoiceChip(
                      label: Text(g),
                      selected: _genre == g,
                      onSelected: (_) => setState(() => _genre = g),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text('Release date',
                  style: txt(context, size: 12, color: c.muted, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < _dates.length; i++)
                    ChoiceChip(
                      label: Text(_dates[i]),
                      selected: _date == i,
                      onSelected: (_) => setState(() => _date = i),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _run,
                icon: const Icon(Icons.filter_alt_rounded),
                label: const Text('Apply filters'),
              ),
            ],
          ),
        if (p == null)
          Padding(
            padding: const EdgeInsets.all(40),
            child: Center(
              child: Text('Search the Jamendo catalogue by song, album, artist or playlist.',
                  textAlign: TextAlign.center,
                  style: txt(context, size: 14, color: c.muted, height: 1.45)),
            ),
          )
        else ...[
          if (_type == 0)
            for (var i = 0; i < tracks.length; i++)
              TrackTile(
                track: tracks[i],
                onPlay: () => MusicPlayerService.instance.playQueue(tracks, i),
              )
          else
            for (final item in p.items) _resultRow(context, item),
          pagedFooter(context, p, () => p.loadMore(_changed), empty: 'No results.'),
        ],
      ],
    );
  }

  Widget _resultRow(BuildContext context, Object item) {
    if (item is MusicAlbum) {
      return ListTile(
        leading: Artwork(url: item.image),
        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(item.artistName, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CollectionScreen(
                kind: 'album', id: item.id, name: item.name, image: item.image),
          ),
        ),
      );
    }
    if (item is MusicArtist) {
      return ListTile(
        leading: Artwork(url: item.image, radius: 26),
        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => TrackListScreen(
              title: item.name,
              loader: (o, l) => JamendoApi.instance
                  .tracks(artistId: item.id, order: 'popularity_total_desc', offset: o, limit: l),
            ),
          ),
        ),
      );
    }
    if (item is MusicPlaylist) {
      return ListTile(
        leading: Icon(Icons.queue_music_rounded, color: context.tc.accent),
        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: item.userName.isEmpty
            ? null
            : Text('by ${item.userName}', maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CollectionScreen(kind: 'playlist', id: item.id, name: item.name),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
