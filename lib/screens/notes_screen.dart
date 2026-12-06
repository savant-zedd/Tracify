import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Opens the note editor sheet and saves the result. Used by Home and Notes.
Future<void> showNoteEditor(BuildContext context, {Map<String, dynamic>? note}) async {
  final text = await showTSheet<String>(
    context,
    (ctx) => _NoteSheet(initial: '${note?['text'] ?? ''}'),
  );
  if (text == null || text.trim().isEmpty) return;
  final notes = await Store.loadList(Store.kNotes);
  final now = DateTime.now().toIso8601String();
  if (note != null) {
    final i = notes.indexWhere((n) => n['id'] == note['id']);
    if (i >= 0) {
      notes[i]['text'] = text.trim();
      notes[i]['updatedAt'] = now;
    }
  } else {
    notes.add({
      'id': Store.newId(),
      'text': text.trim(),
      'createdAt': now,
      'updatedAt': now,
      'pinned': false,
    });
  }
  await Store.saveList(Store.kNotes, notes);
  HapticFeedback.lightImpact();
}

List<Map<String, dynamic>> sortNotes(List<Map<String, dynamic>> notes) {
  final out = List<Map<String, dynamic>>.from(notes);
  out.sort((a, b) {
    final pa = a['pinned'] == true ? 1 : 0;
    final pb = b['pinned'] == true ? 1 : 0;
    if (pa != pb) return pb.compareTo(pa);
    return '${b['updatedAt']}'.compareTo('${a['updatedAt']}');
  });
  return out;
}

String noteStamp(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return '';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final time = fmtClock(d.hour, d.minute);
  if (day == today) return 'Today, $time';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday, $time';
  return '${kMonths[d.month - 1].substring(0, 3)} ${d.day}, $time';
}

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});
  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  List<Map<String, dynamic>> _notes = [];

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
    final n = await Store.loadList(Store.kNotes);
    if (mounted) setState(() => _notes = sortNotes(n));
  }

  Future<void> _togglePin(Map<String, dynamic> note) async {
    final all = await Store.loadList(Store.kNotes);
    final i = all.indexWhere((n) => n['id'] == note['id']);
    if (i < 0) return;
    all[i]['pinned'] = !(all[i]['pinned'] == true);
    await Store.saveList(Store.kNotes, all);
  }

  Future<void> _delete(Map<String, dynamic> note) async {
    final all = await Store.loadList(Store.kNotes);
    all.removeWhere((n) => n['id'] == note['id']);
    await Store.saveList(Store.kNotes, all);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      appBar: AppBar(title: const Text('Quick Notes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showNoteEditor(context),
        icon: const Icon(Icons.edit_rounded),
        label: const Text('New Note', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: _notes.isEmpty
            ? const EmptyState(
                icon: Icons.sticky_note_2_rounded,
                title: 'No notes yet',
                message: 'Jot down ideas, reminders or anything you don’t want to forget.',
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
                itemCount: _notes.length,
                itemBuilder: (context, i) {
                  final note = _notes[i];
                  final pinned = note['pinned'] == true;
                  return Dismissible(
                    key: ValueKey('note_${note['id']}'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(color: c.red, borderRadius: BorderRadius.circular(24)),
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 24),
                      child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                    ),
                    onDismissed: (_) {
                      setState(() => _notes.removeWhere((n) => n['id'] == note['id']));
                      _delete(note);
                    },
                    child: TCard(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.fromLTRB(16, 14, 4, 12),
                      onTap: () => showNoteEditor(context, note: note),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${note['text']}',
                                  maxLines: 6,
                                  overflow: TextOverflow.ellipsis,
                                  style: txt(context, size: 14, height: 1.45),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  noteStamp('${note['updatedAt']}'),
                                  style: txt(context, size: 11, color: c.muted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: pinned ? 'Unpin' : 'Pin',
                            onPressed: () => _togglePin(note),
                            icon: Icon(
                              pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                              color: pinned ? c.accent : c.muted,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _NoteSheet extends StatefulWidget {
  const _NoteSheet({required this.initial});
  final String initial;
  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.initial.isEmpty ? 'New Note' : 'Edit Note',
          style: txt(context, size: 20, weight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _c,
          autofocus: true,
          minLines: 5,
          maxLines: 10,
          textCapitalization: TextCapitalization.sentences,
          style: txt(context, size: 15, height: 1.4),
          decoration: tInput(context, hint: 'Write something…'),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              if (_c.text.trim().isEmpty) {
                showTSnack(context, 'The note is empty', error: true);
                return;
              }
              Navigator.pop(context, _c.text);
            },
            child: const Text('Save Note'),
          ),
        ),
      ],
    );
  }
}
