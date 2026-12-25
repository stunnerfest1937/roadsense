import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../config.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../services/app_settings.dart';
import '../services/device_settings.dart';
import '../services/journey_store.dart';
import '../services/road_api.dart';
import '../services/uploader.dart';
import '../widgets/buttons.dart';
import '../widgets/cards.dart';
import '../widgets/feedback.dart';
import 'history_screen.dart';
import 'info_screens.dart';
import 'onboarding_screen.dart';

/// Profile, permissions, data sync and app information.
class ProfileScreen extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  const ProfileScreen({super.key, required this.onNavigate});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with WidgetsBindingObserver {
  LocationPermission? _location;
  bool? _gpsOn;
  bool? _notifications;
  bool? _battery;
  bool? _serverOk;
  ServerStats? _stats;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // re-check after the user returns from Android settings
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAll();
  }

  Future<void> _checkAll() async {
    final results = await Future.wait<Object?>([
      Geolocator.checkPermission().then<Object?>((v) => v, onError: (_) => null),
      Geolocator.isLocationServiceEnabled().then<Object?>((v) => v, onError: (_) => null),
      DeviceSettings.notificationsEnabled(),
      DeviceSettings.batteryUnrestricted(),
      RoadApi().health(),
      RoadApi().stats().then<Object?>((v) => v, onError: (_) => null),
    ]);
    if (!mounted) return;
    setState(() {
      _location = results[0] as LocationPermission?;
      _gpsOn = results[1] as bool?;
      _notifications = results[2] as bool?;
      _battery = results[3] as bool?;
      _serverOk = results[4] as bool?;
      _stats = results[5] as ServerStats?;
    });
  }

  Future<void> _upload() async {
    setState(() => _uploading = true);
    final msg = await Uploader.uploadAll();
    if (!mounted) return;
    setState(() => _uploading = false);
    showAppSnack(context, msg, error: !msg.startsWith('Uploaded') && !msg.startsWith('Nothing'));
    _checkAll();
  }

  Future<void> _locationTap() async {
    if (_gpsOn == false) {
      await Geolocator.openLocationSettings();
    } else if (_location == LocationPermission.denied) {
      await Geolocator.requestPermission();
      _checkAll();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  Future<void> _notificationsTap() async {
    if (_notifications == true || !await DeviceSettings.requestNotifications()) {
      await DeviceSettings.openNotificationSettings();
    }
    Future.delayed(const Duration(seconds: 2), _checkAll);
  }

  void _push(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (c) => page));

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([AppSettings.instance, JourneyStore.instance]),
          builder: (context, _) {
            final s = AppSettings.instance;
            final store = JourneyStore.instance;
            return RefreshIndicator(
              onRefresh: _checkAll,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(AppSpace.page, AppSpace.md, AppSpace.page, AppSpace.xl),
                children: [
                  Text('Profile', style: context.text.headlineSmall),
                  const SizedBox(height: AppSpace.lg),
                  _profileCard(context, s, store),
                  _group(context, 'Account', [
                    _tile(Icons.badge_outlined, AppColors.primary, 'Display name',
                        s.displayName.isEmpty ? 'Not set (shown only on this phone)' : s.displayName, _editName),
                    _tile(Icons.history_rounded, AppColors.secondary, 'Journey history',
                        '${plural(store.totalJourneys, 'journey')} on this phone', () => _push(const HistoryScreen())),
                  ]),
                  _group(context, 'Preferences', [
                    _tile(Icons.palette_outlined, AppColors.accent, 'Theme', _themeLabel(s.themeMode), _pickTheme),
                  ]),
                  _group(context, 'Bump detection', [
                    _tile(Icons.auto_awesome_outlined, AppColors.secondary, 'Automatic sorting',
                        "Small bump or strong impact, compared with your vehicle's normal shake", null),
                    _tile(Icons.label_outline, AppColors.primary, 'Training mode',
                        'Buttons to label bumps by hand while recording, for training a model',
                        () => s.setTrainingMode(!s.trainingMode),
                        trailing: Switch(value: s.trainingMode, onChanged: s.setTrainingMode)),
                  ]),
                  _group(context, 'Permissions', [
                    _tile(Icons.location_on_outlined, AppColors.primary, 'Location', _locationLabel(), _locationTap,
                        status: _locationOk()),
                    _tile(
                        Icons.notifications_none_rounded,
                        AppColors.warning,
                        'Notifications',
                        _notifications == null
                            ? 'Checking…'
                            : (_notifications! ? 'Allowed' : 'Off: the recording notice is hidden'),
                        _notificationsTap,
                        status: _notifications),
                    _tile(
                        Icons.battery_saver_outlined,
                        AppColors.success,
                        'Battery',
                        _battery == null
                            ? 'Checking…'
                            : (_battery! ? 'Unrestricted' : 'Optimised: may stop background recording'),
                        DeviceSettings.openAppSettings,
                        status: _battery),
                  ]),
                  _group(context, 'Data & sync', [
                    _tile(Icons.dns_outlined, AppColors.secondary, 'Server', s.serverUrl, _editServer,
                        status: _serverOk, statusText: _serverOk == null ? null : (_serverOk! ? 'Online' : 'Offline')),
                    _tile(
                      Icons.cloud_upload_outlined,
                      AppColors.primary,
                      'Waiting to upload',
                      store.pendingJourneys == 0
                          ? 'Everything is uploaded'
                          : '${plural(store.pendingJourneys, 'journey')} · ${store.pendingReadings} readings',
                      null,
                      trailing: _uploading
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                          : store.pendingJourneys == 0
                              ? const Icon(Icons.check_circle, color: AppColors.success)
                              : TextButton(onPressed: _upload, child: const Text('Upload')),
                    ),
                    _tile(Icons.groups_outlined, AppColors.accent, 'Community totals', _statsLabel(), null),
                    _tile(Icons.schedule_rounded, AppColors.noData, 'Last upload',
                        s.lastUploadAt == null ? 'Never' : timeAgo(s.lastUploadAt!), null),
                  ]),
                  _group(context, 'Support', [
                    _tile(Icons.help_outline_rounded, AppColors.primary, 'Help & support', 'Answers to common problems',
                        () => _push(const HelpScreen())),
                    _tile(Icons.privacy_tip_outlined, AppColors.success, 'Privacy policy', 'What is collected and why',
                        () => _push(const PrivacyScreen())),
                    _tile(Icons.info_outline_rounded, AppColors.secondary, 'About RoadSense Lite',
                        'Version $kAppVersion', () => _push(const AboutScreen())),
                    _tile(Icons.slideshow_outlined, AppColors.accent, 'Show introduction again', null,
                        () => _push(OnboardingScreen(onDone: () => Navigator.of(context).pop()))),
                  ]),
                ],
              ),
            );
          },
        ),
      );

  String _statsLabel() {
    final st = _stats;
    if (st == null) return 'Unavailable while the server is offline';
    return '${plural(st.journeys, 'journey')} · ${plural(st.bumps, 'bump')} · '
        '${plural(st.cellsRated, 'rated road segment')}';
  }

  Widget _profileCard(BuildContext context, AppSettings s, JourneyStore store) {
    final name = s.displayName;
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg + 4),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadows.glow(AppColors.primary),
      ),
      child: Column(children: [
        Row(children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.5), width: 3),
            ),
            alignment: Alignment.center,
            child: name.isEmpty
                ? const Icon(Icons.person_rounded, color: AppColors.primary, size: 34)
                : Text(name.characters.first.toUpperCase(),
                    style: const TextStyle(color: AppColors.primary, fontSize: 28, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: AppSpace.lg),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name.isEmpty ? 'Road contributor' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                store.firstJourney == null
                    ? 'Anonymous · no account needed'
                    : 'Anonymous · contributing since ${formatDate(store.firstJourney!)}',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: AppSpace.lg),
        Row(children: [
          _stat('${store.totalJourneys}', 'Journeys'),
          _stat(formatDistance(store.totalDistanceM), 'Distance'),
          _stat('${store.totalBumps}', 'Bumps'),
        ]),
      ]),
    );
  }

  Widget _stat(String value, String label) => Expanded(
        child: Column(children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
        ]),
      );

  Widget _group(BuildContext context, String title, List<Widget> tiles) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
            child: Column(children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const Divider(indent: 68, height: 1),
                tiles[i],
              ],
            ]),
          ),
        ],
      );

  Widget _tile(IconData icon, Color color, String title, String? subtitle, VoidCallback? onTap,
      {bool? status, String? statusText, Widget? trailing}) {
    Widget? end = trailing;
    if (end == null && status != null) {
      end = StatusPill(
        label: statusText ?? (status ? 'OK' : 'Fix'),
        color: status ? AppColors.success : AppColors.warning,
        icon: status ? Icons.check_rounded : Icons.error_outline,
      );
    }
    end ??= onTap == null ? null : Icon(Icons.chevron_right_rounded, color: context.palette.textSecondary);
    return ListTile(
      leading: IconBadge(icon: icon, color: color, size: 40),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: end,
      onTap: onTap,
    );
  }

  String _themeLabel(ThemeMode m) => switch (m) {
        ThemeMode.light => 'Light',
        ThemeMode.dark => 'Dark',
        ThemeMode.system => 'Same as phone',
      };

  bool? _locationOk() {
    if (_location == null || _gpsOn == null) return null;
    return _gpsOn! && (_location == LocationPermission.always || _location == LocationPermission.whileInUse);
  }

  String _locationLabel() {
    if (_gpsOn == false) return 'Location is turned off on this phone';
    return switch (_location) {
      null => 'Checking…',
      LocationPermission.always => 'Allowed all the time',
      LocationPermission.whileInUse => 'Allowed while using the app',
      LocationPermission.denied => 'Not allowed yet',
      LocationPermission.deniedForever => 'Blocked: open settings to allow',
      LocationPermission.unableToDetermine => 'Unknown',
    };
  }

  Future<void> _pickTheme() async {
    final s = AppSettings.instance;
    await showAppSheet<void>(
      context,
      (c) => Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Theme', style: c.text.titleLarge),
          const SizedBox(height: AppSpace.lg),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
              ButtonSegment(value: ThemeMode.system, label: Text('Phone'), icon: Icon(Icons.phone_android_outlined)),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) {
              s.setThemeMode(v.first);
              Navigator.pop(c);
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _editName() async {
    final controller = TextEditingController(text: AppSettings.instance.displayName);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Display name'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Used for the greeting on Home. It stays on this phone and is never uploaded.', style: c.text.bodySmall),
          const SizedBox(height: AppSpace.md),
          TextField(
            controller: controller,
            autofocus: true,
            maxLength: 30,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Your name'),
            onSubmitted: (v) => Navigator.pop(c, v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (name != null) await AppSettings.instance.setDisplayName(name);
  }

  Future<void> _editServer() async {
    final saved = await showAppSheet<bool>(context, (c) => const _ServerSheet());
    if (saved == true) _checkAll();
  }
}

/// Edit and test the backend address.
class _ServerSheet extends StatefulWidget {
  const _ServerSheet();
  @override
  State<_ServerSheet> createState() => _ServerSheetState();
}

class _ServerSheetState extends State<_ServerSheet> {
  late final _text = TextEditingController(text: AppSettings.instance.serverUrl);
  bool _testing = false;
  bool? _ok;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<bool> _test() async {
    setState(() {
      _testing = true;
      _ok = null;
    });
    final ok = await RoadApi().health(AppSettings.normalizeUrl(_text.text));
    if (mounted) {
      setState(() {
        _testing = false;
        _ok = ok;
      });
    }
    return ok;
  }

  Future<void> _save() async {
    await AppSettings.instance.setServerUrl(_text.text);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xl + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Server address', style: context.text.titleLarge),
          const SizedBox(height: 4),
          Text(
              "Your laptop's Wi-Fi IP address and port 8000, e.g. http://192.168.1.7:8000. "
              'On a Mac: ipconfig getifaddr en0. On Windows: ipconfig.',
              style: context.text.bodySmall),
          const SizedBox(height: AppSpace.lg),
          TextField(
            controller: _text,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Server URL',
              prefixIcon: const Icon(Icons.dns_outlined),
              suffixIcon: _ok == null
                  ? null
                  : Icon(_ok! ? Icons.check_circle : Icons.error_outline,
                      color: _ok! ? AppColors.success : AppColors.danger),
            ),
            onChanged: (_) => setState(() => _ok = null),
          ),
          if (_ok == false) ...[
            const SizedBox(height: AppSpace.sm),
            const ErrorState(message: 'No RoadSense server answered at this address.'),
          ],
          const SizedBox(height: AppSpace.lg),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _testing ? null : _test,
                child: _testing
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : const Text('Test'),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(child: GradientButton(label: 'Save', height: 52, onPressed: _save)),
          ]),
          TextButton(
            onPressed: () => setState(() => _text.text = kBaseUrl),
            child: const Text('Reset to default'),
          ),
        ]),
      );
}
