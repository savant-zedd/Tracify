import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/notification_service.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Shared by the Tasks and Home screens.
Color urgencyColor(BuildContext context, DateTime deadline, bool done) {
  final c = context.tc;
  if (done) return c.green;
  final days = deadline.difference(DateTime.now()).inDays;
  if (deadline.isBefore(DateTime.now())) return c.muted;
  if (days == 0) return c.red;
  if (days <= 3) return c.orange;
  if (days <= 7) return c.blue;
  return c.green;
}

String urgencyLabel(DateTime deadline) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(deadline.year, deadline.month, deadline.day);
  final left = d.difference(today).inDays;
  if (deadline.isBefore(now)) return 'Overdue';
  if (left == 0) return 'Today';
  if (left == 1) return 'Tomorrow';
  return '$left Days';
}

String fmtDate(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  if (day == today) return 'Today';
  if (day == today.add(const Duration(days: 1))) return 'Tomorrow';
  return '${kMonths[d.month - 1].substring(0, 3)} ${d.day}, ${d.year}';
}

/// Toggle a task by id and keep `doneAt` in sync for the statistics.
Future<void> toggleTaskById(int id) async {
  final tasks = await Store.loadList(Store.kTasks);
  final i = tasks.indexWhere((t) => t['id'] == id);
  if (i < 0) return;
  final done = !(tasks[i]['isDone'] == true);
  tasks[i]['isDone'] = done;
  final now = DateTime.now();
  if (done) {
    tasks[i]['doneAt'] = now.toIso8601String();
  } else {
    tasks[i].remove('doneAt');
  }
  // Write the permanent history first, then the task, so a crash between the
  // two can never lose a completion.
  if (done) {
    await Store.recordCompletion(id, '${tasks[i]['title'] ?? ''}', now);
  } else {
    await Store.removeCompletion(id);
  }
  await Store.saveList(Store.kTasks, tasks);
  HapticFeedback.lightImpact();
}

class HomeworkScreen extends StatefulWidget {
  const HomeworkScreen({super.key});

  @override
  State<HomeworkScreen> createState() => _HomeworkScreenState();
}

enum _Filter { all, pending, done }

class _HomeworkScreenState extends State<HomeworkScreen> {
  List<Map<String, dynamic>> _tasks = [];
  _Filter _filter = _Filter.all;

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
    final t = await Store.loadList(Store.kTasks);
    if (mounted) setState(() => _tasks = t);
  }

  Future<void> _deleteTask(Map<String, dynamic> task) async {
    final int baseId = task['id'];
    final int daysPlanned = task['daysPlanned'] ?? 365;
    await NotificationService.cancelTaskReminders(baseId, daysPlanned);
    final tasks = await Store.loadList(Store.kTasks);
    tasks.removeWhere((t) => t['id'] == baseId);
    await Store.saveList(Store.kTasks, tasks);
    HapticFeedback.mediumImpact();
    if (mounted) showTSnack(context, 'Task deleted');
  }

  Future<void> _openAdd() async {
    final added = await showTSheet<int>(context, (ctx) => const _AddTaskSheet());
    if (added != null && mounted) {
      HapticFeedback.mediumImpact();
      showTSnack(context, '✨ $added reminders scheduled successfully');
    }
  }

  List<Map<String, dynamic>> get _visible {
    final list = _tasks.where((t) {
      final done = t['isDone'] == true;
      switch (_filter) {
        case _Filter.pending:
          return !done;
        case _Filter.done:
          return done;
        case _Filter.all:
          return true;
      }
    }).toList();
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final pending = _tasks.where((t) => t['isDone'] != true).length;
    final visible = _visible;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAdd,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Task', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: [
          ScreenHeader(
            title: 'Tasks',
            subtitle: _tasks.isEmpty ? 'Nothing planned yet' : '$pending pending · ${_tasks.length - pending} done',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_Filter>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _Filter.all, label: Text('All')),
                  ButtonSegment(value: _Filter.pending, label: Text('Pending')),
                  ButtonSegment(value: _Filter.done, label: Text('Done')),
                ],
                selected: {_filter},
                onSelectionChanged: (s) => setState(() => _filter = s.first),
              ),
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? EmptyState(
                    icon: Icons.task_alt_rounded,
                    title: _tasks.isEmpty ? 'No Tasks Yet' : 'Nothing here',
                    message: _tasks.isEmpty
                        ? 'Tap “Add Task” to create your first task with a deadline and daily reminders.'
                        : 'No tasks match this filter.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
                    itemCount: visible.length,
                    itemBuilder: (context, i) => _taskCard(visible[i], c),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _taskCard(Map<String, dynamic> task, TracifyColors c) {
    final bool isDone = task['isDone'] == true;
    final DateTime due = DateTime.tryParse('${task['time']}') ?? DateTime.now();
    final col = urgencyColor(context, due, isDone);
    final overdue = !isDone && due.isBefore(DateTime.now());
    return Dismissible(
      key: ValueKey('task_${task['id']}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: c.red, borderRadius: BorderRadius.circular(24)),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 28),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 28),
      ),
      onDismissed: (_) {
        setState(() => _tasks.removeWhere((t) => t['id'] == task['id']));
        _deleteTask(task);
      },
      child: TCard(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(8, 12, 14, 14),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TCheck(checked: isDone, onTap: () => toggleTaskById(task['id'] as int)),
                const SizedBox(width: 4),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${task['title']}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: isDone ? c.muted : c.text,
                            decoration: isDone ? TextDecoration.lineThrough : null,
                            decorationColor: c.muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 14,
                          runSpacing: 2,
                          children: [
                            _meta(Icons.calendar_today_rounded, fmtDate(due), c),
                            _meta(Icons.access_time_rounded, fmtClock(due.hour, due.minute), c),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: StatusChip(label: isDone ? 'Done' : urgencyLabel(due), color: col),
                ),
              ],
            ),
            if (!isDone && !overdue) ...[
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _timeProgress(due, col, c),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _meta(IconData icon, String text, TracifyColors c) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: c.muted),
        const SizedBox(width: 5),
        Text(text, style: txt(context, size: 12, color: c.muted)),
      ],
    );
  }

  Widget _timeProgress(DateTime deadline, Color col, TracifyColors c) {
    final totalDays = deadline.difference(DateTime.now()).inDays;
    final progress = totalDays <= 0 ? 1.0 : (1 - (totalDays / 30)).clamp(0.0, 1.0).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Time Progress', style: txt(context, size: 11, color: c.muted)),
            Text(
              '${(progress * 100).toInt()}%',
              style: txt(context, size: 11, weight: FontWeight.w700, color: col),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: c.cardAlt,
            valueColor: AlwaysStoppedAnimation<Color>(col),
          ),
        ),
      ],
    );
  }
}

