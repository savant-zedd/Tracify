import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/home_screen.dart';
import 'screens/homework_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/reviewer_screen.dart';
import 'screens/schedule_screen.dart';
import 'screens/stats_screen.dart';
import 'services/focus_controller.dart';
import 'services/notification_service.dart';
import 'services/store.dart';
import 'theme/app_theme.dart';
import 'widgets/common.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Media session + notification + lock-screen controls for the Music Hub.
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.tracify.zrix.channel.audio',
    androidNotificationChannelName: 'Music playback',
    androidNotificationIcon: 'drawable/ic_notif',
    androidNotificationOngoing: true,
  );
  await NotificationService.init();
  await Store.migrate();
  await ThemeController.instance.load();
  await FocusController.instance.load();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Tracify',
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeController.instance.mode,
          builder: (context, child) {
            final dark = Theme.of(context).brightness == Brightness.dark;
            final mq = MediaQuery.of(context);
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
                statusBarBrightness: dark ? Brightness.dark : Brightness.light,
                systemNavigationBarColor: context.tc.card,
                systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
              ),
              // Keep layouts intact when the system font size is very large.
              child: MediaQuery(
                data: mq.copyWith(
                  textScaler: mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.25),
                ),
                child: child!,
              ),
            );
          },
          home: const SplashChecker(),
          routes: {
            '/home': (context) => const MainNavigation(),
          },
        );
      },
    );
  }
}

class SplashChecker extends StatefulWidget {
  const SplashChecker({super.key});

  @override
  State<SplashChecker> createState() => _SplashCheckerState();
}

class _SplashCheckerState extends State<SplashChecker> {
  @override
  void initState() {
    super.initState();
    _checkOnboarding();
  }

  Future<void> _checkOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    final bool onboardingCompleted = prefs.getBool('onboarding_completed') ?? false;

    await Future.delayed(const Duration(milliseconds: 800));

    if (!mounted) return;
    if (onboardingCompleted) {
      Navigator.of(context).pushReplacementNamed('/home');
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const OnboardingScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 900),
              tween: Tween<double>(begin: 0, end: 1),
              curve: Curves.easeOutBack,
              builder: (context, value, child) => Transform.scale(
                scale: value.clamp(0.0, 1.2).toDouble(),
                child: Opacity(opacity: value.clamp(0.0, 1.0).toDouble(), child: child),
              ),
              child: const TracifyLogo(size: 112),
            ),
            const SizedBox(height: 28),
            Text('Tracify', style: txt(context, size: 32, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Plan. Focus. Achieve.', style: txt(context, size: 14, color: c.muted)),
            const SizedBox(height: 36),
            SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(strokeWidth: 3, color: c.primary),
            ),
          ],
        ),
      ),
    );
  }
}

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    FocusController.instance.sessionEnds.addListener(_onSessionEnd);
  }

  @override
  void dispose() {
    FocusController.instance.sessionEnds.removeListener(_onSessionEnd);
    super.dispose();
  }

  void _go(int i) => setState(() => _index = i);

  void _onSessionEnd() {
    if (!mounted) return;
    final f = FocusController.instance;
    final wasFocus = f.lastEndedWasFocus;

    // Auto-start is on: the next session is already counting down, so just
    // let the user know instead of blocking the screen with a dialog.
    if (f.running) {
      showTSnack(
        context,
        wasFocus ? '🎉 Work complete — break started' : '✨ Break complete — focus started',
      );
      return;
    }

    // Otherwise wait for the user to confirm before the next session begins.
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.tc.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text(
          wasFocus ? '🎉 Work Complete!' : '✨ Break Complete!',
          textAlign: TextAlign.center,
          style: txt(ctx, size: 20, weight: FontWeight.w700),
        ),
        content: Text(
          wasFocus ? 'Time for a well-deserved break' : 'Ready to focus again?',
          textAlign: TextAlign.center,
          style: txt(ctx, size: 14, color: ctx.tc.muted),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              f.start();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(wasFocus ? 'Start break' : 'Start focus'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: IndexedStack(
                index: _index,
                children: [
                  HomeScreen(onNavigate: _go, active: _index == 0),
                  const HomeworkScreen(),
                  const ScheduleScreen(),
                  const ReviewerScreen(),
                  const StatsScreen(),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) {
            HapticFeedback.selectionClick();
            _go(i);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.task_alt_outlined),
              selectedIcon: Icon(Icons.task_alt_rounded),
              label: 'Tasks',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month_rounded),
              label: 'Schedule',
            ),
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book_rounded),
              label: 'Study',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart_rounded),
              label: 'Stats',
            ),
          ],
        ),
      ),
    );
  }
}
