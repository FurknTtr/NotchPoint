//
//  NotchCommands.swift
//  NotchPoint
//

import Foundation

/// Özelliklerin panele komut verebilmesi için köprü (ör. "AI'a sor" → AI sekmesine geç).
/// Denetleyici açılışta bağlar; özellikler denetleyiciyi tanımak zorunda kalmaz.
enum NotchCommands {
    static var showTab: (NotchTab) -> Void = { _ in }
}
