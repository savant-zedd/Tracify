import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../services/backup_service.dart';
import '../services/notification_service.dart';
import '../services/store.dart';
import '../update/update_dialog.dart';
import '../update/update_service.dart';
import '../theme/app_theme.dart';
import '../widgets/about_popup.dart';
import '../widgets/common.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _keepScreenOn = false;
  bool _busy = false;
  String _name = '';

  @override
  void initState() {
    super.initState();
    UpdateService.instance.init();
    _loadName();
    WakelockPlus.enabled.then((v) {
      if (mounted) setState(() => _keepScreenOn = v);
    });
  }

  Future<void> _loadName() async {
    final n = await Store.getString(Store.kName);
    if (mounted) setState(() => _name = n);
  }

  Future<void> _testNotification() async {
    final testTime = DateTime.now().add(const Duration(seconds: 5));
    if (!mounted) return;
    showTSnack(context, 'Test alarm set for 5 seconds. Lock your screen now!');
    await NotificationService.scheduleNotification(
      id: 999,
      title: '🚨 Tracify Test',
      body: 'Vibration and Wake-up successful!',
      scheduledDate: testTime,
    );
  }

  Future<void> _editName() async {
    final value = await showTSheet<String>(context, (ctx) => _NameSheet(initial: _name));
    if (value == null) return;
    await Store.setString(Store.kName, value.trim());
    await _loadName();
  }

  /// Opens the update dialog in manual mode: it shows "checking", then the
  /// result (new version, up to date, offline, or an error with Try Again).
  Future<void> _checkForUpdates() => showUpdateDialog(context, manual: true);

  Future<void> _export() async {
    setState(() => _busy = true);
    final r = await BackupService.export();
    if (!mounted) return;
    setState(() => _busy = false);
    showTSnack(context, r.message, error: !r.ok && r.message != 'Export cancelled');
  }

  Future<void> _import() async {
    final ok = await confirmDialog(
      context,
      title: 'Restore from backup?',
      message: 'This replaces the tasks, schedule, notes, flashcards and stats currently on this device with the contents of the backup file.',
      confirm: 'Choose file',
      danger: false,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final r = await BackupService.importFromFile();
    if (!mounted) return;
    setState(() => _busy = false);
    await _loadName();
    if (!mounted) return;
    showTSnack(context, r.message, error: !r.ok && r.message != 'Import cancelled');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            _label(context, 'Profile'),
            TCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: IconBadge(icon: Icons.person_rounded, color: c.accent, size: 40),
                title: const Text('Your name'),
                subtitle: Text(_name.isEmpty ? 'Not set' : _name),
                trailing: Icon(Icons.edit_rounded, color: c.muted, size: 20),
                onTap: _editName,
              ),
            ),
            _label(context, 'Appearance'),
            TCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconBadge(icon: Icons.palette_rounded, color: c.orange, size: 40),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Theme', style: txt(context, size: 15, weight: FontWeight.w700)),
                            Text('Saved on this device', style: txt(context, size: 12, color: c.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ListenableBuilder(
                    listenable: ThemeController.instance,
                    builder: (context, _) => SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                          ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                          ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                        ],
                        selected: {ThemeController.instance.mode},
                        onSelectionChanged: (s) => ThemeController.instance.setMode(s.first),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _label(context, 'Reminders & alarms'),
            TCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: IconBadge(icon: Icons.light_mode_rounded, color: c.blue, size: 40),
                    title: const Text('Keep Screen On'),
                    subtitle: const Text('Prevents phone from sleeping while app is open'),
                    value: _keepScreenOn,
                    onChanged: (val) {
                      setState(() => _keepScreenOn = val);
                      val ? WakelockPlus.enable() : WakelockPlus.disable();
                    },
                  ),
                  const Divider(),
                  ListTile(
                    leading: IconBadge(icon: Icons.battery_alert_rounded, color: c.orange, size: 40),
                    title: const Text('Ignore Battery Optimization'),
                    subtitle: const Text('Allow the app to ring even when the phone is idle'),
                    onTap: () => NotificationService.checkBatteryOptimization(context),
                  ),
                  const Divider(),
                  ListTile(
                    leading: IconBadge(icon: Icons.vibration_rounded, color: c.green, size: 40),
                    title: const Text('Test Alarm System'),
                    subtitle: const Text('Fires a notification in 5 seconds'),
                    trailing: FilledButton(
                      onPressed: _testNotification,
                      style: FilledButton.styleFrom(minimumSize: const Size(72, 44)),
                      child: const Text('Run'),
                    ),
                  ),
                ],
              ),
            ),
            _label(context, 'Backup & restore'),
            TCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: IconBadge(icon: Icons.file_upload_rounded, color: c.accent, size: 40),
                    title: const Text('Export backup'),
                    subtitle: const Text('Save everything to a JSON file'),
                    enabled: !_busy,
                    onTap: _export,
                  ),
                  const Divider(),
                  ListTile(
                    leading: IconBadge(icon: Icons.file_download_rounded, color: c.blue, size: 40),
                    title: const Text('Import backup'),
                    subtitle: const Text('Restore from a Tracify JSON file'),
                    enabled: !_busy,
                    onTap: _import,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Text(
                'Backups stay on your device. Reviewer file attachments are saved as references, so the files themselves are not included.',
                style: txt(context, size: 12, color: c.muted, height: 1.4),
              ),
            ),
            _label(context, 'About'),
            TCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const TracifyLogo(size: 40),
                title: const Text('About Tracify'),
                subtitle: ListenableBuilder(
                  listenable: UpdateService.instance,
                  builder: (context, _) => Text(
                    UpdateService.instance.installedName.isEmpty
                        ? 'Plan. Focus. Achieve.'
                        : 'Version ${UpdateService.instance.installedName}',
                  ),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: c.muted),
                onTap: () => showAboutPopup(context),
              ),
            ),
            const SizedBox(height: 12),
            TCard(
              padding: EdgeInsets.zero,
              child: ListenableBuilder(
                listenable: UpdateService.instance,
                builder: (context, _) {
                  final u = UpdateService.instance;
                  final checking = u.status == UpdateStatus.checking;
                  final newer = u.status == UpdateStatus.available && u.release != null;
                  return ListTile(
                    leading: IconBadge(icon: Icons.system_update_rounded, color: c.accent, size: 40),
                    title: const Text('Check for updates'),
                    subtitle: Text(newer
                        ? 'Update available: v${u.release!.versionName}'
                        : (u.installedLabel.isEmpty
                            ? 'See if a newer version is available'
                            : 'Installed ${u.installedLabel}')),
                    trailing: checking
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : Icon(Icons.chevron_right_rounded, color: c.muted),
                    enabled: !checking,
                    onTap: _checkForUpdates,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
      child: Text(
        text.toUpperCase(),
        style: txt(context, size: 12, weight: FontWeight.w700, color: context.tc.muted),
      ),
    );
  }
}

class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.initial});
  final String initial;
  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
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
        Text('What should we call you?', style: txt(context, size: 20, weight: FontWeight.w700)),
        const SizedBox(height: 16),
        TextField(
          controller: _c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.pop(context, v),
          style: txt(context, size: 16),
          decoration: tInput(context, hint: 'Your name'),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.pop(context, _c.text),
            child: const Text('Save'),
          ),
        ),
      ],
    );
  }
}
