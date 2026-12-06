import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/document_study_service.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// One quiz question plus the player's answer. Question types:
/// `mcq`, `fill_blank` and `true_false` (pick an option) and `short_answer` (typed).
class QuizItem {
  QuizItem({
    required this.type,
    required this.question,
    required this.answer,
    this.options = const <String>[],
    this.explanation = '',
    this.section = '',
  });

  factory QuizItem.fromMap(Map<String, dynamic> m) => QuizItem(
        type: '${m['type'] ?? 'mcq'}',
        question: '${m['question'] ?? ''}',
        answer: '${m['answer'] ?? ''}',
        options: ((m['options'] as List?) ?? const []).map((e) => '$e').toList(),
        explanation: '${m['explanation'] ?? ''}',
        section: '${m['section'] ?? ''}',
      );

  final String type;
  final String question;
  final String answer;
  final List<String> options;
  final String explanation;
  final String section;

  String? response;
  bool? correct;

  bool get answered => correct != null;
  bool get isTyped => type == 'short_answer';

  /// A copy with no answer recorded, so a new run always starts clean.
  QuizItem fresh() => QuizItem(
        type: type,
        question: question,
        answer: answer,
        options: List<String>.of(options),
        explanation: explanation,
        section: section,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'type': type,
        'question': question,
        'answer': answer,
        if (options.isNotEmpty) 'options': options,
        'explanation': explanation,
        if (section.isNotEmpty) 'section': section,
        if (response != null) 'response': response,
        if (correct != null) 'correct': correct,
      };
}

/// The single place where answers are checked and quiz progress is tracked.
/// Every screen that runs a quiz goes through this class.
class QuizEngine extends ChangeNotifier {
  QuizEngine(this.items);

  final List<QuizItem> items;
  int index = 0;
  bool finished = false;

  QuizItem get current => items[index];
  bool get isLast => index == items.length - 1;
  int get score => items.where((i) => i.correct == true).length;

  /// Records [response] for the current question. Returns whether it was
  /// correct, or null if ignored (blank, already answered, or quiz finished),
  /// so a question can never be submitted twice.
  bool? submit(String response) {
    if (finished) return null;
    final item = current;
    if (item.answered) return null;
    final r = response.trim();
    if (r.isEmpty) return null;
    item.response = r;
    item.correct = evaluate(item, r);
    notifyListeners();
    return item.correct;
  }

  void next() {
    if (!current.answered) return;
    if (isLast) {
      finished = true;
    } else {
      index++;
    }
    notifyListeners();
  }

  void reset({bool shuffle = false}) {
    for (final i in items) {
      i.response = null;
      i.correct = null;
    }
    if (shuffle) items.shuffle();
    index = 0;
    finished = false;
    notifyListeners();
  }

  static bool evaluate(QuizItem item, String response) {
    final given = response.trim();
    final expected = item.answer.trim();
    if (item.isTyped) {
      final a = DocumentStudyService.normalizeForCompare(given);
      final b = DocumentStudyService.normalizeForCompare(expected);
      if (a.isEmpty) return false;
      if (a == b) return true;
      final want = DocumentStudyService.contentStems(expected);
      final have = DocumentStudyService.contentStems(given);
      if (want.isEmpty || have.isEmpty) return false;
      final hit = want.where(have.contains).length;
      return hit / want.length >= 0.6;
    }
    return given.toLowerCase() == expected.toLowerCase();
  }
}

/// Green "Correct!" / red "Not quite" panel. It is built from the engine's
/// recorded result, never from a timer, so it cannot vanish on a rebuild.
class AnswerFeedbackBanner extends StatelessWidget {
  const AnswerFeedbackBanner({
    super.key,
    required this.correct,
    required this.correctAnswer,
    required this.explanation,
    this.yourAnswer,
    this.showSampleAnswer = false,
  });

