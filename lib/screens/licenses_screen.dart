import 'dart:math' as math;

import 'package:flutter/foundation.dart' show LicenseEntry, LicenseParagraph, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Open-source licenses, styled to match Tracify. It reads the same license
/// registry as Flutter's built-in page, so every package that ships with the
/// app is listed automatically and nothing is hard-coded.
class LicensesScreen extends StatefulWidget {
  const LicensesScreen({super.key});

  @override
  State<LicensesScreen> createState() => _LicensesScreenState();
}

class _LicensesScreenState extends State<LicensesScreen> {
  final TextEditingController _search = TextEditingController();
  Map<String, List<LicenseEntry>> _byPackage = const {};
  List<String> _names = const [];
  bool _loading = true;
  bool _failed = false;
  String _query = '';
  String _version = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final map = <String, List<LicenseEntry>>{};
    var failed = false;
    try {
      await for (final entry in LicenseRegistry.licenses) {
        for (final pkg in entry.packages) {
          (map[pkg] ??= <LicenseEntry>[]).add(entry);
        }
      }
    } catch (_) {
      failed = true;
    }
    var version = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    final names = map.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (!mounted) return;
    setState(() {
      _byPackage = map;
      _version = version;
      _names = names;
      _failed = failed && map.isEmpty;
      _loading = false;
    });
  }

  List<String> get _visible {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _names;
    return _names.where((n) => n.toLowerCase().contains(q)).toList();
  }

  void _open(String name) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _LicenseDetailScreen(package: name, entries: _byPackage[name]!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      appBar: AppBar(title: const Text('Open-source licenses')),
      body: SafeArea(
        child: _loading
            ? Center(child: CircularProgressIndicator(strokeWidth: 3, color: c.primary))
            : _failed
                ? const EmptyState(
                    icon: Icons.error_outline_rounded,
                    title: 'Licenses unavailable',
                    message: 'The license list could not be loaded on this device.',
                  )
                : _content(context),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final c = context.tc;
    final visible = _visible;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const TracifyLogo(size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tracify', style: txt(context, size: 16, weight: FontWeight.w700)),
                        Text(
                          _version.isEmpty
                              ? '${_names.length} packages'
                              : 'Version $_version · ${_names.length} packages',
                          style: txt(context, size: 12, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v),
                textInputAction: TextInputAction.search,
                style: txt(context, size: 14),
                decoration: tInput(context, hint: 'Search packages', icon: Icons.search_rounded)
                    .copyWith(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: Icon(Icons.close_rounded, color: c.muted, size: 20),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? const EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No matches',
                  message: 'Try a different package name.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final name = visible[i];
                    final count = _byPackage[name]!.length;
                    return TCard(
                      margin: const EdgeInsets.only(bottom: 10),
                      radius: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: () => _open(name),
                      child: Row(
                        children: [
                          IconBadge(icon: Icons.extension_rounded, color: c.accent, size: 38),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: txt(context, size: 14, weight: FontWeight.w700),
                                ),
                                Text(
                                  '$count license${count == 1 ? '' : 's'}',
                                  style: txt(context, size: 12, color: c.muted),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, color: c.muted),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// One package: its license text in a calm reading card.
class _LicenseDetailScreen extends StatefulWidget {
  const _LicenseDetailScreen({required this.package, required this.entries});

  final String package;
  final List<LicenseEntry> entries;

  @override
  State<_LicenseDetailScreen> createState() => _LicenseDetailScreenState();
}

class _LicenseDetailScreenState extends State<_LicenseDetailScreen> {
  late final List<_Line> _lines = _flatten();

  List<_Line> _flatten() {
    final lines = <_Line>[];
    final entries = widget.entries;
    for (var i = 0; i < entries.length; i++) {
      if (entries.length > 1) {
        lines.add(_Line.header('License ${i + 1} of ${entries.length}'));
      }
      for (final p in entries[i].paragraphs) {
        final centered = p.indent == LicenseParagraph.centeredIndent;
        lines.add(
          _Line.body(p.text, indent: centered ? 0 : math.min(p.indent, 4), centered: centered),
        );
      }
    }
    return lines;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final count = widget.entries.length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.package)),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  IconBadge(icon: Icons.extension_rounded, color: c.accent, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.package,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: txt(context, size: 16, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        StatusChip(
                          label: '$count license${count == 1 ? '' : 's'}',
                          color: c.accent,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: c.border),
                  boxShadow: c.shadow,
                ),
                clipBehavior: Clip.antiAlias,
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _lines.length,
                  itemBuilder: (context, i) => _lineWidget(context, _lines[i], i),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lineWidget(BuildContext context, _Line line, int index) {
    final c = context.tc;
    if (line.isHeader) {
      return Padding(
        padding: EdgeInsets.only(top: index == 0 ? 0 : 6, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (index != 0) ...[
              const Divider(),
              const SizedBox(height: 14),
            ],
            StatusChip(label: line.text, color: c.blue),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: 8, left: line.centered ? 0 : line.indent * 14.0),
      child: SelectableText(
        line.text,
        textAlign: line.centered ? TextAlign.center : TextAlign.start,
        style: txt(context, size: 12.5, height: 1.5),
      ),
    );
  }
}

class _Line {
  const _Line.header(this.text)
      : indent = 0,
        centered = false,
        isHeader = true;
  const _Line.body(this.text, {required this.indent, required this.centered}) : isHeader = false;

  final String text;
  final int indent;
  final bool centered;
  final bool isHeader;
}
