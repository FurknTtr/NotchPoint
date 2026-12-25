//
//  WarningGallery.swift
//  NotchPoint
//

#if DEBUG
import AppKit
import SwiftUI

/// Sadece Debug derlemesinde: uygulamadaki sarı/turuncu uyarı yazılarının hepsi, bulundukları yerdeki yazı boyu ve
/// rengiyle tek pencerede. Ayarlara ya da ajanlara dokunmadan okunabilsinler diye. Metinler `loc` ile uygulamadakilerin
/// aynısı (seçili dilde); genişlikler yaklaşık.
struct WarningGallery: View {
    private static var window: NSWindow?

    /// Menüden ya da `-warningGallery` açılış argümanıyla.
    static func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: WarningGallery().localizedRoot()))
            window.title = "Uyarı vitrini"
            window.setContentSize(NSSize(width: 820, height: 820))
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(verbatim: "Uyarı vitrini (sadece Debug). Numaralar Claude'un listesindekiyle aynı.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                settings
                music
                clipboard
                agents
                others
            }
            .padding(20)
        }
        .frame(minWidth: 800, minHeight: 600)
    }

    // MARK: - Ayarlar

    private var settings: some View {
        section("Ayarlar") {
            entry(1, "Genel › Başlangıç", "Açılışta başlatma Sistem Ayarları'nda kapatılmışsa") {
                settingsBox {
                    HStack {
                        Text(loc("Sistem Ayarları'nda kapatılmış; oradan açılabilir.")).foregroundStyle(.orange)
                        Spacer()
                        Button(loc("Giriş Öğeleri'ni aç")) {}
                    }
                }
            }
            entry(2, "Genel › Başlangıç", "Açılışta başlatma kurulamazsa: macOS'un kendi metni (örnek)") {
                settingsBox {
                    Text(CocoaError(.fileWriteNoPermission).localizedDescription).foregroundStyle(.orange)
                }
            }
            entry(3, "Müzik › Spotify başlığı", "Spotify'a bağlı değilken") {
                settingsBox {
                    HStack {
                        Text(verbatim: "Spotify")
                        Spacer()
                        Label(loc("Spotify Premium gerekli"), systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.yellow)
                    }
                }
            }
            entry(4, "AI › ajan satırı", "Bağlanırken hata olursa: sistemin kendi metni (örnek)") {
                settingsBox {
                    Text(CocoaError(.fileWriteNoPermission).localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            entry(5, "AI › Codex", "Codex bağlandı ama hook'lar ChatGPT'de onaylanmadıysa (koyu görünümde sarı)") {
                settingsBox {
                    HStack(spacing: 12) {
                        Text(loc("Son bir adım: ChatGPT ayarlarında Kodlama › Hook'lar sayfasını açıp NotchPoint'in hook'larını onayla."))
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button(loc("ChatGPT ayarlarını aç")) {}
                    }
                }
            }
            entry(6, "AI › izin tablosu", "Erişilebilirlik izni yoksa (yazı yok, sadece kilit)") {
                settingsBox {
                    Image(systemName: "lock.fill").foregroundStyle(.orange)
                }
            }
        }
    }

    // MARK: - Müzik

    private var music: some View {
        section("Müzik sekmesi") {
            entry(7, "Kontrollerin altı", "Otomasyon izni hiç sorulmadıysa") {
                panelBox(width: 260) { automationNotice(needsPermission: true) }
            }
            entry(8, "Kontrollerin altı", "Otomasyon izni reddedildiyse") {
                panelBox(width: 260) { automationNotice(needsPermission: false) }
            }
        }
    }

    private func automationNotice(needsPermission: Bool) -> some View {
        HStack(spacing: 6) {
            Text(needsPermission ? loc("Kontrol için \("Spotify") izni gerekiyor.") : loc("\("Spotify") kontrolüne izin verilmedi."))
                .font(.system(size: 10))
                .foregroundStyle(.orange)
                .lineLimit(2)
            Button(needsPermission ? loc("İzin ver") : loc("Sistem Ayarları")) {}
                .controlSize(.mini)
        }
    }

    // MARK: - Pano

    private var clipboard: some View {
        section("Pano") {
            entry(9, "Başlık, 3 sn", "İğneler doluyken bir kart daha iğnelenince") {
                panelBox(width: 560) {
                    HStack(spacing: 6) {
                        Text(loc("Pano")).font(.system(size: 12, weight: .semibold))
                        Text(verbatim: "50 / 50").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                        Text(loc("\(ClipboardStore.maxPins) iğne dolu, önce birini kaldır"))
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
            entry(10, "Kartın üst satırı", "Tarayıcıdan kopyalanan görsellerin bir kısmı alınamadıysa · solda kart, ortada imleç gelince, sağda isimli kart") {
                cardPair(.webImages(3))
            }
            entry(11, "Kartın üst satırı", "Kopyalamanın görselleri 20 MB'ı geçtiyse · solda kart, ortada imleç gelince, sağda isimli kart") {
                cardPair(.tooLarge)
            }
            entry(12, "Çeviri kutusu", "Çeviri yapılamazsa") {
                panelBox(width: 300) {
                    Text(loc("Çeviri yapılamadı. Dil paketi indirilmemiş olabilir ya da bu dil çifti desteklenmiyor olabilir."))
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            entry(13, "Düzenleme penceresi, üst çubuk", "Kaydedilmemiş değişiklik varken") {
                settingsBox {
                    Text(loc("Kaydedilmedi")).font(.callout).foregroundStyle(.orange)
                }
            }
        }
    }

    // MARK: - AI

    private var agents: some View {
        section("AI sekmesi (kartlar)") {
            cardEntry(14, "Mesaj, durdurma, Codex cevabı", "Ajanın uygulaması kapalıysa",
                      loc("Uygulama açık değil."))
            cardEntry(15, "Altı ayrı yerde", "Ajanın penceresi küçültülmüş ya da gizliyse",
                      loc("Pencere küçültülmüş ya da gizli."))
            cardEntry(16, "Mesaj ve durdurma", "Sohbet uygulamanın kenar çubuğunda bulunamazsa",
                      loc("NotchPoint bu sohbeti bulamadı; mesaj simgesine basıp uygulamada açabilirsin."))
            cardEntry(17, "Mesaj", "Uygulamanın mesaj kutusunda yazılmış bir şey varsa",
                      loc("Uygulamanın mesaj kutusunda yazılmış bir taslak var; NotchPoint üzerine yazmadı."))
            cardEntry(18, "Mesaj", "Mesaj gönderilemezse",
                      loc("Mesaj gönderilemedi, uygulamanın kendisinden gönder."))
            cardEntry(19, "Durdurma (■)", "Durdurulamazsa",
                      loc("Durdurulamadı, uygulamanın kendisinden durdur."))
            stepEntry(20, "Gemini onay kartı", "Gemini kapalıysa", loc("Gemini açık değil."))
            stepEntry(21, "Gemini onay kartı", "Gemini'deki düğmeye basılamazsa",
                      loc("Gemini'deki düğmeye basılamadı, onayı oradan ver."))
            cardEntry(22, "Gemini soru kartı", "Gemini'de cevaplanamazsa",
                      loc("Gemini'de cevaplanamadı, cevabı oradan ver."))
            stepEntry(23, "Codex izin kartı", "Codex'teki düğmeye basılamazsa",
                      loc("Codex'teki düğmeye basılamadı, cevabını oradan ver."))
        }
    }

    /// Kartın altındaki tek satırlık uyarı (mesaj, durdurma, soru).
    private func cardEntry(_ number: Int, _ place: String, _ when: String, _ text: String) -> some View {
        entry(number, place, when) {
            panelBox(width: 420) {
                Text(text)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
    }

    /// İzin kartının içinde, düğmelerin solunda.
    private func stepEntry(_ number: Int, _ place: String, _ when: String, _ text: String) -> some View {
        entry(number, place, when) {
            panelBox(width: 420) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(loc("Komut çalıştırmak istiyor"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.orange.opacity(0.9))
                    Text(verbatim: "npm run build")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8))
                    HStack {
                        Text(text).foregroundStyle(.orange).lineLimit(2)
                        Spacer(minLength: 8)
                        Button(loc("Reddet")) {}.buttonStyle(.bordered)
                        Button(loc("İzin ver")) {}.buttonStyle(.borderedProminent)
                    }
                    .controlSize(.small)
                }
                .font(.system(size: 10))
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(.orange.opacity(0.08)))
            }
        }
    }

    // MARK: - Uyarı olmayan turuncular

    private var others: some View {
        section("Uyarı değil ama turuncu") {
            entry(24, "İzin kartının başlığı ve arka planı", "Her izin sorusunda") {
                panelBox(width: 420) {
                    Text(loc("Dosya değiştirmek istiyor"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.orange.opacity(0.9))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.orange.opacity(0.08)))
                }
            }
            entry(25, "AI iğne sınırı kutusu", "5. kart iğnelenmek istenince") {
                panelBox(width: 420) {
                    Text(loc("En fazla \(AgentInbox.maxPins) kart iğnelenir. Bunu iğnelersen en alttakinin iğnesi kalkar:"))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.orange.opacity(0.1)))
                }
            }
            entry(26, "Bekleyen kartın simgesi", "Ajan onay ya da cevap beklerken") {
                panelBox(width: 120) {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                }
            }
        }
    }

    // MARK: - Parçalar

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: title).font(.title3.weight(.semibold))
            content()
        }
    }

    private func entry<Sample: View>(_ number: Int, _ place: String, _ when: String,
                                     @ViewBuilder sample: () -> Sample) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "\(number).").font(.headline.monospacedDigit())
                Text(verbatim: place).font(.headline)
                Text(verbatim: "— " + when).font(.callout).foregroundStyle(.secondary)
            }
            sample()
        }
    }

    /// Çentik paneli gibi: siyah zemin, koyu görünüm.
    private func panelBox<Content: View>(width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .foregroundStyle(.white.opacity(0.55))
            .padding(12)
            .frame(width: width, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(.black))
            .environment(\.colorScheme, .dark)
    }

    /// Ayarlar penceresi gibi: sistem zemininde bir satır.
    private func settingsBox<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(10)
            .frame(width: 520, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
    }

    /// Pano kartı (yaklaşık 220 genişlikte): üst satırda uyarı; yanında imleç gelince açılan hâli.
    private func cardPair(_ warning: CardWarning) -> some View {
        HStack(spacing: 12) {
            panelBox(width: 244) { mockCard(warning, showsDetail: false) }
            panelBox(width: 244) { mockCard(warning, showsDetail: true) }
            panelBox(width: 244) { mockCard(warning, showsDetail: false, name: "Gemini cevabı, sunum için") }
        }
    }

    private func mockCard(_ warning: CardWarning, showsDetail: Bool, name: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.3)).frame(width: 14, height: 14)
                Text(verbatim: name ?? "15 dakika önce")
                    .fontWeight(name == nil ? .regular : .medium)
                    .foregroundStyle(.white.opacity(name == nil ? 0.4 : 0.85))
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Label(warning.short, systemImage: warning.symbol)
                    .foregroundStyle(.orange.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: CardWarning.minWidth, alignment: .leading)
                Image(systemName: "eye").font(.system(size: 10, weight: .semibold)).frame(width: 18, height: 14)
            }
            .font(.system(size: 10))
            Text(verbatim: "Kopyalanan metnin ilk satırları burada görünür…")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(8)
        .frame(height: 96)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.11)))
        .overlay {
            if showsDetail {
                VStack(alignment: .leading, spacing: 4) {
                    Label(warning.short, systemImage: warning.symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text(warning.detail)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .minimumScaleFactor(0.8)
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.2)))
            }
        }
    }
}
#endif
