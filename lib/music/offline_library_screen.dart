import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'collection_screen.dart';
import 'download_manager.dart';
import 'models.dart';
import 'music_player_service.dart';
import 'music_widgets.dart';

/// Everything saved on this device. Works fully offline.
class OfflineLibraryScreen extends StatefulWidget {
  const OfflineLibraryScreen({super.key});
  @override
  State<OfflineLibraryScreen> createState() => _OfflineLibraryScreenState();
}

class _OfflineLibraryScreenState extends State<OfflineLibraryScreen> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    DownloadManager.instance.init().then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My Offline Library'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Songs'),
            Tab(text: 'Albums'),
            Tab(text: 'Playlists'),
          ]),
        ),
        bottomNavigationBar: const MiniPlayer(),
        body: SafeArea(
          child: !_ready
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    _summary(context),
                    Expanded(
                      child: TabBarView(children: [
                        _songs(context),
                        _collections(context, 'album'),
                        _collections(context, 'playlist'),
                      ]),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _summary(BuildContext context) {
    final c = context.tc;
    final m = DownloadManager.instance;
    return AnimatedBuilder(
      animation: m,
      builder: (context, _) {
        final songs = m.completed.length;
        final active = m.items.values.where((i) => i.active).length;
        final failed = m.items.values.where((i) => i.state == DlState.failed).length;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.sd_storage_rounded, color: c.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('${fmtBytes(m.totalBytes)} used',
                          style: txt(context, size: 16, weight: FontWeight.w800)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '$songs song${songs == 1 ? '' : 's'}'
                  ' · ${m.collections.length} album/playlist${m.collections.length == 1 ? '' : 's'}'
                  '${active > 0 ? ' · $active downloading' : ''}'
                  '${failed > 0 ? ' · $failed failed' : ''}',
                  style: txt(context, size: 12, color: c.muted),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text('Download on Wi-Fi only',
                          style: txt(context, size: 14, weight: FontWeight.w600)),
                    ),
                    Switch(value: m.wifiOnly, onChanged: m.setWifiOnly),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _songs(BuildContext context) {
    final c = context.tc;
    final m = DownloadManager.instance;
    return AnimatedBuilder(
      animation: m,
      builder: (context, _) {
        final all = m.items.values.toList()
          ..sort((a, b) {
            if (a.state == DlState.completed && b.state != DlState.completed) return 1;
            if (b.state == DlState.completed && a.state != DlState.completed) return -1;
            return b.addedAt.compareTo(a.addedAt);
          });
        if (all.isEmpty) {
          return _empty(context, Icons.download_for_offline_rounded,
              'No downloaded songs yet.\nTap the download icon on any song you’re allowed to save.');
        }
        final done = m.completed.map((e) => e.track).toList();
        return ListView.builder(
          itemCount: all.length,
          itemBuilder: (context, i) {
            final it = all[i];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrackTile(
                  track: it.track,
                  onPlay: () {
                    if (it.state == DlState.completed) {
                      MusicPlayerService.instance
                          .playQueue(done, done.indexWhere((t) => t.id == it.track.id));
                    } else {
                      showDownloadActions(context, it);
                    }
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(80, 0, 16, 4),
                  child: Text(dlStateLabel(it),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: txt(context,
                          size: 11,
                          color: it.state == DlState.failed || it.state == DlState.unavailable
                              ? c.red
                              : c.muted)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _collections(BuildContext context, String kind) {
    final c = context.tc;
    final m = DownloadManager.instance;
    return AnimatedBuilder(
      animation: m,
      builder: (context, _) {
        final list = m.collections.values.where((e) => e.kind == kind).toList()
          ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
        if (list.isEmpty) {
          return _empty(context, Icons.library_music_rounded,
              'No downloaded ${kind}s yet.\nOpen one and tap “Download all”.');
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          itemCount: list.length,
          itemBuilder: (context, i) {
            final col = list[i];
            final st = m.statusOf(col);
            final label = st.complete
                ? 'COMPLETE'
                : st.busy
                    ? 'DOWNLOADING'
                    : st.missing == 0 && st.unavailable > 0
                        ? 'PARTIAL'
                        : 'INCOMPLETE';
            final color = st.complete ? c.green : (st.busy ? c.accent : c.orange);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CollectionScreen(
                      kind: col.kind,
                      id: col.id,
                      name: col.name,
                      image: col.image,
                      knownTracks: col.tracks,
                    ),
                  ),
                ),
                child: TCard(
                  child: Row(
                    children: [
                      Artwork(url: col.image, size: 56),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(col.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: txt(context, size: 15, weight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(
                              '${st.done} of ${st.total} tracks · ${fmtBytes(st.bytes)}'
                              '${st.unavailable > 0 ? ' · ${st.unavailable} unavailable' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: txt(context, size: 12, color: c.muted),
                            ),
                            const SizedBox(height: 6),
                            StatusChip(label: label, color: color),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        onSelected: (v) {
                          if (v == 'play') {
                            final t = m.downloadedTracksOf(col);
                            if (t.isNotEmpty) MusicPlayerService.instance.playQueue(t, 0);
                          } else if (v == 'resume') {
                            m.resumeCollection(col.key);
                          } else if (v == 'delete') {
                            confirmDelete(context, 'Delete “${col.name}” from this device?',
                                () => m.deleteCollection(col.key));
                          }
                        },
                        itemBuilder: (_) => [
                          if (st.done > 0) const PopupMenuItem(value: 'play', child: Text('Play downloaded')),
                          if (st.missing > 0 && !st.busy)
                            const PopupMenuItem(value: 'resume', child: Text('Download missing')),
                          const PopupMenuItem(value: 'delete', child: Text('Delete from device')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _empty(BuildContext context, IconData icon, String text) {
    final c = context.tc;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: c.muted),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: txt(context, size: 14, color: c.muted, height: 1.45)),
          ],
        ),
      ),
    );
  }
}
