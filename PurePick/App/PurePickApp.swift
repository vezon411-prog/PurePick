import SwiftUI

@main
struct PurePickApp: App {
    @StateObject private var library = PhotoLibraryService()
    @StateObject private var ledger = DecisionLedgerStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        PPTheme.configureSystemBarsOnce()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(library: library, ledger: ledger)
                .preferredColorScheme(.dark)
                .onAppear {
                    let ledgerRef = ledger
                    library.onLibraryValidIDsChanged = { [weak ledgerRef] validIDs in
                        ledgerRef?.reconcileWithLibrary(validAssetIDs: validIDs)
                    }
                    if library.hasReadAccess {
                        Task {
                            await library.reloadLibraryIndex()
                        }
                    }
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .background || newPhase == .inactive {
                        ledger.flushToDiskNow()
                    }
                }
        }
    }
}
