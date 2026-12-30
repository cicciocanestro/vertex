import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Mutually exclusive modal surfaces. Keeping them in one value makes invalid
/// combinations (for example settings and diagnostics both open) impossible.
enum ActiveModal: Equatable {
    case add(AddTorrentMode)
    case settings
    case diagnostics
    /// Ids of the torrents whose per-torrent speed limits are being edited.
    case limits([String])
    /// Id of the torrent whose folder or file is being renamed.
    case rename(String)
}

package struct RootView: View {
    @ObservedObject private var engine: TorrentEngine

    package init() {
        self.engine = .shared
    }

    #if DEBUG
        /// Test-only initializer: lets the rendering tests start from a specific UI
        /// state (selected torrent, active modal, search query) without driving the
        /// view through AppKit. Production always uses `init()`.
        @MainActor
        init(
            engine: TorrentEngine,
            filter: TorrentFilter = .all,
            sort: TorrentSort = .recent,
            sortAscending: Bool = false,
            search: String = "",
            selectedID: String? = nil,
            showAddSheet: Bool = false,
            addMode: AddTorrentMode = .magnet,
            showSettings: Bool = false,
            showDiagnostics: Bool = false,
            dropTargeted: Bool = false,
            pendingDeletions: [Torrent] = [],
            showDeleteConfirmation: Bool = false
        ) {
            self.engine = engine
            engine.select(selectedID)
            let modal: ActiveModal?
            if showDiagnostics {
                modal = .diagnostics
            } else if showSettings {
                modal = .settings
            } else if showAddSheet {
                modal = .add(addMode)
            } else {
                modal = nil
            }
            // `@AppStorage` cannot be assigned from an initializer, and it reads the
            // process' UserDefaults when the view is installed: writing here is what
            // makes the DEBUG initializer drive the persisted state. The test runner
            // has its own suite, so the app preferences are never touched.
            let defaults = Preferences.userDefaults
            defaults.set(filter.rawValue, forKey: PrefKey.uiFilter)
            defaults.set(sort.rawValue, forKey: PrefKey.uiSort)
            defaults.set(sortAscending, forKey: PrefKey.uiSortAscending)
            _search = StateObject(wrappedValue: UIState(search))
            _activeModal = StateObject(wrappedValue: UIState(modal))
            _dropTargeted = StateObject(wrappedValue: UIState(dropTargeted))
            _pendingDeletions = StateObject(wrappedValue: UIState(pendingDeletions))
            _showDeleteConfirmation = StateObject(wrappedValue: UIState(showDeleteConfirmation))
        }
    #endif

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow

    // Filter, sort and inspector width survive a relaunch. They live in
    // UserDefaults and not in UIState, so the list opens the way the user left
    // it. The search field is deliberately not persisted: a stale query would
    // hide the whole library on the next launch.
    @AppStorage(PrefKey.uiFilter) private var filterRaw = TorrentFilter.all.rawValue
    @AppStorage(PrefKey.uiSort) private var sortRaw = TorrentSort.recent.rawValue
    @AppStorage(PrefKey.uiSortAscending) private var sortAscending = TorrentSort.recent.defaultAscending
    @AppStorage(PrefKey.uiInspectorWidth) private var inspectorWidth = Double(InspectorResize.defaultValue)
    @StateObject private var liveInspectorWidth = UIState<Double?>(nil)
    @StateObject private var search = UIState("")
    @StateObject private var activeModal = UIState<ActiveModal?>(nil)
    @StateObject private var dropTargeted = UIState(false)
    @StateObject private var pendingDeletions = UIState<[Torrent]>([])
    @StateObject private var showDeleteConfirmation = UIState(false)

    @FocusState private var searchFocused: Bool

    /// A corrupted or outdated value falls back to the default instead of
    /// leaving the list with an impossible filter.
    private var filter: TorrentFilter { TorrentFilter(rawValue: filterRaw) ?? .all }
    private var sort: TorrentSort { TorrentSort(rawValue: sortRaw) ?? .recent }

    private var filterBinding: Binding<TorrentFilter> {
        Binding(get: { filter }, set: { filterRaw = $0.rawValue })
    }

    private var sortBinding: Binding<TorrentSort> {
        Binding(get: { sort }, set: { sortRaw = $0.rawValue })
    }

    /// Clamped on read as well as on write: a window that was shrunk on another
    /// display must not produce a negative or oversized inspector.
    private var inspectorWidthValue: CGFloat {
        InspectorResize.clamped(CGFloat(liveInspectorWidth.value ?? inspectorWidth))
    }

    package var body: some View {
        styledLayout
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: engine.selectedID)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: engine.selectedIDs.count > 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: engine.toast?.id)
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: activeModal.value)
            .onChange(of: filterRaw) { _, _ in
                pruneSelectionToVisible()
            }
            .onChange(of: search.value) { _, _ in
                pruneSelectionToVisible()
            }
            .alert(
                RootActionFactory.deletionTitle(count: pendingDeletions.value.count),
                isPresented: $showDeleteConfirmation.value,
                presenting: pendingDeletions.value.isEmpty ? nil : pendingDeletions.value
            ) { targets in
                Button(L("Rimuovi solo dalla lista")) {
                    engine.remove(targets, deleteFiles: false)
                }
                Button(L("Rimuovi e sposta i file nel Cestino"), role: .destructive) {
                    engine.remove(targets, deleteFiles: true)
                }
                Button(L("Annulla"), role: .cancel) {}
            } message: { targets in
                Text(
                    RootActionFactory.deletionMessage(
                        count: targets.count,
                        name: targets.first?.name
                    ))
            }
            .sheet(isPresented: addSheetPresented) {
                AddTorrentSheet(
                    engine: engine,
                    initialMode: addMode,
                    onClose: {
                        if case .add = activeModal.value {
                            activeModal.value = nil
                        }
                    }
                )
                .defaultAppStorage(Preferences.userDefaults)
            }
            .modifier(RootEventHandlers(actions: rootActions))
            .onAppear {
                let openMainWindow = openWindow
                MenuBarController.openMainWindowHandler = {
                    openMainWindow(id: "main")
                }
                DispatchQueue.main.async {
                    MenuBarController.consumePendingCommand()
                }
            }
            .onDrop(of: [.fileURL, .text], isTargeted: $dropTargeted.value) { providers in
                handleRootDrop(providers)
            }
            #if DEBUG
                .onAppear {
                    if ProcessInfo.processInfo.environment["VERTEX_DEMO_SELECT"] == "1" {
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 700_000_000)
                            if engine.selectedID == nil, let first = engine.torrents.first {
                                select(first)
                            }
                        }
                    }

                    switch ProcessInfo.processInfo.environment["VERTEX_DEMO_SHEET"] {
                    case "add":
                        activeModal.value = .add(.magnet)
                    case "settings":
                        activeModal.value = .settings
                    case "diagnostics":
                        activeModal.value = .diagnostics
                    default:
                        break
                    }

                    if ProcessInfo.processInfo.environment["VERTEX_DEMO_TOAST"] == "1" {
                        engine.showToast(
                            L("Download completato"),
                            kind: .success,
                            detail: "Big.Buck.Bunny.4K.OPEN.MOVIE.mkv",
                            actionTitle: L("Mostra nel Finder"),
                            action: .reveal(path: NSHomeDirectory() + "/Downloads")
                        )
                    }
                }
            #endif
    }

    @ViewBuilder
    private var styledLayout: some View {
        #if DEBUG
            if let debugDynamicTypeSize {
                layout.dynamicTypeSize(debugDynamicTypeSize)
            } else {
                layout
            }
        #else
            layout
        #endif
    }

    #if DEBUG
        /// Pinning the type size unconditionally hid every large-text layout from
        /// development and from the rendering tests: only an explicit
        /// `VERTEX_DYNAMIC_TYPE` now overrides the system setting.
        private var debugDynamicTypeSize: DynamicTypeSize? {
            switch ProcessInfo.processInfo.environment["VERTEX_DYNAMIC_TYPE"] {
            case "xSmall": return .xSmall
            case "small": return .small
            case "medium": return .medium
            case "large": return .large
            case "xLarge": return .xLarge
            case "xxLarge": return .xxLarge
            case "xxxLarge": return .xxxLarge
            default: return nil
            }
        }
    #endif

    private var layout: some View {
        ZStack(alignment: .bottom) {
            AmbientBackground()
            // A modal is app-modal: disabling the background keeps Tab focus
            // and the list/status controls out of the modal's interaction scope.
            mainColumn.disabled(hasModalOverlay)
            dropLayer
            modalLayer
            toastLayer
        }
    }

    @ViewBuilder
    private var modalLayer: some View {
        if case .diagnostics = activeModal.value {
            modalBackdrop {
                NetworkDiagnosticsView(
                    engine: engine,
                    onClose: { activeModal.value = nil },
                    onOpenSettings: { activeModal.value = .settings }
                )
                .onExitCommand { activeModal.value = nil }
            }
        } else if case .settings = activeModal.value {
            modalBackdrop {
                SettingsSheet(
                    engine: engine,
                    onClose: { activeModal.value = nil },
                    onOpenDiagnostics: { activeModal.value = .diagnostics }
                )
                .onExitCommand { activeModal.value = nil }
            }
        } else if case .limits(let ids) = activeModal.value {
            let targets = ids.compactMap { engine.torrent(withID: $0) }
            // Always mount the sheet, even with no surviving targets: gating
            // on `!targets.isEmpty` would unmount it while `activeModal`
            // stays set, leaving an invisible modal with the main column
            // disabled and no Esc handler. The sheet itself disables its
            // actions when the target list is empty.
            modalBackdrop {
                TorrentLimitsSheet(
                    engine: engine,
                    torrents: targets,
                    onClose: { activeModal.value = nil }
                )
                .onExitCommand { activeModal.value = nil }
            }
        } else if case .rename(let id) = activeModal.value {
            // Mounted even when the torrent is gone, like the limits sheet.
            modalBackdrop {
                RenameSheet(
                    engine: engine,
                    torrent: engine.torrent(withID: id),
                    onClose: { activeModal.value = nil }
                )
                .onExitCommand { activeModal.value = nil }
            }
        }
    }

    private func modalBackdrop<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            Color.black
                .opacity(scheme == .dark ? 0.42 : 0.18)
                .ignoresSafeArea()

            content()
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Palette(scheme: scheme).strokeStrong, lineWidth: 1)
                        .allowsHitTesting(false)
                )
                .shadow(color: Color.black.opacity(0.42), radius: 45, x: 0, y: 20)
                .padding(24)
                .accessibilityAddTraits(.isModal)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.985)))
        .zIndex(3)
    }

    private var mainColumn: some View {
        let result = listResult
        let visible = result.torrents
        let visibleBatch = visibleSelectedTorrents(in: visible)
        return VStack(spacing: 0) {
            headerBar
            filterBar(counts: result.counts)
            if visibleBatch.count > 1 {
                multiSelectionBar(batch: visibleBatch)
            }

            HStack(spacing: 0) {
                content(torrents: visible)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let torrent = selectedTorrent {
                    InspectorResizeHandle(
                        width: inspectorWidthValue,
                        onPreviewWidth: { liveInspectorWidth.value = Double($0) },
                        onCommitWidth: {
                            liveInspectorWidth.value = nil
                            inspectorWidth = Double($0)
                        }
                    )
                    inspector(for: torrent)
                }
            }
            .clipped()

            StatusBarView(
                engine: engine,
                onOpenDiagnostics: {
                    guard !showDeleteConfirmation.value else { return }
                    activeModal.value = .diagnostics
                }
            )
        }
    }

    private func multiSelectionBar(batch: [Torrent]) -> some View {
        let palette = Palette(scheme: scheme)
        return HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(Typography.captionMediumText)
                .foregroundStyle(palette.mintText)

            Text(LF("%ld selezionati", batch.count))
                .font(Typography.smallSemiboldText)
                .foregroundStyle(palette.text)

            Spacer()

            Button {
                engine.resume(batch)
            } label: {
                Label(L("Riprendi"), systemImage: "play.fill")
            }
            .buttonStyle(SmallButtonStyle())

            Button {
                engine.pause(batch)
            } label: {
                Label(L("Pausa"), systemImage: "pause.fill")
            }
            .buttonStyle(SmallButtonStyle())

            Button {
                requestDeletion(batch)
            } label: {
                Label(L("Rimuovi…"), systemImage: "trash")
            }
            .buttonStyle(SmallButtonStyle())

            IconButton(icon: "xmark", help: "Deseleziona", size: 22) {
                select(nil)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .vertexCard(palette, radius: 10)
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var headerBar: some View {
        HeaderBar(
            engine: engine,
            search: $search.value,
            searchFocused: $searchFocused,
            onAdd: openAddSheet,
            onSettings: {
                guard !showDeleteConfirmation.value else { return }
                activeModal.value = .settings
            }
        )
    }

    private func filterBar(counts: [TorrentFilter: Int]) -> some View {
        FilterBar(
            filter: filterBinding,
            sort: sortBinding,
            sortAscending: $sortAscending,
            counts: counts
        )
    }

    private func inspector(for torrent: Torrent) -> some View {
        InspectorView(
            engine: engine,
            torrent: torrent,
            onClose: { select(nil) },
            onDeleteWithFiles: { requestDeletion([$0]) },
            onEditLimits: {
                guard !showDeleteConfirmation.value else { return }
                activeModal.value = .limits([torrent.id])
            },
            onRename: { requestRename(torrent) }
        )
        .id(torrent.id)
        .frame(width: inspectorWidthValue)
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    @ViewBuilder
    private var toastLayer: some View {
        if let toast = engine.toast {
            ToastView(
                toast: toast,
                onDismiss: { engine.dismissToast() },
                onAction: handleToastAction
            )
            .padding(.horizontal, 20)
            // Sit above the status bar, and above the multi-selection bar when
            // that one is visible, instead of covering the controls.
            .padding(
                .bottom,
                RootActionFactory.toastBottomPadding(
                    multiSelection: visibleSelectedTorrents(in: listResult.torrents).count > 1
                )
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .zIndex(4)
        }
    }

    @ViewBuilder
    private var dropLayer: some View {
        if dropTargeted.value,
            RootActionFactory.acceptsDrop(
                modalOpen: hasModalOverlay,
                isReady: engine.isReady,
                isRestartingSession: engine.isRestartingSession
            )
        {
            DropOverlay()
                .zIndex(2)
        }
    }

    @ViewBuilder
    private func content(torrents: [Torrent]) -> some View {
        if engine.isStarting {
            LoadingStateView()
        } else if let error = engine.startupError {
            EngineUnavailableView(message: error) {
                engine.retryStartup()
            }
        } else if engine.isReady && !engine.hasLoadedSnapshot && engine.torrents.isEmpty {
            LoadingStateView()
        } else if engine.torrents.isEmpty && search.value.isEmpty {
            EmptyStateView(
                onAdd: openAddSheet,
                onPasteMagnet: pasteMagnet,
                onOpenSettings: {
                    guard !showDeleteConfirmation.value else { return }
                    activeModal.value = .settings
                }
            )
        } else if torrents.isEmpty {
            NoResultsView(query: search.value) {
                search.value = ""
                filterRaw = TorrentFilter.all.rawValue
            }
        } else {
            let visibleIDs = torrents.map(\.id)
            TorrentListView(
                engine: engine,
                torrents: torrents,
                selectedIDs: engine.selectedIDs,
                onSelectClick: { clicked, command, shift in
                    engine.selectClick(
                        clicked.id,
                        visibleIDs: visibleIDs,
                        command: command,
                        shift: shift
                    )
                },
                onSelectAll: {
                    engine.selectAll(visibleIDs: visibleIDs)
                },
                onDeleteSelection: { targets in
                    requestDeletion(targets)
                },
                onEditLimits: { targets in
                    let ids = targets.map(\.id)
                    guard !ids.isEmpty, !showDeleteConfirmation.value else { return }
                    activeModal.value = .limits(ids)
                },
                onRename: requestRename
            )
        }
    }

    private func requestRename(_ torrent: Torrent) {
        guard torrent.hasMetadata, !showDeleteConfirmation.value else { return }
        activeModal.value = .rename(torrent.id)
    }

    private var selectedTorrent: Torrent? {
        guard let id = engine.selectedID else { return nil }
        return engine.torrent(withID: id)
    }

    /// Settings, diagnostics, the add sheet and the deletion confirmation alert
    /// are app-modal: torrent shortcuts must not act on the list behind them.
    private var hasModalOverlay: Bool {
        activeModal.value != nil || showDeleteConfirmation.value
    }

    private func visibleSelectedTorrents(in visible: [Torrent]) -> [Torrent] {
        guard !engine.selectedIDs.isEmpty else { return [] }
        return visible.filter { engine.selectedIDs.contains($0.id) }
    }

    private func pruneSelectionToVisible() {
        guard !engine.selectedIDs.isEmpty else { return }
        let visibleIDs = listResult.torrents.map(\.id)
        let pruned = TorrentListSelection.pruned(
            current: engine.selectedIDs,
            anchor: engine.selectionAnchorID,
            visibleIDs: visibleIDs
        )
        if pruned.selectedIDs != engine.selectedIDs || pruned.anchorID != engine.selectionAnchorID {
            engine.setSelection(pruned)
        }
    }

    private var listResult: TorrentListResult {
        TorrentListPipeline.applyWithCounts(
            to: engine.torrents,
            filter: filter,
            search: search.value,
            sort: sort,
            ascending: sortAscending
        )
    }

    private var addSheetPresented: Binding<Bool> {
        Binding(
            get: {
                if case .add = activeModal.value { return true }
                return false
            },
            set: { presented in
                if !presented, case .add = activeModal.value {
                    activeModal.value = nil
                }
            }
        )
    }

    private var addMode: AddTorrentMode {
        if case .add(let mode) = activeModal.value { return mode }
        return .magnet
    }

    private func openAddSheet() {
        guard !hasModalOverlay else { return }
        guard
            RootActionFactory.canPresentAdd(
                modalOpen: hasModalOverlay,
                isReady: engine.isReady,
                isRestartingSession: engine.isRestartingSession
            )
        else {
            engine.showToast(L("Motore non disponibile."), kind: .error)
            return
        }
        activeModal.value = .add(.magnet)
    }

    private func select(_ torrent: Torrent?) {
        engine.select(torrent?.id)
    }

    private func requestDeletion(_ torrents: [Torrent]) {
        guard !showDeleteConfirmation.value, !torrents.isEmpty else { return }
        pendingDeletions.value = torrents
        showDeleteConfirmation.value = true
    }

    /// Built outside the body so the guards and side effects can be unit-tested
    /// without installing the window.
    private var rootActions: RootEventHandlerActions {
        RootActionFactory.make(
            engine: engine,
            RootActionDependencies(
                isModalOpen: { hasModalOverlay },
                isConfirmationOpen: { showDeleteConfirmation.value },
                selectedTorrent: { selectedTorrent },
                selectedTorrents: { visibleSelectedTorrents(in: listResult.torrents) },
                setModal: { nextModal in
                    guard !showDeleteConfirmation.value else { return }
                    if case .add = nextModal, hasModalOverlay {
                        return
                    }
                    // The Add, Limits and Rename sheets own per-sheet draft state:
                    // replacing them from a shortcut (Cmd+, / Cmd+Shift+D)
                    // would destroy it. The intentional Settings <->
                    // Diagnostics switch goes through the sheets' own
                    // onOpenSettings/onOpenDiagnostics closures, not here.
                    if case .add = activeModal.value {
                        return
                    }
                    if case .limits = activeModal.value {
                        return
                    }
                    if case .rename = activeModal.value {
                        return
                    }
                    activeModal.value = nextModal
                },
                focusSearch: { searchFocused = true },
                toggleInspector: toggleInspector,
                requestDeletion: requestDeletion,
                chooseFile: chooseTorrentFile,
                pasteMagnet: pasteMagnet,
                setFilter: { value in
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) {
                        filterRaw = value.rawValue
                    }
                }
            )
        )
    }

    private func toggleInspector() {
        switch RootActionFactory.inspectorToggle(
            selectedIDs: engine.selectedIDs,
            anchorID: engine.selectionAnchorID,
            visible: listResult.torrents
        ) {
        case .deselect:
            select(nil)
        case .select(let id):
            engine.select(id)
        case .none:
            break
        }
    }

    /// Side effects for actionable toasts. Keeping them here means the toast
    /// model stays a pure value and can be tested without AppKit.
    private func handleToastAction(_ action: ToastMessage.Action) {
        engine.dismissToast()
        if case .openFolder(let path) = action {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            return
        }
        if case .rebind(let name, let address) = action {
            engine.rebind(to: NetworkInterface(name: name, address: address))
            return
        }
        guard case .reveal(let path) = action else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let exists = FileManager.default.fileExists(atPath: path)
            DispatchQueue.main.async {
                let route = RootActionFactory.toastActionRoute(.reveal(path: path)) { _ in exists }
                switch route {
                case .revealExisting(let path):
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                case .revealParent(let path):
                    NSWorkspace.shared.open(URL(fileURLWithPath: path).deletingLastPathComponent())
                case .openFolder, .rebind:
                    break
                }
            }
        }
    }

    private func pasteMagnet() {
        guard !hasModalOverlay else { return }
        guard engine.isReady, !engine.isRestartingSession else {
            engine.showToast(L("Motore non disponibile."), kind: .error)
            return
        }
        guard
            let magnet = RootActionFactory.magnetToAdd(
                from: NSPasteboard.general.string(forType: .string)
            )
        else {
            activeModal.value = .add(.magnet)
            return
        }

        engine.addMagnets(
            magnet,
            destination: nil,
            startPaused: Preferences.startPaused,
            sequential: Preferences.sequentialDefault
        )
    }

    private func chooseTorrentFile() {
        let panel = OpenPanelFactory.torrent(
            allowMultiple: true,
            prompt: L("Aggiungi")
        )

        guard panel.runModal() == .OK else { return }

        let paused = Preferences.startPaused
        let sequential = Preferences.sequentialDefault
        for url in panel.urls {
            _ = engine.addTorrentFile(
                url,
                destination: nil,
                startPaused: paused,
                sequential: sequential
            )
        }
    }

    private func handleRootDrop(_ providers: [NSItemProvider]) -> Bool {
        guard
            RootActionFactory.acceptsDrop(
                modalOpen: hasModalOverlay,
                isReady: engine.isReady,
                isRestartingSession: engine.isRestartingSession
            )
        else { return false }

        let paused = Preferences.startPaused
        let sequential = Preferences.sequentialDefault

        return TorrentDropHandler.handle(providers) { item in
            switch item {
            case .torrent(let url):
                engine.addTorrentFile(
                    url,
                    destination: nil,
                    startPaused: paused,
                    sequential: sequential
                )
            case .magnet(let text):
                engine.addMagnets(
                    text,
                    destination: nil,
                    startPaused: paused,
                    sequential: sequential
                )
            }
        } onRejected: { name in
            engine.showToast(
                L("File ignorato: serve un file .torrent o un link magnet"),
                kind: .info,
                detail: name
            )
        }
    }
}

/// Draggable divider between the torrent list and the inspector. The drag is
/// relative to the width at gesture start; clamping keeps both panes usable.
private struct InspectorResizeHandle: View {
    let width: CGFloat
    let onPreviewWidth: (CGFloat) -> Void
    let onCommitWidth: (CGFloat) -> Void

    @Environment(\.colorScheme) private var scheme
    @StateObject private var hover = UIState(false)
    @StateObject private var dragStart = UIState<CGFloat?>(nil)

    var body: some View {
        let palette = Palette(scheme: scheme)
        ZStack {
            Rectangle()
                .fill(Color.clear)
            Hairline(palette: palette, axis: .vertical)
                .opacity(hover.value ? 1 : 0.55)
                .overlay(
                    Rectangle()
                        .fill(Theme.mint.opacity(hover.value ? 0.5 : 0))
                        .frame(width: hover.value ? 2 : 0)
                        .allowsHitTesting(false)
                )
        }
        .frame(width: 7)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in
            hover.value = inside
            if inside {
                NSCursor.resizeLeftRight.set()
            } else {
                NSCursor.arrow.set()
            }
        }
        .onDisappear {
            dragStart.value = nil
            NSCursor.arrow.set()
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragStart.value == nil { dragStart.value = width }
                    let start = dragStart.value ?? width
                    let next = InspectorResize.dragged(
                        from: start,
                        translation: value.translation.width
                    )
                    onPreviewWidth(next)
                }
                .onEnded { value in
                    let start = dragStart.value ?? width
                    dragStart.value = nil
                    let finalWidth = InspectorResize.dragged(
                        from: start,
                        translation: value.translation.width
                    )
                    onCommitWidth(finalWidth)
                }
        )
        .help(L("Ridimensiona i dettagli"))
        .accessibilityLabel(Text(L("Ridimensiona i dettagli")))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onCommitWidth(InspectorResize.stepped(width, direction: .increment))
            case .decrement:
                onCommitWidth(InspectorResize.stepped(width, direction: .decrement))
            @unknown default:
                break
            }
        }
    }
}

