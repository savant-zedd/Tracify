import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Center(child: TracifyLogo(size: 96)),
            const SizedBox(height: 18),
            Center(child: Text('Tracify', style: txt(context, size: 30, weight: FontWeight.w700))),
            const SizedBox(height: 8),
            Center(child: StatusChip(label: 'Version 2.0', color: c.accent)),
            const SizedBox(height: 24),
            _info(context, Icons.code_rounded, 'Developed By', 'ZeddR1x', c.accent),
            _info(
              context,
              Icons.groups_rounded,
              'For',
              'Students and professionals who want a reliable system for deadlines, focus, and learning, without the clutter.',
              c.blue,
            ),
            _info(context, Icons.star_rounded, 'Tracify', '- Plan. Focus. Achieve.', c.orange),
            TCard(
              margin: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle('Features', icon: Icons.auto_awesome_rounded),
                  const SizedBox(height: 12),
                  _feature(context, Icons.timer_rounded, 'Pomodoro Focus Timer'),
                  _feature(context, Icons.task_alt_rounded, 'Task Management'),
                  _feature(context, Icons.calendar_month_rounded, 'Class Scheduling'),
                  _feature(context, Icons.menu_book_rounded, 'Study Material Organizer'),
                  _feature(context, Icons.style_rounded, 'Flashcards & Quizzes'),
                  _feature(context, Icons.auto_awesome_rounded, 'Offline Document Summaries & Quiz Generation'),
                  _feature(context, Icons.flag_rounded, 'Daily Priority Planner'),
                  _feature(context, Icons.sticky_note_2_rounded, 'Quick Notes'),
                  _feature(context, Icons.bar_chart_rounded, 'Productivity Statistics'),
                  _feature(context, Icons.notifications_active_rounded, 'Smart Reminders'),
                  _feature(context, Icons.backup_rounded, 'Local Backup & Restore'),
                ],
              ),
            ),
            const SizedBox(height: 28),
            Center(
              child: Text(
                'Stay organized and use your time wisely.',
                textAlign: TextAlign.center,
                style: txt(context, size: 13, color: c.muted),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                '© 2026 ZeddR1x • All Rights Reserved',
                style: txt(context, size: 12, color: c.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _info(BuildContext context, IconData icon, String title, String body, Color color) {
    final c = context.tc;
    return TCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: icon, color: color, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: txt(context, size: 12, color: c.muted)),
                const SizedBox(height: 2),
                Text(body, style: txt(context, size: 14, weight: FontWeight.w700, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _feature(BuildContext context, IconData icon, String label) {
    final c = context.tc;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 20, color: c.accent),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: txt(context, size: 14))),
        ],
      ),
    );
  }
}
