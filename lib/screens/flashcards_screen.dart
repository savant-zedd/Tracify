import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'quiz_screen.dart';

/// Flashcards for one Reviewer subject. Cards live in the `review_cards` key,
/// tied to the subject (folder) name from the Reviewer.
class FlashcardsScreen extends StatefulWidget {
  const FlashcardsScreen({super.key, required this.subject});
  final String subject;

  @override
  State<FlashcardsScreen> createState() => _FlashcardsScreenState();
}

class _FlashcardsScreenState extends State<FlashcardsScreen> {
  List<Map<String, dynamic>> _all = [];
  int _tab = 0; // 0 = study, 1 = manage
  List<Map<String, dynamic>> _queue = [];
  int _pos = 0;
  bool _flipped = false;
  bool _onlyUnknown = false;
  int _got = 0;
  int _again = 0;
  bool _loaded = false;

  List<Map<String, dynamic>> get _deck =>
      _all.where((c) => c['subject'] == widget.subject).toList();

  @override
  void initState() {
    super.initState();
    _load(rebuildQueue: true);
  }

  Future<void> _load({bool rebuildQueue = false}) async {
    final all = await Store.loadList(Store.kCards);
    if (!mounted) return;
    setState(() {
      _all = all;
      _loaded = true;
    });
    if (rebuildQueue) _buildQueue();
  }

  void _buildQueue({bool shuffle = true}) {
    var q = _deck;
    if (_onlyUnknown) q = q.where((c) => c['known'] != true).toList();
    if (shuffle) q.shuffle();
    setState(() {
      _queue = q;
      _pos = 0;
      _flipped = false;
      _got = 0;
      _again = 0;
    });
  }

  Future<void> _mark(bool known) async {
    final card = _queue[_pos];
    final i = _all.indexWhere((c) => c['id'] == card['id']);
    if (i >= 0) {
      _all[i]['known'] = known;
      await Store.saveList(Store.kCards, _all);
    }
    HapticFeedback.lightImpact();
    if (!mounted) return;
    setState(() {
      if (known) {
        _got++;
      } else {
        _again++;
      }
      _pos++;
      _flipped = false;
    });
  }

  Future<void> _saveCard({Map<String, dynamic>? existing}) async {
    final result = await showTSheet<Map<String, String>>(
      context,
      (ctx) => _CardSheet(initialQ: '${existing?['q'] ?? ''}', initialA: '${existing?['a'] ?? ''}'),
    );
    if (result == null) return;
    final all = await Store.loadList(Store.kCards);
    if (existing != null) {
      final i = all.indexWhere((c) => c['id'] == existing['id']);
      if (i >= 0) {
        all[i]['q'] = result['q'];
        all[i]['a'] = result['a'];
      }
    } else {
      all.add({
        'id': Store.newId(),
        'subject': widget.subject,
        'q': result['q'],
        'a': result['a'],
        'known': false,
      });
    }
    await Store.saveList(Store.kCards, all);
    await _load(rebuildQueue: true);
  }

  Future<void> _bulkAdd() async {
    final text = await showTSheet<String>(context, (ctx) => const _BulkSheet());
    if (text == null) return;
    final all = await Store.loadList(Store.kCards);
    var n = 0;
    for (final line in text.split('\n')) {
      final parts = line.split('::');
      if (parts.length < 2) continue;
      final q = parts.first.trim();
      final a = parts.sublist(1).join('::').trim();
      if (q.isEmpty || a.isEmpty) continue;
      all.add({
        'id': Store.newId() + n,
        'subject': widget.subject,
        'q': q,
        'a': a,
        'known': false,
      });
      n++;
    }
    if (n == 0) {
      if (mounted) showTSnack(context, 'No cards found. Use one “question :: answer” per line.', error: true);
      return;
    }
    await Store.saveList(Store.kCards, all);
    await _load(rebuildQueue: true);
    if (mounted) showTSnack(context, 'Added $n cards');
  }

