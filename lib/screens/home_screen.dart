import 'package:flutter/material.dart';
import '../services/focus_controller.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/pomodoro_timer.dart';
import 'homework_screen.dart' show toggleTaskById, urgencyColor, urgencyLabel;
import 'notes_screen.dart';
import 'planner_screen.dart';
import 'schedule_screen.dart' show scheduleMinutes;
import '../update/update_dialog.dart';
import '../update/update_service.dart';
import '../widgets/about_popup.dart';
import 'settings_screen.dart';
import '../music/music_hub_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onNavigate, this.active = true});

  /// False while another tab is showing, so the update notice waits for Home.
  final bool active;

  /// Switches the bottom navigation tab (0 Home, 1 Tasks, 2 Schedule, 3 Study, 4 Stats).
  final ValueChanged<int> onNavigate;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _tasks = [];
  List<Map<String, dynamic>> _schedule = [];
  List<Map<String, dynamic>> _notes = [];
  List<Map<String, dynamic>> _priorities = [];
  StatsData _stats = StatsData();
  String _name = '';

  String get _todayKey => Store.dateKey(DateTime.now());

  @override
  void initState() {
    super.initState();
    Store.revision.addListener(_load);
    _load();
    // Optional update check (silent when offline or not configured).
    UpdateService.instance.addListener(_maybeShowUpdate);
    FocusController.instance.addListener(_maybeShowUpdate);
    UpdateService.instance.checkOnStart();
    _launchPopups();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _maybeShowUpdate();
  }

  @override
  void dispose() {
    Store.revision.removeListener(_load);
    UpdateService.instance.removeListener(_maybeShowUpdate);
    FocusController.instance.removeListener(_maybeShowUpdate);
    super.dispose();
  }

  bool _showingUpdate = false;

  /// Shows the update modal only when it can't interrupt anything: Home is the
  /// visible screen and no focus (study) session is running.
  void _maybeShowUpdate() {
    if (!mounted || _showingUpdate || !widget.active) return;
    if (!UpdateService.instance.hasPendingPrompt) return;
    final f = FocusController.instance;
    if (f.running && !f.isBreak) return;
    _showingUpdate = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final canShow = mounted &&
          widget.active &&
          (ModalRoute.of(context)?.isCurrent ?? false) &&
          UpdateService.instance.hasPendingPrompt;
      if (!canShow) {
        _showingUpdate = false;
        return;
      }
      showUpdateDialog(context).whenComplete(() => _showingUpdate = false);
    });
  }

  /// Start-up popups, one at a time and never stacked: "Tracify has been
  /// updated" right after an in-app update, otherwise the About popup (unless
  /// the user turned it off), and then the update notice if one is waiting.
  Future<void> _launchPopups() async {
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted || !widget.active) return;
    final updated = await UpdateService.instance.consumeJustUpdated();
    if (!mounted) return;
    if (updated != null) {
      await showUpdatedDialog(context, updated);
    } else {
      await maybeShowAboutPopupOnLaunch(context);
    }
    if (mounted) _maybeShowUpdate();
  }

  Future<void> _load() async {
    final tasks = await Store.loadList(Store.kTasks);
    final schedule = await Store.loadList(Store.kSchedule);
    final notes = await Store.loadList(Store.kNotes);
    final prios = await loadPriorities(_todayKey);
    final stats = await StatsData.load();
    final name = await Store.getString(Store.kName);
    if (!mounted) return;
    setState(() {
      _tasks = tasks;
      _schedule = schedule;
      _notes = sortNotes(notes);
      _priorities = prios;
      _stats = stats;
      _name = name.trim();
    });
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  int get _dueTodayCount {
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    return _tasks.where((t) {
      if (t['isDone'] == true) return false;
      final due = DateTime.tryParse('${t['time']}');
      return due != null && !due.isAfter(endOfToday);
    }).length;
  }

  List<Map<String, dynamic>> get _todayList {
    final pending = _tasks.where((t) => t['isDone'] != true).toList()
      ..sort((a, b) => '${a['time']}'.compareTo('${b['time']}'));
    final done = _tasks.where((t) => t['isDone'] == true).toList()
      ..sort((a, b) => '${b['doneAt'] ?? ''}'.compareTo('${a['doneAt'] ?? ''}'));
    return [...pending, ...done].take(4).toList();
  }

  void _push(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final s = _stats;
    final due = _dueTodayCount;
    final subtitle = _tasks.where((t) => t['isDone'] != true).isEmpty
        ? 'You’re all caught up. Add a task to keep going.'
        : (due > 0
            ? 'You have $due task${due == 1 ? '' : 's'} due today.'
            : 'Keep going. You’re one step closer to your goals.');
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Row(
          children: [
            const TracifyLogo(size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Tracify', style: txt(context, size: 22, weight: FontWeight.w700)),
            ),
            Material(
              color: c.card,
              shape: CircleBorder(side: BorderSide(color: c.border)),
              child: IconButton(
                tooltip: 'Music',
                onPressed: () => _push(const MusicHubScreen()),
                icon: Icon(Icons.headphones_rounded, color: c.accent),
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: c.card,
              shape: CircleBorder(side: BorderSide(color: c.border)),
              child: IconButton(
                tooltip: 'Settings',
                onPressed: () => _push(const SettingsScreen()),
                icon: Icon(Icons.settings_rounded, color: c.accent),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text.rich(
          TextSpan(
            style: txt(context, size: 26, weight: FontWeight.w700, height: 1.2),
            children: [
              TextSpan(text: _name.isEmpty ? '$_greeting!' : '$_greeting, '),
              if (_name.isNotEmpty) TextSpan(text: '$_name!', style: TextStyle(color: c.accent)),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(subtitle, style: txt(context, size: 14, color: c.muted, height: 1.4)),
        const SizedBox(height: 18),
        TwoUp(
          left: _StatTile(
            icon: Icons.check_rounded,
            color: c.accent,
            value: '${s.doneThisWeek}',
            label: 'Tasks done',
            delta: deltaOf(s.doneThisWeek, s.doneLastWeek),
            series: s.doneByDay.map((e) => e.toDouble()).toList(),
            onTap: () => widget.onNavigate(4),
          ),
          right: _StatTile(
            icon: Icons.timer_rounded,
            color: c.blue,
            value: fmtFocus(s.focusWeek),
            label: 'Focus time',
            delta: deltaOf(s.focusWeek, s.focusLastWeek),
            series: s.focusByDay.map((e) => e.toDouble()).toList(),
            onTap: () => widget.onNavigate(4),
          ),
        ),
        const SizedBox(height: 14),
        _tasksCard(c),
        const SizedBox(height: 14),
        TwoUp(left: _pomodoroCard(c), right: _upcomingCard(c)),
        const SizedBox(height: 14),
        _prioritiesCard(c),
        const SizedBox(height: 14),
        _notesCard(c),
        const SizedBox(height: 14),
        _progressCard(c),
        const SizedBox(height: 14),
        TCard(
          onTap: () => _push(const MusicHubScreen()),
          child: Row(
            children: [
              Icon(Icons.headphones_rounded, size: 32, color: c.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Study Music', style: txt(context, size: 16, weight: FontWeight.w700)),
                    Text('Stream free music, play your own library',
                        style: txt(context, size: 12, color: c.muted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.muted),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _banner(c),
      ],
    );
  }

  Widget _tasksCard(TracifyColors c) {
    final list = _todayList;
    return TCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle("Today's Tasks", icon: Icons.task_alt_rounded, action: 'View All', onAction: () => widget.onNavigate(1)),
          const SizedBox(height: 4),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'No tasks yet. Add one from the Tasks tab.',
                style: txt(context, size: 13, color: c.muted),
              ),
            )
          else
            for (var i = 0; i < list.length; i++) ...[
              if (i > 0) const Divider(),
              _taskRow(list[i], c),
            ],
        ],
      ),
    );
  }

  Widget _taskRow(Map<String, dynamic> t, TracifyColors c) {
    final done = t['isDone'] == true;
    final due = DateTime.tryParse('${t['time']}') ?? DateTime.now();
    return Row(
      children: [
        TCheck(checked: done, onTap: () => toggleTaskById(t['id'] as int)),
        Expanded(
          child: Text(
            '${t['title']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: done ? c.muted : c.text,
              decoration: done ? TextDecoration.lineThrough : null,
              decorationColor: c.muted,
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (!done) StatusChip(label: urgencyLabel(due), color: urgencyColor(context, due, false)),
      ],
    );
  }

  Widget _pomodoroCard(TracifyColors c) {
    final f = FocusController.instance;
    return TCard(
      padding: const EdgeInsets.all(14),
      onTap: () => _push(const PomodoroTimer()),
      child: ListenableBuilder(
        listenable: f,
        builder: (context, _) {
          return Column(
            children: [
              Row(
                children: [
                  Icon(Icons.timer_rounded, size: 20, color: c.blue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pomodoro',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: txt(context, size: 14, weight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: 104,
                height: 104,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size.square(104),
                      painter: RingPainter(
                        progress: f.progress,
                        track: c.cardAlt,
                        color: f.isBreak ? c.green : c.primary,
                        stroke: 8,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(f.clock, style: txt(context, size: 20, weight: FontWeight.w700)),
                        Text(
                          f.isBreak ? 'Break' : 'Focus Time',
                          style: txt(context, size: 10, color: c.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _MiniButton(
                    icon: f.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    filled: true,
                    onTap: f.toggle,
                    tooltip: f.running ? 'Pause' : 'Start',
                  ),
                  const SizedBox(width: 10),
                  _MiniButton(icon: Icons.refresh_rounded, onTap: f.reset, tooltip: 'Reset'),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _upcomingCard(TracifyColors c) {
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final sorted = List<Map<String, dynamic>>.from(_schedule)
      ..sort((a, b) => scheduleMinutes(a).compareTo(scheduleMinutes(b)));
    final upcoming = [
      ...sorted.where((e) => scheduleMinutes(e) >= nowMin),
      ...sorted.where((e) => scheduleMinutes(e) < nowMin),
    ].take(3).toList();
    final dots = [c.accent, c.orange, c.blue];
    return TCard(
      padding: const EdgeInsets.all(14),
      onTap: () => widget.onNavigate(2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.calendar_month_rounded, size: 20, color: c.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Upcoming',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: txt(context, size: 14, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${kWeekdayShort[now.weekday - 1]}, ${kMonths[now.month - 1].substring(0, 3)} ${now.day}',
            style: txt(context, size: 12, color: c.muted),
          ),
          const SizedBox(height: 10),
          if (upcoming.isEmpty)
            Text(
              'No classes scheduled. Tap to add one.',
              style: txt(context, size: 12, color: c.muted, height: 1.4),
            )
          else
            for (var i = 0; i < upcoming.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      margin: const EdgeInsets.only(top: 5, right: 10),
                      decoration: BoxDecoration(color: dots[i % 3], shape: BoxShape.circle),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${upcoming[i]['time']}',
                            style: txt(context, size: 11, color: c.muted),
                          ),
                          Text(
                            '${upcoming[i]['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: txt(context, size: 13, weight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _prioritiesCard(TracifyColors c) {
    return TCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            'Daily Priorities',
            icon: Icons.flag_rounded,
            action: 'Plan',
            onAction: () => _push(const PlannerScreen()),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < _priorities.length; i++)
            Row(
              children: [
                TCheck(
                  checked: _priorities[i]['done'] == true,
                  onTap: () => togglePriority(_todayKey, _priorities[i]['id'] as int),
                ),
                Expanded(
                  child: Text(
                    '${_priorities[i]['text']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: _priorities[i]['done'] == true ? c.muted : c.text,
                      decoration: _priorities[i]['done'] == true ? TextDecoration.lineThrough : null,
                      decorationColor: c.muted,
                    ),
                  ),
                ),
              ],
            ),
          if (_priorities.length < kMaxPriorities)
            TextButton.icon(
              onPressed: () => showAddPriority(context, _todayKey),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(
                _priorities.isEmpty
                    ? 'Choose your top $kMaxPriorities for today'
                    : 'Add priority ${_priorities.length + 1}',
              ),
            ),
        ],
      ),
    );
  }

  Widget _notesCard(TracifyColors c) {
    final shown = _notes.take(2).toList();
    return TCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            'Quick Notes',
            icon: Icons.sticky_note_2_rounded,
            action: 'All',
            onAction: () => _push(const NotesScreen()),
          ),
          const SizedBox(height: 8),
          for (final n in shown)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.cardAlt, borderRadius: BorderRadius.circular(14)),
              child: Text(
                '${n['text']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: txt(context, size: 13, height: 1.4),
              ),
            ),
          TextButton.icon(
            onPressed: () => showNoteEditor(context),
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: Text(shown.isEmpty ? 'Write your first note' : 'Add note'),
          ),
        ],
      ),
    );
  }

  Widget _progressCard(TracifyColors c) {
    final s = _stats;
    return TCard(
      onTap: () => widget.onNavigate(4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Your Progress', icon: Icons.bar_chart_rounded, action: 'Details', onAction: () => widget.onNavigate(4)),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${(s.completion * 100).round()}%',
                      style: txt(context, size: 34, weight: FontWeight.w700),
                    ),
                    Text('Completion Rate', style: txt(context, size: 12, color: c.muted)),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: s.completion,
                        minHeight: 8,
                        backgroundColor: c.cardAlt,
                        valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 3,
                child: WeekBars(
                  values: s.doneByDay,
                  labels: const ['M', 'T', 'W', 'T', 'F', 'S', 'S'],
                  highlight: s.todayIndex,
                  height: 64,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _banner(TracifyColors c) {
    final streak = _stats.streak;
    return TCard(
      onTap: () => widget.onNavigate(4),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [c.primarySoft, c.cardAlt],
      ),
      child: Row(
        children: [
          const Icon(Icons.emoji_events_rounded, size: 40, color: Color(0xFFF5B301)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  streak > 1 ? '🔥 $streak-day streak!' : 'Stay Productive!',
                  style: txt(context, size: 16, weight: FontWeight.w700),
                ),
                Text('Keep going. You’re doing great!', style: txt(context, size: 12, color: c.muted)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.muted),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
    required this.delta,
    required this.series,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  final Delta delta;
  final List<double> series;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final dc = delta.dir > 0 ? c.green : (delta.dir < 0 ? c.red : c.muted);
    return TCard(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(icon: icon, color: color, size: 38, filled: true),
              const Spacer(),
              if (delta.dir != 0) Icon(delta.dir > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 14, color: dc),
              Text(delta.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: dc)),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: txt(context, size: 24, weight: FontWeight.w700)),
          ),
          Text(label, style: txt(context, size: 12, color: c.muted)),
          const SizedBox(height: 8),
          SizedBox(
            height: 30,
            width: double.infinity,
            child: CustomPaint(painter: SparklinePainter(series, color)),
          ),
        ],
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({required this.icon, required this.onTap, required this.tooltip, this.filled = false});
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: filled ? c.primary : c.cardAlt,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, size: 26, color: filled ? Colors.white : c.accent),
          ),
        ),
      ),
    );
  }
}