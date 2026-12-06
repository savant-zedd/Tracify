import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  final TextEditingController _nameController = TextEditingController();
  int _currentPage = 0;
  static const int _lastPage = 3;

  @override
  void dispose() {
    _pageController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _completeOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_completed', true);
    final name = _nameController.text.trim();
    if (name.isNotEmpty) {
      await prefs.setString('user_name', name);
    }
    if (mounted) {
      Navigator.of(context).pushReplacementNamed('/home');
    }
  }

  void _nextPage() {
    HapticFeedback.lightImpact();
    if (_currentPage < _lastPage) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    } else {
      _completeOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
                child: _currentPage < _lastPage
                    ? TextButton(
                        onPressed: () => _pageController.animateToPage(
                          _lastPage,
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                        ),
                        child: const Text('Skip'),
                      )
                    : const SizedBox(height: 48),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (i) => setState(() => _currentPage = i),
                children: [
                  _page(
                    hero: const TracifyLogo(size: 104),
                    title: 'Welcome to Tracify',
                    body: 'Plan your tasks, stay focused and study smarter, all in one place.',
                    extra: Column(
                      children: [
                        _point(Icons.notifications_active_rounded, 'Daily Reminders', 'Never miss a deadline', c.accent),
                        _point(Icons.bar_chart_rounded, 'Progress Tracking', 'See your focus time and streaks', c.blue),
                        _point(Icons.style_rounded, 'Flashcards & Quizzes', 'Turn your reviewers into practice', c.orange),
                      ],
                    ),
                  ),
                  _page(
                    hero: IconBadge(icon: Icons.notifications_active_rounded, color: c.accent, size: 104, filled: true),
                    title: 'Stay On Track',
                    body: 'Tracify sends reminders for every task deadline and class. Allow notifications when asked so nothing slips by.',
                    extra: FilledButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        showTSnack(context, '✓ Notifications are enabled in your phone settings');
                      },
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Got it'),
                    ),
                  ),
                  _page(
                    hero: IconBadge(icon: Icons.touch_app_rounded, color: c.blue, size: 104, filled: true),
                    title: 'How It Works',
                    body: 'Four quick steps to get going.',
                    extra: Column(
                      children: [
                        _point(Icons.add_circle_rounded, 'Tap Add Task', 'Open the Tasks tab', c.accent),
                        _point(Icons.edit_rounded, 'Enter Your Task', 'Write what you need to do', c.blue),
                        _point(Icons.event_rounded, 'Set Deadline', 'Choose date and time', c.orange),
                        _point(Icons.alarm_on_rounded, 'Get Daily Reminders', 'Until the deadline arrives', c.green),
                      ],
                    ),
                  ),
                  _page(
                    hero: IconBadge(icon: Icons.person_rounded, color: c.orange, size: 104, filled: true),
                    title: 'One Last Thing',
                    body: 'What should we call you?',
                    extra: Column(
                      children: [
                        TextField(
                          controller: _nameController,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _completeOnboarding(),
                          style: txt(context, size: 16),
                          decoration: tInput(context, hint: 'Enter your name (optional)', icon: Icons.person_outline_rounded),
                        ),
                        const SizedBox(height: 10),
                        Text('You can change this later in Settings', style: txt(context, size: 12, color: c.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_lastPage + 1, (i) {
                final active = i == _currentPage;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 26 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: active ? c.primary : c.border,
                    borderRadius: BorderRadius.circular(8),
                  ),
                );
              }),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _nextPage,
                  child: Text(_currentPage == _lastPage ? 'Get Started' : 'Next'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _page({required Widget hero, required String title, required String body, required Widget extra}) {
    final c = context.tc;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          children: [
            const SizedBox(height: 12),
            hero,
            const SizedBox(height: 28),
            Text(title, textAlign: TextAlign.center, style: txt(context, size: 26, weight: FontWeight.w700)),
            const SizedBox(height: 10),
            Text(
              body,
              textAlign: TextAlign.center,
              style: txt(context, size: 14, color: c.muted, height: 1.5),
            ),
            const SizedBox(height: 24),
            extra,
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _point(IconData icon, String title, String subtitle, Color color) {
    final c = context.tc;
    return TCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          IconBadge(icon: icon, color: color, size: 42),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: txt(context, size: 14, weight: FontWeight.w700)),
                Text(subtitle, style: txt(context, size: 12, color: c.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
