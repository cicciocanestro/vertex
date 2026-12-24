import CTorrent
import Foundation

// The download queue: moving torrents and keeping their order across launches.

extension TorrentEngine {
    func moveInQueue(_ list: [Torrent], _ move: QueueOrder.Move) {
        let order = QueueOrder.current(torrents)
        let moved = QueueOrder.moved(order, selected: Set(list.map(\.id)), move)
        guard moved != order else { return }
        setQueueOrder(moved)
    }

    /// Called with every snapshot. The order of a new session, or of torrents
    /// back from a missing disk, is put back first; from then on what the
    /// session shows is what gets saved.
    func trackQueueOrder(_ snapshot: VertexSnapshot) {
        let present = Set(snapshot.torrents.map(\.id))
        let away = Set(snapshot.waitingTorrents.flatMap { [$0.id, $0.v1ID].compactMap { $0 } })
        let returned = !queueWaitingIDs.isDisjoint(with: present)
        queueWaitingIDs = away
        guard !isRestoringQueueOrder else { return }

        let saved = Preferences.queueOrder()
        let current = QueueOrder.current(snapshot.torrents)
        if !queueOrderRestored || returned {
            queueOrderRestored = true
            let wanted = QueueOrder.restored(snapshot.torrents, saved: saved)
            if wanted != current {
                setQueueOrder(wanted)
                return
            }
        }
        let order = QueueOrder.merged(current: current, saved: saved, away: away)
        if order != saved {
            Preferences.setQueueOrder(order)
        }
    }

    /// Nothing is saved while the session still shows the old order.
    private func setQueueOrder(_ ids: [String]) {
        let joined = ids.joined(separator: "\n")
        isRestoringQueueOrder = true
        let queued = enqueueSessionOperation { session in
            joined.withCString { vt_set_queue_order(session, $0) }
        } onSuccess: { [weak self] in
            self?.isRestoringQueueOrder = false
            self?.poll()
        } onFailure: { [weak self] _ in
            self?.isRestoringQueueOrder = false
        }
        if !queued {
            isRestoringQueueOrder = false
        }
    }
}