/// Dispatches the menu/shortcut notifications received by `RootView`.
/// The closures do the actual work; this type only maps notifications to
/// actions, which makes the routing testable without a hosted SwiftUI view.
struct RootEventHandlerActions {
    var onAddFile: () -> Void = {}
    var onAddMagnet: () -> Void = {}
    var onPasteMagnet: () -> Void = {}
    var onPauseResume: () -> Void = {}
    var onRemove: () -> Void = {}
    var onReveal: () -> Void = {}
    var onMoveStorage: () -> Void = {}
    var onRename: () -> Void = {}
    var onCopyMagnet: () -> Void = {}
    var onRecheck: () -> Void = {}
    var onFind: () -> Void = {}
    var onToggleInspector: () -> Void = {}
    var onSettings: () -> Void = {}
    var onDiagnostics: () -> Void = {}
    var onFilter: (String) -> Void = { _ in }

    func handle(_ notification: Notification.Name, object: Any? = nil) {
        switch notification {
        case .vertexAddFile: onAddFile()
        case .vertexAddMagnet: onAddMagnet()
        case .vertexPasteMagnet: onPasteMagnet()
        case .vertexPauseResume: onPauseResume()
        case .vertexRemove: onRemove()
        case .vertexReveal: onReveal()
        case .vertexMoveStorage: onMoveStorage()
        case .vertexRename: onRename()
        case .vertexCopyMagnet: onCopyMagnet()
        case .vertexRecheck: onRecheck()
        case .vertexFind: onFind()
        case .vertexToggleInspector: onToggleInspector()
        case .vertexSettings: onSettings()
        case .vertexDiagnostics: onDiagnostics()
        case .vertexFilter:
            guard let raw = object as? String else { return }
            onFilter(raw)
        default:
            return
        }
    }
}

private struct RootEventHandlers: ViewModifier {
    let actions: RootEventHandlerActions

    func body(content: Content) -> some View {
        content.onReceive(
            Publishers.MergeMany(
                AppCommand.notifications.map {
                    NotificationCenter.default.publisher(for: $0)
                }
            )
        ) { note in
            actions.handle(note.name, object: note.object)
        }
    }
}
