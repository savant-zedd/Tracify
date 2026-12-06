import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'jamendo_api.dart';
import 'models.dart';
import 'music_player_service.dart';
import 'music_widgets.dart';

/// Footer for infinite lists: spinner while loading, retry on error.
Widget pagedFooter(BuildContext context, Paged p, VoidCallback retry,
    {String empty = 'Nothing found.'}) {
  final c = context.tc;
  if (p.loading) {
    return const Padding(
      padding: EdgeInsets.all(20),
      child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))),
    );
  }
  if (p.error != null) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Text(p.error!, textAlign: TextAlign.center, style: txt(context, size: 13, color: c.muted)),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: retry, icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
        ],
      ),
    );
  }
  if (p.items.isEmpty) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(child: Text(empty, style: txt(context, size: 14, color: c.muted))),
    );
  }
  return const SizedBox(height: 24);
}

/// Infinite-scrolling list of tracks (New Releases, a genre, an artist…).
class TrackListScreen extends StatefulWidget {
  const TrackListScreen({super.key, required this.title, required this.loader});
  final String title;
  final Future<List<MusicTrack>> Function(int offset, int limit) loader;

  @override
  State<TrackListScreen> createState() => _TrackListScreenState();
}

class _TrackListScreenState extends State<TrackListScreen> {
  late final Paged<MusicTrack> _p = Paged<MusicTrack>(widget.loader);
  final ScrollController _sc = ScrollController();

  @override
  void initState() {
    super.initState();
    _sc.addListener(() {
      if (_sc.position.pixels > _sc.position.maxScrollExtent - 400) _p.loadMore(_changed);
    });
    _p.loadMore(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    JamendoApi.instance.clearCache();
    _p.reset();
    await _p.loadMore(_changed);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      bottomNavigationBar: const MiniPlayer(),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.builder(
            controller: _sc,
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: _p.items.length + 1,
            itemBuilder: (context, i) {
              if (i < _p.items.length) {
                return TrackTile(
                  track: _p.items[i],
                  onPlay: () => MusicPlayerService.instance.playQueue(_p.items, i),
                );
              }
              return pagedFooter(context, _p, () => _p.loadMore(_changed), empty: 'No tracks found.');
            },
          ),
        ),
      ),
    );
  }
}
