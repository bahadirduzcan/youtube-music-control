// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Turkish (`tr`).
class AppLocalizationsTr extends AppLocalizations {
  AppLocalizationsTr([String locale = 'tr']) : super(locale);

  @override
  String get nowPlaying => 'Şimdi Çalıyor';

  @override
  String get connectionLost => 'Sunucuya Ulaşılamıyor';

  @override
  String get checkConnection =>
      'Bilgisayarındaki Pear Desktop sunucusunun açık ve aynı Wi-Fi ağında olduğundan emin ol';

  @override
  String get reconnect => 'Yeniden Bağlan';

  @override
  String get connecting => 'Bağlanıyor...';

  @override
  String get settings => 'Ayarlar';

  @override
  String get volume => 'Ses Seviyesi';

  @override
  String get queue => 'Sıra';

  @override
  String get queueEmpty => 'Çalma sırası boş';

  @override
  String get queueError => 'Sıra yüklenemedi';

  @override
  String get retry => 'Tekrar Dene';

  @override
  String get sleepTimer => 'Uyku Zamanlayıcısı';

  @override
  String get sleepTimerActive => 'Süre dolunca müzik otomatik duracak';

  @override
  String get cancelTimer => 'Zamanlayıcıyı İptal Et';

  @override
  String get minutes => 'Dakika';

  @override
  String get start => 'Başlat';

  @override
  String get saveSettings => 'Kaydet ve Bağlan';

  @override
  String get settingsSaved => 'Bağlantı ayarları kaydedildi';

  @override
  String get host => 'Sunucu / IP Adresi';

  @override
  String get port => 'Port';

  @override
  String get authId => 'Auth ID';

  @override
  String get theme => 'Görünüm';

  @override
  String get themeLight => 'Açık';

  @override
  String get themeDark => 'Koyu';

  @override
  String get themeCosmic => 'Kozmik';

  @override
  String get language => 'Dil';

  @override
  String get english => 'English';

  @override
  String get turkish => 'Türkçe';

  @override
  String get search => 'Ara';

  @override
  String get searchHint => 'Şarkı veya sanatçı ara...';

  @override
  String get searchEmpty => 'Sonuç bulunamadı';

  @override
  String get addToQueue => 'Sıraya ekle';

  @override
  String get addedToQueue => 'Sıraya eklendi';

  @override
  String get share => 'Paylaş';

  @override
  String shareText(String title, String artist) {
    return '$title - $artist dinliyorum';
  }

  @override
  String get shareStory => 'Hikaye Kartı Paylaş';

  @override
  String get storyPreview => 'Hikaye Önizleme';

  @override
  String get infoTip =>
      'Aynı Wi-Fi ağındaki Pear Desktop sunucularını otomatik bulabilir veya IP/port bilgisini elle girebilirsin.';

  @override
  String get listeningOn => 'Dinleniyor';

  @override
  String get invalidPort => 'Geçersiz port numarası';

  @override
  String get enterValidHost => 'Geçerli bir IP adresi veya sunucu adı girin';

  @override
  String get enterValidPort => 'Port 1 ile 65535 arasında olmalıdır';

  @override
  String get enterAuthId => 'Auth ID en az 3 karakter olmalıdır';

  @override
  String get rawData => 'Ham Veri';

  @override
  String get upNext => 'Sıradakiler';

  @override
  String get playing => 'Çalınıyor';

  @override
  String get connectionSection => 'Bağlantı';

  @override
  String get scanNetwork => 'Ağda Sunucu Bul';

  @override
  String get scanningNetwork => 'Yerel ağ taranıyor...';

  @override
  String get stopScan => 'Taramayı Durdur';

  @override
  String serversFound(int count) {
    return '$count sunucu bulundu';
  }

  @override
  String get noServersFound => 'Ağda açık Pear Desktop sunucusu bulunamadı';

  @override
  String get tapToConnect => 'Bağlan';

  @override
  String get connected => 'Bağlı';

  @override
  String connectedTo(String address) {
    return '$address adresine bağlanıldı';
  }

  @override
  String autoDiscovered(String address) {
    return 'Sunucu otomatik bulundu: $address';
  }

  @override
  String get testConnection => 'Bağlantıyı Test Et';

  @override
  String get testingConnection => 'Test ediliyor...';

  @override
  String connectionSuccess(int ms) {
    return 'Bağlantı başarılı ($ms ms)';
  }

  @override
  String get connectionFailed => 'Bağlantı başarısız';

  @override
  String get authRequired => 'Auth gerekli';

  @override
  String get ready => 'Hazır';

  @override
  String get mute => 'Sessize Al';

  @override
  String get unmute => 'Sesi Aç';

  @override
  String get shuffle => 'Karıştır';

  @override
  String get failedToPlaySong => 'Şarkı başlatılamadı';

  @override
  String get failedToShare => 'Paylaşım başarısız oldu';

  @override
  String get idleTitle => 'Çalan şarkı yok';

  @override
  String get idleSubtitle =>
      'YouTube Music üzerinden bir şarkı başlat veya buradan ara';

  @override
  String get networkScannerTitle => 'Ağdaki Sunucular';

  @override
  String get networkScannerSubtitle =>
      'Aynı Wi-Fi ağındaki Pear Desktop portlarını (26538, 8877 vb.) tarar';

  @override
  String get customPortHint =>
      'Farklı port taramak için üstteki Port alanına yazabilirsin';

  @override
  String get repeat => 'Tekrar';

  @override
  String get volumeNotSupported =>
      'Sunucu ses değişimini uygulamadı (Pear Desktop sürüm kısıtı olabilir)';

  @override
  String get removedFromQueue => 'Sıradan kaldırıldı';

  @override
  String get homeWidgetTitle => 'Ana Ekran Widget\'ı';

  @override
  String get homeWidgetSubtitle =>
      'Uygulamayı açmadan müziği ana ekrandan kontrol et';

  @override
  String get addHomeWidget => 'Ana Ekrana Ekle';

  @override
  String get refreshWidget => 'Yenile';

  @override
  String get widgetPinUnsupported =>
      'Ana ekranına uzun basıp Widget\'lar bölümünden YT Music Control\'ü ekleyebilirsin';

  @override
  String get widgetRefreshed => 'Widget güncellendi';
}
