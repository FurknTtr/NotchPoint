//
//  CardFilter.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinde hangi kartların görüneceği: durum ve ajan. İkisi birlikte de seçilebilir (biten Claude işleri gibi).
struct CardFilter: Equatable {
    enum Progress { case ongoing, done, stopped }

    var progress: Progress?
    var agent: CodingAgent?

    func matches(_ thread: AgentThread) -> Bool {
        (progress == nil || progress == Self.progress(of: thread)) && (agent == nil || agent == thread.agent)
    }

    /// Onay ya da cevap bekleyen iş de sürüyor; hata veren bitmedi, duranlarda.
    private static func progress(of thread: AgentThread) -> Progress {
        if thread.isWaiting { return .ongoing }
        switch thread.phase {
        case .working: return .ongoing
        case .finished: return .done
        case .stopped, .failed: return .stopped
        }
    }
}

/// Kartların sağındaki filtre baloncukları (Müzik'tekiler gibi). Seçiliye yeniden basınca filtre kalkar.
struct CardFilterBar: View {
    @Binding var filter: CardFilter

    /// Tek ajan bağlıysa ajan filtresinin işi yok.
    private var agents: [FoundAgent] {
        let connected = AgentDetector.shared.found.filter { AgentInbox.shared.connected.contains($0.agent) }
        return connected.count > 1 ? connected : []
    }

    private static let size: CGFloat = 30

    var body: some View {
        VStack(spacing: 6) {
            progressBubble(.ongoing, symbol: "ellipsis", tint: .blue, title: loc("Sürenler"))
            progressBubble(.done, symbol: "checkmark", tint: .green, title: loc("Bitenler"))
            progressBubble(.stopped, symbol: "stop.fill", tint: Color(white: 0.65), title: loc("Duranlar"))
            ForEach(agents) { found in
                let isActive = filter.agent == found.agent
                bubble(title: loc("Sadece \(found.agent.name)"), tint: found.agent.glowColor, isActive: isActive) {
                    filter.agent = isActive ? nil : found.agent
                } content: {
                    if let icon = found.apps.first?.icon {
                        // Uygulama simgelerinin çevresinde boşluk var (1024'ün 824'ü dolu); büyütülüp daireyle
                        // kırpılınca baloncuğu tamamen doldurur.
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: Self.size * 1.28, height: Self.size * 1.28)
                    }
                }
            }
        }
    }

    private func progressBubble(_ progress: CardFilter.Progress, symbol: String, tint: Color, title: String) -> some View {
        let isActive = filter.progress == progress
        return bubble(title: title, tint: tint, isActive: isActive) {
            filter.progress = isActive ? nil : progress
        } content: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: Self.size, height: Self.size)
                .background(tint.opacity(isActive ? 0.4 : 0.22))
        }
    }

    private func bubble(title: String, tint: Color, isActive: Bool, action: @escaping () -> Void,
                        @ViewBuilder content: () -> some View) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            content()
                .frame(width: Self.size, height: Self.size)
                .clipShape(Circle())
                // Seçilince çevresinde ajanın (ya da durumun) renginde halka yanar; yeri hep ayrılı, simge oynamaz.
                .scaleEffect(0.76)
                .overlay { Circle().strokeBorder(tint, lineWidth: 2).opacity(isActive ? 1 : 0) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
    }
}
