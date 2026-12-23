import Foundation
import Observation

struct SavedThought: Codable, Identifiable, Equatable {
    let id: UUID
    let text: String
}

/// Thoughts kept for tomorrow, in one small protected file that stays on this device.
@MainActor
@Observable
final class SavedThoughts {
    private(set) var items: [SavedThought] = []
    /// False if the last write failed, so the screen can say so honestly.
    private(set) var isStoredOnDevice = true

    @ObservationIgnored private let file: URL

    init(file: URL = SavedThoughts.defaultFile) {
        self.file = file
        if let data = try? Data(contentsOf: file) {
            items = (try? JSONDecoder().decode([SavedThought].self, from: data)) ?? []
        }
    }

    nonisolated static var defaultFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tomorrow-stars.json")
    }

    func add(_ text: String) {
        items.append(SavedThought(id: UUID(), text: text))
        write()
    }

    func clear(_ id: SavedThought.ID) {
        items.removeAll { $0.id == id }
        write()
    }

    private func write() {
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
