import Foundation
import Combine

// MARK: - 数据模型

/// 收藏的消息
struct Bookmark: Codable, Identifiable {
    var id = UUID()
    var text: String
    var conversation: String
    var at = Date()
}

/// 常用语（一键发送的短语）
struct Phrase: Codable, Identifiable {
    var id = UUID()
    var title: String
    var text: String
    var useCount = 0
}

/// 日记
struct JournalEntry: Codable, Identifiable {
    var id = UUID()
    /// yyyy-MM-dd，一天一条
    var day: String
    var text: String
    var mood: String?
    var at = Date()
}

/// 习惯 + 打卡
struct Habit: Codable, Identifiable {
    var id = UUID()
    var name: String
    /// 打卡过的日期 yyyy-MM-dd
    var days: [String] = []

    /// 从今天往前连续打卡了几天
    var streak: Int {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let set = Set(days)
        var n = 0
        var d = Date()
        while set.contains(f.string(from: d)) {
            n += 1
            d = Calendar.current.date(byAdding: .day, value: -1, to: d) ?? d
            if n > 3650 { break }
        }
        return n
    }

    var todayDone: Bool {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return days.contains(f.string(from: Date()))
    }
}

// MARK: - 存储

@MainActor
final class PersonalStore: ObservableObject {
    static let shared = PersonalStore()

    @Published var bookmarks: [Bookmark] = []
    @Published var phrases: [Phrase] = []
    @Published var journal: [JournalEntry] = []
    @Published var habits: [Habit] = []

    private let kBook = "personal.bookmarks.v1"
    private let kPhrase = "personal.phrases.v1"
    private let kJournal = "personal.journal.v1"
    private let kHabit = "personal.habits.v1"

    init() {
        loadAll()
        seedIfEmpty()
    }

    // MARK: 读写

    private func loadAll() {
        let d = UserDefaults.standard
        if let x = d.data(forKey: kBook),
           let v = try? JSONDecoder().decode([Bookmark].self, from: x) { bookmarks = v }
        if let x = d.data(forKey: kPhrase),
           let v = try? JSONDecoder().decode([Phrase].self, from: x) { phrases = v }
        if let x = d.data(forKey: kJournal),
           let v = try? JSONDecoder().decode([JournalEntry].self, from: x) { journal = v }
        if let x = d.data(forKey: kHabit),
           let v = try? JSONDecoder().decode([Habit].self, from: x) { habits = v }
    }

    private func save<T: Encodable>(_ v: T, _ key: String) {
        if let d = try? JSONEncoder().encode(v) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    private func seedIfEmpty() {
        if phrases.isEmpty {
            phrases = [
                Phrase(title: "继续", text: "继续"),
                Phrase(title: "再简短", text: "再简短一点，保留关键信息"),
                Phrase(title: "举例", text: "举一个具体的例子说明"),
                Phrase(title: "换个说法", text: "换个更自然的说法"),
            ]
            save(phrases, kPhrase)
        }
    }

    // MARK: 收藏

    func addBookmark(_ text: String, from conversation: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if bookmarks.contains(where: { $0.text == t }) { return }
        bookmarks.insert(Bookmark(text: t, conversation: conversation), at: 0)
        save(bookmarks, kBook)
    }

    func removeBookmark(_ id: UUID) {
        bookmarks.removeAll { $0.id == id }
        save(bookmarks, kBook)
    }

    // MARK: 常用语

    func addPhrase(_ title: String, _ text: String) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        phrases.append(Phrase(title: title.isEmpty ? String(text.prefix(8)) : title,
                              text: text))
        save(phrases, kPhrase)
    }

    func removePhrase(_ id: UUID) {
        phrases.removeAll { $0.id == id }
        save(phrases, kPhrase)
    }

    func bumpPhrase(_ id: UUID) {
        guard let i = phrases.firstIndex(where: { $0.id == id }) else { return }
        phrases[i].useCount += 1
        save(phrases, kPhrase)
    }

    // MARK: 日记

    /// 今天的日期键
    var todayKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    var todayEntry: JournalEntry? {
        journal.first { $0.day == todayKey }
    }

    func saveToday(_ text: String, mood: String? = nil) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = journal.firstIndex(where: { $0.day == todayKey }) {
            journal[i].text = t
            journal[i].mood = mood
            journal[i].at = Date()
        } else if !t.isEmpty {
            journal.append(JournalEntry(day: todayKey, text: t, mood: mood))
        }
        journal.sort { $0.day > $1.day }
        save(journal, kJournal)
    }

    // MARK: 习惯

    func addHabit(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        habits.append(Habit(name: n))
        save(habits, kHabit)
    }

    func toggleHabit(_ id: UUID) {
        guard let i = habits.firstIndex(where: { $0.id == id }) else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let key = f.string(from: Date())
        if let idx = habits[i].days.firstIndex(of: key) {
            habits[i].days.remove(at: idx)
        } else {
            habits[i].days.append(key)
        }
        save(habits, kHabit)
    }

    func removeHabit(_ id: UUID) {
        habits.removeAll { $0.id == id }
        save(habits, kHabit)
    }
}
