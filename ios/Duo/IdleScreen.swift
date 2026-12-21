import SwiftUI
import UIKit.UIGestureRecognizerSubclass

@MainActor
final class IdleClock: ObservableObject {
    @Published private(set) var mode = IdleSchedule.Mode.desktop
    private var last = ProcessInfo.processInfo.systemUptime
    private var holding = false
    private var task: Task<Void, Never>?
    private var schedule: IdleSchedule?

    func configure(_ value: IdleSchedule?) {
        schedule = value
        wake()
    }

    func activity(holding: Bool? = nil) {
        if let holding { self.holding = holding }
        last = ProcessInfo.processInfo.systemUptime
    }

    func wake() {
        task?.cancel()
        activity()
        mode = .desktop
        guard let schedule else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = self?.advance(schedule) else { return }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            }
        }
    }

    private func advance(_ schedule: IdleSchedule) -> TimeInterval? {
        if holding { activity() }
        let seconds = ProcessInfo.processInfo.systemUptime - last
        let next = schedule.mode(after: seconds)
        if next != mode { mode = next }
        return schedule.next(after: seconds)
    }
}

// Observe touches reaching UIKit without recognizing a gesture
// or competing with taps, swipes, and long presses on the trackpad.
struct ActivityMonitor: UIViewRepresentable {
    let clock: IdleClock

    final class Observer: UIGestureRecognizer {
        weak var clock: IdleClock?
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            clock?.activity(holding: true)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if numberOfTouches <= touches.count { state = .failed }
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
        override func reset() {
            super.reset()
            clock?.activity(holding: false)
        }
    }

    final class Anchor: UIView {
        let observer = Observer(target: nil, action: nil)
        override func didMoveToWindow() {
            super.didMoveToWindow()
            observer.view?.removeGestureRecognizer(observer)
            observer.cancelsTouchesInView = false
            observer.delaysTouchesEnded = false
            window?.addGestureRecognizer(observer)
        }
    }

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) { view.observer.clock = clock }
}

struct IdleScreen: View {
    @AppStorage(SaverStyle.key) private var style = SaverStyle.toasters
    let mode: IdleSchedule.Mode
    let wake: () -> Void

    var body: some View {
        ZStack {
            Color.black
            if mode == .screensaver { SaverAnimation(style: style).allowsHitTesting(false) }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: wake)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mode == .black ? "Screen off" : style.rawValue)
        .accessibilityHint("Tap to return")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { wake() }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }
}
