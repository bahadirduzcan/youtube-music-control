import 'dart:async';

import 'package:controlapp/data/models/media_status_model.dart';
import 'package:controlapp/data/models/track_model.dart';
import 'package:controlapp/domain/entities/discovered_server.dart';
import 'package:controlapp/domain/entities/media_status.dart';
import 'package:controlapp/l10n/app_localizations.dart';
import 'package:controlapp/presentation/screens/home_screen.dart';
import 'package:controlapp/presentation/screens/settings_screen.dart';
import 'package:controlapp/providers/music_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDiscoveryNotifier extends DiscoveryNotifier {
  _FakeDiscoveryNotifier(super.ref, DiscoveryState initialState) {
    state = initialState;
  }

  @override
  Future<List<DiscoveredServer>> startScan({
    String? preferredHost,
    int? preferredPort,
    String? authId,
    List<int> extraPorts = const [],
    bool autoConnectIfSingle = false,
    bool markAutoAttempted = false,
    bool stopOnFirstFound = false,
  }) async {
    return state.servers;
  }
}

Widget _wrapWithApp({
  required Widget home,
  required List<Override> overrides,
  Locale locale = const Locale('tr'),
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('HomeScreen displays active track, controls, and host pill',
      (WidgetTester tester) async {
    const sampleStatus = MediaStatusModel(
      track: TrackModel(
        title: 'Bohemian Rhapsody',
        artist: 'Queen',
        album: 'A Night at the Opera',
        durationMs: 354000,
      ),
      state: PlaybackState.paused,
      positionMs: 65000,
    );

    await tester.pumpWidget(
      _wrapWithApp(
        home: const HomeScreen(),
        overrides: [
          statusStreamProvider.overrideWith((ref) => Stream.value(sampleStatus)),
          discoveryProvider.overrideWith(
            (ref) => _FakeDiscoveryNotifier(ref, const DiscoveryState()),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bohemian Rhapsody'), findsOneWidget);
    expect(find.text('Queen'), findsOneWidget);
    expect(find.text('192.168.1.48:26538'), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
    expect(find.text('5:54'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.shuffle_rounded), findsOneWidget);
    expect(find.byIcon(Icons.repeat_rounded), findsOneWidget);
  });

  testWidgets('HomeScreen displays idle state when connected with empty track',
      (WidgetTester tester) async {
    const idleStatus = MediaStatusModel(
      track: TrackModel(title: '', artist: '', album: '', durationMs: 0),
      state: PlaybackState.stopped,
      positionMs: 0,
    );

    await tester.pumpWidget(
      _wrapWithApp(
        home: const HomeScreen(),
        overrides: [
          statusStreamProvider.overrideWith((ref) => Stream.value(idleStatus)),
          discoveryProvider.overrideWith(
            (ref) => _FakeDiscoveryNotifier(ref, const DiscoveryState()),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Çalan şarkı yok'), findsOneWidget);
    expect(find.text('Ara'), findsOneWidget);
  });

  testWidgets('SettingsScreen renders Turkish l10n and discovered LAN servers',
      (WidgetTester tester) async {
    const discovered = DiscoveredServer(
      host: '192.168.1.99',
      port: 8877,
      latencyMs: 11,
      currentTrackTitle: 'Daft Punk - Harder Better',
    );

    await tester.pumpWidget(
      _wrapWithApp(
        home: const SettingsScreen(),
        overrides: [
          statusStreamProvider.overrideWith((ref) => const Stream.empty()),
          discoveryProvider.overrideWith(
            (ref) => _FakeDiscoveryNotifier(
              ref,
              const DiscoveryState(
                hasScanned: true,
                servers: [discovered],
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ayarlar'), findsOneWidget);
    expect(find.text('Ağdaki Sunucular'), findsOneWidget);
    expect(find.text('Ağda Sunucu Bul'), findsOneWidget);
    expect(find.text('192.168.1.99:8877'), findsOneWidget);
    expect(find.text('Bağlan'), findsOneWidget);
    expect(find.text('Kaydet ve Bağlan'), findsOneWidget);
    expect(find.text('Bağlantıyı Test Et'), findsOneWidget);

    // Tapping discovered server fills host & port and updates config
    await tester.tap(find.text('192.168.1.99:8877'));
    await tester.pumpAndSettle();

    expect(find.text('192.168.1.99'), findsOneWidget);
    expect(find.text('8877'), findsOneWidget);
  });

  testWidgets(
      'HomeScreen updates elapsed time live on 1s ticks and uses preloaded prefs on frame 1',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'connection_host': '192.168.1.97',
      'connection_port': 26538,
      'connection_auth_id': 'bahadir',
    });
    final preloaded = await SharedPreferences.getInstance();

    final controller = StreamController<MediaStatusModel>();
    addTearDown(controller.close);

    await tester.pumpWidget(
      _wrapWithApp(
        home: const HomeScreen(),
        overrides: [
          preloadedSharedPreferencesProvider.overrideWithValue(preloaded),
          statusStreamProvider.overrideWith((ref) => controller.stream),
          discoveryProvider.overrideWith(
            (ref) => _FakeDiscoveryNotifier(ref, const DiscoveryState()),
          ),
        ],
      ),
    );

    // Frame 1 immediately shows preloaded host in both top bar and loading view
    // (never the fallback default 192.168.1.48)
    expect(find.text('192.168.1.97:26538'), findsNWidgets(2));
    expect(find.text('192.168.1.48:26538'), findsNothing);

    const track = TrackModel(
      title: 'Victory Lap',
      artist: 'Fred again..',
      album: 'USB',
      durationMs: 131000,
      videoId: 'nt6aMDN42lo',
    );
    controller.add(
      const MediaStatusModel(
        track: track,
        state: PlaybackState.playing,
        positionMs: 65000,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Victory Lap'), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
    expect(find.text('2:11'), findsOneWidget);

    // Emit position-only ticks — handled via ValueNotifier without full rebuild
    controller.add(
      const MediaStatusModel(
        track: track,
        state: PlaybackState.playing,
        positionMs: 70000,
      ),
    );
    await tester.pump();

    expect(find.text('1:10'), findsOneWidget);
    expect(find.text('1:05'), findsNothing);
  });
}
