//
//  AgentsTab.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesi: bağlı ajanların onay istekleri ve bildirimleri. Ajanları bulma ve bağlama Ayarlar › AI'da.
struct AgentsTab: View {
    private let inbox = AgentInbox.shared
    @Environment(\.openSettings) private var openSettings
    @State private var scroller = CardScroller()
    /// Kartı sola kaydırınca kaldırır.
    @State private var swipe = RowSwipeTracker<AgentThread.ID>(threshold: 60, maxOffset: 90, leftOnly: true)

    var body: some View {
        Group {
            if inbox.threads.isEmpty {
                if launchable.isEmpty { emptyState } else { AgentLauncher(agents: launchable) }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    cards
                    CardFilterBar(filter: Binding { CardFilter.saved } set: { CardFilter.saved = $0 })
                }
            }
        }
        .onAppear { swipe.start { dismiss($0) } }
        // Erişilebilirlik izni Sistem Ayarları'nda verilince kartlar kendini güncellesin: sekme açıkken ve izin
        // yokken 2 sn'de bir bakılır (tek bir sistem sorusu, maliyetsiz). Eskiden sadece kart oluşurken bakılıyordu.
        .task {
            while !Task.isCancelled {
                AccessibilityAccess.shared.refresh()
                if AccessibilityAccess.shared.isTrusted { break }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onDisappear { swipe.stop() }
        // Sekme açılınca ve açıkken yeni iş gelince: görüldü, çentik yanıp sönmeyi bırakır.
        .onChange(of: inbox.unseenWaitingAgents, initial: true) { _, agents in
            if !agents.isEmpty { inbox.markWaitingSeen() }
        }
        .task(id: hasCodexCard) {
            if hasCodexCard { await CodexMessenger.keepReady() }
        }
    }

    /// Bağlı ve uygulaması hâlâ kurulu ajanlar.
    private var launchable: [FoundAgent] {
        AgentDetector.shared.found.filter { AgentConnections.shared.connected.contains($0.agent) }
    }

    private var hasCodexCard: Bool { inbox.threads.contains { $0.agent == .codex } }

    @ViewBuilder
    private var cards: some View {
        let shown = inbox.threads.filter(CardFilter.saved.matches)
        if shown.isEmpty {
            Text(loc("Bu filtrede kart yok"))
                .font(.callout)
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(shown) { thread in
                            ThreadCard(thread: thread)
                                .id(thread.id)
                                .cardSwipe(thread.id, tracker: swipe) { dismiss(thread.id) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                // Kartlar kendi konumlarını buna göre ölçer (uzun kartta ajan simgesi üstte yapışık kalsın).
                .coordinateSpace(.named(ThreadCard.scrollSpace))
                // Uzun cevabı kapatınca görünüm o kartın başına döner (ortada boşlukta kalmasın).
                .environment(scroller)
                .environment(swipe)
                .onChange(of: scroller.request?.serial) {
                    guard let id = scroller.request?.id else { return }
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .top) }
                }
            }
        }
    }

    private func dismiss(_ id: AgentThread.ID) {
        withAnimation(.snappy) { inbox.dismissThread(id) }
    }

    /// Hiç ajan bağlı değilse kurulum yönlendirmesi; bağlı ama uygulaması silinmişse sadece "bildirim yok".
    private var emptyState: some View {
        let hasConnection = !AgentConnections.shared.connected.isEmpty
        return VStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 26, weight: .light))
            Text(hasConnection ? loc("Bildirim yok") : loc("Henüz bağlı ajan yok"))
                .font(.headline)
            Text(hasConnection
                 ? loc("Bağlı ajanlar onay isteyince ya da işini bitirince burada görünür.")
                 : loc("Claude, Gemini (Antigravity) ya da ChatGPT (Codex) ile çalışıyorsan bağla; izin istekleri ve bitti bildirimleri burada çıksın."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !hasConnection {
                Button(loc("Ajanları bağla")) { openSettings.openInFront(.ai) }
                    .controlSize(.small)
                    .padding(.top, 4)
            }
        }
        .foregroundStyle(.white.opacity(0.8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension View {
    /// Kart sola kayar, arkasında çöp kutusu belirir (eşiği geçince kırmızı), bırakınca kalkar. Trackpad'i
    /// olmayanlar için aynı iş sağ tıkta da var.
    func cardSwipe(_ id: AgentThread.ID, tracker: RowSwipeTracker<AgentThread.ID>, remove: @escaping () -> Void) -> some View {
        let offset = tracker.trackedID == id ? tracker.offset : 0
        return self
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset != 0 {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(abs(offset) >= tracker.threshold ? .red : .white.opacity(0.5))
                        .padding(.horizontal, 16)
                }
            }
            .onHover { tracker.hover(id, isInside: $0) }
            .contextMenu { Button(loc("Kartı kaldır"), systemImage: "trash", action: remove) }
            .transition(.move(edge: .leading).combined(with: .opacity))
    }
}
