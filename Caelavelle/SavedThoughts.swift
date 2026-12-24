import Foundation
import Observation

/// Mornings as calendar days in local time, so travel and clock changes behave as expected.
enum Morning {
    static let hour = 8

    /// The next time it is eight in the morning. At 3 AM that is later the same day.
    static func next(after date: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: 0, second: 0),
                          matchingPolicy: .nextTime) ?? date.addingTimeInterval(86_400)
    }

    /// A day such as 2026-12-25. Later days sort after earlier ones.
    static func day(of date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

struct SavedThought: Codable, Identifiable, Equatable {
    let id: UUID
    let text: String
    let savedAt: Date
    /// The morning it is meant for.
    let dueDay: String
}

/// Thoughts kept for tomorrow, in one small protected file that stays on this device.
@MainActor
@Observable
final class SavedThoughts {
    private(set) var items: [SavedThought] = []
    /// False if the last write failed, so the screen can say so honestly.
    private(set) var isStoredOnDevice = true

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let date: () -> Date
    @ObservationIgnored private let calendar: Calendar
    /// False while the file exists but cannot be read, as on a phone that has not been unlocked.
    @ObservationIgnored private var isLoaded = false

    init(file: URL = SavedThoughts.defaultFile, calendar: Calendar = .autoupdatingCurrent, date: @escaping () -> Date = Date.init) {
        self.file = file
        self.calendar = calendar
        self.date = date
        loadIfNeeded()
    }

    /// Reads the file once it can be read, so that a locked phone never hides or replaces it.
    func loadIfNeeded() {
        guard !isLoaded else { return }
        guard FileManager.default.fileExists(atPath: file.path) else {
            isLoaded = true
            return
        }
        guard let data = try? Data(contentsOf: file) else { return }
        items = ((try? JSONDecoder().decode([SavedThought].self, from: data)) ?? []) + items
        isLoaded = true
    }

    nonisolated static var defaultFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tomorrow-stars.json")
    }

    /// Keeps the thought, or reports that it could not be stored and changes nothing.
    @discardableResult
    func add(_ text: String) -> Bool {
        loadIfNeeded()
        let now = date()
        let day = Morning.day(of: Morning.next(after: now, calendar: calendar), calendar: calendar)
        items.append(SavedThought(id: UUID(), text: text, savedAt: now, dueDay: day))
        write()
        if !isStoredOnDevice { items.removeLast() }
        return isStoredOnDevice
    }

    func clear(_ id: SavedThought.ID) {
        items.removeAll { $0.id == id }
        write()
    }

    /// Everything whose morning has come, including what was left from earlier ones.
    /// `day` is the morning of the reminder that was tapped.
    func due(on day: String) -> [SavedThought] {
        let upcoming = Morning.day(of: Morning.next(after: date(), calendar: calendar), calendar: calendar)
        return items.filter { $0.dueDay <= day || $0.dueDay < upcoming }
    }

    private func write() {
        guard isLoaded else {
            isStoredOnDevice = false
            return
        }
        do {
            let files = FileManager.default
            guard !items.isEmpty else {
                if files.fileExists(atPath: file.path) { try files.removeItem(at: file) }
                isStoredOnDevice = true
                return
            }
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(items)
            #if os(iOS)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            // An atomic write replaces the file, so the backup exclusion is set again each time.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var target = file
            try target.setResourceValues(values)
            #else
            try data.write(to: file, options: .atomic)
            #endif
            isStoredOnDevice = true
        } catch {
            isStoredOnDevice = false
        }
    }
}
