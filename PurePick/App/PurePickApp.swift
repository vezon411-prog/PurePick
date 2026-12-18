import SwiftUI

@main
struct PurePickApp: App {
    @StateObject private var library = PhotoLibraryService()
    @StateObject private var ledger = DecisionLedgerStore()
    @StateObject private var permissions = DevicePermissionManager()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        PPTheme.configureSystemBarsOnce()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(library: library, ledger: ledger, permissions: permissions)
                .preferredColorScheme(permissions.appearanceMode.colorScheme)
                .tint(PPTheme.accentBlue)
                .onAppear {
                    let ledgerRef = ledger
                    let permRef = permissions
                    library.onLibraryValidIDsChanged = { [weak ledgerRef] validIDs in
                        ledgerRef?.reconcileWithLibrary(validAssetIDs: validIDs)
                    }
                    ledger.onEarliestIceboxUnlockChanged = { [weak permRef] earliestDate in
                        permRef?.syncIceboxNotificationSchedule(earliestUnlockDate: earliestDate)
                    }
                    Task {
                        await permissions.refreshSystemPermissionStatuses()
                        permissions.syncIceboxNotificationSchedule(
                            earliestUnlockDate: ledger.earliestPendingIceboxUnlockDate
                        )
                        await library.refreshAuthorizationOnForeground()
                        await permissions.autoUnlockOnForegroundIfEligible()
                    }
                }
                .onChange(of: scenePhase) { newPhase in
                    switch newPhase {
                    case .active:
                        Task {
                            await permissions.refreshSystemPermissionStatuses()
                            await library.refreshAuthorizationOnForeground()
                            await permissions.autoUnlockOnForegroundIfEligible()
                        }
                    case .inactive:
                        ledger.flushToDiskNow()
                    case .background:
                        ledger.flushToDiskNow()
                        permissions.lockIfRequiredOnBackground()
                    @unknown default:
                        break
                    }
                }
        }
    }
}