class _AddTaskSheet extends StatefulWidget {
  const _AddTaskSheet();
  @override
  State<_AddTaskSheet> createState() => _AddTaskSheetState();
}

class _AddTaskSheetState extends State<_AddTaskSheet> {
  final TextEditingController _title = TextEditingController();
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _time = TimeOfDay.now();
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  DateTime get _deadline =>
      DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(now) ? now : _date,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      showTSnack(context, 'Please enter a task title', error: true);
      return;
    }
    final deadline = _deadline;
    if (deadline.isBefore(DateTime.now())) {
      showTSnack(context, 'Deadline cannot be in the past!', error: true);
      return;
    }
    setState(() => _saving = true);
    final int baseId = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final totalDays = deadline.difference(DateTime.now()).inDays;
    final count = await NotificationService.scheduleTaskReminders(
      baseId: baseId,
      title: title,
      deadline: deadline,
    );
    final tasks = await Store.loadList(Store.kTasks);
    tasks.insert(0, {
      'id': baseId,
      'daysPlanned': totalDays > 365 ? 365 : totalDays,
      'title': title,
      'time': deadline.toIso8601String(),
      'isDone': false,
    });
    await Store.saveList(Store.kTasks, tasks);
    if (mounted) Navigator.pop(context, count);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const IconBadge(icon: Icons.add_task_rounded, filled: true),
            const SizedBox(width: 12),
            Text('New Task', style: txt(context, size: 20, weight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _title,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          style: txt(context, size: 16),
          decoration: tInput(context, hint: 'What do you need to accomplish?'),
        ),
        const SizedBox(height: 12),
        PickerTile(
          icon: Icons.calendar_today_rounded,
          label: 'Due date',
          value: fmtDate(_date),
          onTap: _pickDate,
        ),
        const SizedBox(height: 10),
        PickerTile(
          icon: Icons.access_time_rounded,
          label: 'Due time',
          value: fmtClock(_time.hour, _time.minute),
          onTap: _pickTime,
        ),
        const SizedBox(height: 10),
        Text(
          'You’ll get a reminder every day until the deadline.',
          style: txt(context, size: 12, color: c.muted),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save Task'),
          ),
        ),
      ],
    );
  }
}
