//
//  TagIcon.swift
//  NotchPoint
//

import SwiftUI

/// Sola bakan, deliğinden ip geçen etiket. Sistemin `tag` simgesi sola çevrilince etikete benzemiyor.
struct TagIcon: View {
    let isFilled: Bool

    private static let tagSize = CGSize(width: 12, height: 8)

    var body: some View {
        // Maske: yarı saydam renkte ip ile etiketin kesiştiği yer koyulaşmasın.
        Rectangle()
            .frame(width: 18, height: 16)
            .mask {
                ZStack {
                    if isFilled {
                        TagShape().fill(style: FillStyle(eoFill: true))
                    } else {
                        TagShape(hasHole: false).stroke(lineWidth: 1.1)
                    }
                    TagString().stroke(style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
                }
                .frame(width: Self.tagSize.width, height: Self.tagSize.height)
                .offset(x: 1.8)
                // Dümdüz dururken oka benziyordu.
                .rotationEffect(.degrees(25))
            }
    }
}

/// Delikten yukarı doğru S gibi kıvrılarak çıkan ip.
private struct TagString: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.height * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        path.move(to: point(0.47, 0.5))
        path.addCurve(to: point(-0.4, 0.02), control1: point(0.17, 0.17), control2: point(-0.17, 0.5))
        return path
    }
}

private struct TagShape: Shape {
    var hasHole = true

    private static func hole(in rect: CGRect) -> Path {
        let size = rect.height * 0.26
        return Path(ellipseIn: CGRect(x: rect.minX + rect.height * 0.34, y: rect.midY - size / 2, width: size, height: size))
    }

    func path(in rect: CGRect) -> Path {
        let shoulder = rect.minX + rect.height * 0.45
        let corners = [CGPoint(x: shoulder, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                       CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: shoulder, y: rect.maxY),
                       CGPoint(x: rect.minX, y: rect.midY)]
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for index in 1...corners.count {
            path.addArc(tangent1End: corners[index % corners.count], tangent2End: corners[(index + 1) % corners.count],
                        radius: rect.height * 0.14)
        }
        path.closeSubpath()
        if hasHole { path.addPath(Self.hole(in: rect)) }
        return path
    }
}
