import 'package:controlapp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/services/settings_service.dart';
import 'domain/entities/app_theme.dart';
import 'presentation/screens/home_screen.dart';
import 'presentation/utils/theme_config.dart';
import 'providers/music_providers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Run orientation lock and SharedPreferences load in parallel so frame 1
  // already has the user's real host/port, theme, and locale (zero flash and
  // zero wasted connection attempts to the fallback default IP).
  SharedPreferences? preloadedPrefs;
  await Future.wait([
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]),
    () async {
      try {
        preloadedPrefs = await SharedPreferences.getInstance();
      } catch (_) {}
    }(),
  ]);

  runApp(
    ProviderScope(
      overrides: [
        if (preloadedPrefs != null)
          preloadedSharedPreferencesProvider.overrideWithValue(preloadedPrefs),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  @override
  void initState() {
    super.initState();
    // Only async-hydrate if prefs were not preloaded in main() (e.g. widget tests).
    if (ref.read(preloadedSharedPreferencesProvider) == null) {
      _loadPreferences();
    }
  }

  Future<void> _loadPreferences() async {
    try {
      final prefs = await ref.read(sharedPreferencesProvider.future);
      if (!mounted) return;
      final settings = SettingsService(prefs);
      final savedTheme = settings.loadTheme();
      ref.read(themeProvider.notifier).state = savedTheme;
      final savedLocale = settings.loadLocale();
      if (savedLocale != null) {
        ref.read(localeProvider.notifier).state = savedLocale;
      }
    } catch (e) {
      debugPrint('Preferences loading failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentTheme = ref.watch(themeProvider);
    final currentLocale = ref.watch(localeProvider);
    final config = ThemeConfig(currentTheme);
    final isDark = currentTheme != AppTheme.light;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'YT Music Control',
        locale: currentLocale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: config.primaryColor,
            brightness: isDark ? Brightness.dark : Brightness.light,
          ),
          scaffoldBackgroundColor: config.backgroundGradient.first,
          textTheme: GoogleFonts.interTextTheme(
            isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme,
          ),
          useMaterial3: true,
        ),
        home: const HomeScreen(),
      ),
    );
  }
}
