import SwiftUI

// Keep the catalog and decoded icons for this connection, including keyboard transitions.
@MainActor final class DockCatalog: ObservableObject {
    @Published private(set) var apps = [DockApp]()
    @Published private(set) var icons = [String: UIImage]()
    @Published private(set) var failed = false
    @Published private(set) var launching: String?
    func update(_ list: [DockApp]) {
        guard !list.isEmpty else { return }
        if failed { failed = false }
        guard list != apps else { return }
        let live = Set(list.map(\.id))
        if icons.keys.contains(where: { !live.contains($0) }) {
            icons = icons.filter { live.contains($0.key) }
        }
        apps = list
    }

    func load(_ remote: Remote) async {
        guard remote.ticket != nil else { return }
        failed = false
        guard let data = await remote.requestTool(DesktopTool(action: "dock"))?.data,
              let list = try? JSONDecoder().decode([DockApp].self, from: data), !list.isEmpty else {
            if !Task.isCancelled { failed = true }
            return
        }
        update(list)
    }

    func loadIcons(_ group: [DockApp], remote: Remote) async {
        let missing = group.filter { !$0.separator && !$0.spacer }.map(\.id).filter { icons[$0] == nil }
        guard !missing.isEmpty, let data = try? JSONEncoder().encode(missing),
              let batch = await remote.requestTool(DesktopTool(action: "dockIcons", data: data))?.apps
        else { return }
        icons.merge(batch.compactMapValues { UIImage(data: $0) }) { _, new in new }
    }

    func open(_ app: DockApp, remote: Remote) async {
        guard launching == nil else { return }
        launching = app.id
        defer { launching = nil }
        if await remote.requestTool(DesktopTool(action: "dockLaunch", name: app.id)) == nil {
            remote.banner = "Couldn’t open \(app.name) on the Mac."
        }
    }
}

struct MacDock: View {
    @ObservedObject var catalog: DockCatalog
    @ObservedObject var space: Workspace
    let remote: Remote
    let laptop: Bool
    let height: CGFloat
    let settings: () -> Void
    let keyboardVisible: Bool
    let keyboard: () -> Void

    private func control(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .frame(width: 44, height: 48).contentShape(Rectangle())
        }.accessibilityLabel(title)
    }

    private func icon(_ app: DockApp) -> some View {
        let active = app.bundle == space.bundle
        let side = min(44, max(20, height - 14))
        return VStack(spacing: 1) {
            ZStack {
                if let image = catalog.icons[app.id] {
                    Image(uiImage: image).resizable().scaledToFit()
                } else if app.role == "AXWindowDockItem" || app.role == "AXMinimizedWindowDockItem" {
                    Image(systemName: "macwindow").font(.title2)
                } else {
                    RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.12)).padding(4)
                    Text(String(app.name.prefix(1))).font(.headline)
                }
                if catalog.launching == app.id {
                    ProgressView().padding(5).background(.black.opacity(0.7), in: Circle())
                }
            }.frame(width: side, height: side)
            Circle().fill(.white).frame(width: 4, height: 4)
                .opacity(app.running ? 0.9 : 0)
        }
        .frame(width: 46, height: height - 8)
        .background(.white.opacity(active ? 0.12 : 0), in: .rect(cornerRadius: 13))
        .contentShape(Rectangle())
        .accessibilityHidden(true)
        .overlay { DockMenuButton(app: app, remote: remote, active: active) }
    }

    var body: some View {
        let groups = Array(stride(from: 0, to: catalog.apps.count, by: DockApp.batchSize))
        HStack(spacing: 0) {
            Group {
                if catalog.failed {
                    Button("Retry Dock", systemImage: "arrow.clockwise") {
                        Task { await catalog.load(remote) }
                    }.font(.footnote)
                } else if catalog.apps.isEmpty {
                    ProgressView().accessibilityLabel("Loading Mac apps")
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 1) {
                            ForEach(groups, id: \.self) { start in
                                let batch = Array(catalog.apps.dropFirst(start).prefix(DockApp.batchSize))
                                HStack(spacing: 1) {
                                    ForEach(batch) { app in
                                        if app.separator {
                                            Divider().frame(height: min(30, height - 12)).padding(.horizontal, 5)
                                        } else if app.spacer {
                                            Color.clear.frame(width: app.role == "AXSmallSpacerDockItem" ? 16 : 44)
                                        } else {
                                            icon(app)
                                        }
                                    }
                                }
                                .task(id: batch.map(\.id)) { await catalog.loadIcons(batch, remote: remote) }
                            }
                        }
                    }
                }
            }.frame(maxWidth: .infinity)
            if !laptop {
                Divider().frame(height: 32).padding(.horizontal, 3)
                control("Workspace", "slider.horizontal.3") { space.panel = true }
                control("Computer settings", "gearshape", perform: settings)
                control(keyboardVisible ? "Hide keyboard" : "Show keyboard",
                        keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard", perform: keyboard)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(height: height - 8).padding(.horizontal, 6).padding(.vertical, 4)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.22)))
        .environment(\.colorScheme, .dark)
        .task(id: remote.ticket) { await catalog.load(remote) }
        .onAppear { space.dockVisible = true }
        .onDisappear { space.dockVisible = false }
    }
}
