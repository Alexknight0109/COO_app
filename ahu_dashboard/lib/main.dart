import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'dart:io';
import 'package:provider/provider.dart';
import 'providers/app_provider.dart';
import 'providers/or_lights_provider.dart';
import 'providers/or_phone_provider.dart';
import 'providers/or_session_provider.dart';
import 'providers/theme_provider.dart';
import 'screens/login_screen.dart';
import 'services/app_version.dart';
import 'theme/app_theme.dart';

/// Detect if running on Raspberry Pi for performance optimizations
bool get isRaspberryPi {
  if (!Platform.isLinux) return false;
  try {
    final result = File('/proc/cpuinfo').readAsStringSync();
    return result.contains('Raspberry') || result.contains('BCM');
  } catch (e) {
    return false;
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // RPi Performance: Disable debug painting and checkerboards
  debugPaintSizeEnabled = false;
  debugPaintBaselinesEnabled = false;
  debugPaintLayerBordersEnabled = false;
  debugRepaintRainbowEnabled = false;

  // Enable fullscreen mode on launch
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.immersiveSticky,
    overlays: [], // Hide all system UI overlays
  );

  // Set preferred orientations (optional - can be removed if rotation is needed)
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // Pre-load screen lock state before app starts
  final appProvider = AppProvider();
  await appProvider.loadScreenLockPasscode();
  await appProvider.loadSavedAccount();
  appProvider.startSubmeterLink();
  await AppVersion.load();

  final orSession = OrSessionProvider();
  final orLights = OrLightsProvider();
  final orPhone = OrPhoneProvider();
  await orSession.load();
  await orLights.load();
  await orPhone.load();

  runApp(AhuDashboardApp(
    appProvider: appProvider,
    orSession: orSession,
    orLights: orLights,
    orPhone: orPhone,
  ));
}

/// Custom scroll behavior that:
/// - Hides scrollbars completely (no side scrollbar)
/// - Enables touch scrolling on all devices
/// - Uses bouncing physics for natural touch feel
class TouchFriendlyScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };

  @override
  Widget buildScrollbar(
      BuildContext context, Widget child, ScrollableDetails details) {
    // Return child directly without wrapping in Scrollbar - hides scrollbar completely
    return child;
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    // Use bouncing physics for natural touch feel
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }
}

class AhuDashboardApp extends StatefulWidget {
  final AppProvider appProvider;
  final OrSessionProvider orSession;
  final OrLightsProvider orLights;
  final OrPhoneProvider orPhone;

  const AhuDashboardApp({
    super.key,
    required this.appProvider,
    required this.orSession,
    required this.orLights,
    required this.orPhone,
  });

  @override
  State<AhuDashboardApp> createState() => _AhuDashboardAppState();
}

class _AhuDashboardAppState extends State<AhuDashboardApp>
    with WidgetsBindingObserver {
  bool _sawBackgroundState = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _sawBackgroundState = true;
      return;
    }

    if (state == AppLifecycleState.resumed && _sawBackgroundState) {
      _sawBackgroundState = false;
      widget.appProvider.unlockScreenAfterWake();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // Use pre-loaded provider with lock state already initialized
        ChangeNotifierProvider.value(value: widget.appProvider),
        ChangeNotifierProvider.value(value: widget.orSession),
        ChangeNotifierProvider.value(value: widget.orLights),
        ChangeNotifierProvider.value(value: widget.orPhone),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) {
          return MaterialApp(
            title: 'AHU Control Dashboard',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeProvider.themeMode,
            // Apply global touch-friendly scroll behavior (no scrollbar, touch/drag everywhere)
            scrollBehavior: TouchFriendlyScrollBehavior(),
            home: const LoginScreen(),
          );
        },
      ),
    );
  }
}
