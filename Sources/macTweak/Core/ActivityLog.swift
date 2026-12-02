import Foundation

struct ActivityEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let module: String
    let message: String
}

@MainActor
final class ActivityLog: ObservableObject {
    static let shared = ActivityLog()

    @Published private(set) var entries: [ActivityEntry] = []
    private let maxEntries = 100

    private init() {}

    func record(module: String, _ message: String) {
        let entry = ActivityEntry(timestamp: Date(), module: module, message: message)
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }
}
