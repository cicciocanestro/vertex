import Foundation

// Following a bound interface that comes back with another address.
extension TorrentEngine {
    private static let bindScanInterval: TimeInterval = 5

    /// Called after every poll. Looks at the interfaces only while the bound
    /// session is not listening (or the interface name is still unknown), at
    /// most every few seconds and off the main actor. It never changes the
    /// binding: the traffic stays blocked until the user accepts the proposal.
    func refreshBindingState(_ stats: SessionStats, now: Date = Date()) {
        let address = stats.bindAddress
        let knownName = Preferences.userDefaults.string(forKey: PrefKey.bindInterfaceName) ?? ""
        guard stats.isBoundToAddress, !stats.isListening || knownName.isEmpty else {
            clearBindCandidate()
            return
        }
        guard !isBindScanInFlight,
            lastBindScan.map({ now.timeIntervalSince($0) >= Self.bindScanInterval }) ?? true
        else { return }
        isBindScanInFlight = true
        lastBindScan = now
        let scanner = interfaceScanner
        let generation = sessionGeneration
        Task { [weak self] in
            let interfaces = await Task.detached(priority: .utility) { scanner() }.value
            guard let self else { return }
            self.isBindScanInFlight = false
            guard generation == self.sessionGeneration, !self.isShuttingDown,
                self.stats.bindAddress == address
            else { return }
            self.finishBindScan(address: address, interfaces: interfaces)
        }
    }

    private func finishBindScan(address: String, interfaces: [NetworkInterface]) {
        let defaults = Preferences.userDefaults
        if let present = interfaces.first(where: { $0.address == address }) {
            // Bindings made before the name was stored learn it here.
            defaults.set(present.name, forKey: PrefKey.bindInterfaceName)
            clearBindCandidate()
            return
        }
        let candidate = LocalNetwork.rebindCandidates(
            missing: address,
            interfaceName: defaults.string(forKey: PrefKey.bindInterfaceName) ?? "",
            interfaces: interfaces
        ).first
        bindCandidate = candidate
        guard let candidate, candidate != announcedBindCandidate else { return }
        announcedBindCandidate = candidate
        showToast(
            L("L'interfaccia associata ha un nuovo indirizzo"),
            kind: .info,
            detail: candidate.label,
            actionTitle: L("Usa questo indirizzo"),
            action: .rebind(name: candidate.name, address: candidate.address)
        )
    }

    private func clearBindCandidate() {
        if bindCandidate != nil { bindCandidate = nil }
        announcedBindCandidate = nil
    }

    /// Moves the binding to the address the user has just accepted.
    func rebind(to interface: NetworkInterface) {
        let defaults = Preferences.userDefaults
        defaults.set(interface.name, forKey: PrefKey.bindInterfaceName)
        defaults.set(interface.address, forKey: PrefKey.bindAddress)
        clearBindCandidate()
        lastBindScan = nil
        applySettingsNow()
    }
}
