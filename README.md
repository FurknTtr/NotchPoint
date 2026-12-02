# NotchPoint

MacBook'un çentiğini (notch) küçük bir kontrol merkezine çeviren, menü çubuğunda yaşayan bir macOS uygulaması.
İmleci çentiğe götürünce panel açılır; dosyalar, pano geçmişi, AI ve çalan müzik tek yerde.

> Kişisel proje. SwiftUI ile yazıldı, Dock'ta görünmez (menü çubuğu uygulaması).

---

## Gereksinimler

- macOS 27 veya üstü, Apple Silicon Mac
- Çentikli ekranda en iyi görünür; çentiksiz ekranlarda üstte ortada küçük bir hap şekli çıkar
- Xcode (derlemek için)
- İsteğe bağlı:
  - **AI sekmesi** için [Claude Code CLI](https://docs.claude.com/en/docs/claude-code) (`claude`) ve/veya Google Antigravity CLI (`agy`). İkisi de kendi hesabınla giriş yapmış olmalı.
  - **Müzik sekmesi** için Spotify veya Apple Music

## Kurulum

1. `NotchPoint.xcodeproj` dosyasını Xcode'da aç.
2. `NotchPoint` şemasını seçip çalıştır (⌘R).
3. Menü çubuğunda NotchPoint simgesi belirir. Ayarlar ve Çıkış oradan açılır.

İlk kullanımda macOS bazı izinler ister:

| İzin | Ne zaman | Neden |
|---|---|---|
| Masaüstü / Belgeler / İndirilenler / harici diskler | Dosyalar sekmesi ilk açıldığında | Dosyaları göstermek ve sürüklemek için |
| Otomasyon → Spotify / Müzik | İlk müzik komutunda | Çalan şarkıyı okumak ve kontrol etmek için |

İzni sonradan değiştirmek için: Sistem Ayarları › Gizlilik ve Güvenlik.

## Nasıl kullanılır

- **Aç:** İmleci çentiğin üzerine getir. Panel kısa bir gecikmeyle açılır.
- **Kapat:** İmleci panelden çıkar. Sürükleme ya da menü sürerken panel kapanmaz.
- **Klavyeyle aç:** **⌥ Space** paneli AI sekmesiyle açar ve soru kutusuna odaklanır. **Esc** kapatır.
- **Sekmeler:** Çentiğin iki yanında durur: Dosyalar, Pano, AI, Müzik. Sağ üstteki dişli Ayarlar'ı açar.
- **Kapalıyken:** Müzik çalıyorsa çentik iki yana hafifçe genişler. Solda küçük albüm kapağı, sağda zıplayan çubuklar görünür.

---

## Özellikler

### 📁 Dosyalar

- Seçtiğin klasörü (varsayılan İndirilenler) ızgara halinde, küçük resimleriyle gösterir. Klasör değişince liste kendiliğinden yenilenir.
- **Konum menüsü:** Macintosh HD, favori klasörler ve bağlı diskler arasında geçiş. Favoriler Ayarlar'dan düzenlenir.
- **Arama:** Spotlight ile bütün Mac'te ya da sadece bulunduğun klasörde ara.
- **"Son" şeridi:** İnternetten son indirdiğin dosyalar.
- **Desk'ler:** Dosyaları taşımadan kısayol olarak topladığın sanal klasörler.
  - En fazla 2 tane olabilir, yan yana açılabilir.
  - Dosyaları desk'ler arasında taşıyabilir, dışarıdan içeri bırakabilir, içinden dışarı sürükleyebilirsin.
  - Görünüm modu seçilebilir.
- **Sürükle-bırak:** Dosyayı panelden doğrudan Finder'a, Mail'e ya da başka bir uygulamaya sürükle.
- **Klavyeyle gezinme** ve hızlı önizleme.
- **Sağ tık › AI'a sor:** Dosyayı AI'a soru olarak ekler.

### 📋 Pano

- Kopyaladığın her şeyi saklar: metin, biçimli metin, görsel, görselli metin. En fazla 50 öğe.
- **Gizlilik:** Şifre yöneticilerinin gizli ya da geçici olarak işaretlediği kopyaları kaydetmez. Aynı içerik iki kez kaydedilmez.
- Biçimli metinde biçim korunur. Uzun metinler ve görselli metinler dosya olarak da sürüklenebilir (.txt/.rtf/.rtfd/.png).
- Web'den kopyalanan metindeki görseller indirilip metne gömülür (sınırlı sayıda ve boyutta).
- **Görseldeki yazı:** Görsellerdeki metin cihaz içinde okunur (OCR).
- **Çeviri:** Sağ tık › Çevir. Cihaz içinde çalışır, dil paketi indirildiyse internet gerekmez. Hedef dil Ayarlar'dan seçilir.
- **Düzenleme:** Sağ tık › Düzenle… Notlar benzeri ayrı bir pencerede açılır.
- **Sağ tık menüsü:** Kopyala, Düzenle, Çevir, AI'a sor, Finder'da Göster, Sil.
- **Sınırlar:** Kopyalama başına 20 MB, toplam 200 MB. Daha büyük kopyalarda metin yine kurtarılır.

### ✨ AI

Bilgisayarındaki **resmi AI komut satırı araçlarını** kendi hesabınla çalıştırır. NotchPoint giriş bilgilerine dokunmaz.

- **Claude** (Claude Code CLI):
  - Modeller: Fable, Opus, Sonnet, Haiku.
  - Düşünme seviyesi: low, medium, high, xhigh, max.
- **Gemini** (Antigravity CLI): Model listesi CLI'dan gelir.
- Cevap kelime kelime akar. Her cevabın altında ilk kelimenin ve cevabın tamamının ne kadar sürdüğü yazar, yanında da kopyala düğmesi vardır.
- **Sohbet geçmişi:** Sadece bu Mac'te tutulur, en fazla 20 sohbet. Önceki sohbete kaldığın yerden devam edebilirsin. Silinen sohbetin CLI'daki kaydı da silinir.
- **Dosya ekleme:** Soru alanına dosya sürükle (en fazla 5 dosya, dosya başına 30 MB). AI sadece o sohbetin eklerini okuyabilir.
- **Güvenlik:** Hızlı soru için AI'ın araçları kapalıdır, dosya yazamaz ve komut çalıştıramaz. İnternet erişimi sadece Müzik'teki şarkı sorularında açılır.
- **Her yerden sor:** Dosyalar ve Pano'da sağ tık › "Claude'a sor" / "Gemini'ye sor".

### 🎵 Müzik

- Spotify ve Apple Music'te çalan şarkıyı gösterir: kapak, şarkı adı, sanatçı. Hangisi çalıyorsa o görünür.
- Önceki, oynat/duraklat ve sonraki düğmeleri var.
- **Sözler:** "Sözler" baloncuğuyla açılıp kapanır.
  - Zamanlı sözlerde o an söylenen satır vurgulanır ve şarkıyla birlikte akar.
  - **Bir satıra tıklarsan şarkı o yere atlar.**
  - Sözler [LRCLIB](https://lrclib.net)'den alınır ve bir kez indirildikten sonra bilgisayarda saklanır.
- **AI baloncukları:** "Bu şarkı ne anlatıyor?" ve "Sözleriyle yorumla".
  - Soruya şarkının sözleri eklenir, AI ek bilgi için internete de bakabilir.
  - Bütün şarkı soruları AI'daki **"Şarkılar"** sohbetinde toplanır.
  - Baloncuğun üzerine gelince gidecek sorunun önizlemesi çıkar.
- **Pil dostu:** Çentikteki animasyonu macOS kendisi çizer, müzik çalarken işlemci yükü neredeyse sıfırdır.

### ⚙️ Ayarlar

- **Dosyalar:** Gösterilecek klasör, favori klasörler ve sıraları.
- **Pano:** Kaç kelimeden uzun metinlerin dosya olarak da kaydedileceği (varsayılan 150) ve çeviri hedef dili.
- **AI:** Varsayılan sağlayıcı, model ve düşünme seviyesi.
- **Panel boyutu:** Her sekme için Orta veya Büyük. Müzik sekmesi sabit boyuttadır.

---

## Veriler nerede?

Her şey bu Mac'te, `~/Library/Application Support/NotchPoint/` içinde tutulur:

| Dosya / klasör | İçerik |
|---|---|
| `settings.json` | Ayarlar |
| `desks.json` | Desk'ler ve içlerindeki kısayollar |
| `Clipboard/` | Pano geçmişi ve kopyaların dosyaları |
| `AI/history.json` | AI sohbet geçmişi |
| `AI/attachments/` | AI'a eklenen dosyaların kopyaları ve sohbet klasörleri |
| `Lyrics/` | İndirilmiş şarkı sözleri |

İnternete çıkan özellikler:
- AI soruları: kullandığın CLI'nın kendi sunucusuna gider.
- Şarkı sözü araması: lrclib.net'e sadece şarkı adı, sanatçı ve süre gönderilir.
- Spotify kapak resimleri indirilir.
- Pano'da web görselleri indirilir.

## Proje yapısı

```
NotchPoint/
├── App/                 Uygulama girişi, menü çubuğu
├── Notch/               Çentik paneli, şekil, sekme çubuğu, açma/kapama
├── Features/
│   ├── Files/           Dosyalar
│   ├── Clipboard/       Pano
│   ├── AI/              AI (Claude CLI, Antigravity CLI)
│   └── Music/           Müzik ve sözler
├── Settings/            Ayarlar penceresi ve kayıt
└── Shared/              Ortak yardımcılar
```

## Bilinen sınırlamalar

- AI sekmesi CLI'lar kurulu ve giriş yapılmış değilse çalışmaz.
- Gemini CLI'da araçlar tamamen kapatılamıyor ve her soru görece yavaş (~6 sn ilk kelime).
- Bazı şarkıların sözleri LRCLIB'de bulunmayabilir.
- Spotify'ın kendi penceresinden ileri sarınca sözler birkaç saniye geriden gelebilir.
- Açılışta otomatik başlatma henüz yok.
