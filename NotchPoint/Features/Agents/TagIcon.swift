//
//  TagIcon.swift
//  NotchPoint
//

import SwiftUI

/// Sola bakan etiket: sol ucu sivri, delikli. Sistemin `tag` simgesi çapraz duruyor, sola çevrilince etikete benzemiyor.
struct TagIcon: View {
    let isFilled: Bool

    var body: some View {
        ZStack {
            if isFilled {
                TagShape(hasHole: true).fill(style: FillStyle(eoFill: true))
            } else {
                TagShape(hasHole: false).stroke(lineWidth: 1.2)
                TagShape.hole(in: CGRect(origin: .zero, size: Self.size)).fill()
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private static let size = CGSize(width: 14, height: 9)
}

private struct TagShape: Shape {
    let hasHole: Bool

    static func hole(in rect: CGRect) -> Path {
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
