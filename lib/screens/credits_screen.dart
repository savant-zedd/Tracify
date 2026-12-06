import 'package:flutter/material.dart';

import '../config/about_links.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'licenses_screen.dart';

/// Developer, contributors, libraries and other acknowledgments.
/// Opened from the About popup.
class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});

  // Keep in step with pubspec.yaml when packages are added or removed.
  static const List<(String, String)> _packages = [
    ('Flutter', 'UI framework'),
    ('shared_preferences', 'Saves your tasks, notes and settings on the device'),
    ('flutter_local_notifications', 'Reminders and alarms'),
    ('timezone', 'Scheduling reminders at the right local time'),
    ('permission_handler', 'Asking for permissions such as notifications'),
    ('wakelock_plus', 'Keeping the screen on'),
    ('file_picker', 'Choosing study files'),
    ('open_filex_plus', 'Opening attached files'),
    ('syncfusion_flutter_pdf', 'Reading text from PDF documents'),
    ('archive', 'Reading compressed document formats'),
    ('dio', 'Downloading files'),
    ('path_provider', 'Finding folders for saved files'),
    ('just_audio', 'Music playback'),
    ('just_audio_background', 'Playback controls in the notification and lock screen'),
    ('audio_metadata_reader', 'Reading song details from audio files'),
    ('url_launcher', 'Opening links in your browser'),
    ('connectivity_plus', 'Checking the network connection'),
    ('package_info_plus', 'Reading the installed app version'),
    ('crypto', 'Verifying update downloads with SHA-256'),
    ('cupertino_icons', 'Icon set'),
  ];

  static const List<(String, String)> _other = [
    ('Poppins', 'Typeface · SIL Open Font License 1.1'),
    ('Jamendo', 'Free Creative Commons music catalogue used by Study Music'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      appBar: AppBar(title: const Text('Credits & Acknowledgments')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            const Center(child: TracifyLogo(size: 72)),
            const SizedBox(height: 12),
            Center(child: Text('Tracify', style: txt(context, size: 24, weight: FontWeight.w700))),
            const SizedBox(height: 4),
            Center(
              child: Text(
                'Thank you to everyone behind the tools that make it work.',
                textAlign: TextAlign.center,
                style: txt(context, size: 13, color: c.muted, height: 1.4),
              ),
            ),
            const SizedBox(height: 20),
            TCard(
              margin: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  IconBadge(icon: Icons.code_rounded, color: c.accent, size: 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Developer', style: txt(context, size: 12, color: c.muted)),
                        const SizedBox(height: 2),
                        Text(
                          AboutLinks.developer,
                          style: txt(context, size: 15, weight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            TCard(
              margin: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle('Contributors', icon: Icons.groups_rounded),
                  const SizedBox(height: 10),
                  if (AboutLinks.contributors.isEmpty)
                    Text(
                      'No additional contributors are listed yet.',
                      style: txt(context, size: 13, color: c.muted),
                    )
                  else
                    for (final name in AboutLinks.contributors)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(name, style: txt(context, size: 14, weight: FontWeight.w600)),
                      ),
                ],
              ),
            ),
            _listCard(
              context,
              title: 'Libraries & packages',
              icon: Icons.extension_rounded,
              rows: _packages,
            ),
            _listCard(
              context,
              title: 'Fonts & services',
              icon: Icons.auto_awesome_rounded,
              rows: _other,
            ),
            TCard(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const LicensesScreen()),
              ),
              child: Row(
                children: [
                  IconBadge(icon: Icons.description_rounded, color: c.blue, size: 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Open-source licenses',
                          style: txt(context, size: 15, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Full license text for every package',
                          style: txt(context, size: 12, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.muted),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Center(
              child: Text(
                '© 2026 ${AboutLinks.developer} • All Rights Reserved',
                style: txt(context, size: 12, color: c.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _listCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<(String, String)> rows,
  }) {
    final c = context.tc;
    return TCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(title, icon: icon),
          const SizedBox(height: 6),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rows[i].$1, style: txt(context, size: 13.5, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(rows[i].$2, style: txt(context, size: 12, color: c.muted, height: 1.35)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
