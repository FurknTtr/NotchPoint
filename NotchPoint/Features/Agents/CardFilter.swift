//
//  CardFilter.swift
//  NotchPoint
//

import SwiftUI

/// AI sekmesinde hangi kartların görüneceği: durum ve ajan. İkisi birlikte de seçilebilir (biten Claude işleri gibi).
struct CardFilter: Equatable {
    enum Progress: String { case ongoing, done, stopped }

    var progress: Progress?
    var agent: CodingAgent?

    /// Hatırlanan seçim. Baloncuğu artık görünmeyen ajan (bağlantısı kesilmiş) sayılmaz; yoksa filtre kaldırılamazdı.
    static var saved: CardFilter {
        get {
            let settings = AppSettings.shared
            let agent = settings.aiFilterAgent.flatMap(CodingAgent.init)
            return CardFilter(progress: settings.aiFilterProgress.flatMap(Progress.init),
                              agent: filterableAgents.contains { $0.agent == agent } ? agent : nil)
        }
        set {
            AppSettings.shared.aiFilterProgress = newValue.progress?.rawValue
            AppSettings.shared.aiFilterAgent = newValue.agent?.rawValue
        }
    }

    /// Tek ajan bağlıysa ajan filtresinin işi yok.
    static var filterableAgents: [FoundAgent] {
        let connected = AgentDetector.shared.found.filter { AgentInbox.shared.connected.contains($0.agent) }
        return connected.count > 1 ? connected : []
    }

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

    private static let size: CGFloat = 30

    /// Seçili filtrenin gizlediği, onay ya da cevap bekleyen kartlar. Onları gösterecek baloncukta beyaz * çıkar.
    private var hiddenWaiting: [AgentThread] {
        AgentInbox.shared.threads.filter { $0.isWaiting && !filter.matches($0) }
    }

    var body: some View {
        VStack(spacing: 6) {
            progressBubble(.ongoing, symbol: "ellipsis", tint: .blue, title: loc("Sürenler"))
            progressBubble(.done, symbol: "checkmark", tint: .green, title: loc("Bitenler"))
            progressBubble(.stopped, symbol: "stop.fill", tint: Color(white: 0.65), title: loc("Duranlar"))
            ForEach(CardFilter.filterableAgents) { found in
                let isActive = filter.agent == found.agent
                let hidesWaiting = filter.agent != nil && !isActive && hiddenWaiting.contains { $0.agent == found.agent }
                bubble(title: loc("Sadece \(found.agent.name)"), tint: found.agent.glowColor, isActive: isActive,
                       hasMark: hidesWaiting) {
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
        let hidesWaiting = progress == .ongoing && filter.progress != nil && !isActive && !hiddenWaiting.isEmpty
        return bubble(title: title, tint: tint, isActive: isActive, hasMark: hidesWaiting) {
            filter.progress = isActive ? nil : progress
        } content: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: Self.size, height: Self.size)
                .background(tint.opacity(isActive ? 0.4 : 0.22))
        }
    }

    private func bubble(title: String, tint: Color, isActive: Bool, hasMark: Bool, action: @escaping () -> Void,
                        @ViewBuilder content: () -> some View) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            content()
                .frame(width: Self.size, height: Self.size)
                .clipShape(Circle())
                // Seçilince çevresinde ajanın (ya da durumun) renginde halka yanar; yeri hep ayrılı, simge oynamaz.
                .scaleEffect(0.76)
                .overlay { Circle().strokeBorder(tint, lineWidth: 2).opacity(isActive ? 1 : 0) }
                .overlay(alignment: .topTrailing) {
                    if hasMark {
                        Image(systemName: "asterisk")
                            .font(.system(size: 7, weight: .heavy))
                            .foregroundStyle(.white)
                            // Panelin siyahıyla boşluk: Gemini'nin beyaz simgesinde de okunsun.
                            .background(Circle().fill(.black).frame(width: 10, height: 10))
                            // Halkanın yeri boşken uzakta kalmasın, baloncuğun kenarına otursun.
                            .offset(x: -2, y: 2)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
    }
}