  Future<void> _delete(Map<String, dynamic> card) async {
    final all = await Store.loadList(Store.kCards);
    all.removeWhere((c) => c['id'] == card['id']);
    await Store.saveList(Store.kCards, all);
    await _load(rebuildQueue: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final deck = _deck;
    final known = deck.where((e) => e['known'] == true).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.subject, overflow: TextOverflow.ellipsis),
        actions: [
          if (deck.length >= 2)
            TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => QuizScreen(subject: widget.subject)),
              ),
              icon: const Icon(Icons.quiz_rounded, size: 20),
              label: const Text('Quiz'),
            ),
        ],
      ),
      floatingActionButton: _tab == 1
          ? FloatingActionButton.extended(
              onPressed: () => _saveCard(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Card', style: TextStyle(fontWeight: FontWeight.w700)),
            )
          : null,
      body: SafeArea(
        child: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: [
                          const ButtonSegment(value: 0, icon: Icon(Icons.style_rounded), label: Text('Study')),
                          ButtonSegment(value: 1, icon: const Icon(Icons.edit_note_rounded), label: Text('Cards (${deck.length})')),
                        ],
                        selected: {_tab},
                        onSelectionChanged: (s) => setState(() => _tab = s.first),
                      ),
                    ),
                  ),
                  if (deck.isNotEmpty && _tab == 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Row(
                        children: [
                          Text('$known of ${deck.length} known', style: txt(context, size: 12, color: c.muted)),
                          const Spacer(),
                          Text('Unknown only', style: txt(context, size: 12, color: c.muted)),
                          Switch(
                            value: _onlyUnknown,
                            onChanged: (v) {
                              _onlyUnknown = v;
                              _buildQueue();
                            },
                          ),
                        ],
                      ),
                    ),
                  Expanded(child: _tab == 0 ? _study(c, deck) : _manage(c, deck)),
                ],
              ),
      ),
    );
  }

  Widget _study(TracifyColors c, List<Map<String, dynamic>> deck) {
    if (deck.isEmpty) {
      return EmptyState(
        icon: Icons.style_rounded,
        title: 'No flashcards yet',
        message: 'Add cards for ${widget.subject} to start studying.',
      );
    }
    if (_queue.isEmpty) {
      return EmptyState(
        icon: Icons.celebration_rounded,
        title: 'All caught up!',
        message: 'Every card in this deck is marked as known. Turn off “Unknown only” to review them all.',
      );
    }
    if (_pos >= _queue.length) {
      final total = _got + _again;
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                SizedBox(
                  width: 120,
                  height: 120,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size.square(120),
                        painter: RingPainter(
                          progress: total == 0 ? 0 : _got / total,
                          track: c.cardAlt,
                          color: c.green,
                          stroke: 12,
                        ),
                      ),
                      Text('$_got/$total', style: txt(context, size: 24, weight: FontWeight.w700)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('Round complete', style: txt(context, size: 18, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  _again == 0 ? 'You knew every card!' : '$_again card${_again == 1 ? '' : 's'} to review again.',
                  style: txt(context, size: 13, color: c.muted),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      setState(() => _onlyUnknown = _again > 0);
                      _buildQueue();
                    },
                    child: Text(_again > 0 ? 'Review missed cards' : 'Study again'),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final card = _queue[_pos];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _pos / _queue.length,
                  minHeight: 6,
                  backgroundColor: c.cardAlt,
                  valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text('${_pos + 1} / ${_queue.length}', style: txt(context, size: 12, color: c.muted)),
          ],
        ),
        const SizedBox(height: 16),
        _FlipCard(
          key: ValueKey('card_${card['id']}'),
          front: '${card['q']}',
          back: '${card['a']}',
          flipped: _flipped,
          onTap: () => setState(() => _flipped = !_flipped),
        ),
        const SizedBox(height: 16),
        if (!_flipped)
          Center(child: Text('Tap the card to reveal the answer', style: txt(context, size: 13, color: c.muted)))
        else
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _mark(false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 52),
                    foregroundColor: c.red,
                    side: BorderSide(color: c.red),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.replay_rounded),
                  label: const Text('Still learning'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _mark(true),
                  style: FilledButton.styleFrom(backgroundColor: c.green),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Got it'),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _manage(TracifyColors c, List<Map<String, dynamic>> deck) {
    if (deck.isEmpty) {
      return EmptyState(
        icon: Icons.edit_note_rounded,
        title: 'Create your first card',
        message: 'Add a question and answer, or paste many at once.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _bulkAdd,
            icon: const Icon(Icons.playlist_add_rounded),
            label: const Text('Bulk add'),
          ),
        ),
        for (final card in deck)
          Dismissible(
            key: ValueKey('mc_${card['id']}'),
            direction: DismissDirection.endToStart,
            background: Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(color: c.red, borderRadius: BorderRadius.circular(24)),
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 24),
              child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
            ),
            onDismissed: (_) {
              setState(() => _all.removeWhere((e) => e['id'] == card['id']));
              _delete(card);
            },
            child: TCard(
              margin: const EdgeInsets.only(bottom: 10),
              onTap: () => _saveCard(existing: card),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${card['q']}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: txt(context, size: 14, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${card['a']}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: txt(context, size: 13, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    card['known'] == true ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    color: card['known'] == true ? c.green : c.muted,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _FlipCard extends StatelessWidget {
  const _FlipCard({super.key, required this.front, required this.back, required this.flipped, required this.onTap});
  final String front;
  final String back;
  final bool flipped;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    Widget face(String label, String text, Color tag) => TCard(
          padding: const EdgeInsets.all(24),
          borderColor: tag.withValues(alpha: 0.5),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 260),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                StatusChip(label: label, color: tag),
                const SizedBox(height: 20),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: txt(context, size: 22, weight: FontWeight.w700, height: 1.35),
                ),
              ],
            ),
          ),
        );
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: flipped ? 1 : 0),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
      builder: (context, v, _) {
        final showFront = v < 0.5;
        return GestureDetector(
          onTap: onTap,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..rotateY(v * math.pi),
            child: showFront
                ? face('QUESTION', front, c.accent)
                : Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationY(math.pi),
                    child: face('ANSWER', back, c.green),
                  ),
          ),
        );
      },
    );
  }
}

