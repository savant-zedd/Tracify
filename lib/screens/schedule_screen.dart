import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/notification_service.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'homework_screen.dart' show toggleTaskById;

int scheduleMinutes(Map<String, dynamic> item) {
  final h = item['hour'];
  final m = item['minute'];
  if (h is num && m is num) return h.toInt() * 60 + m.toInt();
  return parseClockLabel('${item['time'] ?? ''}');
}

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});
  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  List<Map<String, dynamic>> _schedule = [];
  List<Map<String, dynamic>> _tasks = [];
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _selected = DateTime(n.year, n.month, n.day);
    Store.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Store.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final s = await Store.loadList(Store.kSchedule);
    final t = await Store.loadList(Store.kTasks);
    s.sort((a, b) => scheduleMinutes(a).compareTo(scheduleMinutes(b)));
    if (mounted) {
      setState(() {
        _schedule = s;
        _tasks = t;
      });
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final int id = item['id'];
    await NotificationService.cancelNotification(id);
    final list = await Store.loadList(Store.kSchedule);
    list.removeWhere((e) => e['id'] == id);
    await Store.saveList(Store.kSchedule, list);
    HapticFeedback.mediumImpact();
  }

  Future<void> _add() async {
    await showTSheet<void>(context, (ctx) => const _AddClassSheet());
  }

  DateTime get _weekStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day - (n.weekday - 1));
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  List<Map<String, dynamic>> _tasksOn(DateTime day) {
    final out = _tasks.where((t) {
      final due = DateTime.tryParse('${t['time']}');
      return due != null && _sameDay(due, day);
    }).toList();
    out.sort((a, b) => '${a['time']}'.compareTo('${b['time']}'));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final dayTasks = _tasksOn(_selected);
    final today = DateTime.now();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Class', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          ScreenHeader(
            title: 'Schedule',
            subtitle: '${kMonths[_selected.month - 1]} ${_selected.year}',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Row(
              children: List.generate(7, (i) {
                final d = DateTime(_weekStart.year, _weekStart.month, _weekStart.day + i);
                final sel = _sameDay(d, _selected);
                final isToday = _sameDay(d, today);
                final hasTasks = _tasksOn(d).isNotEmpty;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selected = d),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: sel ? c.primary : c.card,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: sel ? c.primary : (isToday ? c.accent : c.border)),
                        boxShadow: sel ? const [] : c.shadow,
                      ),
                      child: Column(
                        children: [
                          Text(
                            kWeekdayShort[i],
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: sel ? Colors.white70 : c.muted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${d.day}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: sel ? Colors.white : c.text,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: hasTasks ? (sel ? Colors.white : c.orange) : Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: SectionTitle('Deadlines · ${fmtDayName(_selected, today)}', icon: Icons.flag_rounded),
          ),
          const SizedBox(height: 10),
          if (dayTasks.isEmpty)
            _hint('No task deadlines on this day.')
          else
            for (final t in dayTasks) _deadlineRow(t, c),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: const SectionTitle('Class Reminders', icon: Icons.school_rounded),
          ),
          const SizedBox(height: 10),
          if (_schedule.isEmpty)
            _hint('No classes yet. Tap “Add Class” to get a reminder 5 minutes before it starts.')
          else
            for (final item in _schedule) _classRow(item, c),
        ],
      ),
    );
  }

  static String fmtDayName(DateTime d, DateTime today) {
    if (d.year == today.year && d.month == today.month && d.day == today.day) return 'Today';
    return '${kMonths[d.month - 1].substring(0, 3)} ${d.day}';
  }

  Widget _hint(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      child: Text(text, style: txt(context, size: 13, color: context.tc.muted, height: 1.4)),
    );
  }

  Widget _deadlineRow(Map<String, dynamic> t, TracifyColors c) {
    final done = t['isDone'] == true;
    final due = DateTime.tryParse('${t['time']}') ?? DateTime.now();
    return TCard(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      padding: const EdgeInsets.fromLTRB(6, 4, 16, 4),
      child: Row(
        children: [
          TCheck(checked: done, onTap: () => toggleTaskById(t['id'] as int)),
          Expanded(
            child: Text(
              '${t['title']}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: done ? c.muted : c.text,
                decoration: done ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(fmtClock(due.hour, due.minute), style: txt(context, size: 12, color: c.muted)),
        ],
      ),
    );
  }

  Widget _classRow(Map<String, dynamic> item, TracifyColors c) {
    return Dismissible(
      key: ValueKey('class_${item['id']}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
        decoration: BoxDecoration(color: c.red, borderRadius: BorderRadius.circular(24)),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      onDismissed: (_) {
        setState(() => _schedule.removeWhere((e) => e['id'] == item['id']));
        _delete(item);
      },
      child: TCard(
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            IconBadge(icon: Icons.school_rounded, color: c.blue, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${item['name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: txt(context, size: 15, weight: FontWeight.w700),
                  ),
                  Text(
                    '${item['time']} · reminder 5 min before',
                    style: txt(context, size: 12, color: c.muted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete class',
              onPressed: () async {
                final ok = await confirmDialog(
                  context,
                  title: 'Delete class?',
                  message: 'This removes “${item['name']}” and its reminder.',
                );
                if (ok) {
                  setState(() => _schedule.removeWhere((e) => e['id'] == item['id']));
                  _delete(item);
                }
              },
              icon: Icon(Icons.delete_outline_rounded, color: c.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddClassSheet extends StatefulWidget {
  const _AddClassSheet();
  @override
  State<_AddClassSheet> createState() => _AddClassSheetState();
}

class _AddClassSheetState extends State<_AddClassSheet> {
  final TextEditingController _name = TextEditingController();
  TimeOfDay _time = TimeOfDay.now();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showTSnack(context, 'Please enter a subject name', error: true);
      return;
    }
    final int id = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final label = fmtClock(_time.hour, _time.minute);
    final list = await Store.loadList(Store.kSchedule);
    list.add({
      'id': id,
      'name': name,
      'time': label,
      'hour': _time.hour,
      'minute': _time.minute,
    });
    await Store.saveList(Store.kSchedule, list);
    await NotificationService.scheduleClassReminder(
      id: id,
      name: name,
      hour: _time.hour,
      minute: _time.minute,
      timeLabel: label,
    );
    HapticFeedback.mediumImpact();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const IconBadge(icon: Icons.school_rounded, filled: true),
            const SizedBox(width: 12),
            Text('Add Class', style: txt(context, size: 20, weight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          style: txt(context, size: 16),
          decoration: tInput(context, label: 'Subject Name'),
        ),
        const SizedBox(height: 12),
        PickerTile(
          icon: Icons.access_time_rounded,
          label: 'Time',
          value: fmtClock(_time.hour, _time.minute),
          onTap: () async {
            final t = await showTimePicker(context: context, initialTime: _time);
            if (t != null) setState(() => _time = t);
          },
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: _save, child: const Text('Save Class')),
        ),
      ],
    );
  }
}
