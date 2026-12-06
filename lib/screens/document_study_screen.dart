import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/document_study_service.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/quiz_runner.dart';

enum _Mode { home, review, quiz }

/// File Summary: offline summary, flashcard review and quiz for one document
/// (PDF, DOCX, PPTX, text). Quizzes run through the shared [QuizRunner].
class DocumentStudyScreen extends StatefulWidget {
  const DocumentStudyScreen({
    super.key,
    required this.subject,
    required this.path,
    required this.fileName,
    this.initialSummary,
  });
  final String subject;
  final String path;
  final String fileName;
  final String? initialSummary;
  @override
  State<DocumentStudyScreen> createState() => _DocumentStudyScreenState();
}

class _DocumentStudyScreenState extends State<DocumentStudyScreen> {
  String _text = '';
  String _summary = '';
  List<String> _notices = [];
  String? _loadError;

  List<Map<String, dynamic>> _questions = [];
  String? _genNotice;
  String _setDifficulty = 'Medium';
  int _count = 10;
  String _difficulty = 'Medium';

  bool _loading = true;
  bool _working = false;
  bool _saving = false;

  _Mode _mode = _Mode.home;
  int _reviewIndex = 0;
  bool _showAnswer = false;
  bool _reviewDone = false;
  final Map<int, bool> _marks = {}; // true = known, false = needs review
  int _quizRun = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final doc = await DocumentStudyService.extractDocument(widget.path);
      final summary = (widget.initialSummary?.isNotEmpty ?? false)
          ? widget.initialSummary!
          : await DocumentStudyService.summarize(doc.text);
      if (!mounted) return;
      setState(() {
        _text = doc.text;
        _summary = summary;
        _notices = doc.notices;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '$e';
      });
    }
  }

  Future<void> _generate() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final set = await DocumentStudyService.generateStudySet(
        _text,
        count: _count,
        difficulty: _difficulty,
      );
      if (!mounted) return;
      setState(() {
        _questions = set.questions;
        _genNotice = set.notice;
        _setDifficulty = _difficulty;
        _marks.clear();
        _mode = _Mode.home;
        _working = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _working = false);
      showTSnack(context, 'Could not generate questions: $e', error: true);
    }
  }

  String _front(Map<String, dynamic> q) => '${q['cardQuestion'] ?? q['question']}'.trim();

  String _fingerprint(String q, String a) =>
      '${DocumentStudyService.normalizeForCompare(q)}|${DocumentStudyService.normalizeForCompare(a)}';

  Future<void> _saveFlashcards() async {
    if (_saving || _questions.isEmpty) return;
    setState(() => _saving = true);
    try {
      final all = await Store.loadList(Store.kCards);
      final existing = all
          .where((c) => c['subject'] == widget.subject)
          .map((c) => _fingerprint('${c['q']}', '${c['a']}'))
          .toSet();
      var added = 0;
      var skipped = 0;
      for (var i = 0; i < _questions.length; i++) {
        final q = _questions[i];
        final front = _front(q);
        final back = '${q['answer']}'.trim();
        if (front.isEmpty || back.isEmpty) continue;
        if (!existing.add(_fingerprint(front, back))) {
          skipped++;
          continue;
        }
        all.add(<String, dynamic>{
          'id': Store.newId() + added,
          'subject': widget.subject,
          'q': front,
          'a': back,
          'explanation': '${q['explanation'] ?? ''}',
          'known': _marks[i] == true,
          'source': widget.fileName,
        });
        added++;
      }
      if (added > 0) await Store.saveList(Store.kCards, all);
      if (!mounted) return;
      showTSnack(
        context,
        added == 0
            ? 'These cards are already in ${widget.subject}.'
            : 'Added $added card${added == 1 ? '' : 's'} to ${widget.subject}'
                '${skipped > 0 ? ' ($skipped duplicate${skipped == 1 ? '' : 's'} skipped)' : ''}.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _startReview() => setState(() {
        _mode = _Mode.review;
        _reviewIndex = 0;
        _showAnswer = false;
        _reviewDone = false;
      });

  void _startQuiz() => setState(() {
        _mode = _Mode.quiz;
        _quizRun++; // a new key gives the runner a fresh, empty state
      });

  void _goHome() => setState(() => _mode = _Mode.home);

  void _mark(bool known) {
    HapticFeedback.lightImpact();
    _marks[_reviewIndex] = known;
    _advance();
  }

  void _advance() => setState(() {
        _showAnswer = false;
        if (_reviewIndex >= _questions.length - 1) {
          _reviewDone = true;
        } else {
          _reviewIndex++;
        }
      });

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      appBar: AppBar(title: Text(widget.fileName, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
                ? _errorBody(c)
                : _mode == _Mode.quiz
                    ? _quizBody(c)
                    : _mode == _Mode.review
                        ? (_reviewDone ? _reviewSummary(c) : _reviewBody(c))
                        : _homeBody(c),
      ),
    );
  }

  Widget _errorBody(TracifyColors c) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.error_outline_rounded, color: c.red),
                  const SizedBox(width: 10),
                  Expanded(child: Text('This file could not be used', style: txt(context, size: 16, weight: FontWeight.w700))),
                ]),
                const SizedBox(height: 10),
                Text(_loadError!, style: txt(context, size: 14, color: c.muted, height: 1.45)),
              ],
            ),
          ),
        ],
      );

  Widget _homeBody(TracifyColors c) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        if (_notices.isNotEmpty) ...[
          TCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.info_outline_rounded, color: c.orange, size: 20),
                  const SizedBox(width: 8),
                  Text('Heads up', style: txt(context, size: 14, weight: FontWeight.w700)),
                ]),
                const SizedBox(height: 8),
                for (final n in _notices)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• $n', style: txt(context, size: 12, color: c.muted, height: 1.4)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        TCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('Offline document summary', icon: Icons.auto_awesome_rounded),
              const SizedBox(height: 10),
              Text(_summary.isEmpty ? 'No summary available.' : _summary,
                  style: txt(context, size: 14, height: 1.5)),
              const SizedBox(height: 8),
              Text('${_text.length} characters read on this device',
                  style: txt(context, size: 11, color: c.muted)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        TCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('Generate flashcards & quiz', icon: Icons.quiz_rounded),
              const SizedBox(height: 14),
              Text('Questions: $_count', style: txt(context, size: 13, weight: FontWeight.w700)),
              Slider(
                value: _count.toDouble(),
                min: 3,
                max: 30,
                divisions: 9,
                label: '$_count',
                onChanged: (v) => setState(() => _count = v.round()),
              ),
              const SizedBox(height: 6),
              Text('Difficulty', style: txt(context, size: 13, weight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in const ['Easy', 'Medium', 'Hard'])
                    ChoiceChip(
                      label: Text(d),
                      selected: _difficulty == d,
                      onSelected: (_) => setState(() => _difficulty = d),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _difficulty == 'Easy'
                    ? 'Definitions, basic facts and direct recall.'
                    : _difficulty == 'Hard'
                        ? 'Connecting ideas, spotting what the source does not say, explaining why.'
                        : 'Understanding concepts, relationships and reasons.',
                style: txt(context, size: 12, color: c.muted),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _working ? null : _generate,
                  icon: _working
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.auto_awesome_rounded),
                  label: Text(_working ? 'Generating locally…' : 'Generate study set'),
                ),
              ),
            ],
          ),
        ),
        if (_genNotice != null) ...[
          const SizedBox(height: 14),
          TCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, color: c.orange, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(_genNotice!, style: txt(context, size: 13, color: c.muted, height: 1.45))),
              ],
            ),
          ),
        ],
        if (_questions.isNotEmpty) ...[
          const SizedBox(height: 16),
          TCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle('Your study set is ready', icon: Icons.auto_awesome_rounded),
                const SizedBox(height: 6),
                Text(
                  '${_questions.length} $_setDifficulty questions. Answers stay hidden until you reveal them in review or answer them in the quiz.',
                  style: txt(context, size: 13, color: c.muted, height: 1.4),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _startReview,
                    icon: const Icon(Icons.style_rounded),
                    label: const Text('Review flashcards first'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _startQuiz,
                    icon: const Icon(Icons.quiz_rounded),
                    label: const Text('Start quiz directly'),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _saving ? null : _saveFlashcards,
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: Text(_saving ? 'Saving…' : 'Save this set to My Flashcards'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _quizBody(TracifyColors c) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: _goHome, child: const Text('Exit quiz')),
        ),
        Expanded(
          child: QuizRunner(
            key: ValueKey(_quizRun),
            items: _questions.map(QuizItem.fromMap).toList(),
            subject: widget.subject,
            source: widget.fileName,
            difficulty: _setDifficulty,
            generated: true,
            onExit: _goHome,
          ),
        ),
      ],
    );
  }

  Widget _reviewBody(TracifyColors c) {
    final i = _reviewIndex;
    final q = _questions[i];
    final expl = '${q['explanation'] ?? ''}'.trim();
    final marked = _marks[i];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Flashcard ${i + 1} of ${_questions.length}',
                  style: txt(context, size: 13, color: c.muted, weight: FontWeight.w700)),
            ),
            TextButton(onPressed: _goHome, child: const Text('Exit review')),
          ],
        ),
        const SizedBox(height: 12),
        TCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Text('QUESTION', style: txt(context, size: 11, color: c.accent, weight: FontWeight.w800)),
                const Spacer(),
                if (marked != null)
                  StatusChip(
                    label: marked ? 'KNOWN' : 'REVIEW',
                    color: marked ? c.green : c.orange,
                  ),
              ]),
              const SizedBox(height: 12),
              Text(_front(q), style: txt(context, size: 18, weight: FontWeight.w700, height: 1.4)),
              const SizedBox(height: 20),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: _showAnswer
                    ? Container(
                        key: const ValueKey('answer'),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.green.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: c.green.withValues(alpha: 0.55)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('ANSWER', style: txt(context, size: 11, color: c.green, weight: FontWeight.w800)),
                            const SizedBox(height: 8),
                            Text('${q['answer']}', style: txt(context, size: 16, weight: FontWeight.w700, height: 1.35)),
                            if (expl.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(expl, style: txt(context, size: 12, color: c.muted, height: 1.4)),
                            ],
                          ],
                        ),
                      )
                    : Container(
                        key: const ValueKey('hidden'),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: c.cardAlt, borderRadius: BorderRadius.circular(14)),
                        child: Text('Think of your answer, then tap Reveal answer.',
                            style: txt(context, size: 13, color: c.muted)),
                      ),
              ),
              const SizedBox(height: 16),
              if (!_showAnswer)
                FilledButton.icon(
                  onPressed: () => setState(() => _showAnswer = true),
                  icon: const Icon(Icons.visibility_rounded),
                  label: const Text('Reveal answer'),
                )
              else ...[
                OutlinedButton.icon(
                  onPressed: () => setState(() => _showAnswer = false),
                  icon: const Icon(Icons.visibility_off_rounded),
                  label: const Text('Hide answer'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _mark(false),
                        style: OutlinedButton.styleFrom(foregroundColor: c.orange),
                        child: const Text('Needs review'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _mark(true),
                        child: const Text('I know this'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: i == 0
                    ? null
                    : () => setState(() {
                          _reviewIndex = i - 1;
                          _showAnswer = false;
                        }),
                child: const Text('Previous'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: _advance,
                child: Text(i == _questions.length - 1 ? 'Finish review' : 'Next card'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: _startQuiz,
          icon: const Icon(Icons.quiz_rounded),
          label: const Text('I’m ready — start quiz'),
        ),
      ],
    );
  }

  Widget _reviewSummary(TracifyColors c) {
    final known = _marks.values.where((v) => v).length;
    final again = _marks.values.where((v) => !v).length;
    final unmarked = _questions.length - known - again;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TCard(
          child: Column(
            children: [
              Icon(Icons.task_alt_rounded, color: c.green, size: 44),
              const SizedBox(height: 10),
              Text('Review complete', style: txt(context, size: 20, weight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                '$known known · $again to review${unmarked > 0 ? ' · $unmarked not marked' : ''}',
                style: txt(context, size: 13, color: c.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: _startQuiz,
          icon: const Icon(Icons.quiz_rounded),
          label: const Text('Start quiz'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _startReview,
          icon: const Icon(Icons.replay_rounded),
          label: const Text('Review again'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _saving ? null : _saveFlashcards,
          icon: const Icon(Icons.bookmark_add_outlined),
          label: Text(_saving ? 'Saving…' : 'Save to My Flashcards'),
        ),
        TextButton(onPressed: _goHome, child: const Text('Back to document')),
      ],
    );
  }
}