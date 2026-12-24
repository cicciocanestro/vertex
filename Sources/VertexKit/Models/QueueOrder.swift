/// The download queue as a list of ids, first to start on top. libtorrent does
/// not save it, so the app does; these are the pure rules.
package enum QueueOrder {
    package enum Move: CaseIterable, Sendable {
        case top
        case up
        case down
        case bottom
    }

    /// The torrents in the queue, in their current order. Complete ones have no
    /// position.
    package static func current(_ torrents: [Torrent]) -> [String] {
        torrents.filter { $0.queuePosition >= 0 }
            .sorted { $0.queuePosition < $1.queuePosition }
            .map(\.id)
    }

    /// What a restart should restore: the saved order, then the torrents it
    /// does not know by the date they were added.
    package static func restored(_ torrents: [Torrent], saved: [String]) -> [String] {
        let rank = Dictionary(saved.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return torrents.filter { $0.queuePosition >= 0 }
            .sorted {
                let lhs = rank[$0.id] ?? Int.max
                let rhs = rank[$1.id] ?? Int.max
                if lhs != rhs { return lhs < rhs }
                if $0.added != $1.added { return $0.added < $1.added }
                return $0.id < $1.id
            }
            .map(\.id)
    }

    /// The order to save: the current one, keeping the place of torrents that
    /// are away waiting for their disk.
    package static func merged(current: [String], saved: [String], away: Set<String>) -> [String] {
        var result = current
        var previous: String?
        for id in saved {
            if away.contains(id), !result.contains(id) {
                let index = previous.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                result.insert(id, at: index)
            }
            if result.contains(id) { previous = id }
        }
        return result
    }

    /// Moves the selected torrents, keeping their order among themselves.
    package static func moved(_ order: [String], selected: Set<String>, _ move: Move) -> [String] {
        var result = order
        switch move {
        case .top:
            return order.filter(selected.contains) + order.filter { !selected.contains($0) }
        case .bottom:
            return order.filter { !selected.contains($0) } + order.filter(selected.contains)
        case .up:
            for index in result.indices.dropFirst()
            where selected.contains(result[index]) && !selected.contains(result[index - 1]) {
                result.swapAt(index, index - 1)
            }
        case .down:
            for index in result.indices.dropLast().reversed()
            where selected.contains(result[index]) && !selected.contains(result[index + 1]) {
                result.swapAt(index, index + 1)
            }
        }
        return result
    }
}
