import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/about_links.dart';
import '../music/external_links.dart';
import '../screens/credits_screen.dart';
import '../screens/user_manual_screen.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Shows the compact "About Tracify" popup. Used both for the automatic
/// start-up display and for the About row in Settings.
Future<void> showAboutPopup(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => const AboutPopup(),
  );
}

/// Local storage for the "Don't show this again" choice.
class AboutPopupPrefs {
  AboutPopupPrefs._();

  static Future<bool> isAutoShowDisabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(Store.kAboutHidden) ?? false;
  }

  static Future<void> setAutoShowDisabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(Store.kAboutHidden, value);
  }
}

bool _autoShownThisLaunch = false;

/// Called from the home screen. Shows the popup at most once per app launch,
/// and never when the user has ticked "Don't show this again".
Future<void> maybeShowAboutPopupOnLaunch(BuildContext context) async {
  if (_autoShownThisLaunch) return;
  _autoShownThisLaunch = true;
  if (await AboutPopupPrefs.isAutoShowDisabled()) return;
  if (!context.mounted) return;
  // Don't stack on top of another screen the user has already moved to.
  if (ModalRoute.of(context)?.isCurrent == false) return;
  await showAboutPopup(context);
}

class AboutPopup extends StatefulWidget {
  const AboutPopup({super.key});

  @override
  State<AboutPopup> createState() => _AboutPopupState();
}

class _AboutPopupState extends State<AboutPopup> {
  bool _dontShow = false;
  bool _touched = false;
  bool _connectOpen = false;
  String? _notice;
  Timer? _noticeTimer;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Reflect the saved choice, e.g. when reopened from Settings.
    AboutPopupPrefs.isAutoShowDisabled().then((saved) {
      if (mounted && !_touched) setState(() => _dontShow = saved);
    });
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Expands or collapses the Instagram / GitHub choices under "Connect with Me".
  void _toggleConnect() {
    setState(() => _connectOpen = !_connectOpen);
    if (!_connectOpen) return;
    // Once the new rows have animated in, make sure they are in view.
    Future<void>.delayed(const Duration(milliseconds: 230), () {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  /// '@name' taken from the last part of a profile link, or '' if unset.
  String _handleOf(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return '';
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? '' : '@${parts.last}';
  }

  Future<void> _toggleDontShow() async {
    final next = !_dontShow;
    _touched = true;
    setState(() => _dontShow = next);
    await AboutPopupPrefs.setAutoShowDisabled(next);
  }

  /// Feedback is shown inside the popup: a SnackBar would sit under the
  /// dimmed background and be hard to read.
  void _say(String message) {
    _noticeTimer?.cancel();
    setState(() => _notice = message);
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _openPage(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _openLink(String url, String name) async {
    final target = url.trim();
    if (target.isEmpty) {
      _say('The $name link isn’t set up yet.');
      return;
    }
    final ok = await openExternalUrl(target);
    if (!ok && mounted) _say('Could not open the link.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final size = MediaQuery.of(context).size;

    // About 84% of the screen width (like the reference dialog), capped so it
    // stays compact on large phones and tablets.
    final dialogWidth = math.min(340.0, size.width * 0.84);
    final maxHeight = math.max(240.0, size.height * 0.8);
    final shortScreen = size.height < 600;

    return Dialog(
      backgroundColor: c.card,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      insetPadding: EdgeInsets.symmetric(
        horizontal: (size.width - dialogWidth) / 2,
        vertical: 20,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: c.border),
      ),
      child: SizedBox(
        width: dialogWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Only this part scrolls, so the footer is always reachable.
              Flexible(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: TracifyLogo(size: shortScreen ? 48 : 60)),
                      const SizedBox(height: 10),
                      Text(
                        'About Tracify',
                        textAlign: TextAlign.center,
                        style: txt(context, size: 18, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Plan. Focus. Achieve. Manage your tasks, schedule and study material in one clean, simple app.',
                        textAlign: TextAlign.center,
                        style: txt(context, size: 12.5, color: c.muted, height: 1.4),
                      ),
                      const SizedBox(height: 14),
                      _OptionTile(
                        icon: Icons.menu_book_rounded,
                        color: c.blue,
                        label: 'User Manual',
                        onTap: () => _openPage(const UserManualScreen()),
                      ),
                      const SizedBox(height: 8),
                      _OptionTile(
                        icon: Icons.stars_rounded,
                        color: c.green,
                        label: 'Credits & Acknowledgments',
                        onTap: () => _openPage(const CreditsScreen()),
                      ),
                      const SizedBox(height: 8),
                      _OptionTile(
                        icon: Icons.local_cafe_rounded,
                        color: c.orange,
                        label: 'Buy Me a Coffee',
                        external: true,
                        onTap: () => _openLink(AboutLinks.supportUrl, 'Buy Me a Coffee'),
                      ),
                      const SizedBox(height: 8),
                      _OptionTile(
                        icon: Icons.public_rounded,
                        color: c.accent,
                        label: 'Connect with Me',
                        trailing: _connectOpen
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        onTap: _toggleConnect,
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        alignment: Alignment.topCenter,
                        child: _connectOpen
                            ? Padding(
                                padding: const EdgeInsets.only(top: 8, left: 14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    _OptionTile(
                                      dense: true,
                                      icon: Icons.camera_alt_rounded,
                                      color: c.red,
                                      label: 'Instagram',
                                      subtitle: _handleOf(AboutLinks.instagramUrl),
                                      external: true,
                                      onTap: () => _openLink(AboutLinks.instagramUrl, 'Instagram'),
                                    ),
                                    const SizedBox(height: 6),
                                    _OptionTile(
                                      dense: true,
                                      icon: Icons.code_rounded,
                                      color: c.blue,
                                      label: 'GitHub',
                                      subtitle: _handleOf(AboutLinks.githubUrl),
                                      external: true,
                                      onTap: () => _openLink(AboutLinks.githubUrl, 'GitHub'),
                                    ),
                                  ],
                                ),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      if (_notice != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _notice!,
                          textAlign: TextAlign.center,
                          style: txt(context, size: 12, weight: FontWeight.w600, color: c.orange),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              _Footer(
                checked: _dontShow,
                onToggle: _toggleDontShow,
                onClose: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One compact, clearly separated row: icon, label and a subtle indicator.
/// Pages show a chevron; links that leave the app show an "open" arrow.
class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
    this.external = false,
    this.trailing,
    this.subtitle,
    this.dense = false,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  final bool external;
  final IconData? trailing;
  final String? subtitle;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Material(
      color: c.cardAlt,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.border),
      ),
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: dense ? 40 : 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                IconBadge(icon: icon, color: color, size: dense ? 26 : 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: txt(context, size: dense ? 12.5 : 13, weight: FontWeight.w600),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: txt(context, size: 11, color: c.muted),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  trailing ??
                      (external ? Icons.north_east_rounded : Icons.chevron_right_rounded),
                  size: 18,
                  color: c.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimal footer: the "Don't show this again" checkbox and a Close button.
class _Footer extends StatelessWidget {
  const _Footer({required this.checked, required this.onToggle, required this.onClose});

  final bool checked;
  final VoidCallback onToggle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 2, 10, 2),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.border))),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              checked: checked,
              label: "Don't show this again",
              onTap: onToggle,
              child: ExcludeSemantics(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onToggle,
                  child: Row(
                    children: [
                      TCheck(checked: checked, onTap: onToggle, size: 22),
                      Expanded(
                        child: Text(
                          "Don't show this again",
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: txt(context, size: 12, color: c.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: onClose,
            style: TextButton.styleFrom(
              minimumSize: const Size(60, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
