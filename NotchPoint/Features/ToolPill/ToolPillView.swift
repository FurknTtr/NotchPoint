//
//  ToolPillView.swift
//  NotchPoint
//

import SwiftUI

/// Araç hapı: yan yana araç simgeleri. Birine basınca simgesi sola kayar, soluna geri oku gelir, ötekiler kaybolur ve
/// hap o aracın boyuna geçer.
struct ToolPillView: View {
    let model: ToolPillModel
    let notch: NotchViewModel

    var body: some View {
        ZStack(alignment: .top) {
            if model.isShown {
                Group {
                    if model.reducesMotion {
                        // Hiçbir şey kaymasın: eski hâl solar, yenisi belirir.
                        Pill(model: model, tool: model.tool, size: model.size, cornerRadius: model.cornerRadius, isSmall: model.isSmall)
                            .id(model.tool)
                            .transition(.opacity)
                    } else {
                        Pill(model: model, tool: model.tool, size: model.size, cornerRadius: model.cornerRadius, isSmall: model.isSmall)
                            .animation(model.animation, value: model.size)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: model.reducesMotion ? 1 : 0.9, anchor: .top)))
            }
        }
        .padding(.top, model.top(under: notch))
        // Panel açılıp kapanırken ve sekme değişince panelle aynı yayla kayar.
        .animation(notch.isOpen ? NotchViewModel.openAnimation : NotchViewModel.closeAnimation, value: notch.isOpen)
        .animation(NotchViewModel.tabAnimation, value: notch.openSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

/// `model` dışındakiler dışarıdan verilir: solarak giden eski hâl, yenisinin içeriğine dönmesin.
private struct Pill: View {
    let model: ToolPillModel
    let tool: PillTool?
    let size: CGSize
    let cornerRadius: CGFloat
    let isSmall: Bool

    /// Araç açıkken simgesinin yeri: geri okunun hemen sağı.
    private static let backWidth: CGFloat = 22
    /// Aracın içeriği üst sırada buradan başlar.
    private static let contentX = backWidth + ToolPillModel.buttonWidth + 4

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if let tool {
                    content(tool)
                        .frame(width: size.width, height: size.height)
                        // Simge yerine otururken belirir.
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.18).delay(model.reducesMotion ? 0 : 0.14)),
                            removal: .opacity.animation(.easeOut(duration: 0.1))
                        ))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            // Hap büyüyüp küçülürken içerik dışına taşmasın; kronometre düğmelerinin ipucu hapın
            // altında çıkar, oluşturulan dosya da oraya düşer.
            .mask { shape.padding(.bottom, -overflow) }

            if tool != nil {
                PillButton(symbol: "chevron.left", title: loc("Geri"), width: Self.backWidth, height: ToolPillModel.barHeight, iconSize: 10) { model.showOptions() }
                    .transition(.offset(x: -14).combined(with: .opacity))
            }

            ForEach(Array(PillTool.allCases.enumerated()), id: \.element) { index, item in
                // Kaybolanlar tamamen kalkar: klavye ve VoiceOver görünmeyen düğmeye ulaşmasın.
                if tool == nil || tool == item {
                    PillButton(symbol: item.symbol, title: item.title, width: ToolPillModel.buttonWidth, height: ToolPillModel.barHeight, isSelected: tool == item) {
                        model.toggle(item)
                    }
                    .offset(x: tool == item ? Self.backWidth : ToolPillModel.inset + CGFloat(index) * ToolPillModel.buttonWidth)
                    .transition(.opacity)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(shape.fill(.black))
        .background { ring.opacity(isSmall ? 1 : 0) }
    }

    /// Küçük hapı belirgin kılan, hemen dışında sabit yeşil çember; hap büyürken söner. Çizgisi sekme çubuğundaki çemberlerin kalınlığında, ışığı çentikteki ajan
    /// ışığının (`NotchGlow`) yakın katmanı kadar. Hapın arkasında durduğu için içeri sızmaz.
    private var ring: some View {
        // Çizgi değil, hapın arkasında 1,5 nokta büyük dolgu: alçak hapta sürekli köşenin çizgisi uçlarda taşıyordu.
        shape.inset(by: -1.5)
            .fill(Color.newcomer)
            .shadow(color: .newcomer.opacity(0.9), radius: 5)
            // Işık yukarıda çentiğin üstüne taşmasın.
            .mask { Rectangle().padding(.top, -ToolPillModel.gap).padding([.horizontal, .bottom], -20) }
            .allowsHitTesting(false)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }

    private var overflow: CGFloat {
        switch tool {
        case .stopwatch: QuickHint.reach + 4
        case .files: NewFileView.fallDistance
        case .translation, nil: 0
        }
    }

    @ViewBuilder
    private func content(_ tool: PillTool) -> some View {
        switch tool {
        case .translation:
            PillTranslationView(model: model.translation, barLeading: Self.contentX)
        case .files:
            NewFileView(model: model.files, reducesMotion: model.reducesMotion, barLeading: Self.contentX)
        case .stopwatch:
            StopwatchView()
                .padding(.leading, Self.contentX)
                .padding(.trailing, 4)
        }
    }
}

/// Üst sıradaki düğme. Görünen küçük, tıklanan yer bütün sıra yüksekliği.
struct PillButton: View {
    let symbol: String
    let title: String
    let width: CGFloat
    let height: CGFloat
    var iconSize: CGFloat = 13
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(.white.opacity(isSelected ? 1 : 0.75))
                .frame(width: 24, height: 20)
                .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(isSelected ? 0.2 : 0)))
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .quickHint(title)
    }
}
