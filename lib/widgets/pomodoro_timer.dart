import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/focus_controller.dart';
import '../services/store.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Full-screen Pomodoro timer. State lives in [FocusController].
class PomodoroTimer extends StatelessWidget {
  const PomodoroTimer({super.key});

  @override
  Widget build(BuildContext context) {
    final f = FocusController.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Focus Timer')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: f,
          builder: (context, _) {
            final c = context.tc;
            final width = MediaQuery.of(context).size.width;
            final ringSize = math.min(width * 0.7, 300.0);
            final color = f.isBreak ? c.green : c.primary;
            final playLabel = f.running ? 'Pause' : (f.hasProgress ? 'Resume' : 'Start');
            return ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Center(
                  child: StatusChip(
                    label: f.isBreak ? 'BREAK TIME' : 'FOCUS TIME',
                    color: f.isBreak ? c.green : c.accent,
                  ),
                ),
                const SizedBox(height: 24),
                Center(
                  child: SizedBox(
                    width: ringSize,
                    height: ringSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: f.progress),
                          duration: const Duration(milliseconds: 400),
                          builder: (context, v, _) => CustomPaint(
                            size: Size.square(ringSize),
                            painter: RingPainter(
                              progress: v,
                              track: c.cardAlt,
                              color: color,
                              stroke: 14,
                            ),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: ringSize * 0.72,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  f.clock,
                                  style: txt(context, size: ringSize * 0.2, weight: FontWeight.w700),
                                ),
                              ),
                            ),
                            Text(
                              f.isBreak ? 'Take a breather' : 'Stay focused',
                              style: txt(context, size: 13, color: c.muted),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _Control(
                      label: 'Reset',
                      child: _RoundButton(
                        icon: Icons.refresh_rounded,
                        tooltip: 'Reset',
                        onTap: f.reset,
                      ),
                    ),
                    const SizedBox(width: 20),
                    _Control(
                      label: playLabel,
                      child: _RoundButton(
                        icon: f.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        tooltip: playLabel,
                        big: true,
                        onTap: f.toggle,
                      ),
                    ),
                    const SizedBox(width: 20),
                    _Control(
                      label: 'Skip',
                      child: _RoundButton(
                        icon: Icons.skip_next_rounded,
                        tooltip: f.isBreak ? 'Skip break' : 'Skip to break',
                        onTap: f.skip,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                TCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Custom Timer', style: txt(context, size: 15, weight: FontWeight.w700)),
                      const SizedBox(height: 12),
                      _DurationEditor(
                        label: 'Focus',
                        icon: Icons.bolt_rounded,
                        color: c.accent,
                        seconds: f.workSeconds,
                        enabled: !(f.running && !f.isBreak),
                        onChanged: f.setWorkSeconds,
                      ),
                      const SizedBox(height: 10),
                      _DurationEditor(
                        label: 'Break',
                        icon: Icons.free_breakfast_rounded,
                        color: c.green,
                        seconds: f.breakSeconds,
                        enabled: !(f.running && f.isBreak),
                        onChanged: f.setBreakSeconds,
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Auto-start next session',
                          style: txt(context, size: 14, weight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          f.autoStartNext
                              ? 'Starts on its own, up to ${FocusController.autoChainLimit} sessions in a row'
                              : 'Waits for you to confirm each session',
                          style: txt(context, size: 12, color: c.muted),
                        ),
                        value: f.autoStartNext,
                        onChanged: f.setAutoStartNext,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        f.running
                            ? 'Pause the timer to change the session that is running. The other length can be changed any time.'
                            : 'Saved on this device. Changing the current session\u2019s length restarts it.',
                        style: txt(context, size: 12, color: c.muted, height: 1.4),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const _TodayFocus(),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap, required this.tooltip, this.big = false});
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final size = big ? 76.0 : 56.0;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: big ? c.primary : c.cardAlt,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: big ? 40 : 26, color: big ? Colors.white : c.accent),
          ),
        ),
      ),
    );
  }
}

/// A round button with a small caption underneath.
class _Control extends StatelessWidget {
  const _Control({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const SizedBox(height: 6),
        Text(label, style: txt(context, size: 11, color: context.tc.muted)),
      ],
    );
  }
}

