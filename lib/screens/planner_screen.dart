import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

const int kMaxPriorities = 3;

Future<List<Map<String, dynamic>>> loadPriorities(String dayKey) async {
  final map = await Store.loadMap(Store.kPlanner);
  final raw = map[dayKey];
  if (raw is List) {
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }
  return <Map<String, dynamic>>[];
}

Future<void> savePriorities(String dayKey, List<Map<String, dynamic>> items) async {
  final map = await Store.loadMap(Store.kPlanner);
  if (items.isEmpty) {
    map.remove(dayKey);
  } else {
    map[dayKey] = items;
  }
  // Keep the planner small: drop entries older than 60 days.
  final cutoff = Store.dateKey(DateTime.now().subtract(const Duration(days: 60)));
  map.removeWhere((k, _) => k.compareTo(cutoff) < 0);
  await Store.saveMap(Store.kPlanner, map);
}

Future<void> togglePriority(String dayKey, int id) async {
  final items = await loadPriorities(dayKey);
  final i = items.indexWhere((e) => e['id'] == id);
  if (i < 0) return;
  items[i]['done'] = !(items[i]['done'] == true);
  await savePriorities(dayKey, items);
  HapticFeedback.lightImpact();
}

/// Sheet to add a priority (free text, or tap a pending task to fill it in).
Future<void> showAddPriority(BuildContext context, String dayKey) async {
  final current = await loadPriorities(dayKey);
  if (current.length >= kMaxPriorities) {
    if (context.mounted) showTSnack(context, 'Keep it focused: max $kMaxPriorities priorities per day');
    return;
  }
  if (!context.mounted) return;
  final text = await showTSheet<String>(context, (ctx) => const _PrioritySheet());
  if (text == null || text.trim().isEmpty) return;
  final items = await loadPriorities(dayKey);
  if (items.length >= kMaxPriorities) return;
  items.add({'id': Store.newId(), 'text': text.trim(), 'done': false});
  await savePriorities(dayKey, items);
  HapticFeedback.mediumImpact();
}

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({super.key});
  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> {
  int _day = 0; // 0 = today, 1 = tomorrow
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _yesterdayLeft = [];

  DateTime get _date {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + _day);
  }

  String get _key => Store.dateKey(_date);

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
    final items = await loadPriorities(_key);
    final prev = DateTime(_date.year, _date.month, _date.day - 1);
    final left = (await loadPriorities(Store.dateKey(prev))).where((e) => e['done'] != true).toList();
    if (mounted) {
      setState(() {
        _items = items;
        _yesterdayLeft = left;
      });
    }
  }

  Future<void> _carryOver() async {
    final items = await loadPriorities(_key);
    for (final e in _yesterdayLeft) {
      if (items.length >= kMaxPriorities) break;
      if (items.any((x) => x['text'] == e['text'])) continue;
      items.add({'id': Store.newId() + items.length, 'text': e['text'], 'done': false});
    }
    await savePriorities(_key, items);
  }

  Future<void> _remove(Map<String, dynamic> item) async {
    final items = await loadPriorities(_key);
    items.removeWhere((e) => e['id'] == item['id']);
    await savePriorities(_key, items);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final done = _items.where((e) => e['done'] == true).length;
    final canAdd = _items.length < kMaxPriorities;
    return Scaffold(
      appBar: AppBar(title: const Text('Daily Priorities')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('Today')),
                  ButtonSegment(value: 1, label: Text('Tomorrow')),
                ],
                selected: {_day},
                onSelectionChanged: (s) {
                  setState(() => _day = s.first);
                  _load();
                },
              ),
            ),
            const SizedBox(height: 16),
            TCard(
              child: Row(
                children: [
                  IconBadge(icon: Icons.flag_rounded, color: c.orange),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${kMonths[_date.month - 1]} ${_date.day}',
                          style: txt(context, size: 16, weight: FontWeight.w700),
                        ),
                        Text(
                          _items.isEmpty
                              ? 'Pick up to $kMaxPriorities things that matter most'
                              : '$done of ${_items.length} done',
                          style: txt(context, size: 12, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < _items.length; i++) _row(i, c),
            if (canAdd)
              OutlinedButton.icon(
                onPressed: () => showAddPriority(context, _key),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 56),
                  foregroundColor: c.accent,
                  side: BorderSide(color: c.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                icon: const Icon(Icons.add_rounded),
                label: Text('Add priority ${_items.length + 1}'),
              ),
            if (_day == 0 && canAdd && _yesterdayLeft.isNotEmpty)
              TextButton.icon(
                onPressed: _carryOver,
                icon: const Icon(Icons.history_rounded, size: 18),
                label: Text('Carry over ${_yesterdayLeft.length} from yesterday'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(int i, TracifyColors c) {
    final item = _items[i];
    final done = item['done'] == true;
    return Dismissible(
      key: ValueKey('prio_${item['id']}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: c.red, borderRadius: BorderRadius.circular(24)),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      onDismissed: (_) {
        setState(() => _items.removeWhere((e) => e['id'] == item['id']));
        _remove(item);
      },
      child: TCard(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(6, 4, 16, 4),
        child: Row(
          children: [
            TCheck(checked: done, onTap: () => togglePriority(_key, item['id'] as int)),
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.primarySoft, shape: BoxShape.circle),
              child: Text(
                '${i + 1}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.accent),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  '${item['text']}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: done ? c.muted : c.text,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrioritySheet extends StatefulWidget {
  const _PrioritySheet();
  @override
  State<_PrioritySheet> createState() => _PrioritySheetState();
}

class _PrioritySheetState extends State<_PrioritySheet> {
  final TextEditingController _c = TextEditingController();
  List<Map<String, dynamic>> _pending = [];

  @override
  void initState() {
    super.initState();
    _loadTasks();
  }

  Future<void> _loadTasks() async {
    final t = await Store.loadList(Store.kTasks);
    final p = t.where((e) => e['isDone'] != true).toList();
    p.sort((a, b) => '${a['time']}'.compareTo('${b['time']}'));
    if (mounted) setState(() => _pending = p.take(5).toList());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    if (_c.text.trim().isEmpty) {
      showTSnack(context, 'Write a priority or pick a task', error: true);
      return;
    }
    Navigator.pop(context, _c.text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Add priority', style: txt(context, size: 20, weight: FontWeight.w700)),
        const SizedBox(height: 16),
        TextField(
          controller: _c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          style: txt(context, size: 15),
          decoration: tInput(context, hint: 'What must get done?'),
        ),
        if (_pending.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Or pick from your tasks', style: txt(context, size: 12, color: c.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in _pending)
                ActionChip(
                  label: Text('${t['title']}', overflow: TextOverflow.ellipsis),
                  backgroundColor: c.cardAlt,
                  side: BorderSide(color: c.border),
                  labelStyle: TextStyle(color: c.text, fontSize: 13),
                  onPressed: () => setState(() => _c.text = '${t['title']}'),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: _submit, child: const Text('Add')),
        ),
      ],
    );
  }
}
