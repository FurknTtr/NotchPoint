//
//  DeskTrash.swift
//  NotchPoint
//

import SwiftUI

/// Desk'in başlığındaki çöp kutusu. Üstüne bırakılan dosya Desk'ten çıkar (asıl dosyaya dokunulmaz), basınca veya
/// üstüne bir Desk bırakılınca o Desk silinir. Geri alması olmadığı için dolu Desk önce "Sil?" diye sorar.
struct DeskTrash: View {
    @Environment(FilesBrowser.self) private var browser
    let deskID: UUID
    let drag: BubbleDrag
    /// İki Desk yan yanayken yer dar: yazısı gizlenir.
    let showsTitle: Bool

    @State private var isFileOver = false

    private var isTargeted: Bool { isFileOver || drag.trashPane(in: browser.desks.panes) == deskID }

    /// Bu çöpün sorduğu Desk (üstüne başka bir Desk bırakılmış olabilir).
    private var asked: Desk? {
        guard let deletion = drag.deletion, deletion.paneID == deskID else { return nil }
        return browser.desks.desk(deletion.deskID)
    }

    var body: some View {
        Button {
            if let asked { delete(asked.id) } else { drag.askToDelete(deskID, in: deskID, store: browser.desks) }
        } label: {
            if let asked {
                Text(asked.id == deskID ? loc("Sil?") : loc("\(asked.name) silinsin mi?"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: DeskHeaderButton.height)
                    .background(Capsule().fill(Self.red))
                    .contentShape(Capsule())
            } else {
                DeskHeaderButton.Face(
                    symbol: "trash", title: showsTitle ? loc("Sil") : nil,
                    foreground: isTargeted ? .white : .white.opacity(0.7),
                    background: isTargeted ? Self.red : .white.opacity(0.1)
                )
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(isTargeted ? 1.15 : 1)
        .animation(.snappy(duration: 0.15), value: isTargeted)
        .quickHint(
            isFileOver ? loc("Desk'ten çıkar · dosya silinmez") : loc("Desk'i sil"),
            isEnabled: asked == nil, isForced: isTargeted, alignment: .trailing
        )
        // Sadece Desk'lerin içinden gelenler: soldaki listeden ya da Finder'dan gelen dosya buraya bırakılamaz.
        .dropDestination(for: DeskDragPayload.self) { payloads, _ in
            withAnimation(.snappy) {
                for payload in payloads { browser.desks.remove(entryID: payload.entryID, from: payload.deskID) }
            }
            return !payloads.isEmpty
        } isTargeted: { isFileOver = $0 }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(BubbleDrag.space)) } action: {
            drag.trashAreas[deskID] = $0
        }
        // Cevap gelmezse vazgeçilmiş sayılır.
        .task(id: drag.deletion) {
            guard asked != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { withAnimation(.snappy) { drag.deletion = nil } }
        }
    }

    private func delete(_ id: UUID) {
        withAnimation(.snappy) {
            drag.deletion = nil
            browser.desks.deleteDesk(id)
        }
    }

    private static let red = Color(red: 0.66, green: 0.24, blue: 0.22)
}

/// Başlıktaki düğmelerin ortak görünüşü.
struct DeskHeaderButton: View {
    static let height: CGFloat = 22

    let symbol: String
    var title: String?
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Face(symbol: symbol, title: title, foreground: .white.opacity(0.7), background: .white.opacity(0.1))
        }
        .buttonStyle(.plain)
        .quickHint(help, alignment: .trailing)
    }

    struct Face: View {
        let symbol: String
        let title: String?
        let foreground: Color
        let background: Color

        var body: some View {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                if let title {
                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                }
            }
            .foregroundStyle(foreground)
            .fixedSize()
            .padding(.horizontal, title == nil ? 0 : 9)
            .frame(width: title == nil ? DeskHeaderButton.height : nil, height: DeskHeaderButton.height)
            .background(Capsule().fill(background))
            .contentShape(Capsule())
        }
    }
}
