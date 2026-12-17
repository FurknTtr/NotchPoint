//
//  AgentsTab.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesi: bağlı ajanların onay istekleri ve bildirimleri. Ajanları bulma ve bağlama Ayarlar › AI'da.
struct AgentsTab: View {
    private let inbox = AgentInbox.shared

    var body: some View {
        if inbox.approvals.isEmpty, inbox.notices.isEmpty {
            emptyState
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(inbox.approvals) { ApprovalCard(approval: $0) }
                    ForEach(inbox.notices) { NoticeCard(notice: $0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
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
