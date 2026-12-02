# YouTube Music Control

> **Android ve iOS cihazınızdan aynı Wi-Fi ağındaki YouTube Music (Pear Desktop) uygulamasını kontrol edin**

| Şimdi Çalıyor | Otomatik Ağ Keşfi | Şarkı Arama | Ayarlar & Bağlantı |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/home.png" alt="Şimdi Çalıyor" width="210" /> | <img src="docs/screenshots/network-discovery.png" alt="Ağdaki Sunucular" width="210" /> | <img src="docs/screenshots/search.png" alt="Şarkı Arama" width="210" /> | <img src="docs/screenshots/settings.png" alt="Ayarlar" width="210" /> |

[Pear Desktop](https://github.com/pear-devs/pear-desktop) (HTTP & WebSocket API destekli YouTube Music masaüstü istemcisi) ile çalışan Flutter tabanlı uzaktan kumanda uygulaması. Telefonunuzdan aynı ağdaki bilgisayarları otomatik bulun, şarkı değiştirin, arama yapın, sırayı yönetin ve hikaye kartı paylaşın.

## Özellikler

- **Otomatik Ağ & Port Keşfi (LAN Discovery)** – Aynı Wi-Fi ağındaki Pear Desktop sunucularını (`26538`, `8877` ve özel portlar) `/doc` OpenAPI parmak iziyle otomatik bulur; kayıtlı IP değiştiğinde otomatik tarayıp bağlanır
- **Çalma Kontrolleri** – Oynat, duraklat, ileri, geri, `-10s`/`+10s`, karıştır (shuffle), tekrar modu (`NONE` / `ALL` / `ONE`)
- **Etkileşimli Dalga Formu Çubuğu** – Sürükleme önizlemeli waveform ilerleme çubuğu ve hassas zaman atlama (`seek-to`)
- **Canlı WebSocket Senkronizasyonu** – `/api/v1/ws?token=...` üzerinden anlık şarkı, süre, ses, tekrar ve karıştırma durumu
- **Şarkı Arama** – Debounce destekli arama, oynatılabilir parça filtreleme, doğrudan çalma ve sıraya ekleme
- **Sıra Yönetimi** – Çalma sırasını görüntüleme, sıradan parça seçme ve kaldırma (`DELETE /api/v1/queue/{index}`)
- **Ses Kontrolü & Beğen/Beğenme** – Sunucudan gerçek ses/mute/beğeni durumu okuma ve doğrulamalı ses ayarı
- **Uyku Zamanlayıcısı** – Belirlenen süre sonunda müziği otomatik durdurma
- **Hikaye Kartı Paylaşımı** – Dinlenen şarkıyı 9:16 görsel kart olarak paylaşma
- **Studio Temalar & Çoklu Dil** – Yüksek kontrastlı Koyu, Açık ve Kozmik temalar + tam Türkçe / İngilizce desteği

## Mimari

Proje **Clean Architecture** yaklaşımıyla yapılandırılmıştır:

```
lib/
├── main.dart
├── data/
│   ├── models/                      # JSON serileştirme modelleri
│   │   ├── track_model.dart
│   │   └── media_status_model.dart
│   └── services/
│       ├── music_api_service.dart       # HTTP/WebSocket API istemcisi
│       ├── network_discovery_service.dart # LAN alt ağ & port tarayıcısı
│       └── settings_service.dart        # SharedPreferences yönetimi
├── domain/
│   └── entities/                    # Saf domain nesneleri
│       ├── track.dart
│       ├── media_status.dart
│       ├── connection_config.dart
│       ├── discovered_server.dart
│       └── app_theme.dart
├── presentation/
│   ├── screens/
│   │   ├── home_screen.dart             # Ana çalma ekranı
│   │   ├── search_screen.dart           # Şarkı arama
│   │   ├── queue_screen.dart            # Çalma sırası
│   │   ├── settings_screen.dart         # Bağlantı, ağ tarama ve ayarlar
│   │   └── story_preview_screen.dart    # Hikaye kartı önizleme
│   ├── widgets/
│   │   ├── animated_gradient_background.dart
│   │   ├── network_scanner_sheet.dart   # Ağdaki sunucular alt sayfası
│   │   └── waveform_progress_bar.dart   # Sürükleme önizlemeli scrubber
│   └── utils/
│       ├── theme_config.dart
│       ├── share_helper.dart
│       └── validators.dart
└── providers/
    └── music_providers.dart         # Riverpod state yönetimi
```

## Kurulum

### Gereksinimler

- **Flutter** SDK 3.6.0+
- **Android** 8.0+ veya **iOS** cihaz
- **[Pear Desktop](https://github.com/pear-devs/pear-desktop)** bilgisayarınızda kurulu ve **API Server** eklentisi etkin
- Her iki cihaz **aynı Wi-Fi ağında**

### 1. Pear Desktop API Server Ayarı

1. [Pear Desktop](https://github.com/pear-devs/pear-desktop) uygulamasını başlatın ve **API Server** eklentisini açın
2. Varsayılan API portu **`26538`**'dir (API şeması: `http://127.0.0.1:26538/swagger`)
3. Aynı ağdaki telefonun erişebilmesi için host ayarının yerel ağa (`0.0.0.0`) açık olduğundan emin olun

### 2. Flutter Uygulamasını Çalıştırın

```bash
flutter pub get
flutter run
```

Uygulama ilk açıldığında aynı Wi-Fi ağındaki Pear Desktop sunucusunu otomatik arayıp bağlanır; isterseniz üstteki bağlantı çubuğundan veya **Ayarlar → Ağdaki Sunucular** bölümünden sunucu seçebilir ya da IP/port/Auth ID bilgilerini elle test edip kaydedebilirsiniz.

## Kullanılan Pear Desktop API Uçları

| Endpoint | Yöntem | Açıklama |
|---|---|---|
| `/doc` | GET | OpenAPI 3.1.0 şeması (LAN keşif parmak izi) |
| `/auth/{id}` | POST | JWT erişim token'ı alma |
| `/api/v1/song` | GET | Anlık şarkı ve çalma durumu |
| `/api/v1/play`, `/pause`, `/next`, `/previous` | POST | Temel çalma kontrolleri |
| `/api/v1/seek-to`, `/go-forward`, `/go-back` | POST | Süre atlama |
| `/api/v1/volume`, `/toggle-mute` | GET / POST | Ses seviyesi ve sessize alma |
| `/api/v1/like-state`, `/like`, `/dislike` | GET / POST | Beğeni durumu |
| `/api/v1/shuffle` | GET / POST | Karıştırma durumu |
| `/api/v1/repeat-mode`, `/switch-repeat` | GET / POST | Tekrar modu (`NONE` / `ALL` / `ONE`) |
| `/api/v1/search` | POST | Şarkı arama |
| `/api/v1/queue`, `/api/v1/queue/{index}` | GET / POST / PATCH / DELETE | Sıra listeleme, ekleme, geçiş ve silme |
| `/api/v1/ws?token={jwt}` | WS | Gerçek zamanlı `PLAYER_INFO` ve durum akışı |

## Lisans

MIT
