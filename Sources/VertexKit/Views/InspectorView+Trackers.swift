import SwiftUI

// Trackers tab: tracker list and the add/remove editor with its pending-mutation bookkeeping.
extension InspectorView {
    @ViewBuilder
    func trackersContent(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            trackerEditor(palette)

            if let detail = currentDetail {
                let visibleTrackers = detail.trackers.filter {
                    !pendingRemovedTrackers.value.contains($0.url.lowercased())
                }
                let addedURLs = pendingAddedTrackers.value
                if !visibleTrackers.isEmpty || !addedURLs.isEmpty {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleTrackers) { tracker in
                            trackerRow(tracker, palette)
                            if tracker.id != visibleTrackers.last?.id || !addedURLs.isEmpty {
                                Hairline(palette: palette)
                            }
                        }
                        ForEach(addedURLs, id: \.self) { url in
                            pendingTrackerRow(url, palette)
                            if url != addedURLs.last {
                                Hairline(palette: palette)
                            }
                        }
                    }
                } else {
                    waiting(palette, text: "Nessun tracker disponibile")
                }
            } else {
                loadingDetail(palette)
            }
        }
    }

    /// Tracker editor. The list is replaced as a whole (see
    /// `TorrentEngine.setTrackers`), so both actions below send the full list
    /// only once `currentDetail` is loaded and no tracker update is in flight.
    func trackerEditor(_ palette: Palette) -> some View {
        let isEditable = currentDetail != nil && !isUpdatingTrackers.value
        return HStack(spacing: 6) {
            TextField(L("Aggiungi tracker (URL)"), text: $newTracker.value)
                .textFieldStyle(.plain)
                .font(Typography.captionMonoText)
                .foregroundStyle(palette.text)
                .padding(.vertical, 4)
                .frame(minHeight: 24)
                .padding(.horizontal, 7)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(palette.input)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(palette.stroke, lineWidth: 1)
                        .allowsHitTesting(false)
                )
                .disabled(!isEditable)
                .onSubmit { commitTracker() }

            Button(L("Aggiungi")) {
                commitTracker()
            }
            .buttonStyle(SmallButtonStyle())
            .disabled(!canAddTracker)
        }
    }

    var trimmedNewTracker: String {
        TrackerInput.trimmed(newTracker.value)
    }

    func effectiveTrackerURLs(from detail: TorrentDetail) -> [String] {
        let kept = detail.trackers.map(\.url).filter {
            !pendingRemovedTrackers.value.contains($0.lowercased())
        }
        return kept + pendingAddedTrackers.value
    }

    var canAddTracker: Bool {
        guard let detail = currentDetail, !isUpdatingTrackers.value else { return false }
        return TrackerInput.canAdd(
            newTracker.value,
            existing: effectiveTrackerURLs(from: detail)
        )
    }

    func commitTracker() {
        guard let detail = currentDetail, !isUpdatingTrackers.value else { return }
        let candidate = trimmedNewTracker
        let existing = effectiveTrackerURLs(from: detail)
        guard TrackerInput.canAdd(candidate, existing: existing) else { return }
        let urls = existing + [candidate]
        pendingAddedTrackers.value.append(candidate)
        let token = beginTrackerMutation()
        let completionHandler = makeTrackerMutationCompletion(token: token)
        engine.setTrackers(urls, torrentID: torrent.id, completion: completionHandler)
        newTracker.value = ""
    }

    func removeTracker(_ url: String) {
        guard let detail = currentDetail, !isUpdatingTrackers.value else { return }
        let lower = url.lowercased()
        let urls = effectiveTrackerURLs(from: detail).filter { $0.lowercased() != lower }
        pendingRemovedTrackers.value.insert(lower)
        pendingAddedTrackers.value.removeAll { $0.lowercased() == lower }
        let token = beginTrackerMutation()
        let completionHandler = makeTrackerMutationCompletion(token: token)
        engine.setTrackers(urls, torrentID: torrent.id, completion: completionHandler)
    }

    func beginTrackerMutation() -> Int {
        pendingTrackerMutations.value += 1
        isUpdatingTrackers.value = true
        trackerUnlockTask.value?.cancel()
        let token = trackerSessionID.value
        let sessionState = trackerSessionID
        let mutationsState = pendingTrackerMutations
        let unlockTaskState = trackerUnlockTask
        let updatingState = isUpdatingTrackers
        let addedState = pendingAddedTrackers
        let removedState = pendingRemovedTrackers
        unlockTaskState.value = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, sessionState.value == token else { return }
            unlockTaskState.value = nil
            mutationsState.value = 0
            updatingState.value = false
            addedState.value = []
            removedState.value = []
        }
        return token
    }

    func makeTrackerMutationCompletion(token: Int) -> @MainActor (Bool) -> Void {
        let sessionState = trackerSessionID
        let mutationsState = pendingTrackerMutations
        let unlockTaskState = trackerUnlockTask
        let updatingState = isUpdatingTrackers
        let addedState = pendingAddedTrackers
        let removedState = pendingRemovedTrackers
        let engineRef = engine
        let targetTorrentID = torrent.id
        return { succeeded in
            guard sessionState.value == token else { return }
            mutationsState.value = max(0, mutationsState.value - 1)
            if !succeeded {
                addedState.value = []
                removedState.value = []
            } else if engineRef.selectedID == targetTorrentID, let detail = engineRef.detail {
                let reconciled = InspectorTrackerMutation.reconcile(
                    added: addedState.value,
                    removed: removedState.value,
                    with: detail.trackers
                )
                addedState.value = reconciled.added
                removedState.value = reconciled.removed
            }
            if mutationsState.value == 0 {
                unlockTaskState.value?.cancel()
                unlockTaskState.value = nil
                updatingState.value = false
                addedState.value = []
                removedState.value = []
            }
        }
    }

    func reconcilePendingTrackerMutation() {
        guard let detail = currentDetail else { return }
        let reconciled = InspectorTrackerMutation.reconcile(
            added: pendingAddedTrackers.value,
            removed: pendingRemovedTrackers.value,
            with: detail.trackers
        )
        if pendingAddedTrackers.value != reconciled.added {
            pendingAddedTrackers.value = reconciled.added
        }
        if pendingRemovedTrackers.value != reconciled.removed {
            pendingRemovedTrackers.value = reconciled.removed
        }
        if pendingTrackerMutations.value == 0,
            reconciled.added.isEmpty,
            reconciled.removed.isEmpty
        {
            trackerUnlockTask.value?.cancel()
            trackerUnlockTask.value = nil
            isUpdatingTrackers.value = false
        }
    }

    func clearPendingTrackerMutation() {
        trackerUnlockTask.value?.cancel()
        trackerUnlockTask.value = nil
        pendingTrackerMutations.value = 0
        isUpdatingTrackers.value = false
        pendingAddedTrackers.value = []
        pendingRemovedTrackers.value = []
    }

    func resetTrackerEditState() {
        trackerSessionID.value &+= 1
        newTracker.value = ""
        clearPendingTrackerMutation()
    }

    func trackerRow(_ tracker: TorrentTracker, _ palette: Palette) -> some View {
        let color: Color =
            tracker.verified
            ? Theme.green
            : (tracker.fails > 0 ? Theme.coral : Theme.amber)

        return HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 3) {
                Text(tracker.url)
                    .font(Typography.captionMonoMediumText)
                    .foregroundStyle(palette.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                if !tracker.message.isEmpty {
                    Text(tracker.message)
                        .font(Typography.captionTinyText)
                        .foregroundStyle(palette.coralText)
                        .lineLimit(2)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            if tracker.peers >= 0 {
                Text(verbatim: "\(tracker.peers)")
                    .font(Typography.microRoundedMediumText)
                    .monospacedDigit()
                    .foregroundStyle(palette.tertiary)
            }

            IconButton(icon: "xmark", help: "Rimuovi tracker", size: 20) {
                removeTracker(tracker.url)
            }
            .disabled(isUpdatingTrackers.value)
        }
        .padding(.vertical, 7)
    }

    func pendingTrackerRow(_ url: String, _ palette: Palette) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(Theme.amber)
                .frame(width: 5, height: 5)
                .padding(.top, 4)

            Text(url)
                .font(Typography.captionMonoMediumText)
                .foregroundStyle(palette.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .layoutPriority(1)

            Spacer(minLength: 4)

            IconButton(icon: "xmark", help: "Rimuovi tracker", size: 20) {
                removeTracker(url)
            }
            .disabled(isUpdatingTrackers.value)
        }
        .padding(.vertical, 7)
    }
}
