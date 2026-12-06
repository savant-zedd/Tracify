import 'package:flutter/material.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  StatsData _s = StatsData();
  bool _showFocus = false;

  @override
  void initState() {
    super.initState();
    Store.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Store.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final s = await StatsData.load();
    if (mounted) setState(() => _s = s);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final s = _s;
    final taskDelta = deltaOf(s.doneThisWeek, s.doneLastWeek);
    final focusDelta = deltaOf(s.focusWeek, s.focusLastWeek);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        const ScreenHeader(title: 'Statistics', subtitle: 'Your productivity at a glance'),
        const SizedBox(height: 8),
        TCard(
          child: Row(
            children: [
              SizedBox(
                width: 96,
                height: 96,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size.square(96),
                      painter: RingPainter(
                        progress: s.completion,
                        track: c.cardAlt,
                        color: c.primary,
                        stroke: 10,
                      ),
                    ),
                    Text(
                      '${(s.completion * 100).round()}%',
                      style: txt(context, size: 20, weight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Completion Rate', style: txt(context, size: 16, weight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      s.tasksTotal == 0
                          ? 'Add tasks to start tracking.'
                          : '${s.tasksDone} of ${s.tasksTotal} tasks completed',
                      style: txt(context, size: 13, color: c.muted),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        StatusChip(label: '${s.pending} pending', color: c.blue),
                        if (s.overdue > 0) StatusChip(label: '${s.overdue} overdue', color: c.red),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TwoUp(
          left: _MetricCard(
            icon: Icons.check_circle_rounded,
            color: c.accent,
            value: '${s.doneThisWeek}',
            label: 'Tasks this week',
            delta: taskDelta,
          ),
          right: _MetricCard(
            icon: Icons.timer_rounded,
            color: c.blue,
            value: fmtFocus(s.focusWeek),
            label: 'Focus this week',
            delta: focusDelta,
          ),
        ),
        const SizedBox(height: 12),
        TCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Weekly Progress', style: txt(context, size: 16, weight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Tasks done')),
                    ButtonSegment(value: true, label: Text('Focus (min)')),
                  ],
                  selected: {_showFocus},
                  onSelectionChanged: (v) => setState(() => _showFocus = v.first),
                ),
              ),
              const SizedBox(height: 18),
              WeekBars(
                values: _showFocus ? s.focusByDay.map((e) => (e / 60).round()).toList() : s.doneByDay,
                labels: kWeekdayShort,
                highlight: s.todayIndex,
                height: 110,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TwoUp(
          left: _MetricCard(
            icon: Icons.local_fire_department_rounded,
            color: c.orange,
            value: '${s.streak}',
            label: 'Day streak',
          ),
          right: _MetricCard(
            icon: Icons.today_rounded,
            color: c.green,
            value: fmtFocus(s.focusToday),
            label: 'Focused today',
          ),
        ),
        const SizedBox(height: 12),
        TCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('All-time', icon: Icons.insights_rounded),
              const SizedBox(height: 12),
              _line(context, 'Total focus time', fmtFocus(s.focusTotal)),
              _line(context, 'Focus sessions completed', '${s.sessions}'),
              _line(context, 'Tasks completed', '${s.tasksDone}'),
              _line(context, 'Flashcards known', s.cards == 0 ? '—' : '${s.cardsKnown} / ${s.cards}'),
              _line(context, 'Quizzes taken', '${s.quizzes}'),
              _line(context, 'Average quiz score', s.quizzes == 0 ? '—' : '${s.quizAvg}%', last: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _line(BuildContext context, String label, String value, {bool last = false}) {
    final c = context.tc;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: txt(context, size: 13, color: c.muted))),
          Text(value, style: txt(context, size: 14, weight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
    this.delta,
  });
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  final Delta? delta;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final d = delta;
    final dc = d == null ? c.muted : (d.dir > 0 ? c.green : (d.dir < 0 ? c.red : c.muted));
    return TCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(icon: icon, color: color, size: 38),
              const Spacer(),
              if (d != null) ...[
                if (d.dir != 0)
                  Icon(d.dir > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 14, color: dc),
                Text(d.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: dc)),
              ],
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: txt(context, size: 26, weight: FontWeight.w700)),
          ),
          Text(label, style: txt(context, size: 12, color: c.muted)),
        ],
      ),
    );
  }
}
