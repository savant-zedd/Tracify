import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex_plus/open_filex_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'update_config.dart';

enum UpdateStatus { idle, checking, upToDate, available, downloading, verifying, ready, error }

enum CheckOutcome { available, upToDate, offline, notConfigured, error }

class CheckResult {
  const CheckResult(this.outcome, [this.message = '']);
  final CheckOutcome outcome;
  final String message;
}

class UpdateException implements Exception {
  UpdateException(this.message, {this.offline = false});
  final String message;
  final bool offline;
  @override
  String toString() => message;
}

/// One line of the "What's New" list, already stripped of markdown.
class NoteLine {
  const NoteLine(this.text, {this.heading = false});
  final String text;
  final bool heading;
}

class ReleaseInfo {
  const ReleaseInfo({
    required this.tag,
    required this.notes,
    required this.versionName,
    required this.versionCode,
    required this.apkName,
    required this.apkUrl,
    required this.apkSize,
    required this.sha256,
    required this.pageUrl,
  });

  final String tag;
  final String notes;
  final String versionName;
  final int? versionCode;
  final String apkName;
  final String apkUrl;
  final int apkSize;
  final String? sha256;
  final String pageUrl;

  List<NoteLine> get noteLines => parseReleaseNotes(notes);

  /// A short sentence for the top of the dialog: the first plain line of the notes.
  String? get summary {
    for (final l in noteLines) {
      if (!l.heading && !l.bullet) return l.text.length > 160 ? '${l.text.substring(0, 157)}…' : l.text;
    }
    return null;
  }
}

extension on NoteLine {
  bool get bullet => text.startsWith('\u2022 ');
}

/// What was just installed from inside the app, for the closing popup.
class JustUpdated {
  const JustUpdated({required this.versionName, required this.versionCode, required this.notes});

  final String versionName;
  final int? versionCode;
  final String notes;

  List<NoteLine> get noteLines => parseReleaseNotes(notes);
}

// ----------------------------------------------------------------------
// Release-note and version parsing (pure functions)
// ----------------------------------------------------------------------

final RegExp _machineLine = RegExp(
  r'^(sha-?256|checksum|version\s*code|build(\s*number)?|full changelog)\b',
  caseSensitive: false,
);

String _stripInline(String s) {
  var t = s;
  t = t.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '');
  t = t.replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m.group(1) ?? '');
  t = t.replaceAll(RegExp(r'<[^>]+>'), '');
  t = t.replaceAll(RegExp(r'(\*\*|__|~~|`)'), '');
  t = t.replaceAllMapped(RegExp(r'(^|\s)[*_]([^*_\s][^*_]*)[*_](?=\s|$)'), (m) => '${m.group(1)}${m.group(2)}');
  return t.trim();
}

List<NoteLine> parseReleaseNotes(String body) {
  final out = <NoteLine>[];
  for (final raw in body.replaceAll('\r', '').split('\n')) {
    var line = raw.trim();
    if (line.isEmpty || RegExp(r'^[-*_=]{3,}$').hasMatch(line)) continue;
    var heading = false;
    var bullet = false;
    final h = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(line);
    if (h != null) {
      heading = true;
      line = h.group(1) ?? '';
    } else {
      final b = RegExp(r'^(?:[-*+]|\d+[.)])\s+(.*)$').firstMatch(line);
      if (b != null) {
        bullet = true;
        line = b.group(1) ?? '';
      }
    }
    line = _stripInline(line);
    if (line.isEmpty || _machineLine.hasMatch(line)) continue;
    out.add(NoteLine(bullet ? '\u2022 $line' : line, heading: heading));
    if (out.length >= 40) break;
  }
  return out;
}

class _Version {
  const _Version(this.name, this.code);
  final String name;
  final int? code;
}

