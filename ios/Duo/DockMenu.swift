import SwiftUI

// One request per long press. Commands refer to live elements on the Mac.
@MainActor private final class DockMenuSession {
    private let token = UUID().uuidString
    private let remote: Remote
    private let ticket: String?
    private var dismissed = false
    private var selected = false
    private var loaded = false

    init(remote: Remote) {
        self.remote = remote
        ticket = remote.ticket
    }

    func load(_ app: DockApp) async -> [UIMenuElement] {
        let response = await remote.requestTool(DesktopTool(action: "dockMenu", name: app.id, detail: token))
        loaded = true
        if dismissed {
            dismiss()
            return []
        }
        guard let data = response?.data, let rows = try? JSONDecoder().decode([DockCommand].self, from: data),
              !rows.isEmpty else {
            return [UIAction(title: "Mac menu unavailable", attributes: .disabled) { _ in }]
        }
        return sections(rows)
    }

    private func sections(_ rows: [DockCommand]) -> [UIMenuElement] {
        rows.split(whereSeparator: { $0.title.isEmpty }).map { group in
            let items: [UIMenuElement] = group.map { row in
                if row.enabled && !row.children.isEmpty {
                    return UIMenu(title: row.title, children: sections(row.children))
                }
                return UIAction(title: row.title, attributes: row.enabled ? [] : .disabled,
                                state: row.marked ? .on : .off) { [self] _ in
                    guard !selected, !dismissed, remote.ticket == ticket else { return }
                    selected = true
                    Task {
                        let request = DesktopTool(action: "dockChoose", name: row.id.uuidString, detail: token)
                        if await remote.requestTool(request) == nil {
                            remote.banner = "The Mac menu changed. Hold the Dock icon to try again."
                        }
                    }
                }
            }
            return UIMenu(options: .displayInline, children: items)
        }
    }

    func dismiss() {
        dismissed = true
        guard loaded, !selected, ticket == remote.ticket else { return }
        loaded = false
        Task { _ = await remote.requestTool(DesktopTool(action: "dockDismiss", detail: token)) }
    }
}

struct DockMenuButton: UIViewRepresentable {
    let app: DockApp
    let remote: Remote
    let active: Bool

    final class Control: UIButton {
        fileprivate var session: DockMenuSession?
        var appID: String?

        override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                             willEndFor configuration: UIContextMenuConfiguration,
                                             animator: UIContextMenuInteractionAnimating?) {
            super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
            let prior = session
            session = nil
            // UIKit may dispatch the selected action during the dismissal animation.
            if let animator { animator.addCompletion { DispatchQueue.main.async { prior?.dismiss() } } }
            else { DispatchQueue.main.async { prior?.dismiss() } }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Control, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 46, height: 52))
    }

    func makeUIView(context: Context) -> Control {
        let button = Control(type: .custom)
        button.preferredMenuElementOrder = .fixed
        button.showsMenuAsPrimaryAction = false
        return button
    }

    func updateUIView(_ button: Control, context: Context) {
        button.accessibilityLabel = app.name
        button.accessibilityValue = active ? "Frontmost" : app.running ? "Running" : ""
        guard button.appID != app.id else { return }
        button.appID = app.id
        let actionID = UIAction.Identifier("openDockItem")
        button.removeAction(identifiedBy: actionID, for: .touchUpInside)
        button.addAction(UIAction(identifier: actionID) { _ in
            Task { await remote.dock.open(app, remote: remote) }
        }, for: .touchUpInside)
        button.menu = UIMenu(title: app.name, children: [
            UIDeferredMenuElement.uncached { [weak button] completion in
                Task { @MainActor in
                    guard let button else { completion([]); return }
                    let session = DockMenuSession(remote: remote)
                    button.session = session
                    completion(await session.load(app))
                }
            }
        ])
    }

    static func dismantleUIView(_ button: Control, coordinator: ()) {
        button.session?.dismiss()
        button.session = nil
    }
}
