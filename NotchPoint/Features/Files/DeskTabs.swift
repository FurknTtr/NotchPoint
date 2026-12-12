//
//  DeskTabs.swift
//  NotchPoint
//

import SwiftUI

/// Başlıktaki desk sekmeleri ve "+ Desk" butonu (en fazla 2 desk).
/// Oluştururken isim kutusu açılır; Enter varsayılan ismi ("Desk 1") onaylar.
struct DeskTabs: View {
    @Environment(FilesBrowser.self) private var browser

    @State private var renamingID: UUID?
    @State private var draftName = ""
    @FocusState private var isNameFieldFocused: Bool

    var body: some View {
        let store = browser.desks

        HStack(spacing: 4) {
            ForEach(store.desks) { desk in
                if renamingID == desk.id {
                    nameField(for: desk)
                } else {
                    // İki desk modunda ikisi de açık sayılır.
                    chip(for: desk, isActive: store.visibleDesks.contains { $0.id == desk.id })
                }
            }

            if store.canCreateDesk {
                Button(action: createDesk) {
                    Label("Desk", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(loc("Yeni desk oluştur"))
            }
        }
    }

    // MARK: - Parçalar

    /// Büyük panelde sekmede kısayol sayısı da yazar: "Desk 1 · 4".
    private var showsCounts: Bool {
        AppSettings.shared.panelSize(for: .files) == .large
    }

    private func chip(for desk: Desk, isActive: Bool) -> some View {
        Button {
            // Açık desk'e tekrar tıklamak klasör görünümüne döner.
            browser.desks.activeDeskID = isActive ? nil : desk.id
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "tray.full")
                    .font(.system(size: 10))
                Text(desk.name)
                    .lineLimit(1)
                if showsCounts {
                    Text("· \(desk.entries.count)")
                        .foregroundStyle(.white.opacity(0.45))
                        .fixedSize()
                }
            }
            .font(.system(size: 11, weight: isActive ? .semibold : .regular))
            .foregroundStyle(isActive ? .white : .white.opacity(0.6))
            .padding(.horizontal, 8)
            .frame(height: 20)
            .frame(maxWidth: showsCounts ? 140 : 110)
            .background(Capsule().fill(isActive ? .white.opacity(0.16) : .white.opacity(0.05)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(loc("\(desk.name) · \(desk.entries.count) kısayol"))
        .contextMenu {
            Button(loc("Yeniden Adlandır")) { startRenaming(desk) }
            Button(loc("Desk'i Sil"), role: .destructive) {
                browser.desks.deleteDesk(desk.id)
            }
        }
    }

    private func nameField(for desk: Desk) -> some View {
        TextField(loc("Desk adı"), text: $draftName)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(width: 96, height: 20)
            .background(Capsule().fill(.white.opacity(0.16)))
            .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.7)))
            .focused($isNameFieldFocused)
            .onSubmit { commitRename(desk.id) }
            .onKeyPress(.escape) {
                // Vazgeçilirse mevcut (varsayılan) isim kalır.
                renamingID = nil
                return .handled
            }
            .onChange(of: isNameFieldFocused) { _, focused in
                if !focused, renamingID == desk.id { commitRename(desk.id) }
            }
            .onAppear { isNameFieldFocused = true }
    }

    // MARK: - Eylemler

    private func createDesk() {
        guard let id = browser.desks.createDesk(),
              let desk = browser.desks.desks.first(where: { $0.id == id })
        else { return }
        startRenaming(desk)
    }

    private func startRenaming(_ desk: Desk) {
        draftName = desk.name
        renamingID = desk.id
    }

    private func commitRename(_ deskID: UUID) {
        browser.desks.rename(deskID, to: draftName)
        renamingID = nil
    }
}
