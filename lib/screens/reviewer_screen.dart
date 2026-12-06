import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex_plus/open_filex_plus.dart';
import '../services/store.dart';
import '../services/document_study_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'flashcards_screen.dart';
import 'quiz_screen.dart';
import 'document_study_screen.dart';

/// Study hub: your reviewer subjects (with files), plus flashcards and quizzes.
class ReviewerScreen extends StatefulWidget {
  const ReviewerScreen({super.key});
  @override
  State<ReviewerScreen> createState() => _ReviewerScreenState();
}

class _ReviewerScreenState extends State<ReviewerScreen> {
  List<Map<String, dynamic>> _folders = [];
  List<Map<String, dynamic>> _cards = [];
  final Set<String> _open = <String>{};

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
    final f = await Store.loadList(Store.kFolders);
    final c = await Store.loadList(Store.kCards);
    if (mounted) {
      setState(() {
        _folders = f;
        _cards = c;
      });
    }
  }

  int _cardCount(String subject) => _cards.where((c) => c['subject'] == subject).length;

  Future<void> _save() => Store.saveList(Store.kFolders, _folders);

  Future<void> _createFolder() async {
    final name = await showTSheet<String>(context, (ctx) => const _SubjectSheet());
    if (name == null) return;
    final exists = _folders.any((f) => '${f['name']}'.toLowerCase() == name.toLowerCase());
    if (exists) {
      if (mounted) showTSnack(context, 'A subject named “$name” already exists', error: true);
      return;
    }
    _folders.add({'name': name, 'files': []});
    await _save();
    HapticFeedback.mediumImpact();
  }

  Future<void> _addFile(Map<String, dynamic> folder) async {
    final name = '${folder['name']}';
    final PlatformFile? picked = await FilePicker.pickFile();
    if (picked != null && picked.path != null) {
      // Look the subject up again: the list may have been reloaded while the picker was open.
      final i = _folders.indexWhere((f) => f['name'] == name);
      if (i >= 0) {
        final currentFiles = _folders[i]['files'] as List;
        if (!currentFiles.contains(picked.path!)) currentFiles.add(picked.path!);
        await _save();
        // Extract and summarize immediately after import. Parsing is local-only;
        // the selected file remains attached even if its format is unsupported.
        try {
          final extracted = await DocumentStudyService.extractDocument(picked.path!);
          final summary = await DocumentStudyService.summarize(extracted.text);
          final docs = await Store.loadList(Store.kDocuments);
          docs.removeWhere((d) => d['path'] == picked.path && d['subject'] == name);
          docs.add({
            'id': Store.newId(),
            'subject': name,
            'name': picked.name,
            'path': picked.path!,
            'summary': summary,
            'summaryVersion': 2, // summaries from older builds are regenerated
            'importedAt': DateTime.now().toIso8601String(),
            'characters': extracted.text.length,
          });
          await Store.saveList(Store.kDocuments, docs);
          if (mounted) {
            showTSnack(
              context,
              extracted.notices.isEmpty
                  ? 'Document imported and summarized offline.'
                  : 'Imported. ${extracted.notices.first}',
            );
          }
        } catch (e) {
          if (mounted) showTSnack(context, 'File attached. Summary unavailable: $e', error: true);
        }
      }
    }
  }

  Future<void> _openDocumentTools(String subject, String path) async {
    final docs = await Store.loadList(Store.kDocuments);
    final doc = docs.where((d) => d['subject'] == subject && d['path'] == path).toList();
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => DocumentStudyScreen(
      subject: subject,
      path: path,
      fileName: path.split(Platform.pathSeparator).last,
      // Only reuse summaries made by the fixed pipeline (version 2+).
      initialSummary: (doc.isEmpty || ((doc.last['summaryVersion'] as num?)?.toInt() ?? 0) < 2)
          ? null
          : '${doc.last['summary'] ?? ''}',
    )));
  }

  Future<void> _removeFile(Map<String, dynamic> folder, String path) async {
    final i = _folders.indexWhere((f) => f['name'] == folder['name']);
    if (i >= 0) {
      (_folders[i]['files'] as List).remove(path);
      await _save();
      final docs = await Store.loadList(Store.kDocuments);
      docs.removeWhere((d) => d['subject'] == folder['name'] && d['path'] == path);
      await Store.saveList(Store.kDocuments, docs);
    }
  }

  Future<void> _deleteFolder(Map<String, dynamic> folder) async {
    final name = '${folder['name']}';
    final n = _cardCount(name);
    final ok = await confirmDialog(
      context,
      title: 'Delete “$name”?',
      message: n > 0
          ? 'This removes the subject, its file list and its $n flashcards. Your files stay on the device.'
          : 'This removes the subject and its file list. Your files stay on the device.',
    );
    if (!ok) return;
    _folders.removeWhere((f) => f['name'] == name);
    await _save();
    final docs = await Store.loadList(Store.kDocuments);
    docs.removeWhere((d) => d['subject'] == name);
    await Store.saveList(Store.kDocuments, docs);
    final cards = await Store.loadList(Store.kCards);
    cards.removeWhere((c) => c['subject'] == name);
    await Store.saveList(Store.kCards, cards);
    HapticFeedback.mediumImpact();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createFolder,
        icon: const Icon(Icons.create_new_folder_rounded),
        label: const Text('Add Subject', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          const ScreenHeader(title: 'Study', subtitle: 'Reviewers, flashcards & quizzes'),
          if (_cards.length >= 2)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: TCard(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF8B5CF6), Color(0xFF6D28D9)],
                ),
                borderColor: Colors.transparent,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const QuizScreen()),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.bolt_rounded, color: Colors.white, size: 32),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quick Quiz',
                            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Mix questions from all your subjects',
                            style: TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                  ],
                ),
              ),
            ),
          if (_folders.isEmpty)
            const SizedBox(
              height: 420,
              child: EmptyState(
                icon: Icons.menu_book_rounded,
                title: 'No Subjects Yet',
                message: 'Create a subject to organize your reviewer files and build flashcards and quizzes for it.',
              ),
            )
          else
            for (final folder in _folders) _subjectCard(folder, c),
        ],
      ),
    );
  }

  Widget _subjectCard(Map<String, dynamic> folder, TracifyColors c) {
    final name = '${folder['name']}';
    final files = List<dynamic>.from(folder['files'] as List? ?? []);
    final cards = _cardCount(name);
    final open = _open.contains(name);
    return TCard(
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => open ? _open.remove(name) : _open.add(name)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  IconBadge(icon: open ? Icons.folder_open_rounded : Icons.folder_rounded, color: c.accent),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: txt(context, size: 16, weight: FontWeight.w700),
                        ),
                        Text(
                          '${files.length} file${files.length == 1 ? '' : 's'} · $cards card${cards == 1 ? '' : 's'}',
                          style: txt(context, size: 12, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: c.muted),
                ],
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => FlashcardsScreen(subject: name)),
                          ),
                          icon: const Icon(Icons.style_rounded, size: 20),
                          label: const Text('Flashcards'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: cards >= 2
                              ? () => Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (_) => QuizScreen(subject: name)),
                                  )
                              : () => showTSnack(context, 'Add at least 2 flashcards to start a quiz'),
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                          icon: const Icon(Icons.quiz_rounded, size: 20),
                          label: const Text('Quiz'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (files.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('No files attached yet.', style: txt(context, size: 13, color: c.muted)),
                    )
                  else
                    for (final p in files) _fileRow('$p', folder, c),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () => _addFile(folder),
                        icon: const Icon(Icons.attach_file_rounded, size: 18),
                        label: const Text('Add file'),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => _deleteFolder(folder),
                        style: TextButton.styleFrom(foregroundColor: c.red),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('Delete subject'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _fileRow(String path, Map<String, dynamic> folder, TracifyColors c) {
    final fileName = path.split(Platform.pathSeparator).last;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => OpenFilex.open(path),
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.only(left: 12),
        decoration: BoxDecoration(
          color: c.cardAlt,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(Icons.description_rounded, size: 20, color: c.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: txt(context, size: 13, weight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: 'Summarize & generate quiz offline',
              onPressed: () => _openDocumentTools('${folder['name']}', path),
              icon: Icon(Icons.auto_awesome_rounded, size: 20, color: c.accent),
            ),
            IconButton(
              tooltip: 'Remove file',
              onPressed: () => _removeFile(folder, path),
              icon: Icon(Icons.close_rounded, size: 20, color: c.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubjectSheet extends StatefulWidget {
  const _SubjectSheet();
  @override
  State<_SubjectSheet> createState() => _SubjectSheetState();
}

class _SubjectSheetState extends State<_SubjectSheet> {
  final TextEditingController _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _name.text.trim();
    if (v.isEmpty) {
      showTSnack(context, 'Please enter a subject name', error: true);
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const IconBadge(icon: Icons.create_new_folder_rounded, filled: true),
            const SizedBox(width: 12),
            Text('New Subject', style: txt(context, size: 20, weight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          style: txt(context, size: 16),
          decoration: tInput(context, hint: 'e.g. Science, Math'),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: _submit, child: const Text('Create Subject')),
        ),
      ],
    );
  }
}
