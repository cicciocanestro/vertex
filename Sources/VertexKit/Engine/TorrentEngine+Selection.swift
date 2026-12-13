import Foundation

// List selection: single, click with modifiers, select all.
extension TorrentEngine {
    package var selectedTorrents: [Torrent] {
        guard !selectedIDs.isEmpty else { return [] }
        return torrents.filter { selectedIDs.contains($0.id) }
    }

    func select(_ id: String?) {
        if let id {
            setSelection(TorrentListSelection.State(selectedIDs: [id], anchorID: id))
        } else {
            setSelection(TorrentListSelection.State())
        }
    }

    package func setSelection(_ state: TorrentListSelection.State) {
        selectedIDs = state.selectedIDs
        selectionAnchorID = state.anchorID
        let singleID = state.selectedIDs.count == 1 ? state.selectedIDs.first : nil
        if let singleID {
            if selectedID != singleID || detail == nil {
                selectedID = singleID
                detailTick = 0
                detail = nil
                loadDetail(singleID)
            }
        } else {
            detailTask?.cancel()
            detailTask = nil
            selectedID = nil
            detailTick = 0
            detail = nil
        }
    }

    package func selectClick(
        _ id: String,
        visibleIDs: [String],
        command: Bool,
        shift: Bool
    ) {
        let next = TorrentListSelection.handleClick(
            on: id,
            in: visibleIDs,
            current: selectedIDs,
            anchor: selectionAnchorID ?? selectedID,
            command: command,
            shift: shift
        )
        setSelection(next)
    }

    package func selectAll(visibleIDs: [String]) {
        let next = TorrentListSelection.selectAll(
            in: visibleIDs,
            currentAnchor: selectionAnchorID ?? selectedID
        )
        setSelection(next)
    }
}