/// Understands tags like `v1.2.0+5` (Flutter's `version: 1.2.0+5`), or a
/// `versionCode: 5` / `build: 5` line in the release notes.
_Version _parseVersion(String tag, String title, String body) {
  final re = RegExp(r'^[vV]?(\d+(?:\.\d+){0,3})(?:\+(\d+))?');
  String? name;
  int? code;
  for (final s in [tag.trim(), title.trim()]) {
    final m = re.firstMatch(s);
    if (m != null) {
      name ??= m.group(1);
      code ??= int.tryParse(m.group(2) ?? '');
    }
  }
  if (code == null) {
    final m = RegExp(r'(?:version\s*code|build(?:\s*number)?)\s*[:=]\s*(\d+)', caseSensitive: false)
        .firstMatch(body);
    if (m != null) code = int.tryParse(m.group(1) ?? '');
  }
  return _Version(name ?? tag.replaceFirst(RegExp(r'^[vV]'), ''), code);
}

int _compareNames(String a, String b) {
  List<int> parts(String s) =>
      [for (final p in s.split('.')) int.tryParse(RegExp(r'\d+').stringMatch(p) ?? '') ?? 0];
  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final p = i < x.length ? x[i] : 0;
    final q = i < y.length ? y[i] : 0;
    if (p != q) return p.compareTo(q);
  }
  return 0;
}

String? _hexFrom(String? s) {
  if (s == null) return null;
  final m = RegExp(r'\b([a-fA-F0-9]{64})\b').firstMatch(s);
  return m?.group(1)?.toLowerCase();
}

// ----------------------------------------------------------------------
// The service
// ----------------------------------------------------------------------

/// Checks GitHub Releases for a newer Tracify, downloads the APK, verifies
/// its SHA-256 when one is published, and hands it to Android's installer.
/// Nothing runs in the background: it only works while the app is open.
class UpdateService extends ChangeNotifier {
  UpdateService._();
  static final UpdateService instance = UpdateService._();

  static const String _kDismissed = 'update_dismissed_tag';
  static const String _kLastCheck = 'update_last_check_ms';
  static const String _kPendingName = 'update_pending_name';
  static const String _kPendingCode = 'update_pending_code';
  static const String _kPendingNotes = 'update_pending_notes';

  UpdateStatus status = UpdateStatus.idle;
  ReleaseInfo? release;
  String? error;
  double progress = 0;
  int received = 0;
  int total = 0;
  bool checksumVerified = false;

  String installedName = '';
  int installedCode = 0;

  String? _dismissedTag;
  bool _promptShown = false;
  bool _busy = false;
  CancelToken? _cancel;
  File? _apk;
  Future<void>? _init;
  double _lastNotified = -1;

  Future<void> init() => _init ??= _load();

