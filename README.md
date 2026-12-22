# NotchPoint

MacBook'un çentiğini (notch) küçük bir kontrol merkezine çeviren, menü çubuğunda yaşayan bir macOS uygulaması.
İmleci çentiğe götürünce panel açılır: dosyaların, pano geçmişin, kodlama ajanlarının bildirimleri ve çalan müzik tek yerde.

> SwiftUI ile yazıldı, Dock'ta görünmez (menü çubuğu uygulaması). Açık kaynak, kişisel proje.

---

## Gereksinimler

- **macOS 15 veya üstü** desteklenecek şekilde yazıldı, ama şimdiye kadar **yalnızca macOS 27'de kullanıldı ve denendi.**
  Eski sürümlerde sorun çıkarsa bildirmen yeter.
- Çentikli ekranda en iyi görünür; çentiksiz ekranda üstte ortada küçük bir hap şekli çıkar.
- **Xcode** (derlemek için).
- İsteğe bağlı:
  - **Müzik:** Spotify ve/veya Apple Music. Spotify'da arama, sıraya ekleme, çalma listeleri ve beğenme için
    kendi Spotify geliştirici uygulamanın Client ID'si (adımlar Ayarlar › Müzik'te). Spotify'ın kuralı gereği bunun için
    Spotify Premium gerekir; Premium olmadan da çalma, kapak, sözler ve karıştırma çalışır.
  - **AI:** Claude (Claude Code), Gemini (Antigravity) ya da ChatGPT (Codex) uygulaması.

## Kurulum

1. `NotchPoint.xcodeproj`'u Xcode'da aç, `NotchPoint` şemasını çalıştır (⌘R).
2. Menü çubuğunda NotchPoint simgesi belirir; Ayarlar ve Çıkış oradan.
3. İstersen Ayarlar › Genel › **"Mac açılınca NotchPoint'i başlat"**.

