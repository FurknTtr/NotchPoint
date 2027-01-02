//
//  ToolPillModel.swift
//  NotchPoint
//

import SwiftUI

/// Araç hapındaki araçlar. Yeni araç: buraya bir satır, boyu `ToolPillModel.size`'a, görünümü `ToolPillView`'deki
/// switch'e.
enum PillTool: String, CaseIterable, Identifiable {
    case translation, stopwatch, files

    var id: String { rawValue }

    var title: String {
        switch self {
        case .translation: loc("Çeviri")
        case .stopwatch: loc("Kronometre")
        case .files: loc("Yeni dosya")
        }
    }

    var symbol: String {
        switch self {
        case .translation: "translate"
        case .stopwatch: "stopwatch"
        case .files: "doc.badge.plus"
        }
    }
}

/// Açık hapın durumu. Hap kapanınca silinir, her açılış seçeneklerden ve boş başlar.
@Observable
final class ToolPillModel {
    /// Seçeneklerin ve araçların simgelerinin durduğu üst sıra; hap uzamıyorsa hapın kendisi.
    static let barHeight: CGFloat = 26
    /// Bir araç düğmesinin tıklanan eni; düğmeler yan yana bitişir, yükseklikte bütün sırayı kaplar.
    static let buttonWidth: CGFloat = 27
    static let inset: CGFloat = 3
    /// Çentikle (açık panelle, menü çubuğuyla) hap arasındaki boşluk.
    static let gap: CGFloat = 5
    /// En büyük aracın boyu; pencere buna göre kurulur.
    static let maxSize = CGSize(width: 300, height: 196)

    var isShown = false
    /// Açık araç; `nil`: seçenekler.
    private(set) var tool: PillTool?
    /// Hap NotchPoint'in durmadığı bir ekrandaysa o ekranın menü çubuğunun boyu; `nil`: çentiğin altında.
    var menuBarHeight: CGFloat?
    /// Seçeneklere dönülünce kaybolmasın diye görünümde değil burada.
    let translation = PillTranslation()
    let files = NewFiles()
    /// Sistemdeki "Hareketi azalt": kayma yerine kısa solma.
    let reducesMotion: Bool

    init(reducesMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        self.reducesMotion = reducesMotion
    }

    /// Hapın şu anki boyu.
    var size: CGSize {
        switch tool {
        case nil:
            return CGSize(width: Self.inset * 2 + CGFloat(PillTool.allCases.count) * Self.buttonWidth, height: Self.barHeight)
        case .translation:
            return Self.maxSize
        case .files:
            return CGSize(width: 300, height: 98)
        case .stopwatch:
            return CGSize(width: Stopwatch.shared.hasHours ? 156 : 140, height: Self.barHeight)
        }
    }

    /// Hap tek sıra mı (seçenekler, kronometre): yeşil çember yalnızca o zaman durur. Boydan bilinir, yeni araçta ayrıca
    /// yazmak gerekmez.
    var isSmall: Bool { size.height <= Self.barHeight }

    var cornerRadius: CGFloat { isSmall ? 13 : 14 }

    /// Hapın üst kenarının ekranın tepesine uzaklığı.
    func top(under notch: NotchViewModel) -> CGFloat {
        (menuBarHeight ?? (notch.isOpen ? notch.openSize.height : notch.closedSize.height)) + Self.gap
    }

    var animation: Animation {
        reducesMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82)
    }

    /// Açık aracın simgesine yeniden basmak seçeneklere döndürür.
    func toggle(_ tool: PillTool) {
        withAnimation(animation) { self.tool = self.tool == tool ? nil : tool }
    }

    func showOptions() {
        withAnimation(animation) { tool = nil }
    }
}
