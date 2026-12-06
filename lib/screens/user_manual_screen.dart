import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Short guide to using Tracify, opened from the About popup.
class UserManualScreen extends StatelessWidget {
  const UserManualScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final topics = <_Topic>[
      _Topic(Icons.home_rounded, c.accent, 'Home', const [
        'Your dashboard shows today’s tasks, the Pomodoro timer, upcoming classes, daily priorities, quick notes and your weekly progress.',
        'Use the bar at the bottom to switch between Home, Tasks, Schedule, Study and Stats.',
      ]),
      _Topic(Icons.task_alt_rounded, c.blue, 'Tasks', const [
        'Tap Add Task, describe what you need to do, then choose a due date and time.',
        'Tick the circle to mark a task as done. Finished tasks move to the Done list and count toward your statistics.',
      ]),
      _Topic(Icons.calendar_month_rounded, c.green, 'Schedule', const [
        'Add a class with a subject name and time.',
        'Class Reminders help you arrive on time.',
        'Pick a day on the calendar to see its classes and task deadlines.',
      ]),
      _Topic(Icons.timer_rounded, c.orange, 'Focus timer', const [
        'Open the Pomodoro card on Home to start a focus session.',
        'Use Custom Timer to set your own Focus and Break lengths. They are saved on your device.',
        'Pause, resume, reset or skip to the next session whenever you like.',
        'Turn on Auto-start next session to move straight into the next one, or leave it off to confirm each session yourself.',
      ]),
      _Topic(Icons.flag_rounded, c.accent, 'Priorities & notes', const [
        'Daily Priorities: choose what must get done today or tomorrow, type your own or pick from your tasks, and carry unfinished items over from yesterday.',
        'Quick Notes: tap New Note to jot something down. Notes are saved on your device.',
      ]),
      _Topic(Icons.menu_book_rounded, c.blue, 'Study', const [
        'Create a subject, attach your study files, and build flashcards and quizzes for it.',
        'Choose Summarize & generate quiz offline on a file to get a summary, flashcards and a quiz made on your device.',
        'In Flashcards, tap a card to reveal the answer, then mark it Got it or Still learning.',
      ]),
      _Topic(Icons.bar_chart_rounded, c.green, 'Statistics', const [
        'See your completion rate, tasks done and focus time this week, and your day streak.',
      ]),
      _Topic(Icons.headphones_rounded, c.orange, 'Study music', const [
        'Tap the headphones button on Home to stream free music or play your own library while you study.',
      ]),
      _Topic(Icons.settings_rounded, c.accent, 'Settings & backup', const [
        'Tap the gear on Home to set your name, choose a Light, Dark or Auto theme, and keep the screen on.',
        'Export backup saves everything to a JSON file and Import backup restores it. Backups stay on your device.',
        'You can reopen About Tracify from Settings at any time.',
      ]),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('User Manual')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
              child: Text(
                'Everything you need to get started with Tracify.',
                style: txt(context, size: 14, color: c.muted, height: 1.4),
              ),
            ),
            for (final t in topics) _TopicCard(topic: t),
          ],
        ),
      ),
    );
  }
}

class _Topic {
  const _Topic(this.icon, this.color, this.title, this.points);
  final IconData icon;
  final Color color;
  final String title;
  final List<String> points;
}

class _TopicCard extends StatelessWidget {
  const _TopicCard({required this.topic});
  final _Topic topic;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return TCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(icon: topic.icon, color: topic.color, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  topic.title,
                  style: txt(context, size: 16, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final p in topic.points)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1, right: 8),
                    child: Text('•', style: txt(context, size: 13, color: c.accent)),
                  ),
                  Expanded(
                    child: Text(p, style: txt(context, size: 13, color: c.muted, height: 1.45)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
