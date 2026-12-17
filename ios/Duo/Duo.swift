import SwiftUI

@main
struct Duo: App {
    #if DEBUG
    init() {
        // Development installs can be provisioned from the paired Mac without
        // embedding any personal addresses or Tailscale credentials in the app.
        let seed = URL.documentsDirectory.appending(path: "LaptopHosts.json")
        let provisioned = try? Data(contentsOf: seed)
        let launched = ProcessInfo.processInfo.environment["LAPTOP_DIRECTORY"].map { Data($0.utf8) }
        if let data = provisioned ?? launched,
           let directory = try? JSONDecoder().decode(HostDirectory.self, from: data),
           directory.validated(for: directory.source)[directory.source] != nil {
            UserDefaults.standard.set(data, forKey: "hostDirectory")
            if provisioned != nil { try? FileManager.default.removeItem(at: seed) }
        }
    }
    #endif
    @AppStorage("lastMac") private var lastMac = ""
    @State private var reconnectOnActivation = true
    @State private var desktop = ""
    @State private var session: Remote?
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let session {
                    Console(remote: session, changeMac: changeMac)
                        .onReceive(session.$ready) { ready in
                            if ready, self.session === session, let host = session.url.host, host != lastMac {
                                if UserDefaults.standard.dictionary(forKey: "tailnetRoute")?[host] == nil {
                                    UserDefaults.standard.removeObject(forKey: "tailnetRoute")
                                }
                                lastMac = host
                            }
                        }
                } else {
                    Connect(desktop: $desktop, savedMac: $lastMac) { url, ip in
                        desktop = url.host ?? ""
                        session = Remote(url, discoveredIP: ip)
                    }
                }
            }
            .statusBarHidden()
            .onChange(of: phase, initial: true) { _, value in
                if value != .active { session?.send("release") }
                if value == .background {
                    session?.record(.background)
                    reconnectOnActivation = session != nil
                    disconnect()
                } else if value == .active && reconnectOnActivation {
                    reconnectOnActivation = false
                    var address = lastMac
                    #if DEBUG
                        address = ProcessInfo.processInfo.environment["DUO_HOST"] ?? address
                    #endif
                    if session == nil, let url = Endpoint.parse(address) {
                        desktop = address
                        session = Remote(url)
                    }
                }
            }
            .overlay { if phase != .active { Color.black.ignoresSafeArea() } }
        }
    }

    private func changeMac() {
        reconnectOnActivation = false
        desktop = lastMac.isEmpty ? desktop : lastMac
        disconnect()
    }

    private func disconnect() {
        session?.close()
        session = nil
    }
}

struct Connect: View {
    @Binding var desktop: String
    @Binding var savedMac: String
    let start: (URL, String?) -> Void
    @StateObject private var directory = Discovery()
    @State private var refresh = 0
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.09, green: 0.13, blue: 0.21), .black],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image("Brand").resizable().frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Laptop").font(.largeTitle.bold())
                    HStack {
                        Text("On Tailscale").font(.headline)
                        Spacer()
                        if directory.looking { ProgressView() }
                        Button { refresh += 1 } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                        }.disabled(directory.looking).accessibilityLabel("Refresh computers")
                    }
                    if directory.hosts.isEmpty {
                        Text(directory.looking ? "Looking for TailRemote hosts…" :
                            "No hosts found. Check Tailscale and open TailRemote on your computer, or enter its address below.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(directory.hosts) { host in
                        Button {
                            if let url = Endpoint.parse(host.id) { start(url, host.ip) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "desktopcomputer").font(.title2).foregroundStyle(.mint)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(host.name).font(.headline)
                                    Text(host.id).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }.padding().background(.white.opacity(0.09), in: .rect(cornerRadius: 14))
                        }.buttonStyle(.plain)
                    }
                    Divider()
                    Text("Connect manually").font(.headline)
                    TextField("mac.your-tailnet.ts.net", text: $desktop)
                        .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .padding().background(.white.opacity(0.09), in: .rect(cornerRadius: 14))
                    if !desktop.isEmpty && Endpoint.parse(desktop) == nil {
                        Text("Use a machine.tailnet.ts.net name or its HTTPS link on port 7443.")
                            .foregroundStyle(.orange)
                    }
                    Button {
                        if let url = Endpoint.parse(desktop) { start(url, nil) }
                    } label: {
                        Label("Connect", systemImage: "lock.fill").font(.headline).frame(maxWidth: .infinity)
                            .padding(6)
                    }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black).disabled(
                        Endpoint.parse(desktop) == nil)
                    if !savedMac.isEmpty {
                        Button("Forget saved Mac", role: .destructive) {
                            if Endpoint.parse(desktop)?.host == savedMac { desktop = "" }
                            savedMac = ""
                            UserDefaults.standard.removeObject(forKey: "hostDirectory")
                            refresh += 1
                            UserDefaults.standard.removeObject(forKey: "tailnetRoute")
                        }
                    }
                }.padding(28).padding(.top, 44).frame(maxWidth: 540)
            }.scrollDismissesKeyboard(.interactively)
        }.preferredColorScheme(.dark)
        .task(id: phase == .active ? refresh : nil) {
            if phase == .active { await directory.refresh(saved: savedMac) }
        }
    }
}
