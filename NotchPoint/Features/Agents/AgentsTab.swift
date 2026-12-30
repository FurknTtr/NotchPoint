//
//  AgentsTab.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesi: bağlı ajanların onay istekleri ve bildirimleri. Ajanları bulma ve bağlama Ayarlar › AI'da.
struct AgentsTab: View {
    private let inbox = AgentInbox.shared
    @Environment(\.openSettings) private var openSettings
    @State private var board = CardBoard()
    /// Kartı sola kaydırınca kaldırır.
    @State private var swipe = RowSwipeTracker<AgentThread.ID>(threshold: 60, maxOffset: 90, leftOnly: true)

    var body: some View {
        Group {
            if inbox.threads.isEmpty {
                if launchable.isEmpty { emptyState } else { AgentLauncher(agents: launchable) }
            } else if let thread = inbox.threads.first(where: { $0.id == board.reading }) {
                ThreadReader(thread: thread, waiting: inbox.ordered.filter { $0.isWaiting && $0.id != thread.id })
                    // Başka sohbete geçince baştan başlasın (kaydırma yeri, açık mesaj).
                    .id(thread.id)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    rows
                    CardFilterBar(filter: Binding { CardFilter.saved } set: { CardFilter.saved = $0 })
                }
            }
        }
        .environment(board)
        .modifier(StepLock())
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
    private var rows: some View {
        // Ekip, içinden biri filtreye uyuyorsa bütün görünür.
        let shown = inbox.groups.filter { $0.threads.contains(where: CardFilter.saved.matches) }
        if shown.isEmpty {
            Text(loc("Bu filtrede kart yok"))
                .font(.callout)
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, group in
                            row(group)
                                .cardFrame(group.id, board: board)
                                // Düğmenin ipucu alttaki satırların üstüne taşar.
                                .zIndex(Double(-index))
                        }
                    }
                }
                .scrollIndicators(.never)
                // İğne sınırı uyarısı sırayı uzatır; dört iğnelinin altında kaldığı için görünür yere kaydırılır.
                .task(id: board.asksPin) {
                    guard let id = board.asksPin, let group = shown.first(where: { $0.threads.contains { $0.id == id } }) else { return }
                    // Önce uzasın, yoksa eski boyuna göre kayıyor.
                    try? await Task.sleep(for: .milliseconds(400))
                    withAnimation(.snappy) { proxy.scrollTo(group.id, anchor: .bottom) }
                }
            }
            .environment(swipe)
            .coordinateSpace(.named(CardBoard.space))
            .overlay { CardDragOverlay(board: board) }
        }
    }

    @ViewBuilder
    private func row(_ group: ThreadGroup) -> some View {
        if group.members.isEmpty {
            ThreadRow(thread: group.lead)
                .cardSwipe(group.lead.id, tracker: swipe) { dismiss(group.lead.id) }
                .cardDrag(group.lead.id, board: board)
        } else {
            TeamView(group: group, onRemove: dismiss)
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