İzinler (her biri ilk gerektiğinde sorulur, sonradan Sistem Ayarları › Gizlilik ve Güvenlik'ten değiştirilir):

| İzin | Ne için |
|---|---|
| Masaüstü / Belgeler / İndirilenler / harici diskler | Dosyalar sekmesinde dosyaları göstermek ve sürüklemek |
| Otomasyon → Spotify / Müzik | Çalan şarkıyı okumak ve kontrol etmek |
| Erişilebilirlik *(isteğe bağlı)* | Ajan uygulamalarına çentikten mesaj yazmak, izin/seçenek düğmelerine basmak |

## Nasıl kullanılır

- **Aç / kapat:** İmleci çentiğe getir; çıkınca kapanır. Sürükleme ya da menü sürerken kapanmaz.
- **Hangi sekmeden açılır:** Panel kapalıyken en son ne olduysa ondan:
  bir dosya indiyse Dosyalar (Son indirilenler), ekran görüntüsü/kaydı aldıysan Dosyalar (Son kullanılanlar),
  bir şey kopyaladıysan Pano (ayara göre), bir ajan bildirimi geldiyse AI, medya tuşlarıyla (F7/F8/F9) şarkı
  değiştirdiysen Müzik. Hiçbiri yoksa son açık sekmeden. Dışarıdan dosya sürükleyince Dosyalar açılır.
- **Klavye:** ⌥ Space → AI, ⌃⌥F → Dosyalar, ⌃⌥V → Pano, ⌃⌥M → Müzik. Sekme çubuğunda ← → gez, ↓ içeri, Esc kapat.
- **Kapalı çentik:** Müzik çalarken iki yana genişler (solda kapak, sağda zıplayan çubuklar). Ajan seni beklerken
  çentik o ajanın renginde yanıp söner.
- **Caffeinate:** Dişlinin yanındaki fincan, Mac'in ve ekranın uyumasını engeller.

---

## Özellikler

### 📁 Dosyalar

- **Solda üç liste:** Son indirilenler, Son kullanılanlar, Klasörler (favori klasörler ve diskler). Başlıkta arama
  (Spotlight). Yeni inen dosyalar ve yeni ekran görüntüleri yeşil noktayla işaretlenir.
- **Desk'ler:** Dosyaları taşımadan, kısayol olarak topladığın kalıcı alanlar. 8'e kadar, renkli; en fazla 2'si yan yana.
  - Listeden ya da Finder'dan desk'e sürükle, desk'ler arasında taşı, dışarı sürükle.
  - Bütün desk'i tek hamlede sürükle, zip'le, çöpe bırakarak dosyayı desk'ten çıkar.
  - Dosyalar kopyalanmaz ve taşınmaz; desk sadece yerlerini hatırlar.
- Tür filtresi, Quick Look (boşluk), klavyeyle gezinme, dosyayı panelden başka uygulamaya sürükleme.

### 📋 Pano

- Kopyaladığın her şeyi saklar: metin, biçimli metin, görsel, görselli metin, bağlantı. 50 öğe / 200 MB.
- **Gizlilik:** Şifre yöneticilerinin gizli işaretlediği kopyalar kaydedilmez; aynı içerik iki kez kaydedilmez.
- **İğne** (20'ye kadar, sınıra sayılmaz) ve isim; iğnelileri sürükleyerek sırala.
- **Filtreler:** Görseller, Metinler, Bağlantılar, İğneliler.
- **Seç:** Birden çok kartı birlikte sürükle ya da sil. Quick Look ile önizle.
- Görseldeki yazıyı oku (OCR), cihaz içinde **çevir**, ayrı pencerede **düzenle**.
- Uzun ve görselli metinler dosya olarak da sürüklenebilir (.txt / .rtf / .rtfd / .png).

### ✨ AI — kodlama ajanları paneli

Claude Code, Gemini (Antigravity) ve Codex'in bildirimleri çentikte kart olarak görünür:

- **İzin istekleri:** İzin ver / Reddet. **Sorular:** seçenekleri çentikten seç. **Bitti:** son cevabı oku.
- Çentikten **mesaj gönder**, çalışan işi **durdur**. Ajanın uygulaması öne gelmez, tam ekrandaysan yerinde kalırsın.
- Kartlarda iğne, isim, filtreler (sürenler, bitenler, ajan ajan); sola kaydırınca kart kalkar.
- Her ajanın kendi ışık rengi (Ayarlar › AI'dan değiştirilir).
- **Bağlantı:** Ayarlar › AI › "Bağla", ajanın kendi hook ayarına NotchPoint'i ekler. Bildirimler izinsiz gelir;
  çentikten yazmak ve düğmelere basmak için Erişilebilirlik izni gerekir (hangi ajan neyi ister, Ayarlar'da yazar).

### 🎵 Müzik

- Spotify ve Apple Music; hangisi çalıyorsa o görünür. Karıştır, önceki, oynat/duraklat, sonraki, tekrarla, beğen
  (Apple Music'te favori yıldızı).
- **Sözler** ([LRCLIB](https://lrclib.net)): zamanlı sözler şarkıyla akar, **satıra tıklayınca şarkı oraya atlar**.
- **Spotify (kendi Client ID'nle):** arama, sıraya ekleme (iki parmakla kaydır), çalma listeleri, albümü baştan çal,
  Spotify'ı öne getirmeden çalma.
- **Görünüm:** Kapağın renginden, yavaşça kayan bir ışık panelin arkasını boyar (istenirse bütün sekmelerde).
  Sekme çubuğundaki Müzik düğmesi müzik çalarken hoparlör zarı gibi titreşir.
  - Ayarlar › Müzik: Hareketli görünüm ve ışığın hızı (Sakin / Orta / Hızlı / **Dinamik**).
  - **Dinamik:** genel hız şarkının temposundan (BPM, Deezer), şarkı içindeki dalgalanma zamanlı sözlerin
    akışından gelir; sözsüz bölümlerde şarkının kendi hızında akar.
- **Pil dostu:** Bütün sürekli animasyonları macOS'un çizim sunucusu çizer (Core Animation); uygulama her karede çalışmaz.

### ⚙️ Ayarlar

- **Genel:** Açılışta başlat, dil, kapak rengini bütün sekmelerde göster, Caffeinate düğmesi.
- **Dosyalar:** Favori klasörler ve sıraları, panel boyutu.
- **Pano:** İmleç gelince Pano'dan açılma (her kopyalamada / 2+ kopyalamada / hiç), çeviri dili, uzun metin sınırı,
  geçmişi temizle.
- **AI:** Ajanları bağla, Erişilebilirlik izni, ışık renkleri.
- **Müzik:** Görünüm ve hız, Spotify bağlantısı.
- Panel boyutu her sekme için Orta veya Büyük (Müzik sabit).

---

## Veriler nerede?

Her şey bu Mac'te, `~/Library/Application Support/NotchPoint/` içinde:

| Dosya / klasör | İçerik |
|---|---|
| `settings.json` | Ayarlar |
| `desks.json` | Desk'ler ve içlerindeki kısayollar |
| `seen-downloads.json` | Görülen indirmeler (yeşil nokta için) |
| `Clipboard/` | Pano geçmişi ve kopyaların dosyaları |
| `Lyrics/`, `BPM/` | İndirilmiş sözler ve tempolar (önbellek) |
| `*-hook.sh`, `agents.sock` | Ajanlardan bildirim almak için |

Spotify girişi macOS Anahtar Zinciri'nde saklanır.

**İnternete çıkan özellikler** (sadece gerekeni gönderir):
- **Sözler:** lrclib.net'e şarkı adı, sanatçı ve süre.
- **Dinamik ışık hızı:** Deezer'a şarkı adı ve sanatçı (sadece Dinamik seçiliyken).
- **Apple Music kapağı** bulunamazsa iTunes aramasına şarkı, sanatçı ve albüm.
- **Spotify:** kapak resimleri ve (bağlıysan) Spotify Web API.
- **Pano:** web'den kopyalanan metindeki görseller indirilir.

## Proje yapısı

```
NotchPoint/
├── App/            Uygulama girişi, menü çubuğu
├── Notch/          Çentik paneli, şekil, sekme çubuğu, açılış sekmesi (LatestEvent), klavye
├── Features/
│   ├── Files/      Dosyalar (Desks/, List/)
│   ├── Clipboard/  Pano (Drag/: macOS 26+ ve 15–25 için toplu sürükleme)
│   ├── Agents/     AI ajan paneli (Claude/, Codex/, Gemini/)
│   ├── Music/      Müzik, sözler, görünüm (Spotify/, AppleMusic/, Deezer/)
│   └── Caffeinate/
├── Settings/       Ayarlar penceresi ve kayıt
└── Shared/         Ortak yardımcılar
```

## Bilinen sınırlamalar

- Hazır derlenmiş `.app` başka bir Mac'e verilirse macOS'un güvenlik kontrolü (Gatekeeper) ilk açılışta uyarır, çünkü
  uygulama Apple'ın ücretli geliştirici imzasını taşımıyor: Sistem Ayarları › Gizlilik ve Güvenlik › "Yine de Aç".
  Kaynaktan Xcode ile derleyince bu uyarı çıkmaz.
- Ajanlar: penceresi Dock'a küçültülmüş ya da gizlenmiş uygulamaya çentikten yazılamaz.
- Sözü LRCLIB'de olmayan şarkılarda sözler çıkmaz; Deezer bazı şarkılarda tempoyu vermez ya da iki katı verir.
- Pano'nun macOS 15–25 için toplu sürükleme yolu henüz gerçek bir eski sürümde denenmedi.
