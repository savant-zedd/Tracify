import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../music/external_links.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'update_service.dart';

/// Shows the update dialog.
///
/// From the start-up check this opens on the "A new version is here." view.
/// With [manual] true (Settings > Check for updates) it opens straight away,
/// shows a "checking" state, and ends on whichever result applies: a new
/// version, "you're up to date", offline, or an error with Try Again.
Future<void> showUpdateDialog(BuildContext context, {bool manual = false}) {
  UpdateService.instance.markPromptShown();
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => UpdateDialog(manual: manual),
  );
}

/// The closing popup: shown once, the first time Tracify opens after an
/// update that was installed from inside the app.
Future<void> showUpdatedDialog(BuildContext context, JustUpdated info) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => _UpdatedDialog(info: info),
  );
}

String _mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

// ----------------------------------------------------------------------
// Update dialog
// ----------------------------------------------------------------------

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, this.manual = false});

  final bool manual;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _checking = false;
  CheckResult? _result;
  String? _installNote;
  bool _installing = false;

  @override
  void initState() {
    super.initState();
    if (widget.manual) {
      _checking = true;
      _runCheck();
    }
  }

  Future<void> _runCheck() async {
    final r = await UpdateService.instance.checkNow();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = r;
    });
  }

  void _checkAgain() {
    setState(() {
      _checking = true;
      _result = null;
    });
    _runCheck();
  }

  Future<void> _install() async {
    setState(() {
      _installing = true;
      _installNote = null;
    });
    final msg = await UpdateService.instance.install();
    if (!mounted) return;
    setState(() {
      _installing = false;
      _installNote = msg;
    });
  }

  Future<void> _later() async {
    final nav = Navigator.of(context);
    await UpdateService.instance.dismiss();
    if (nav.mounted) nav.pop();
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final svc = UpdateService.instance;
    return ListenableBuilder(
      listenable: svc,
      builder: (context, _) => PopScope(
        canPop: !svc.isBusy,
        child: _content(context, svc),
      ),
    );
  }

  Widget _content(BuildContext context, UpdateService svc) {
    if (widget.manual && _checking) return _checkingView(context);
    final res = _result;
    if (widget.manual && res != null && res.outcome != CheckOutcome.available) {
      return _resultView(context, svc, res);
    }
    final r = svc.release;
    if (r == null) return const SizedBox.shrink();
    return _releaseView(context, svc, r);
  }

  // ------------------------------------------------------------ checking
  Widget _checkingView(BuildContext context) {
    final c = context.tc;
    return _Shell(
      icon: Icons.system_update_rounded,
      iconColor: c.accent,
      title: 'Checking for updates…',
      onClose: _close,
      body: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              minHeight: 6,
              backgroundColor: c.border,
              valueColor: AlwaysStoppedAnimation<Color>(c.primary),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Looking for the latest version of Tracify.',
            textAlign: TextAlign.center,
            style: txt(context, size: 13, color: c.muted, height: 1.4),
          ),
        ],
      ),
      actions: Center(child: TextButton(onPressed: _close, child: const Text('Close'))),
    );
  }

  // ------------------------------------------------------------ result
  Widget _resultView(BuildContext context, UpdateService svc, CheckResult res) {
    final c = context.tc;
    final IconData icon;
    final Color color;
    final String title;
    var message = res.message;
    var canRetry = false;
    switch (res.outcome) {
      case CheckOutcome.upToDate:
        icon = Icons.check_circle_rounded;
        color = c.green;
        title = 'You’re up to date';
        message = svc.installedLabel.isEmpty
            ? 'You’re on the newest version of Tracify.'
            : 'Tracify ${svc.installedLabel} is the newest version available.';
      case CheckOutcome.offline:
        icon = Icons.wifi_off_rounded;
        color = c.orange;
        title = 'You’re offline';
        canRetry = true;
      case CheckOutcome.notConfigured:
        icon = Icons.link_off_rounded;
        color = c.muted;
        title = 'Updates aren’t set up';
      case CheckOutcome.error:
      case CheckOutcome.available:
        icon = Icons.error_outline_rounded;
        color = c.red;
        title = 'Couldn’t check for updates';
        canRetry = true;
    }
    return _Shell(
      icon: icon,
      iconColor: color,
      title: title,
      onClose: _close,
      body: Text(
        message,
        textAlign: TextAlign.center,
        style: txt(context, size: 13.5, color: c.muted, height: 1.45),
      ),
      actions: canRetry
          ? Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _checkAgain,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try Again'),
                  ),
                ),
                TextButton(onPressed: _close, child: const Text('Close')),
              ],
            )
          : SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _close, child: const Text('Done')),
            ),
    );
  }

  // ------------------------------------------------------------ release
  Widget _releaseView(BuildContext context, UpdateService svc, ReleaseInfo r) {
    final c = context.tc;
    final showDetails = svc.status != UpdateStatus.downloading && svc.status != UpdateStatus.verifying;
    return _Shell(
      icon: Icons.system_update_rounded,
      iconColor: c.accent,
      title: 'A new version is here.',
      onClose: svc.isBusy ? null : _later,
      heroExtra: _versionRow(context, svc, r),
      body: showDetails
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  r.summary ?? 'A fresh update for Tracify is ready to download.',
                  textAlign: TextAlign.center,
                  style: txt(context, size: 14, color: c.muted, height: 1.45),
                ),
                const SizedBox(height: 18),
                _NotesSection(lines: r.noteLines, pageUrl: r.pageUrl),
              ],
            )
          : null,
      actions: _actions(context, svc),
    );
  }

  Widget _versionRow(BuildContext context, UpdateService svc, ReleaseInfo r) {
    final c = context.tc;
    final facts = [
      if (r.versionCode != null) 'Build ${r.versionCode}',
      if (r.apkSize > 0) _mb(r.apkSize),
    ].join(' · ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            if (svc.installedName.isNotEmpty) ...[
              StatusChip(label: 'v${svc.installedName}', color: c.muted),
              Icon(Icons.arrow_forward_rounded, size: 16, color: c.muted),
            ],
            StatusChip(label: 'v${r.versionName}', color: c.accent),
          ],
        ),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(facts, style: txt(context, size: 12, color: c.muted)),
        ],
      ],
    );
  }

  Widget _actions(BuildContext context, UpdateService svc) {
    final c = context.tc;
    switch (svc.status) {
      case UpdateStatus.downloading:
        final pct = svc.total > 0 ? (svc.progress * 100).round() : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  pct == null ? 'Downloading…' : '$pct%',
                  style: txt(context, size: pct == null ? 16.0 : 26.0, weight: FontWeight.w700, height: 1.1),
                ),
                const Spacer(),
                Text(
                  svc.total > 0 ? '${_mb(svc.received)} of ${_mb(svc.total)}' : _mb(svc.received),
                  style: txt(context, size: 12, color: c.muted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: svc.total > 0 ? svc.progress : null,
                minHeight: 10,
                backgroundColor: c.border,
                valueColor: AlwaysStoppedAnimation<Color>(c.primary),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Please keep Tracify open while it downloads.',
              textAlign: TextAlign.center,
              style: txt(context, size: 11.5, color: c.muted),
            ),
            Center(child: TextButton(onPressed: svc.cancelDownload, child: const Text('Cancel'))),
          ],
        );
      case UpdateStatus.verifying:
        return _Panel(
          color: c.accent,
          leading: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: c.primary),
          ),
          text: 'Checking the download to make sure it’s intact…',
        );
      case UpdateStatus.ready:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Panel(
              color: c.green,
              leading: Icon(
                svc.checksumVerified ? Icons.verified_rounded : Icons.check_circle_rounded,
                size: 20,
                color: c.green,
              ),
              text: svc.checksumVerified
                  ? 'Download verified. Android will ask you to confirm the install.'
                  : 'Download complete. Android will ask you to confirm the install.',
            ),
            if (_installNote != null) ...[
              const SizedBox(height: 10),
              Text(
                _installNote!,
                textAlign: TextAlign.center,
                style: txt(context, size: 12, color: c.orange, height: 1.4),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _installing ? null : _install,
              icon: const Icon(Icons.system_update_alt_rounded),
              label: const Text('Install'),
            ),
            Center(child: TextButton(onPressed: _later, child: const Text('Maybe Later'))),
          ],
        );
      case UpdateStatus.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Panel(
              color: c.red,
              leading: Icon(Icons.error_outline_rounded, size: 20, color: c.red),
              text: svc.error ?? 'Something went wrong.',
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: svc.download,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try Again'),
            ),
            Center(child: TextButton(onPressed: _later, child: const Text('Maybe Later'))),
          ],
        );
      case UpdateStatus.idle:
      case UpdateStatus.checking:
      case UpdateStatus.upToDate:
      case UpdateStatus.available:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: svc.download,
              icon: const Icon(Icons.download_rounded),
              label: const Text('Download Update'),
            ),
            Center(child: TextButton(onPressed: _later, child: const Text('Maybe Later'))),
          ],
        );
    }
  }
}

