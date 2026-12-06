import 'dart:convert';
import 'package:dio/dio.dart';
import 'models.dart';
import 'music_config.dart';

class JamendoException implements Exception {
  JamendoException(this.message, {this.offline = false});
  final String message;
  final bool offline;
  @override
  String toString() => message;
}

String friendlyError(Object e) {
  if (e is JamendoException) return e.message;
  if (e is DioException) {
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return 'No internet connection.';
      default:
        return 'Network error (${e.response?.statusCode ?? e.type.name}).';
    }
  }
  return '$e';
}

class _Entry {
  _Entry(this.data) : at = DateTime.now();
  final Map<String, dynamic> data;
  final DateTime at;
}

/// Thin client for the Jamendo v3 API. Metadata is cached in memory for
/// [ttl]; if the network fails, the last cached copy is served instead.
class JamendoApi {
  JamendoApi._();
  static final JamendoApi instance = JamendoApi._();

  static const Duration ttl = Duration(minutes: 10);

  final Dio _dio = Dio(BaseOptions(
    baseUrl: MusicConfig.baseUrl,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 25),
  ));
  final Map<String, _Entry> _cache = {};

  void clearCache() => _cache.clear();

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, dynamic> params, {
    bool useCache = true,
  }) async {
    if (!MusicConfig.configured) {
      throw JamendoException('Add your free Jamendo client id in lib/music/music_config.dart.');
    }
    final q = <String, dynamic>{
      ...params,
      'client_id': MusicConfig.clientId,
      'format': 'json',
    };
    final keys = q.keys.toList()..sort();
    final key = '$path?${keys.map((k) => '$k=${q[k]}').join('&')}';
    final hit = _cache[key];
    if (useCache && hit != null && DateTime.now().difference(hit.at) < ttl) {
      return hit.data;
    }
    try {
      final r = await _dio.get<dynamic>(path, queryParameters: q);
      final raw = r.data;
      final data = raw is Map
          ? Map<String, dynamic>.from(raw)
          : Map<String, dynamic>.from(json.decode('$raw') as Map);
      final h = data['headers'];
      if (h is Map && '${h['status']}' != 'success') {
        throw JamendoException('${h['error_message']}');
      }
      if (_cache.length > 80) _cache.remove(_cache.keys.first);
      _cache[key] = _Entry(data);
      return data;
    } on DioException catch (e) {
      if (hit != null) return hit.data; // stale copy beats an error
      throw JamendoException(friendlyError(e), offline: true);
    }
  }

  List<Map<String, dynamic>> _results(Map<String, dynamic> data) {
    final r = data['results'];
    if (r is! List) return const [];
    return [for (final e in r) if (e is Map) Map<String, dynamic>.from(e)];
  }

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Release-date window for the search filter ("past week" etc.).
  static String dateWindow(int days) {
    final now = DateTime.now();
    return '${_day(now.subtract(Duration(days: days)))}_${_day(now)}';
  }

  /// Tracks. [order] examples: releasedate_desc, popularity_week_desc,
  /// popularity_total_desc, id_desc (newest added), relevance (search).
  Future<List<MusicTrack>> tracks({
    String? search,
    String? artistName,
    String? artistId,
    String? tags,
    String? dateBetween,
    String? order,
    int offset = 0,
    int limit = 20,
  }) async {
    final params = <String, dynamic>{
      'limit': limit,
      'offset': offset,
      'imagesize': 300,
      'order': order ?? (search != null && search.isNotEmpty ? 'relevance' : 'popularity_week_desc'),
    };
    if (search != null && search.trim().isNotEmpty) params['search'] = search.trim();
    if (artistName != null && artistName.trim().isNotEmpty) params['artist_name'] = artistName.trim();
    if (artistId != null && artistId.isNotEmpty) params['artist_id'] = artistId;
    if (tags != null && tags.isNotEmpty) params['tags'] = tags;
    if (dateBetween != null && dateBetween.isNotEmpty) params['datebetween'] = dateBetween;
    final data = await _get('/tracks/', params);
    return [
      for (final j in _results(data))
        if ('${j['id']}'.isNotEmpty) MusicTrack.fromJson(j),
    ];
  }

  /// Fresh (uncached) copy of one track, used to re-check download permission
  /// right before downloading.
  Future<MusicTrack?> trackById(String id) async {
    final data = await _get('/tracks/', {'id': id, 'imagesize': 300}, useCache: false);
    final list = _results(data);
    return list.isEmpty ? null : MusicTrack.fromJson(list.first);
  }

  Future<List<MusicAlbum>> albums({
    String? search,
    String? order,
    int offset = 0,
    int limit = 20,
  }) async {
    final params = <String, dynamic>{
      'limit': limit,
      'offset': offset,
      'imagesize': 300,
      'order': order ?? (search != null && search.isNotEmpty ? 'relevance' : 'releasedate_desc'),
    };
    if (search != null && search.trim().isNotEmpty) params['namesearch'] = search.trim();
    final data = await _get('/albums/', params);
    return [for (final j in _results(data)) MusicAlbum.fromJson(j)];
  }

  Future<List<MusicPlaylist>> playlists({
    String? search,
    int offset = 0,
    int limit = 20,
  }) async {
    final params = <String, dynamic>{'limit': limit, 'offset': offset, 'order': 'creationdate_desc'};
    if (search != null && search.trim().isNotEmpty) params['namesearch'] = search.trim();
    final data = await _get('/playlists/', params);
    return [for (final j in _results(data)) MusicPlaylist.fromJson(j)];
  }

  Future<List<MusicArtist>> artists({
    String? search,
    int offset = 0,
    int limit = 20,
  }) async {
    final params = <String, dynamic>{
      'limit': limit,
      'offset': offset,
      'imagesize': 200,
      'order': 'popularity_month_desc',
    };
    if (search != null && search.trim().isNotEmpty) params['namesearch'] = search.trim();
    final data = await _get('/artists/', params);
    return [for (final j in _results(data)) MusicArtist.fromJson(j)];
  }

  Future<TrackCollection> albumTracks(String albumId) async {
    final data = await _get('/albums/tracks/', {'id': albumId, 'imagesize': 300});
    final list = _results(data);
    if (list.isEmpty) return const TrackCollection(name: '', image: '', tracks: []);
    final a = list.first;
    final name = '${a['name'] ?? ''}';
    final image = '${a['image'] ?? ''}';
    final artist = '${a['artist_name'] ?? ''}';
    final artistId = '${a['artist_id'] ?? ''}';
    final tracks = <MusicTrack>[];
    for (final t in (a['tracks'] as List? ?? const [])) {
      if (t is! Map) continue;
      final tr = MusicTrack.fromJson(
        Map<String, dynamic>.from(t),
        artistName: artist,
        albumName: name,
        albumId: albumId,
        image: image,
      );
      tracks.add(tr.artistId.isEmpty
          ? MusicTrack(
              id: tr.id, name: tr.name, artistName: tr.artistName, artistId: artistId,
              albumId: tr.albumId, albumName: tr.albumName, image: tr.image,
              duration: tr.duration, releaseDate: tr.releaseDate, streamUrl: tr.streamUrl,
              downloadUrl: tr.downloadUrl, downloadAllowed: tr.downloadAllowed,
              licenseUrl: tr.licenseUrl, shareUrl: tr.shareUrl)
          : tr);
    }
    return TrackCollection(name: name, image: image, tracks: tracks);
  }

  Future<TrackCollection> playlistTracks(String playlistId) async {
    final data = await _get('/playlists/tracks/', {'id': playlistId, 'imagesize': 300});
    final list = _results(data);
    if (list.isEmpty) return const TrackCollection(name: '', image: '', tracks: []);
    final p = list.first;
    final tracks = <MusicTrack>[];
    for (final t in (p['tracks'] as List? ?? const [])) {
      if (t is Map) tracks.add(MusicTrack.fromJson(Map<String, dynamic>.from(t)));
    }
    final image = tracks.isNotEmpty ? tracks.first.image : '';
    return TrackCollection(name: '${p['name'] ?? ''}', image: image, tracks: tracks);
  }
}