  final bool correct;
  final String correctAnswer;
  final String explanation;
  final String? yourAnswer;
  final bool showSampleAnswer;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final color = correct ? c.green : c.red;
    return Semantics(
      liveRegion: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        builder: (context, v, child) => Opacity(
          opacity: v.clamp(0.0, 1.0).toDouble(),
          child: Transform.scale(scale: 0.94 + 0.06 * v, child: child),
        ),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: color, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0.3, end: 1),
                    duration: const Duration(milliseconds: 520),
                    curve: Curves.elasticOut,
                    builder: (context, v, child) => Transform.scale(scale: v, child: child),
                    child: Icon(correct ? Icons.check_circle_rounded : Icons.cancel_rounded,
                        color: color, size: 30),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(correct ? 'Correct!' : 'Not quite',
                        style: txt(context, size: 20, weight: FontWeight.w800, color: color)),
                  ),
                ],
              ),
              if (!correct || showSampleAnswer) ...[
                const SizedBox(height: 10),
                if (!correct && yourAnswer != null && yourAnswer!.isNotEmpty) ...[
                  Text('Your answer: $yourAnswer', style: txt(context, size: 13, color: c.muted)),
                  const SizedBox(height: 4),
                ],
                Text(showSampleAnswer ? 'Expected answer: $correctAnswer' : 'Correct answer: $correctAnswer',
                    style: txt(context, size: 14, weight: FontWeight.w700, height: 1.35)),
              ],
              if (explanation.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(explanation, style: txt(context, size: 13, color: c.muted, height: 1.4)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Complete quiz UI (question, options, feedback, results, history saving).
/// Used by File Summary, Subject Reviewer and Quick Quiz so they all behave
/// identically. Give it a new [Key] to start a fresh quiz.
class QuizRunner extends StatefulWidget {
  const QuizRunner({
    super.key,
    required this.items,
    required this.subject,
    this.source,
    this.difficulty,
    this.generated = false,
    this.onExit,
    this.onRetry,
  });

  final List<QuizItem> items;
  final String subject;
  final String? source;
  final String? difficulty;
  final bool generated;

  /// Called by "Done". Defaults to popping the current route.
  final VoidCallback? onExit;

  /// Called by "Try Again". Defaults to restarting the same questions shuffled.
  final VoidCallback? onRetry;

  @override
  State<QuizRunner> createState() => _QuizRunnerState();
}

class _QuizRunnerState extends State<QuizRunner> {
  late final QuizEngine _engine;
  final TextEditingController _typed = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _historySaved = false;

  @override
  void initState() {
    super.initState();
    _engine = QuizEngine(widget.items.map((e) => e.fresh()).toList());
    _engine.addListener(_onEngine);
  }

  @override
  void dispose() {
    _engine.removeListener(_onEngine);
    _engine.dispose();
    _typed.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onEngine() {
    if (!mounted) return;
    setState(() {});
    if (_engine.finished && !_historySaved) {
      _historySaved = true;
      _saveHistory();
    }
  }

  Future<void> _saveHistory() async {
    final history = await Store.loadList(Store.kQuiz);
    history.add(<String, dynamic>{
      'id': Store.newId(),
      'date': DateTime.now().toIso8601String(),
      'subject': widget.subject,
      'score': _engine.score,
      'total': _engine.items.length,
      if (widget.source != null) 'source': widget.source,
      if (widget.difficulty != null) 'difficulty': widget.difficulty,
      'generated': widget.generated,
      if (widget.generated) 'questions': _engine.items.map((e) => e.toMap()).toList(),
    });
    await Store.saveList(Store.kQuiz, history.length > 100 ? history.sublist(history.length - 100) : history);
  }

  void _submit(String response) {
    final result = _engine.submit(response);
    if (result == null) return;
    if (result) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.heavyImpact();
    }
    // Bring the feedback into view and keep it there until "Next" is tapped.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(_scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  void _next() {
    _typed.clear();
    _engine.next();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _exit() {
    if (widget.onExit != null) {
      widget.onExit!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _retry() {
    if (widget.onRetry != null) {
      widget.onRetry!();
      return;
    }
    _typed.clear();
    _historySaved = false;
    _engine.reset(shuffle: true);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) =>
      _engine.finished ? _results(context) : _question(context);

  Widget _question(BuildContext context) {
    final c = context.tc;
    final item = _engine.current;
    final n = _engine.items.length;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (_engine.index + (item.answered ? 1 : 0)) / n,
                  minHeight: 6,
                  backgroundColor: c.cardAlt,
                  valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text('${_engine.index + 1} / $n', style: txt(context, size: 12, color: c.muted)),
          ],
        ),
        const SizedBox(height: 16),
        TCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StatusChip(label: _chipLabel(item), color: const Color(0xFF8B5CF6)),
              const SizedBox(height: 14),
              Text(item.question, style: txt(context, size: 18, weight: FontWeight.w700, height: 1.4)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (item.isTyped) _typedAnswer(context, item) else for (final o in item.options) _optionTile(context, item, o),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOut,
          child: item.answered
              ? Padding(
                  key: ValueKey('feedback-${_engine.index}'),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AnswerFeedbackBanner(
                    correct: item.correct == true,
                    correctAnswer: item.answer,
                    explanation: item.explanation,
                    yourAnswer: item.isTyped ? item.response : null,
                    showSampleAnswer: item.isTyped,
                  ),
                )
              : SizedBox(key: ValueKey('nofeedback-${_engine.index}')),
        ),
        if (item.answered)
          FilledButton(
            onPressed: _next,
            child: Text(_engine.isLast ? 'See Results' : 'Next Question'),
          ),
      ],
    );
  }

  String _chipLabel(QuizItem item) {
    switch (item.type) {
      case 'true_false':
        return 'TRUE OR FALSE';
      case 'short_answer':
        return 'SHORT ANSWER';
      case 'fill_blank':
        return 'FILL IN THE BLANK';
      default:
        return 'QUESTION';
    }
  }

  Widget _typedAnswer(BuildContext context, QuizItem item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: ValueKey('typed-${_engine.index}'),
          controller: _typed,
          enabled: !item.answered,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: tInput(context, label: 'Your answer'),
        ),
        if (!item.answered) ...[
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => _submit(_typed.text),
            child: const Text('Check answer'),
          ),
        ],
      ],
    );
  }

  Widget _optionTile(BuildContext context, QuizItem item, String option) {
    final c = context.tc;
    final answered = item.answered;
    final isCorrect = option.trim().toLowerCase() == item.answer.trim().toLowerCase();
    final isPicked = item.response == option;
    Color border = c.border;
    Color fill = c.card;
    Color text = c.text;
    IconData? icon;
    if (answered) {
      if (isCorrect) {
        border = c.green;
        fill = c.green.withValues(alpha: 0.16);
        icon = Icons.check_circle_rounded;
      } else if (isPicked) {
        border = c.red;
        fill = c.red.withValues(alpha: 0.16);
        icon = Icons.cancel_rounded;
      } else {
        text = c.muted;
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: answered ? null : () => _submit(option),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border, width: answered && (isCorrect || isPicked) ? 2 : 1),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(option, style: txt(context, size: 15, color: text, weight: FontWeight.w600, height: 1.3)),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                  child: icon == null
                      ? const SizedBox(key: ValueKey('none'), width: 24)
                      : Padding(
                          key: ValueKey(icon),
                          padding: const EdgeInsets.only(left: 8),
                          child: Icon(icon, color: isCorrect ? c.green : c.red),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _results(BuildContext context) {
    final c = context.tc;
    final score = _engine.score;
    final total = _engine.items.length;
    final pct = total == 0 ? 0.0 : score / total;
    final missed = _engine.items.where((q) => q.correct != true).toList();
    final msg = pct >= 0.8 ? 'Great job!' : (pct >= 0.5 ? 'Good effort!' : 'Keep practicing!');
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        TCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              SizedBox(
                width: 140,
                height: 140,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size.square(140),
                      painter: RingPainter(
                        progress: pct,
                        track: c.cardAlt,
                        color: pct >= 0.5 ? c.green : c.orange,
                        stroke: 13,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$score/$total', style: txt(context, size: 28, weight: FontWeight.w700)),
                        Text('${(pct * 100).round()}%', style: txt(context, size: 12, color: c.muted)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(msg, style: txt(context, size: 20, weight: FontWeight.w700)),
            ],
          ),
        ),
        if (missed.isNotEmpty) ...[
          const SizedBox(height: 20),
          const SectionTitle('Review these', icon: Icons.lightbulb_rounded),
          const SizedBox(height: 10),
          for (final q in missed)
            TCard(
              margin: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(q.question, style: txt(context, size: 14, weight: FontWeight.w700, height: 1.35)),
                  const SizedBox(height: 6),
                  Text('Answer: ${q.answer}', style: txt(context, size: 13, color: c.green, weight: FontWeight.w600)),
                  if (q.explanation.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(q.explanation, style: txt(context, size: 12, color: c.muted, height: 1.4)),
                  ],
                ],
              ),
            ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _exit,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 52),
                  foregroundColor: c.accent,
                  side: BorderSide(color: c.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text('Done'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: FilledButton(onPressed: _retry, child: const Text('Try Again'))),
          ],
        ),
      ],
    );
  }
}
