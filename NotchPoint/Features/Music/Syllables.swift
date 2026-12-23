//
//  Syllables.swift
//  NotchPoint
//

import Foundation
import NaturalLanguage

/// Söz satırlarındaki hece sayısı (Dinamik ışık hızı için hece/sn).
///
/// - Türkçe ve İngilizce dışındaki dillerde ünlüler sayılır: Türkçede her hecede tek ünlü var, tam tutar. Uzatılan
///   ses tek hece: aynı harf yan yana tekrarlanıyorsa bir sayılır ("Eeeey", "Oo-ooo" 1 hece; önceden 4 ve 5 sayılıyordu,
///   nida satırları olduğundan hızlı görünüyordu). Türkçede aynı ünlü yan yana çok az gelir (saat, maaş).
/// - İngilizcede yazılış heceyi tam göstermez ("time" tek hece); yan yana ünlüler bir sayılır, okunmayan sonlar
///   ("love", "loved", "times") düşülür. Tahmindir, bazı kelimelerde şaşar.
/// - Kelime değil hece: Türkçe kelimeler uzun, kelime/sn Türkçe şarkıları olduğundan yavaş gösterir.
nonisolated enum Syllables {
    /// Şarkının dili, satırların oyuyla (aynı satır bir kez sayılır: tekrarlanan nakarat ya da "la la" oyu bozmasın).
    static func isEnglish(_ lines: [String]) -> Bool {
        var votes: [NLLanguage: Int] = [:]
        for line in Set(lines) where line.count > 3 {
            if let language = NLLanguageRecognizer.dominantLanguage(for: line) { votes[language, default: 0] += 1 }
        }
        return votes.max { $0.value < $1.value }?.key == .english
    }

    static func count(in line: String, isEnglish: Bool) -> Int {
        line.lowercased().split(whereSeparator: \.isWhitespace).reduce(0) { total, word in
            total + (isEnglish ? english(word) : byVowels(word))
        }
    }

    /// "y" yok: Türkçede ünsüz.
    private static let vowels = Set("aeıioöuüâîûáàäéèêëíìïóòôúùû")

    private static func byVowels(_ word: Substring) -> Int {
        var count = 0
        var previous: Character?
        for letter in word where letter.isLetter {
            if vowels.contains(letter), letter != previous { count += 1 }
            previous = letter
        }
        return count
    }

    private static func english(_ word: Substring) -> Int {
        let letters = String(word.filter { $0.isASCII && $0.isLetter })
        guard !letters.isEmpty else { return 0 }
        var count = letters.matches(of: /[aeiouy]+/).count
        if letters.contains(/[^aeiouy]e$/), !letters.contains(/[^aeiouy]le$/) { count -= 1 }  // love, time (little değil)
        if letters.contains(/[^aeiouytd]ed$/) { count -= 1 }                                    // loved (wanted değil)
        if letters.contains(/[^aeiouyscxzgh]es$/) { count -= 1 }                                // times (kisses değil)
        return max(count, 1)
    }
}
