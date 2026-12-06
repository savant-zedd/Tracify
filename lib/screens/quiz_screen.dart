import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/document_study_service.dart';
import '../services/store.dart';
import '../widgets/common.dart';
import '../widgets/quiz_runner.dart';

/// Multiple-choice quiz generated from the flashcards of one subject
/// (or from every subject when [subject] is null). Answer checking and
/// feedback are handled by the shared [QuizRunner], exactly like the quiz
/// that starts from a document in File Summary.
class QuizScreen extends StatefulWidget {
  const QuizScreen({super.key, this.subject});
  final String? subject;

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  static const int _maxQuestions = 10;
  final math.Random _rnd = math.Random();
  List<QuizItem> _items = [];
  bool _loading = true;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  String _n(String s) => DocumentStudyService.normalizeForCompare(s);

  Future<void> _start() async {
    final all = await Store.loadList(Store.kCards);
    final pool = widget.subject == null
        ? List<Map<String, dynamic>>.from(all)
        : all.where((c) => c['subject'] == widget.subject).toList();
    pool.shuffle(_rnd);

    final items = <QuizItem>[];
    final seenQuestions = <String>{};
    for (final card in pool) {
      if (items.length >= _maxQuestions) break;
      final question = '${card['q']}'.trim();
      final correct = '${card['a']}'.trim();
      if (question.isEmpty || correct.isEmpty) continue;
      if (!seenQuestions.add(_n(question))) continue; // never ask the same card twice
      final correctN = _n(correct);

      final same = all
          .where((c) => c['id'] != card['id'] && c['subject'] == card['subject'])
          .toList()
        ..shuffle(_rnd);
      final other = all.where((c) => c['subject'] != card['subject']).toList()..shuffle(_rnd);
      final wrong = <String>[];
      final wrongN = <String>{correctN};
      for (final o in [...same, ...other]) {
        final a = '${o['a']}'.trim();
        final an = _n(a);
        if (a.isEmpty || !wrongN.add(an)) continue; // no duplicate choices
        wrong.add(a);
        if (wrong.length >= 3) break;
      }
      if (wrong.isEmpty) continue;
      final options = <String>[correct, ...wrong]..shuffle(_rnd);
      items.add(QuizItem(
        type: 'mcq',
        question: question,
        answer: correct,
        options: options,
        explanation: '${card['explanation'] ?? ''}',
      ));
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  void _retry() {
    setState(() {
      _loading = true;
      _run++;
    });
    _start();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.subject == null ? 'Quick Quiz' : '${widget.subject} Quiz')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _items.isEmpty
                ? const EmptyState(
                    icon: Icons.quiz_rounded,
                    title: 'Not enough cards',
                    message: 'Add at least 2 flashcards with different answers to generate a quiz.',
                  )
                : QuizRunner(
                    key: ValueKey(_run),
                    items: _items,
                    subject: widget.subject ?? 'All subjects',
                    onRetry: _retry,
                  ),
      ),
    );
  }
}