class _CardSheet extends StatefulWidget {
  const _CardSheet({required this.initialQ, required this.initialA});
  final String initialQ;
  final String initialA;
  @override
  State<_CardSheet> createState() => _CardSheetState();
}

class _CardSheetState extends State<_CardSheet> {
  late final TextEditingController _q = TextEditingController(text: widget.initialQ);
  late final TextEditingController _a = TextEditingController(text: widget.initialA);

  @override
  void dispose() {
    _q.dispose();
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initialQ.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(editing ? 'Edit Card' : 'New Card', style: txt(context, size: 20, weight: FontWeight.w700)),
        const SizedBox(height: 16),
        TextField(
          controller: _q,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          style: txt(context, size: 15),
          decoration: tInput(context, label: 'Question / term'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _a,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: txt(context, size: 15),
          decoration: tInput(context, label: 'Answer / definition'),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              final q = _q.text.trim();
              final a = _a.text.trim();
              if (q.isEmpty || a.isEmpty) {
                showTSnack(context, 'Add both a question and an answer', error: true);
                return;
              }
              Navigator.pop(context, <String, String>{'q': q, 'a': a});
            },
            child: const Text('Save Card'),
          ),
        ),
      ],
    );
  }
}

class _BulkSheet extends StatefulWidget {
  const _BulkSheet();
  @override
  State<_BulkSheet> createState() => _BulkSheetState();
}

class _BulkSheetState extends State<_BulkSheet> {
  final TextEditingController _t = TextEditingController();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Bulk add cards', style: txt(context, size: 20, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
          'One card per line, written as  question :: answer',
          style: txt(context, size: 13, color: c.muted),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _t,
          autofocus: true,
          minLines: 6,
          maxLines: 10,
          style: txt(context, size: 14),
          decoration: tInput(context, hint: 'Capital of France :: Paris\nH2O :: Water'),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.pop(context, _t.text),
            child: const Text('Add Cards'),
          ),
        ),
      ],
    );
  }
}
