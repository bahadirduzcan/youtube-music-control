import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_tr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('tr')
  ];

  /// No description provided for @nowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now Playing'**
  String get nowPlaying;

  /// No description provided for @connectionLost.
  ///
  /// In en, this message translates to:
  /// **'Server Unreachable'**
  String get connectionLost;

  /// No description provided for @checkConnection.
  ///
  /// In en, this message translates to:
  /// **'Make sure Pear Desktop is running on your computer and both devices share the same Wi-Fi'**
  String get checkConnection;

  /// No description provided for @reconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect'**
  String get reconnect;

  /// No description provided for @connecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get connecting;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @volume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get volume;

  /// No description provided for @queue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get queue;

  /// No description provided for @queueEmpty.
  ///
  /// In en, this message translates to:
  /// **'Queue is empty'**
  String get queueEmpty;

  /// No description provided for @queueError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load queue'**
  String get queueError;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @sleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep Timer'**
  String get sleepTimer;

  /// No description provided for @sleepTimerActive.
  ///
  /// In en, this message translates to:
  /// **'Playback will pause when timer ends'**
  String get sleepTimerActive;

  /// No description provided for @cancelTimer.
  ///
  /// In en, this message translates to:
  /// **'Cancel Timer'**
  String get cancelTimer;

  /// No description provided for @minutes.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get minutes;

  /// No description provided for @start.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get start;

  /// No description provided for @saveSettings.
  ///
  /// In en, this message translates to:
  /// **'Save & Connect'**
  String get saveSettings;

  /// No description provided for @settingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Connection settings saved'**
  String get settingsSaved;

  /// No description provided for @host.
  ///
  /// In en, this message translates to:
  /// **'Host / IP Address'**
  String get host;

  /// No description provided for @port.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get port;

  /// No description provided for @authId.
  ///
  /// In en, this message translates to:
  /// **'Auth ID'**
  String get authId;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get theme;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeCosmic.
  ///
  /// In en, this message translates to:
  /// **'Cosmic'**
  String get themeCosmic;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @english.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get english;

  /// No description provided for @turkish.
  ///
  /// In en, this message translates to:
  /// **'Türkçe'**
  String get turkish;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search songs or artists...'**
  String get searchHint;

  /// No description provided for @searchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get searchEmpty;

  /// No description provided for @addToQueue.
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get addToQueue;

  /// No description provided for @addedToQueue.
  ///
  /// In en, this message translates to:
  /// **'Added to queue'**
  String get addedToQueue;

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @shareText.
  ///
  /// In en, this message translates to:
  /// **'Listening to {title} by {artist}'**
  String shareText(String title, String artist);

  /// No description provided for @shareStory.
  ///
  /// In en, this message translates to:
  /// **'Share Story Card'**
  String get shareStory;

  /// No description provided for @storyPreview.
  ///
  /// In en, this message translates to:
  /// **'Story Preview'**
  String get storyPreview;

  /// No description provided for @infoTip.
  ///
  /// In en, this message translates to:
  /// **'Auto-discover Pear Desktop servers on your Wi-Fi network, or enter host and port manually.'**
  String get infoTip;

  /// No description provided for @listeningOn.
  ///
  /// In en, this message translates to:
  /// **'Listening on'**
  String get listeningOn;

  /// No description provided for @invalidPort.
  ///
  /// In en, this message translates to:
  /// **'Invalid port number'**
  String get invalidPort;

  /// No description provided for @enterValidHost.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid IP address or hostname'**
  String get enterValidHost;

  /// No description provided for @enterValidPort.
  ///
  /// In en, this message translates to:
  /// **'Port must be between 1 and 65535'**
  String get enterValidPort;

  /// No description provided for @enterAuthId.
  ///
  /// In en, this message translates to:
  /// **'Auth ID must be at least 3 characters'**
  String get enterAuthId;

  /// No description provided for @rawData.
  ///
  /// In en, this message translates to:
  /// **'Raw Data'**
  String get rawData;

  /// No description provided for @upNext.
  ///
  /// In en, this message translates to:
  /// **'Up Next'**
  String get upNext;

  /// No description provided for @playing.
  ///
  /// In en, this message translates to:
  /// **'Playing'**
  String get playing;

  /// No description provided for @connectionSection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get connectionSection;

  /// No description provided for @scanNetwork.
  ///
  /// In en, this message translates to:
  /// **'Scan Network'**
  String get scanNetwork;

  /// No description provided for @scanningNetwork.
  ///
  /// In en, this message translates to:
  /// **'Scanning local network...'**
  String get scanningNetwork;

  /// No description provided for @stopScan.
  ///
  /// In en, this message translates to:
  /// **'Stop Scan'**
  String get stopScan;

  /// No description provided for @serversFound.
  ///
  /// In en, this message translates to:
  /// **'{count} server(s) found'**
  String serversFound(int count);

  /// No description provided for @noServersFound.
  ///
  /// In en, this message translates to:
  /// **'No Pear Desktop server found on this network'**
  String get noServersFound;

  /// No description provided for @tapToConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get tapToConnect;

  /// No description provided for @connected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get connected;

  /// No description provided for @connectedTo.
  ///
  /// In en, this message translates to:
  /// **'Connected to {address}'**
  String connectedTo(String address);

  /// No description provided for @autoDiscovered.
  ///
  /// In en, this message translates to:
  /// **'Server auto-discovered: {address}'**
  String autoDiscovered(String address);

  /// No description provided for @testConnection.
  ///
  /// In en, this message translates to:
  /// **'Test Connection'**
  String get testConnection;

  /// No description provided for @testingConnection.
  ///
  /// In en, this message translates to:
  /// **'Testing...'**
  String get testingConnection;

  /// No description provided for @connectionSuccess.
  ///
  /// In en, this message translates to:
  /// **'Connected ({ms} ms)'**
  String connectionSuccess(int ms);

  /// No description provided for @connectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Connection failed'**
  String get connectionFailed;

  /// No description provided for @authRequired.
  ///
  /// In en, this message translates to:
  /// **'Auth required'**
  String get authRequired;

  /// No description provided for @ready.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get ready;

  /// No description provided for @mute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get mute;

  /// No description provided for @unmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get unmute;

  /// No description provided for @shuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get shuffle;

  /// No description provided for @failedToPlaySong.
  ///
  /// In en, this message translates to:
  /// **'Failed to play song'**
  String get failedToPlaySong;

  /// No description provided for @failedToShare.
  ///
  /// In en, this message translates to:
  /// **'Failed to share'**
  String get failedToShare;

  /// No description provided for @idleTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing playing'**
  String get idleTitle;

  /// No description provided for @idleSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Start a track in YouTube Music or search from here'**
  String get idleSubtitle;

  /// No description provided for @networkScannerTitle.
  ///
  /// In en, this message translates to:
  /// **'Servers on Network'**
  String get networkScannerTitle;

  /// No description provided for @networkScannerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Scans your Wi-Fi for Pear Desktop ports (26538, 8877, etc.)'**
  String get networkScannerSubtitle;

  /// No description provided for @customPortHint.
  ///
  /// In en, this message translates to:
  /// **'Enter any custom port above to include it in the scan'**
  String get customPortHint;

  /// No description provided for @repeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get repeat;

  /// No description provided for @volumeNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Server did not apply volume change (Pear Desktop API limitation)'**
  String get volumeNotSupported;

  /// No description provided for @removedFromQueue.
  ///
  /// In en, this message translates to:
  /// **'Removed from queue'**
  String get removedFromQueue;

  /// No description provided for @homeWidgetTitle.
  ///
  /// In en, this message translates to:
  /// **'Home Screen Widget'**
  String get homeWidgetTitle;

  /// No description provided for @homeWidgetSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Control playback right from your Android home screen'**
  String get homeWidgetSubtitle;

  /// No description provided for @addHomeWidget.
  ///
  /// In en, this message translates to:
  /// **'Add to Home Screen'**
  String get addHomeWidget;

  /// No description provided for @refreshWidget.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refreshWidget;

  /// No description provided for @widgetPinUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Long-press your home screen and add YT Music Control from Widgets'**
  String get widgetPinUnsupported;

  /// No description provided for @widgetRefreshed.
  ///
  /// In en, this message translates to:
  /// **'Widget updated'**
  String get widgetRefreshed;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'tr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'tr':
      return AppLocalizationsTr();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
