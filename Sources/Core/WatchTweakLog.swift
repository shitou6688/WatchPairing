import Foundation

func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

/// Minimal in-memory log used by Hotd0g.swift / PlistStore.swift.
final class FacetLog {
    static let shared = FacetLog()
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ text: String) {
        lock.lock()
        storage.append(text)
        if storage.count > 500 { storage.removeFirst(storage.count - 500) }
        lock.unlock()
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return storage.joined(separator: "\n")
    }
}
