import Foundation

struct IdleSchedule: Equatable {
    enum Mode { case desktop, screensaver, black }
    let saver: Int
    let off: Int

    func mode(after seconds: TimeInterval) -> Mode {
        if off > 0 && seconds >= Double(off) { return .black }
        if saver > 0 && seconds >= Double(saver) { return .screensaver }
        return .desktop
    }

    func next(after seconds: TimeInterval) -> TimeInterval? {
        guard mode(after: seconds) != .black else { return nil }
        return [saver, off].filter { $0 > 0 }.map(Double.init)
            .filter { $0 > seconds }.min().map { $0 - seconds }
    }
}
