import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'download_manager.dart';
import 'jamendo_api.dart';
import 'models.dart';
import 'music_player_service.dart';
import 'music_widgets.dart';

/// An album or playlist: play it, and download all of it for offline use.
class CollectionScreen extends StatefulWidget {
  const CollectionScreen({
    super.key,
    required this.kind,
    required this.id,
    required this.name,
    this.image = '',
    this.knownTracks,
  });

  final String kind; // 'album' | 'playlist'
  final String id;
  final String name;
  final String image;

  /// Provided when opened from the offline library (no network needed).
  final List<MusicTrack>? knownTracks;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  List<MusicTrack> _tracks = [];
  String _image = '';
  String? _error;
  bool _loading = true;

  String get _key => '${widget.kind}_${widget.id}';

  @override
  void initState() {
    super.initState();
    _image = widget.image;
    DownloadManager.instance.init().then((_) => _load());
  }

  Future<void> _load() async {
    if (widget.knownTracks != null) {
      setState(() {
        _tracks = widget.knownTracks!;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = JamendoApi.instance;
      final r = widget.kind == 'album'
          ? await api.albumTracks(widget.id)
          : await api.playlistTracks(widget.id);
      if (!mounted) return;
      setState(() {
        _tracks = r.tracks;
        if (r.image.isNotEmpty) _image = r.image;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      final saved = DownloadManager.instance.collections[_key];
      setState(() {
        if (saved != null) {
          _tracks = saved.tracks; // offline: show the saved copy
        } else {
          _error = friendlyError(e);
        }
        _loading = false;
      });
    }
  }

  Future<void> _confirmDownload() async {
    final m = DownloadManager.instance;
    final todo = _tracks.where((t) => t.canDownload && m.localPath(t.id) == null).toList();
    final blocked = _tracks.where((t) => !t.canDownload).length;
    if (todo.isEmpty) return;
    final size = todo.fold<int>(0, (s, t) => s + estimateBytes(t.duration));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Download for offline?'),
        content: Text(
          '${todo.length} track${todo.length == 1 ? '' : 's'} · about ${fmtBytes(size)} (estimate).\n\n'
          '${blocked > 0 ? '$blocked track${blocked == 1 ? '' : 's'} can’t be downloaded because the artist hasn’t allowed it, so this ${widget.kind} will be marked partial.\n\n' : ''}'
          '${m.wifiOnly ? 'Wi-Fi-only is on.' : 'Wi-Fi-only is off: mobile data may be used.'}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Download')),
        ],
      ),
    );
    if (ok != true) return;
    await m.downloadCollection(
      kind: widget.kind,
      id: widget.id,
      name: widget.name,
      image: _image,
      tracks: _tracks,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      bottomNavigationBar: const MiniPlayer(),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? _errorBody()
                : _body(),
      ),
    );
  }

  Widget _errorBody() {
    final c = context.tc;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 40, color: c.muted),
            const SizedBox(height: 10),
            Text(_error!, textAlign: TextAlign.center, style: txt(context, size: 14, color: c.muted)),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final c = context.tc;
    final m = DownloadManager.instance;
    return AnimatedBuilder(
      animation: m,
      builder: (context, _) {
        final saved = m.collections[_key];
        final st = saved == null ? null : m.statusOf(saved);
        final downloadable = _tracks.where((t) => t.canDownload).length;
        final blocked = _tracks.length - downloadable;
        final size = _tracks
            .where((t) => t.canDownload)
            .fold<int>(0, (s, t) => s + estimateBytes(t.duration));

        Widget downloadArea;
        if (_tracks.isEmpty) {
          downloadArea = const SizedBox.shrink();
        } else if (st == null || (st.done == 0 && !st.busy && st.paused == 0 && st.failed == 0)) {
          downloadArea = downloadable == 0
              ? Text('None of these tracks can be downloaded (artists have not allowed it).',
                  style: txt(context, size: 13, color: c.orange))
              : FilledButton.icon(
                  onPressed: _confirmDownload,
                  icon: const Icon(Icons.download_rounded),
                  label: Text('Download all · ~${fmtBytes(size)}'),
                );
        } else {
          final progress = st.downloadable > 0 ? st.done / st.downloadable : 0.0;
          downloadArea = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      st.complete
                          ? 'Fully downloaded · ${fmtBytes(st.bytes)}'
                          : st.missing == 0 && st.unavailable > 0
                              ? 'Downloaded ${st.done} of ${st.total} · ${st.unavailable} unavailable'
                              : '${st.done} of ${st.downloadable} tracks downloaded',
                      style: txt(context,
                          size: 13,
                          weight: FontWeight.w700,
                          color: st.complete ? c.green : null),
                    ),
                  ),
                  if (st.complete)
                    StatusChip(label: 'COMPLETE', color: c.green)
                  else if (st.missing == 0 && st.unavailable > 0)
                    StatusChip(label: 'PARTIAL', color: c.orange),
                ],
              ),
              if (!st.complete && st.downloadable > 0) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(value: progress.clamp(0.0, 1.0)),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (st.busy)
                    OutlinedButton.icon(
                      onPressed: () => m.pauseCollection(_key),
                      icon: const Icon(Icons.pause_rounded),
                      label: const Text('Pause'),
                    ),
                  if (!st.busy && st.missing > 0)
                    FilledButton.icon(
                      onPressed: () => m.resumeCollection(_key),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(st.failed > 0
                          ? 'Retry failed & resume (${st.missing})'
                          : 'Download missing (${st.missing})'),
                    ),
                  if (st.busy || st.paused > 0 || st.failed > 0)
                    OutlinedButton.icon(
                      onPressed: () => m.cancelCollection(_key),
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Cancel'),
                    ),
                  if (st.done > 0 && !st.busy)
                    OutlinedButton.icon(
                      onPressed: () => confirmDelete(
                        context,
                        'Delete this ${widget.kind} from your device? Tracks used by other downloads are kept.',
                        () => m.deleteCollection(_key),
                      ),
                      icon: Icon(Icons.delete_outline_rounded, color: c.red),
                      label: const Text('Delete'),
                    ),
                ],
              ),
            ],
          );
        }

        return ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Artwork(url: _image, size: 96, radius: 16),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.name,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: txt(context, size: 18, weight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(
                          '${_tracks.length} tracks'
                          '${blocked > 0 ? ' · $blocked not downloadable' : ''}',
                          style: txt(context, size: 12, color: c.muted),
                        ),
                        const SizedBox(height: 10),
                        if (_tracks.isNotEmpty)
                          FilledButton.icon(
                            onPressed: () => MusicPlayerService.instance.playQueue(_tracks, 0),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Play'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: downloadArea),
            const Divider(height: 1),
            if (_tracks.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(child: Text('No tracks in this ${widget.kind}.', style: txt(context, size: 14, color: c.muted))),
              ),
            for (var i = 0; i < _tracks.length; i++)
              TrackTile(
                track: _tracks[i],
                onPlay: () => MusicPlayerService.instance.playQueue(_tracks, i),
              ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}