/// One "label  [min] [sec]" row. The value is applied when the user leaves
/// the fields (or taps outside / presses done), so typing never fights with
/// the timer.
class _DurationEditor extends StatefulWidget {
  const _DurationEditor({
    required this.label,
    required this.icon,
    required this.color,
    required this.seconds,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final Color color;
  final int seconds;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  State<_DurationEditor> createState() => _DurationEditorState();
}

class _DurationEditorState extends State<_DurationEditor> {
  late final TextEditingController _min = TextEditingController(text: _mm(widget.seconds));
  late final TextEditingController _sec = TextEditingController(text: _ss(widget.seconds));
  final FocusNode _minFocus = FocusNode();
  final FocusNode _secFocus = FocusNode();

  static String _mm(int s) => '${s ~/ 60}';
  static String _ss(int s) => (s % 60).toString().padLeft(2, '0');

  @override
  void initState() {
    super.initState();
    _minFocus.addListener(_onFocusChange);
    _secFocus.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _DurationEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seconds != widget.seconds && !_minFocus.hasFocus && !_secFocus.hasFocus) {
      _show(widget.seconds);
    }
  }

  @override
  void dispose() {
    _minFocus.removeListener(_onFocusChange);
    _secFocus.removeListener(_onFocusChange);
    _minFocus.dispose();
    _secFocus.dispose();
    _min.dispose();
    _sec.dispose();
    super.dispose();
  }

  void _show(int seconds) {
    _min.text = _mm(seconds);
    _sec.text = _ss(seconds);
  }

  void _onFocusChange() {
    if (!_minFocus.hasFocus && !_secFocus.hasFocus) _commit();
  }

  void _commit() {
    if (!mounted) return;
    final m = int.tryParse(_min.text.trim()) ?? 0;
    final s = int.tryParse(_sec.text.trim()) ?? 0;
    final total = m * 60 + s; // 90 seconds becomes 1:30
    if (total < FocusController.minSeconds) {
      showTSnack(context, 'Set at least 1 second.', error: true);
      _show(widget.seconds);
      return;
    }
    final value = total > FocusController.maxSeconds ? FocusController.maxSeconds : total;
    _show(value);
    if (value != widget.seconds) {
      widget.onChanged(value);
      // If the timer refused the change (a session started in the meantime),
      // put the real value back once the screen has rebuilt.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_minFocus.hasFocus && !_secFocus.hasFocus) _show(widget.seconds);
      });
    }
  }

  Widget _field(
    BuildContext context, {
    required TextEditingController controller,
    required FocusNode focusNode,
    required String suffix,
    required int maxLength,
    required TextInputAction action,
  }) {
    final c = context.tc;
    return TextField(
      controller: controller,
      focusNode: focusNode,
      enabled: widget.enabled,
      keyboardType: TextInputType.number,
      textInputAction: action,
      textAlign: TextAlign.center,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(maxLength),
      ],
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      style: txt(context, size: 16, weight: FontWeight.w700),
      decoration: tInput(context).copyWith(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        suffixText: suffix,
        suffixStyle: TextStyle(color: c.muted, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: widget.enabled ? 1 : 0.5,
      child: Row(
        children: [
          IconBadge(icon: widget.icon, color: widget.color, size: 36),
          const SizedBox(width: 10),
          SizedBox(
            width: 52,
            child: Text(widget.label, style: txt(context, size: 14, weight: FontWeight.w700)),
          ),
          Expanded(
            child: _field(
              context,
              controller: _min,
              focusNode: _minFocus,
              suffix: 'min',
              maxLength: 3,
              action: TextInputAction.next,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _field(
              context,
              controller: _sec,
              focusNode: _secFocus,
              suffix: 'sec',
              maxLength: 2,
              action: TextInputAction.done,
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayFocus extends StatefulWidget {
  const _TodayFocus();
  @override
  State<_TodayFocus> createState() => _TodayFocusState();
}

class _TodayFocusState extends State<_TodayFocus> {
  StatsData? _s;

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
    return TCard(
      child: Row(
        children: [
          IconBadge(icon: Icons.local_fire_department_rounded, color: c.orange),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Focused today', style: txt(context, size: 12, color: c.muted)),
                Text(
                  s == null ? '—' : fmtFocus(s.focusToday),
                  style: txt(context, size: 20, weight: FontWeight.w700),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('This week', style: txt(context, size: 12, color: c.muted)),
              Text(
                s == null ? '—' : fmtFocus(s.focusWeek),
                style: txt(context, size: 16, weight: FontWeight.w700, color: c.accent),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
