import Foundation
import ServiceManagement

/// ServiceManagement can block on synchronous XPC for minutes. Keep only one
/// read in flight and let HTTP requests use the last completed snapshot.
@MainActor
final class ServiceStatusCache {
    struct Snapshot: Sendable {
        var launchAtLogin = false
        var lockScreenAccess = false
    }

    private let read: @Sendable () -> Snapshot
    private var snapshot = Snapshot()
    private var refreshing = false
    private var nextRead = ContinuousClock.now
    private var onUpdate: (@MainActor (Snapshot) -> Void)?

    init(read: @escaping @Sendable () -> Snapshot = {
        Snapshot(launchAtLogin: SMAppService.mainApp.status == .enabled,
                 lockScreenAccess: SMAppService.daemon(plistName: PrivilegedDaemonService.plistName).status == .enabled)
    }) {
        self.read = read
    }

    private var needsRefresh = false

    func invalidate() {
        nextRead = .now
        needsRefresh = refreshing
    }

    @discardableResult
    func current(onUpdate: (@MainActor (Snapshot) -> Void)? = nil) -> Snapshot {
        if let onUpdate { self.onUpdate = onUpdate }
        guard !refreshing, .now >= nextRead else { return snapshot }
        refreshing = true
        DispatchQueue.global(qos: .utility).async { [weak self, read] in
            let result = read()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshing = false
                if self.needsRefresh {
                    self.needsRefresh = false
                    self.current()
                    return
                }
                self.snapshot = result
                self.nextRead = .now + .seconds(5)
                self.onUpdate?(result)
            }
        }
        return snapshot
    }
}