  Future<void> _load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      installedName = info.version;
      installedCode = int.tryParse(info.buildNumber) ?? 0;
    } catch (_) {}
    final p = await SharedPreferences.getInstance();
    _dismissedTag = p.getString(_kDismissed);
    notifyListeners();
  }

  String get installedLabel {
    if (installedName.isEmpty) return '';
    return installedCode > 0 ? 'v$installedName (build $installedCode)' : 'v$installedName';
  }

  bool get isBusy => status == UpdateStatus.downloading || status == UpdateStatus.verifying;

  /// True when a newer release was found and the user has not yet seen or dismissed it.
  bool get hasPendingPrompt =>
      status == UpdateStatus.available &&
      release != null &&
      !_promptShown &&
      release!.tag != _dismissedTag;

  void markPromptShown() => _promptShown = true;

  Future<void> dismiss() async {
    _dismissedTag = release?.tag;
    if (status == UpdateStatus.error) status = UpdateStatus.available;
    notifyListeners();
    if (_dismissedTag != null) {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kDismissed, _dismissedTag!);
    }
  }

  Future<bool> _online() async {
    try {
      final r = await Connectivity().checkConnectivity();
      return r.any((e) => e != ConnectivityResult.none);
    } catch (_) {
      return true; // can't tell: let the request itself decide
    }
  }

  /// The installed versionCode, with the multiple of 1000 that split-per-ABI
  /// builds add taken off when the release's own code is a plain small number.
  int _installedBase(int releaseCode) =>
      (releaseCode < 1000 && installedCode >= 1000) ? installedCode % 1000 : installedCode;

  bool _isNewer(ReleaseInfo r) {
    final code = r.versionCode;
    if (code != null && installedCode > 0) {
      return code > _installedBase(code);
    }
    return _compareNames(r.versionName, installedName) > 0;
  }

  /// Quiet check at app start. Never shows an error and does nothing offline.
  Future<void> checkOnStart() async {
    if (!UpdateConfig.isConfigured || _busy || isBusy) return;
    await init();
    final p = await SharedPreferences.getInstance();
    final last = p.getInt(_kLastCheck) ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - last < UpdateConfig.checkInterval.inMilliseconds) return;
    if (!await _online()) return;
    await _check();
  }

  /// Manual check from Settings: ignores the interval and any earlier dismissal.
  Future<CheckResult> checkNow() async {
    await init();
    if (!UpdateConfig.isConfigured) {
      return const CheckResult(CheckOutcome.notConfigured, 'The update source isn’t set up yet.');
    }
    if (isBusy) return const CheckResult(CheckOutcome.available);
    if (!await _online()) {
      return const CheckResult(CheckOutcome.offline, 'No internet connection. Try again when you’re online.');
    }
    return _check();
  }

  Future<CheckResult> _check() async {
    if (_busy) return const CheckResult(CheckOutcome.error, 'A check is already running.');
    _busy = true;
    status = UpdateStatus.checking;
    error = null;
    notifyListeners();
    try {
      final r = await _fetchLatest();
      if (_isNewer(r)) {
        if (release?.tag != r.tag) _apk = null;
        release = r;
        status = UpdateStatus.available;
        notifyListeners();
        return const CheckResult(CheckOutcome.available);
      }
      release = null;
      status = UpdateStatus.upToDate;
      final p = await SharedPreferences.getInstance();
      await p.setInt(_kLastCheck, DateTime.now().millisecondsSinceEpoch);
      notifyListeners();
      return const CheckResult(CheckOutcome.upToDate);
    } on UpdateException catch (e) {
      status = UpdateStatus.idle;
      error = e.message;
      notifyListeners();
      return CheckResult(e.offline ? CheckOutcome.offline : CheckOutcome.error, e.message);
    } catch (_) {
      status = UpdateStatus.idle;
      error = 'Couldn’t check for updates right now.';
      notifyListeners();
      return CheckResult(CheckOutcome.error, error!);
    } finally {
      _busy = false;
    }
  }

  // ------------------------------------------------------------ GitHub
  Dio _dio({Duration? receive, bool strict = false}) => Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: receive ?? const Duration(seconds: 20),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
        },
        validateStatus: (s) => s != null && (strict ? (s >= 200 && s < 300) : s < 500),
      ));

  bool _isOffline(DioException e) =>
      e.type == DioExceptionType.connectionError || e.error is SocketException;

  Future<ReleaseInfo> _fetchLatest() async {
    final dio = _dio();
    Response<dynamic> res;
    try {
      res = await dio.get<dynamic>(UpdateConfig.latestReleaseApi);
    } on DioException catch (e) {
      if (_isOffline(e)) throw UpdateException('No internet connection.', offline: true);
      throw UpdateException('Couldn’t reach GitHub. Please try again.');
    }
    final code = res.statusCode ?? 0;
    if (code == 404) throw UpdateException('No release has been published yet.');
    if (code == 403 || code == 429) {
      throw UpdateException('GitHub is limiting requests right now. Please try again later.');
    }
    final data = res.data;
    if (code != 200 || data is! Map) throw UpdateException('GitHub sent an unexpected response.');

    final tag = '${data['tag_name'] ?? ''}'.trim();
    if (tag.isEmpty) throw UpdateException('The latest release has no version tag.');
    final title = '${data['name'] ?? ''}';
    final body = '${data['body'] ?? ''}';
    final ver = _parseVersion(tag, title, body);

    final assets = [
      for (final a in (data['assets'] as List? ?? const []))
        if (a is Map) Map<String, dynamic>.from(a),
    ];
    final apks = assets.where((a) => '${a['name']}'.toLowerCase().endsWith('.apk')).toList();
    if (apks.isEmpty) throw UpdateException('This release has no APK file attached.');
    final apk = _pickApk(apks);
    final apkName = '${apk['name']}';
    final apkUrl = '${apk['browser_download_url'] ?? ''}';
    if (!apkUrl.startsWith('https://')) throw UpdateException('The release’s APK link is invalid.');

    // SHA-256: the asset digest GitHub computes, a published .sha256 file, or the notes.
    String? sum = _hexFrom('${apk['digest'] ?? ''}'.replaceFirst('sha256:', ''));
    if (sum == null) {
      final side = assets.where((a) {
        final n = '${a['name']}'.toLowerCase();
        return n == '${apkName.toLowerCase()}.sha256' || n.contains('sha256');
      });
      for (final a in side) {
        final url = '${a['browser_download_url'] ?? ''}';
        if (!url.startsWith('https://')) continue;
        try {
          final r = await dio.get<String>(url, options: Options(responseType: ResponseType.plain));
          final text = r.data ?? '';
          // "<hash>  file.apk" lists: prefer the line naming our APK.
          final line = text.split('\n').firstWhere(
                (l) => l.toLowerCase().contains(apkName.toLowerCase()),
                orElse: () => text,
              );
          sum = _hexFrom(line);
          if (sum != null) break;
        } catch (_) {}
      }
    }
    sum ??= _hexFrom(RegExp(r'sha-?256[^\n]*', caseSensitive: false).firstMatch(body)?.group(0));

    return ReleaseInfo(
      tag: tag,
      notes: body,
      versionName: ver.name,
      versionCode: ver.code,
      apkName: apkName,
      apkUrl: apkUrl,
      apkSize: (apk['size'] as num?)?.toInt() ?? 0,
      sha256: sum,
      pageUrl: '${data['html_url'] ?? UpdateConfig.releasesPage}',
    );
  }

  /// Prefers a universal APK; otherwise the 64-bit ARM build most phones use.
  Map<String, dynamic> _pickApk(List<Map<String, dynamic>> apks) {
    int score(String n) {
      final s = n.toLowerCase();
      var v = 0;
      if (s.contains('universal')) v += 4;
      if (!RegExp(r'arm64|armeabi|x86').hasMatch(s)) v += 3;
      if (s.contains('arm64-v8a')) v += 1;
      if (s.contains('debug')) v -= 5;
      return v;
    }

    final sorted = [...apks]..sort((a, b) => score('${b['name']}').compareTo(score('${a['name']}')));
    return sorted.first;
  }

  // ------------------------------------------------------------ download
  Future<Directory> _updateDir() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}/tracify_update');
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    await dir.create(recursive: true);
    return dir;
  }

  void _fail(String message) {
    status = UpdateStatus.error;
    error = message;
    notifyListeners();
  }

  void _progress(int rec, int tot) {
    received = rec;
    total = tot > 0 ? tot : (release?.apkSize ?? 0);
    progress = total > 0 ? (rec / total).clamp(0.0, 1.0).toDouble() : 0;
    if (progress - _lastNotified >= 0.005 || progress >= 1) {
      _lastNotified = progress;
      notifyListeners();
    }
  }

  Future<void> download() async {
    final r = release;
    if (r == null || isBusy) return;
    if (!await _online()) {
      _fail('No internet connection. Check your connection and try again.');
      return;
    }
    status = UpdateStatus.downloading;
    progress = 0;
    received = 0;
    total = r.apkSize;
    error = null;
    checksumVerified = false;
    _lastNotified = -1;
    notifyListeners();

    final token = CancelToken();
    _cancel = token;
    try {
      final dir = await _updateDir();
      final safe = r.apkName.replaceAll(RegExp(r'[^A-Za-z0-9._+-]'), '_');
      final target = File('${dir.path}/$safe');
      final part = File('${target.path}.part');

      await _dio(receive: const Duration(seconds: 60), strict: true).download(
        r.apkUrl,
        part.path,
        cancelToken: token,
        deleteOnError: true,
        onReceiveProgress: _progress,
        options: Options(headers: const {'Accept': 'application/octet-stream'}),
      );

      status = UpdateStatus.verifying;
      notifyListeners();
      final len = await part.length();
      if (len <= 0 || (r.apkSize > 0 && len != r.apkSize)) {
        try {
          await part.delete();
        } catch (_) {}
        throw UpdateException('The download was incomplete. Please try again.');
      }
      if (r.sha256 != null) {
        final digest = await sha256.bind(part.openRead()).first;
        if (digest.toString().toLowerCase() != r.sha256!.toLowerCase()) {
          try {
            await part.delete();
          } catch (_) {}
          throw UpdateException(
              'The downloaded file didn’t match its checksum, so it was deleted. Please try again.');
        }
        checksumVerified = true;
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      _apk = target;
      status = UpdateStatus.ready;
      notifyListeners();
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        status = UpdateStatus.available;
        progress = 0;
        notifyListeners();
      } else if (_isOffline(e)) {
        _fail('The connection was lost. Check your internet and try again.');
      } else {
        _fail('The download was interrupted. Please try again.');
      }
    } on UpdateException catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail('Something went wrong while downloading. Please try again.');
    } finally {
      _cancel = null;
    }
  }

  void cancelDownload() => _cancel?.cancel('cancelled');

  // ------------------------------------------------------------ after the update
  /// Saved just before Android's installer opens, so the next start can say
  /// "Tracify has been updated" even with no internet.
  Future<void> _rememberInstalling(ReleaseInfo r) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kPendingName, r.versionName);
      await p.setInt(_kPendingCode, r.versionCode ?? 0);
      await p.setString(_kPendingNotes, r.notes.length > 4000 ? r.notes.substring(0, 4000) : r.notes);
    } catch (_) {}
  }

  /// Returns what was just installed from inside the app (once), or null.
  /// If the installer was cancelled the note is kept for a later update.
  Future<JustUpdated?> consumeJustUpdated() async {
    try {
      await init();
      final p = await SharedPreferences.getInstance();
      final name = p.getString(_kPendingName);
      if (name == null) return null;
      final code = p.getInt(_kPendingCode) ?? 0;
      final landed = (code > 0 && installedCode > 0)
          ? _installedBase(code) >= code
          : (installedName.isNotEmpty && _compareNames(installedName, name) >= 0);
      if (!landed) return null;
      final notes = p.getString(_kPendingNotes) ?? '';
      await p.remove(_kPendingName);
      await p.remove(_kPendingCode);
      await p.remove(_kPendingNotes);
      return JustUpdated(versionName: name, versionCode: code > 0 ? code : null, notes: notes);
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------ install
  /// Opens Android's package installer. Returns a message if it can't, or
  /// null when the installer was opened (the user confirms there).
  Future<String?> install() async {
    final f = _apk;
    if (f == null || !await f.exists()) {
      status = UpdateStatus.available;
      notifyListeners();
      return 'The downloaded file is missing. Please download it again.';
    }
    if (Platform.isAndroid) {
      var st = await Permission.requestInstallPackages.status;
      if (!st.isGranted) st = await Permission.requestInstallPackages.request();
      if (!st.isGranted) {
        return 'Allow Tracify to install updates in the Android settings that opened, then tap Install again.';
      }
    }
    final rel = release;
    if (rel != null) await _rememberInstalling(rel);
    try {
      final res = await OpenFilex.open(f.path, type: 'application/vnd.android.package-archive');
      if (res.type.name != 'done') {
        return 'Android couldn’t open the installer. Please try again.';
      }
    } catch (_) {
      return 'Android couldn’t open the installer. Please try again.';
    }
    return null;
  }
}
