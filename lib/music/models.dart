String _s(dynamic v) => v == null ? '' : '$v';
int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
bool _b(dynamic v) =>
    v == true || v == 1 || '$v'.toLowerCase() == 'true' || '$v' == '1';

String fmtDuration(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

String fmtBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(2)} GB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / kb).toStringAsFixed(0)} KB';
}

/// Rough size estimate (~160 kbps) shown before downloading. Real size is
/// known only once the file starts downloading.
int estimateBytes(int durationSeconds) => durationSeconds * 20000;

class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.name,
    required this.artistName,
    this.artistId = '',
    this.albumId = '',
    this.albumName = '',
    this.image = '',
    this.duration = 0,
    this.releaseDate = '',
    this.streamUrl = '',
    this.downloadUrl = '',
    this.downloadAllowed = false,
    this.licenseUrl = '',
    this.shareUrl = '',
    this.localPath = '',
  });

  final String id;
  final String name;
  final String artistId;
  final String artistName;
  final String albumId;
  final String albumName;
  final String image;
  final int duration;
  final String releaseDate;
  final String streamUrl;
  final String downloadUrl;
  final bool downloadAllowed;
  final String licenseUrl;
  final String shareUrl;

  /// Set for songs imported into "My Music" (a file inside the app's own storage).
  /// Jamendo tracks leave this empty.
  final String localPath;

  bool get isLocal => localPath.isNotEmpty;

  /// Only true when the artist explicitly allows downloads AND a URL exists.
  bool get canDownload => downloadAllowed && downloadUrl.isNotEmpty;

  /// e.g. "CC BY-NC-ND 3.0". Attribution requires showing the license.
  String get licenseLabel {
    final u = licenseUrl.toLowerCase();
    if (u.isEmpty) return '';
    final m = RegExp(r'licenses/([a-z\-]+)/([\d.]+)').firstMatch(u);
    if (m != null) return 'CC ${m.group(1)!.toUpperCase()} ${m.group(2)}';
    if (u.contains('zero') || u.contains('publicdomain')) return 'CC0';
    return 'Creative Commons';
  }

  factory MusicTrack.fromJson(
    Map<String, dynamic> j, {
    String artistName = '',
    String albumName = '',
    String albumId = '',
    String image = '',
  }) {
    final albumImage = _s(j['album_image']);
    final ownImage = _s(j['image']);
    return MusicTrack(
      id: _s(j['id']),
      name: _s(j['name']),
      artistId: _s(j['artist_id']),
      artistName: _s(j['artist_name']).isNotEmpty ? _s(j['artist_name']) : artistName,
      albumId: _s(j['album_id']).isNotEmpty ? _s(j['album_id']) : albumId,
      albumName: _s(j['album_name']).isNotEmpty ? _s(j['album_name']) : albumName,
      image: albumImage.isNotEmpty ? albumImage : (ownImage.isNotEmpty ? ownImage : image),
      duration: _i(j['duration']),
      releaseDate: _s(j['releasedate']),
      streamUrl: _s(j['audio']),
      downloadUrl: _s(j['audiodownload']),
      downloadAllowed: _b(j['audiodownload_allowed']),
      licenseUrl: _s(j['license_ccurl']),
      shareUrl: _s(j['shareurl']),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'artistId': artistId,
        'artistName': artistName,
        'albumId': albumId,
        'albumName': albumName,
        'image': image,
        'duration': duration,
        'releaseDate': releaseDate,
        'streamUrl': streamUrl,
        'downloadUrl': downloadUrl,
        'downloadAllowed': downloadAllowed,
        'licenseUrl': licenseUrl,
        'shareUrl': shareUrl,
        'localPath': localPath,
      };

  factory MusicTrack.fromMap(Map<String, dynamic> m) => MusicTrack(
        id: _s(m['id']),
        name: _s(m['name']),
        artistId: _s(m['artistId']),
        artistName: _s(m['artistName']),
        albumId: _s(m['albumId']),
        albumName: _s(m['albumName']),
        image: _s(m['image']),
        duration: _i(m['duration']),
        releaseDate: _s(m['releaseDate']),
        streamUrl: _s(m['streamUrl']),
        downloadUrl: _s(m['downloadUrl']),
        downloadAllowed: _b(m['downloadAllowed']),
        licenseUrl: _s(m['licenseUrl']),
        shareUrl: _s(m['shareUrl']),
        localPath: _s(m['localPath']),
      );
}

class MusicAlbum {
  const MusicAlbum({
    required this.id,
    required this.name,
    required this.artistName,
    this.artistId = '',
    this.image = '',
    this.releaseDate = '',
  });
  final String id;
  final String name;
  final String artistName;
  final String artistId;
  final String image;
  final String releaseDate;

  factory MusicAlbum.fromJson(Map<String, dynamic> j) => MusicAlbum(
        id: _s(j['id']),
        name: _s(j['name']),
        artistName: _s(j['artist_name']),
        artistId: _s(j['artist_id']),
        image: _s(j['image']),
        releaseDate: _s(j['releasedate']),
      );
}

class MusicPlaylist {
  const MusicPlaylist({
    required this.id,
    required this.name,
    this.userName = '',
    this.creationDate = '',
  });
  final String id;
  final String name;
  final String userName;
  final String creationDate;

  factory MusicPlaylist.fromJson(Map<String, dynamic> j) => MusicPlaylist(
        id: _s(j['id']),
        name: _s(j['name']),
        userName: _s(j['user_name']),
        creationDate: _s(j['creationdate']),
      );
}

class MusicArtist {
  const MusicArtist({required this.id, required this.name, this.image = ''});
  final String id;
  final String name;
  final String image;

  factory MusicArtist.fromJson(Map<String, dynamic> j) => MusicArtist(
        id: _s(j['id']),
        name: _s(j['name']),
        image: _s(j['image']),
      );
}

/// Tracks + the collection info returned by album / playlist endpoints.
class TrackCollection {
  const TrackCollection({required this.name, required this.image, required this.tracks});
  final String name;
  final String image;
  final List<MusicTrack> tracks;
}
