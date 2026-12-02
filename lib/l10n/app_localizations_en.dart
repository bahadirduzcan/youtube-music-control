// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get nowPlaying => 'Now Playing';

  @override
  String get connectionLost => 'Server Unreachable';

  @override
  String get checkConnection =>
      'Make sure Pear Desktop is running on your computer and both devices share the same Wi-Fi';

  @override
  String get reconnect => 'Reconnect';

  @override
  String get connecting => 'Connecting...';

  @override
  String get settings => 'Settings';

  @override
  String get volume => 'Volume';

  @override
  String get queue => 'Queue';

  @override
  String get queueEmpty => 'Queue is empty';

  @override
  String get queueError => 'Failed to load queue';

  @override
  String get retry => 'Retry';

  @override
  String get sleepTimer => 'Sleep Timer';

  @override
  String get sleepTimerActive => 'Playback will pause when timer ends';

  @override
  String get cancelTimer => 'Cancel Timer';

  @override
  String get minutes => 'Minutes';

  @override
  String get start => 'Start';

  @override
  String get saveSettings => 'Save & Connect';

  @override
  String get settingsSaved => 'Connection settings saved';

  @override
  String get host => 'Host / IP Address';

  @override
  String get port => 'Port';

  @override
  String get authId => 'Auth ID';

  @override
  String get theme => 'Appearance';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeCosmic => 'Cosmic';

  @override
  String get language => 'Language';

  @override
  String get english => 'English';

  @override
  String get turkish => 'Türkçe';

  @override
  String get search => 'Search';

  @override
  String get searchHint => 'Search songs or artists...';

  @override
  String get searchEmpty => 'No results found';

  @override
  String get addToQueue => 'Add to queue';

  @override
  String get addedToQueue => 'Added to queue';

  @override
  String get share => 'Share';

  @override
  String shareText(String title, String artist) {
    return 'Listening to $title by $artist';
  }

  @override
  String get shareStory => 'Share Story Card';

  @override
  String get storyPreview => 'Story Preview';

  @override
  String get infoTip =>
      'Auto-discover Pear Desktop servers on your Wi-Fi network, or enter host and port manually.';

  @override
  String get listeningOn => 'Listening on';

  @override
  String get invalidPort => 'Invalid port number';

  @override
  String get enterValidHost => 'Enter a valid IP address or hostname';

  @override
  String get enterValidPort => 'Port must be between 1 and 65535';

  @override
  String get enterAuthId => 'Auth ID must be at least 3 characters';

  @override
  String get rawData => 'Raw Data';

  @override
  String get upNext => 'Up Next';

  @override
  String get playing => 'Playing';

  @override
  String get connectionSection => 'Connection';

  @override
  String get scanNetwork => 'Scan Network';

  @override
  String get scanningNetwork => 'Scanning local network...';

  @override
  String get stopScan => 'Stop Scan';

  @override
  String serversFound(int count) {
    return '$count server(s) found';
  }

  @override
  String get noServersFound => 'No Pear Desktop server found on this network';

  @override
  String get tapToConnect => 'Connect';

  @override
  String get connected => 'Connected';

  @override
  String connectedTo(String address) {
    return 'Connected to $address';
  }

  @override
  String autoDiscovered(String address) {
    return 'Server auto-discovered: $address';
  }

  @override
  String get testConnection => 'Test Connection';

  @override
  String get testingConnection => 'Testing...';

  @override
  String connectionSuccess(int ms) {
    return 'Connected ($ms ms)';
  }

  @override
  String get connectionFailed => 'Connection failed';

  @override
  String get authRequired => 'Auth required';

  @override
  String get ready => 'Ready';

  @override
  String get mute => 'Mute';

  @override
  String get unmute => 'Unmute';

  @override
  String get shuffle => 'Shuffle';

  @override
  String get failedToPlaySong => 'Failed to play song';

  @override
  String get failedToShare => 'Failed to share';

  @override
  String get idleTitle => 'Nothing playing';

  @override
  String get idleSubtitle =>
      'Start a track in YouTube Music or search from here';

  @override
  String get networkScannerTitle => 'Servers on Network';

  @override
  String get networkScannerSubtitle =>
      'Scans your Wi-Fi for Pear Desktop ports (26538, 8877, etc.)';

  @override
  String get customPortHint =>
      'Enter any custom port above to include it in the scan';

  @override
  String get repeat => 'Repeat';

  @override
  String get volumeNotSupported =>
      'Server did not apply volume change (Pear Desktop API limitation)';

  @override
  String get removedFromQueue => 'Removed from queue';

  @override
  String get homeWidgetTitle => 'Home Screen Widget';

  @override
  String get homeWidgetSubtitle =>
      'Control playback right from your Android home screen';

  @override
  String get addHomeWidget => 'Add to Home Screen';

  @override
  String get refreshWidget => 'Refresh';

  @override
  String get widgetPinUnsupported =>
      'Long-press your home screen and add YT Music Control from Widgets';

  @override
  String get widgetRefreshed => 'Widget updated';
}
