import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private struct ResultIcon: View {
    let state: ActionStatus.ContentState

    var body: some View {
        Image(systemName: state.symbol)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(state.tint)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(state.phase == .reply ? "Reply received" : state.message)
    }
}

private struct ResultRow: View {
    let state: ActionStatus.ContentState

    var body: some View {
        HStack(spacing: 13) {
            ResultIcon(state: state)
                .font(.system(size: 36, weight: .semibold))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Label("Laptop Mode", systemImage: "laptopcomputer")
                    .font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.72))
                Text(state.message)
                    .font(.headline).foregroundStyle(.white)
                    .lineLimit(state.phase == .reply ? 4 : 2).minimumScaleFactor(0.82)
                    .privacySensitive(state.phase == .reply)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

struct LaptopIsland: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ActionStatus.self) { context in
            ResultRow(state: context.state)
                .padding(16)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(context.state.tint)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    ResultRow(state: state).padding(.horizontal, 8).padding(.bottom, 8)
                }
            } compactLeading: {
                ResultIcon(state: state).font(.system(size: 18, weight: .semibold))
            } compactTrailing: {
                Text(state.label)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(state.tint)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
            } minimal: {
                ResultIcon(state: state).font(.system(size: 17, weight: .semibold))
            }
            .keylineTint(state.tint)
        }
    }
}

struct PowerEntry: TimelineEntry {
    let date: Date
    let battery: String
}
struct PowerProvider: TimelineProvider {
    func placeholder(in context: Context) -> PowerEntry { .init(date: .now, battery: "80%") }
    func getSnapshot(in context: Context, completion: @escaping (PowerEntry) -> Void) {
        completion(.init(date: .now, battery: BatteryCache.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PowerEntry>) -> Void) {
        completion(Timeline(entries: [PowerEntry(date: .now, battery: BatteryCache.read())], policy: .never))
    }
}
struct QuickWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LaptopQuick", provider: PowerProvider()) { entry in
            VStack(alignment: .leading) {
                Link(destination: URL(string: "laptopmode://connect")!) {
                    Label("Connect", systemImage: "laptopcomputer").font(.headline)
                }
                Text("Last seen · " + entry.battery).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(intent: QuickMacIntent(.wake)) { Label("Wake", systemImage: "sun.max") }
                    Button(intent: QuickMacIntent(.lock)) { Label("Lock", systemImage: "lock") }
                }
                HStack {
                    Button(intent: QuickMacIntent(.sleep)) { Label("Sleep", systemImage: "moon") }
                    Button(intent: QuickMacIntent(.favourite)) { Label("Favourite", systemImage: "star") }
                }
            }.labelStyle(.iconOnly).buttonStyle(.bordered).containerBackground(.fill.tertiary, for: .widget)
        }.configurationDisplayName("Mac controls").description("Last reported battery and quick actions.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@available(iOSApplicationExtension 18.0, *)
struct MacControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "LaptopWake") {
            ControlWidgetButton(action: QuickMacIntent(.wake)) { Label("Wake Mac", systemImage: "sun.max") }
        }.displayName("Wake Mac")
    }
}
@available(iOSApplicationExtension 18.0, *)
struct FavouriteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "LaptopFavourite") {
            ControlWidgetButton(action: QuickMacIntent(.favourite)) {
                Label("Favourite Action", systemImage: "star.fill")
            }
        }.displayName("Favourite Action")
    }
}
@main struct LaptopWidgets: WidgetBundle {
    var body: some Widget {
        LaptopIsland()
        QuickWidget()
        if #available(iOSApplicationExtension 18.0, *) {
            MacControl()
            FavouriteControl()
        }
    }
}
