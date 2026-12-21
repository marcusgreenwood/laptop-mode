import SwiftUI

struct OpeningLaptop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = false
    @State private var drift = false

    private var lit: Bool { open || reduceMotion }

    var body: some View {
        ZStack {
            Ellipse()
                .fill(
                    LinearGradient(colors: [.purple, .indigo, .cyan], startPoint: .leading, endPoint: .trailing)
                )
                .frame(width: 123, height: 54)
                .blur(radius: 34)
                .opacity(lit ? 0.52 : 0)
            VStack(spacing: 0) {
                ZStack {
                    LinearGradient(
                        colors: [.orange, .pink, .purple, .cyan, .indigo],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                    Ellipse().fill(.cyan).frame(width: 68, height: 58)
                        .blur(radius: 15).offset(x: drift ? 38 : 24, y: -16)
                    Ellipse().fill(.pink).frame(width: 84, height: 50)
                        .blur(radius: 15).offset(x: drift ? -2 : -25, y: 31)
                    Path { p in
                        p.move(to: CGPoint(x: -2, y: 40))
                        p.addCurve(
                            to: CGPoint(x: 92, y: 20),
                            control1: CGPoint(x: 40, y: 63), control2: CGPoint(x: 55, y: 0))
                    }
                    .stroke(.white.opacity(0.85), lineWidth: 1)
                    .shadow(color: .white, radius: 3)
                }
                .frame(width: 90, height: 54)
                .clipShape(.rect(cornerRadius: 5))
                .padding(4).background(.black, in: .rect(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.8), lineWidth: 1))
                .rotation3DEffect(
                    .degrees(lit ? 0 : -89), axis: (x: 1, y: 0, z: 0),
                    anchor: .bottom, perspective: 0.45)
                Capsule().fill(LinearGradient(colors: [.white, .gray], startPoint: .top, endPoint: .bottom))
                    .frame(width: 116, height: 5)
                    .overlay(alignment: .top) {
                        Capsule().fill(.black.opacity(0.38)).frame(width: 21, height: 2)
                    }
                    .shadow(color: .cyan.opacity(0.55), radius: 8, y: 3)
            }
            .offset(y: lit ? 0 : -30)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Connecting to Mac")
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.52)) { open = true }
            withAnimation(.easeInOut(duration: 1.6).repeatForever()) { drift = true }
        }
    }
}

// Keep the retained frame readable while the new stream negotiates.
struct ReconnectFlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var waiting = false
    @State private var started = Date.now
    let clockwise: Bool
    let changeMac: () -> Void

    private func division(in geo: GeometryProxy) -> CGRect? {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            return geo.reservedRegions(kind: .division).first(where: \.isActive)?.frame
        }
        #endif
        return nil
    }

    @ViewBuilder private func border(_ panel: ReconnectPanel, in geo: GeometryProxy,
                                     ink: AngularGradient) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *), let radii = geo.concentricCornerRadii {
            // Subtract the gap once. strokeBorder insets the line itself.
            let corners = RectangleCornerRadii(
                topLeading: panel.squareTop || panel.squareLeft ? 0 : max(0, radii.topLeading - 2),
                bottomLeading: panel.squareBottom || panel.squareLeft ? 0 : max(0, radii.bottomLeading - 2),
                bottomTrailing: panel.squareBottom || panel.squareRight ? 0 : max(0, radii.bottomTrailing - 2),
                topTrailing: panel.squareTop || panel.squareRight ? 0 : max(0, radii.topTrailing - 2))
            UnevenRoundedRectangle(cornerRadii: corners, style: .continuous)
                .strokeBorder(ink, lineWidth: 4)
                .padding(2)
        } else {
            relativeBorder(ink)
        }
        #else
        relativeBorder(ink)
        #endif
    }

    @ViewBuilder private func relativeBorder(_ ink: AngularGradient) -> some View {
        if #available(iOS 26.0, *) {
            ConcentricRectangle().stroke(ink, lineWidth: 4).padding(4)
        } else {
            ContainerRelativeShape().stroke(ink, lineWidth: 4).padding(4)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let hinge = division(in: geo)
            let layout = FoldLayout(size: geo.size, division: hinge, clockwise: clockwise)
            let panel = ReconnectPanel(layout: layout)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduce)) { tick in
                let turn = reduce ? 0 : tick.date.timeIntervalSince(started) / 3.4
                let ink = AngularGradient(
                    colors: [.mint, .cyan, .indigo, .purple, .pink, .cyan, .mint],
                    center: .center, angle: .degrees(turn * 360))
                border(panel, in: geo, ink: ink)
                    .frame(width: panel.frame.width, height: panel.frame.height)
                    .shadow(color: .cyan.opacity(0.65), radius: 7)
                    .clipped()
                    .position(x: panel.frame.midX, y: panel.frame.midY)
            }.accessibilityHidden(true)
            if waiting {
                ZStack {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Reconnecting").font(.headline).foregroundStyle(.white)
                    }
                    .padding(.vertical, 14).padding(.horizontal, 21)
                    .background(.black.opacity(0.84), in: Capsule())
                    .position(x: layout.size.width / 2, y: (layout.hinge?.minY ?? layout.size.height) / 2)
                    VStack {
                        Spacer()
                        Button("Change Mac", action: changeMac)
                            .buttonStyle(.borderedProminent).tint(.indigo).padding(.bottom, 48)
                    }
                }
                .frame(width: layout.size.width, height: layout.size.height)
                .rotationEffect(.degrees(layout.degrees))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .task {
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            withAnimation(.easeOut(duration: 0.2)) { waiting = true }
        }
    }
}
