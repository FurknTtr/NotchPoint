//
//  AgentCards.swift
//  NotchPoint
//

import SwiftUI

/// Kartın solundaki simge: ajanı taşıyan uygulamanın simgesi (Gemini, Claude, ChatGPT), sağ alt köşesinde durum
/// rozeti (el = onay bekliyor, tik = bitti). Uygulama bulunamazsa sadece rozet simgesi büyük gösterilir.
struct AgentBadgeIcon: View {
    let agent: CodingAgent
    let symbol: String
    let tint: Color

    private var appIcon: NSImage? {
        AgentDetector.shared.found.first { $0.agent == agent }?.apps.first?.icon
    }

    var body: some View {
        if let appIcon {
            Image(nsImage: appIcon)
                .resizable()
                .frame(width: 26, height: 26)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: symbol)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(tint))
                        .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1.5))
                        .offset(x: 4, y: 3)
                }
        } else {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
        }
    }
}

/// Ajanın onay isteği: ne yapmak istediği + İzin ver / Reddet.
struct ApprovalCard: View {
    let approval: PendingApproval

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                AgentBadgeIcon(agent: approval.agent, symbol: "hand.raised.fill", tint: .orange)
                Text(verbatim: approval.agent.name)
                    .fontWeight(.semibold)
                Text(approval.action)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .font(.system(size: 12))

            Text(verbatim: approval.detail)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(3)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.35)))

            HStack {
                if let summary = approval.summary {
                    Text(verbatim: summary)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button(loc("Reddet")) {
                    AgentInbox.shared.decide(approval.id, allow: false)
                }
                .buttonStyle(.bordered)
                Button(loc("İzin ver")) {
                    AgentInbox.shared.decide(approval.id, allow: true)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.orange.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.orange.opacity(0.35)))
    }
}
