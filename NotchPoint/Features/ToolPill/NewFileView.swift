//
//  NewFileView.swift
//  NotchPoint
//

import SwiftUI

/// Haptaki dosya oluşturucu: tek sıra renkli dosya. Basınca Masaüstü'nde oluşur, sürükleyince bırakılan yerde.
struct NewFileView: View {
    let model: NewFiles
    let reducesMotion: Bool
    /// Üst sırada geri oku ve simgenin kapladığı yer.
    let barLeading: CGFloat

    /// Düşen dosya hapın altından bu kadar çıkar; hapın kırpması bu kadar yer bırakır.
    static let fallDistance: CGFloat = 90

    /// Masaüstü'nde oluşan türün düşüşü; her oluşturmada yeni kimlik, art arda basınca baştan oynar.
    private struct Fall: Equatable { let id = UUID(); let kind: NewFileKind; var isDown = false }
    @State private var falls: [Fall] = []

    var body: some View {
        VStack(spacing: 0) {
            Text(model.problem ?? "")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frame(height: ToolPillModel.barHeight)
                .padding(.leading, barLeading)
                .padding(.trailing, 13)
            HStack(spacing: 47 - NewFileTile.size.width) {
                ForEach(NewFileKind.allCases) { kind in
                    tile(kind)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 13)
            .padding(.top, 36 - ToolPillModel.barHeight)
            Spacer(minLength: 0)
        }
    }

    private func tile(_ kind: NewFileKind) -> some View {
        NewFileTile(kind: kind)
            .opacity(model.dragged == kind ? 0.35 : 1)
            .overlay {
                ForEach(falls.filter { $0.kind == kind }, id: \.id) { fall in
                    NewFileTile(kind: kind)
                        // "Hareketi azalt"ta kaymaz, yerinde hafifçe büyüyüp solar.
                        .scaleEffect(!fall.isDown ? 1 : reducesMotion ? 1.15 : 0.8)
                        .offset(y: fall.isDown && !reducesMotion ? Self.fallDistance : 0)
                        .opacity(fall.isDown ? 0 : 1)
                }
                .allowsHitTesting(false)
            }
            .overlay {
                NewFileDragSource(kind: kind, model: model) { create(kind) }
            }
            .accessibilityElement()
            .accessibilityLabel(loc("Yeni \(kind.title) dosyası"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { create(kind) }
    }

    private func create(_ kind: NewFileKind) {
        Task {
            guard await model.createOnDesktop(kind) else { return }
            let fall = Fall(kind: kind)
            falls.append(fall)
            // Önce yerinde görünsün, sonra düşsün.
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(reducesMotion ? .easeOut(duration: 0.15) : .easeIn(duration: 0.38)) {
                if let index = falls.firstIndex(where: { $0.id == fall.id }) { falls[index].isDown = true }
            } completion: {
                falls.removeAll { $0.id == fall.id }
            }
        }
    }
}

/// Sağ üstü kıvrık renkli sayfa, altında türün adı.
struct NewFileTile: View {
    let kind: NewFileKind

    static let size = CGSize(width: 38, height: 48)
    private static let fold: CGFloat = 11

    var body: some View {
        Page(fold: Self.fold)
            .fill(kind.color)
            .overlay(alignment: .topTrailing) {
                Fold()
                    .fill(.white.opacity(0.4))
                    .frame(width: Self.fold, height: Self.fold)
            }
            .overlay(alignment: .bottom) {
                Text(kind.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.bottom, 6)
            }
            .frame(width: Self.size.width, height: Self.size.height)
    }

    private struct Page: Shape {
        let fold: CGFloat
        nonisolated func path(in rect: CGRect) -> Path {
            let radius: CGFloat = 7
            var path = Path()
            path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
            path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius)
            path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius)
            path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
            path.closeSubpath()
            return path
        }
    }

    /// Kıvrılan köşe: sayfanın kesilen yerine içeri katlanmış üçgen.
    private struct Fold: Shape {
        nonisolated func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: 3)
            path.closeSubpath()
            return path
        }
    }
}
