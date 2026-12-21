import SwiftUI

// An offscreen text client gives iOS ownership of the keyboard and input
// methods. Keep a bounded context for corrections, never the Mac's document.
struct SystemKeyboard: UIViewRepresentable {
    static let shortcutHeight: CGFloat = 50
    let remote: Remote
    let active: Bool
    let context: Int
    let accessory: AnyView?
    let topChanged: (CGFloat?) -> Void

    final class Field: UITextField, UITextFieldDelegate {
        weak var remote: Remote?
        var wantsKeyboard = false
        var context = 0
        var topChanged: ((CGFloat?) -> Void)?
        private var previous = ""
        private var shortcuts: UIHostingController<AnyView>?

        // Let UIKit position and animate the shortcuts with the keyboard.
        // The keyboard frame notification includes the accessory's height.
        func installShortcuts(_ content: AnyView?) {
            if let content, let shortcuts {
                shortcuts.rootView = content
                return
            }
            guard content != nil || shortcuts != nil else { return }
            if let content {
                let bar = UIInputView(frame: CGRect(x: 0, y: 0, width: 390, height: SystemKeyboard.shortcutHeight),
                                      inputViewStyle: .keyboard)
                bar.autoresizingMask = [.flexibleWidth]
                let host = UIHostingController(rootView: content)
                host.safeAreaRegions = []
                host.view.backgroundColor = .clear
                host.view.frame = bar.bounds
                host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                bar.addSubview(host.view)
                shortcuts = host
                inputAccessoryView = bar
            } else {
                inputAccessoryView = nil
                shortcuts = nil
            }
            if isFirstResponder { reloadInputViews() }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            delegate = self
            autocorrectionType = .yes
            autocapitalizationType = .none
            keyboardType = .default
            smartQuotesType = .no
            smartDashesType = .no
            addTarget(self, action: #selector(changed), for: .editingChanged)
            NotificationCenter.default.addObserver(self, selector: #selector(frameChanged),
                name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        }
        required init?(coder: NSCoder) { fatalError() }

        @objc private func frameChanged(_ notification: Notification) {
            guard let window, let rect = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let local = window.convert(rect, from: window.screen.coordinateSpace)
            let docked = local.maxY >= window.bounds.maxY - 1 && local.minY < window.bounds.maxY
            if docked && isFirstResponder {
                let height = window.bounds.maxY - local.minY - (inputAccessoryView?.bounds.height ?? 0)
                ActionsKeyboard.remember(height, in: window.bounds.size)
            }
            topChanged?(docked && isFirstResponder ? local.minY : nil)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { updateFocus() }
        }

        func updateFocus() {
            if wantsKeyboard && !isFirstResponder && window != nil {
                becomeFirstResponder()
            } else if !wantsKeyboard && isFirstResponder {
                reset()
                resignFirstResponder()
            }
        }

        func reset() {
            previous = ""
            text = ""
        }

        override func deleteBackward() {
            if !hasText && markedTextRange == nil {
                remote?.send("key", "Backspace")
            } else {
                super.deleteBackward()
            }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            reset()
            remote?.send("key", "Enter")
            return false
        }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange,
                       replacementString string: String) -> Bool {
            guard let remote, !remote.modifiers.isEmpty else { return true }
            if string.isEmpty || KeyboardEdit.shortcut(string) != nil {
                reset()
                remote.send("key", KeyboardEdit.shortcut(string) ?? "Backspace")
                return false
            }
            remote.modifiers.removeAll()
            return true
        }

        @objc private func changed() {
            guard markedTextRange == nil, let remote, remote.ready, wantsKeyboard else { return }
            let current = text ?? ""
            let edit = KeyboardEdit(previous: previous, current: current)
            for _ in 0..<edit.backspaces { remote.send("key", "Backspace") }
            if !edit.insertion.isEmpty { remote.send("text", edit.insertion) }
            previous = current
            if current.count > 64 {
                previous = String(current.suffix(32))
                text = previous
            }
        }
    }

    func makeUIView(context: Context) -> Field { Field(frame: .zero) }

    func updateUIView(_ field: Field, context: Context) {
        field.remote = remote
        field.topChanged = topChanged
        if field.context != self.context {
            field.context = self.context
            field.reset()
        }
        field.installShortcuts(accessory)
        field.wantsKeyboard = active
        field.updateFocus()
    }

    static func dismantleUIView(_ field: Field, coordinator: ()) {
        field.topChanged = nil
        field.wantsKeyboard = false
        field.updateFocus()
        field.installShortcuts(nil)
    }
}
