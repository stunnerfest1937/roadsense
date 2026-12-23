import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/theme.dart';
import 'screens/splash_screen.dart';
import 'services/app_settings.dart';
import 'services/recorder.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.instance.load(); // theme + onboarding flag before the first frame
  runApp(RoadSenseApp(recorder: Recorder()));
}

class RoadSenseApp extends StatelessWidget {
  /// Shared so recording survives tab switches and screen changes.
  final Recorder recorder;
  const RoadSenseApp({super.key, required this.recorder});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppSettings.instance,
        builder: (context, _) => MaterialApp(
          title: 'RoadSense Lite',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: AppSettings.instance.themeMode,
          // Default status bar icons for screens without an app bar
          // (onboarding, full-screen maps). Splash and tabs set their own.
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: (Theme.of(context).brightness == Brightness.dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                .copyWith(statusBarColor: Colors.transparent),
            child: child!,
          ),
          home: SplashScreen(recorder: recorder),
        ),
      );
}
