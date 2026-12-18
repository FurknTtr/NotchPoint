//
//  AgentsTab.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesi: bağlı ajanların onay istekleri ve bildirimleri. Ajanları bulma ve bağlama Ayarlar › AI'da.
struct AgentsTab: View {
    private let inbox = AgentInbox.shared
    @State private var scroller = CardScroller()

    var body: some View {
        if inbox.approvals.isEmpty, inbox.threads.isEmpty {
            emptyState
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(inbox.approvals) { ApprovalCard(approval: $0) }
                        ForEach(inbox.threads) { ThreadCard(thread: $0).id($0.id) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                // Kartlar kendi konumlarını buna göre ölçer (uzun kartta ajan simgesi üstte yapışık kalsın).
                .coordinateSpace(.named(ThreadCard.scrollSpace))
                // Uzun cevabı kapatınca görünüm o kartın başına döner (ortada boşlukta kalmasın).
                .environment(scroller)
                .onChange(of: scroller.request?.serial) {
                    guard let id = scroller.request?.id else { return }
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .top) }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 26, weight: .light))
            Text(loc("Bildirim yok"))
                .font(.headline)
            Text(loc("Bağlı ajanlar onay isteyince ya da işini bitirince burada görünür. Ajanları Ayarlar › AI'dan bağlarsın."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
