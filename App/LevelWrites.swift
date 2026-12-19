import Foundation

/// Skickar en nivå i taget till samma plats. Snabba tryck byter mål även under en pågående sparning.
@MainActor
final class LevelWrites {
    enum Key: Hashable {
        case chat(String)
        case schedule(String)
    }

    private final class Change {
        var next: ChatLevel
        var task: Task<Bool, Never>?

        init(_ level: ChatLevel) { next = level }
    }

    private var pending: [Key: Change] = [:]
    private var finished: [Key: Int] = [:]
    private(set) var version = 0

    /// En redan påbörjad menyhämtning får inte skriva över det användaren just valde.
    func keepLocal(_ key: Key, since start: Int) -> Bool {
        pending[key] != nil || (finished[key] ?? 0) > start
    }

    func saving(_ key: Key) -> Task<Bool, Never>? { pending[key]?.task }

    @discardableResult
    func save(_ level: ChatLevel, for key: Key, from previous: ChatLevel?,
              write: @escaping @MainActor (ChatLevel) async throws -> Void,
              failed: @escaping @MainActor (ChatLevel?, Error) -> Void) -> Task<Bool, Never> {
        if let change = pending[key], let task = change.task {
            change.next = level
            return task
        }
        let change = Change(level)
        pending[key] = change
        let task = Task { @MainActor in
            defer {
                change.task = nil
                if self.pending[key] === change {
                    self.pending[key] = nil
                    self.version += 1
                    self.finished[key] = self.version
                }
            }
            var saved = previous
            while !Task.isCancelled {
                let target = change.next
                do {
                    try await write(target)
                    saved = target
                    if change.next == target { return !Task.isCancelled }
                } catch {
                    if Task.isCancelled { return false }
                    if change.next != target { continue }
                    failed(saved, error)
                    return false
                }
            }
            return false
        }
        change.task = task
        return task
    }

    func cancelAll() {
        for change in pending.values { change.task?.cancel() }
        pending.removeAll()
        finished.removeAll()
        version += 1
    }
}