// ----------------------------------------------------------------------
// "Tracify has been updated" popup
// ----------------------------------------------------------------------

class _UpdatedDialog extends StatelessWidget {
  const _UpdatedDialog({required this.info});

  final JustUpdated info;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final lines = info.noteLines;
    return _Shell(
      icon: Icons.check_circle_rounded,
      iconColor: c.green,
      title: 'Tracify has been updated.',
      onClose: () => Navigator.of(context).pop(),
      heroExtra: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          StatusChip(label: 'v${info.versionName}', color: c.green),
          if (info.versionCode != null) StatusChip(label: 'Build ${info.versionCode}', color: c.muted),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'You’re all set. Your tasks, notes and settings are exactly as you left them.',
            textAlign: TextAlign.center,
            style: txt(context, size: 14, color: c.muted, height: 1.45),
          ),
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 18),
            _NotesSection(lines: lines, title: 'What’s New in v${info.versionName}'),
          ],
        ],
      ),
      actions: FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Got it'),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Shared pieces
// ----------------------------------------------------------------------

/// The common frame: a tinted header (same gradient as the Home banner) with
/// an icon, title and optional extras, a scrolling body, and pinned actions.
class _Shell extends StatelessWidget {
  const _Shell({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.actions,
    this.heroExtra,
    this.body,
    this.onClose,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final Widget actions;
  final Widget? heroExtra;
  final Widget? body;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final size = MediaQuery.of(context).size;
    final width = math.min(400.0, size.width - 40);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: SizedBox(
        width: width,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height * 0.88),
          child: TCard(
            radius: 28,
            padding: EdgeInsets.zero,
            child: AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [c.primarySoft, c.cardAlt],
                      ),
                    ),
                    child: Stack(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconBadge(icon: icon, color: iconColor, size: 64),
                              const SizedBox(height: 14),
                              Text(
                                title,
                                textAlign: TextAlign.center,
                                style: txt(context, size: 22, weight: FontWeight.w700, height: 1.2),
                              ),
                              if (heroExtra != null) ...[
                                const SizedBox(height: 12),
                                heroExtra!,
                              ],
                            ],
                          ),
                        ),
                        if (onClose != null)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: IconButton(
                              tooltip: 'Close',
                              onPressed: onClose,
                              icon: Icon(Icons.close_rounded, color: c.muted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(22, 16, 22, 4),
                      child: body ?? const SizedBox.shrink(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 10, 22, 16),
                    child: actions,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tinted status strip: spinner or icon on the left, a short message beside it.
class _Panel extends StatelessWidget {
  const _Panel({required this.color, required this.leading, required this.text});

  final Color color;
  final Widget leading;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: leading),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: txt(context, size: 12.5, color: c.text, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// "What's New": the release notes as a tidy bullet list in a scrollable box.
class _NotesSection extends StatefulWidget {
  const _NotesSection({required this.lines, this.title = 'What’s New', this.pageUrl});

  final List<NoteLine> lines;
  final String title;
  final String? pageUrl;

  @override
  State<_NotesSection> createState() => _NotesSectionState();
}

class _NotesSectionState extends State<_NotesSection> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _line(BuildContext context, NoteLine l) {
    final c = context.tc;
    if (l.heading) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(l.text, style: txt(context, size: 13, weight: FontWeight.w700, height: 1.4)),
      );
    }
    if (l.text.startsWith('\u2022 ')) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 7, right: 10),
              child: Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
              ),
            ),
            Expanded(
              child: Text(
                l.text.substring(2),
                style: txt(context, size: 13, weight: FontWeight.w500, height: 1.45),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(l.text, style: txt(context, size: 13, color: c.muted, height: 1.45)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final maxHeight = math.min(210.0, MediaQuery.of(context).size.height * 0.26);
    final lines = widget.lines.isEmpty
        ? const [NoteLine('\u2022 Bug fixes and improvements.')]
        : widget.lines;
    final url = widget.pageUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(Icons.auto_awesome_rounded, size: 18, color: c.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: txt(context, size: 15, weight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: c.cardAlt,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border),
          ),
          child: Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final l in lines) _line(context, l)],
              ),
            ),
          ),
        ),
        if (url != null && url.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => openExternalUrl(url),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Full release notes'),
            ),
          ),
      ],
    );
  }
}
