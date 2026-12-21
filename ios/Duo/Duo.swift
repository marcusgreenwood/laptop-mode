import SwiftUI
import LocalAuthentication
import VisionKit
import AVFoundation

@main
struct Duo: App {
    @UIApplicationDelegateAdaptor(LaptopAppDelegate.self) private var appDelegate
    #if DEBUG
    init() {
        if CommandLine.arguments.contains("-verifyBackgroundTyping") {
            Task { @MainActor in await LaptopCommands.shared.checkBackgroundTyping() }
        }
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
    @AppStorage("requireUnlock") private var secure = false
    @State private var locked = UserDefaults.standard.bool(forKey:"requireUnlock")
    @State private var unlocking = false
    @State private var reconnectOnActivation = true
    @State private var desktop = ""
    @State private var session: Remote?
    @State private var clockwise = UIDevice.current.orientation != .landscapeRight
    @State private var preview: DesktopPreview?
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if locked {
                    Button("Unlock Laptop Mode",systemImage:"lock") {
                        unlocking = true
                        Task {
                            defer { unlocking = false }
                            guard (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication,
                                localizedReason:"Access your remote computers")) == true, phase != .background else { return }
                            locked = false
                            if reconnectOnActivation, let url = Endpoint.parse(lastMac) {
                                reconnectOnActivation = false
                                session = Remote(url)
                            }
                        }
                    }.disabled(unlocking)
                } else if let session {
                    Console(remote: session, changeMac: changeMac, clockwise: $clockwise)
                        .id(ObjectIdentifier(session))
                        #if DEBUG
                        .onReceive(session.$ready.removeDuplicates()) { ready in
                            if ready { Task { await LaptopCommands.shared.checkIsland() } }
                        }
                        #endif
                        .onReceive(session.$error) { error in
                            if error != nil, self.session === session { preview = nil }
                        }
                        .onReceive(session.$ready) { ready in
                            if ready, self.session === session, phase == .active { clearPreview() }
                            if ready, self.session === session, let host = session.url.host {
                                var dates = UserDefaults.standard.dictionary(forKey:"lastSeen") ?? [:]
                                dates[host] = Date()
                                UserDefaults.standard.set(dates,forKey:"lastSeen")
                            }
                            if ready, self.session === session, let host = session.url.host, host != lastMac {
                                if UserDefaults.standard.dictionary(forKey: "tailnetRoute")?[host] == nil {
                                    UserDefaults.standard.removeObject(forKey: "tailnetRoute")
                                }
                                lastMac = host
                            }
                        }
                } else {
                    Connect(desktop: $desktop, savedMac: $lastMac) { url, _ in
                        desktop = url.host ?? ""
                        session = Remote(url)
                    }
                }
            }
            .onOpenURL { url in
                guard url.absoluteString == "laptopmode://connect", !locked, session == nil, let address = Endpoint.parse(lastMac) else {return}
                session = Remote(address)
            }
            .statusBarHidden()
            .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification)) { note in
                guard let scene = note.object as? UIWindowScene,
                      scene === session?.window?.windowScene else { return }
                freezeDesktop()
            }
            .onChange(of: phase, initial: true) { _, value in
                if value != .active {
                    freezeDesktop()
                    session?.send("release")
                }
                if value == .background {
                    if secure { locked = true; preview = nil }
                    reconnectOnActivation = session != nil
                    disconnect()
                } else if value == .active && !locked && reconnectOnActivation {
                    reconnectOnActivation = false
                    var address = lastMac
                    #if DEBUG
                        address = ProcessInfo.processInfo.environment["DUO_HOST"] ?? address
                    #endif
                    if session == nil, let url = Endpoint.parse(address) {
                        if preview?.host != url.host { preview = nil }
                        desktop = address
                        session = Remote(url)
                    } else {
                        preview = nil
                    }
                } else if value == .active {
                    // Control Center and short interruptions keep the stream alive.
                    clearPreview()
                }
            }
            .overlay {
                if secure && phase != .active {
                    Color.black.ignoresSafeArea()
                } else if let preview {
                    ZStack {
                        Color.black
                        preview.aspectRatio(preview.ratio, contentMode: .fit)
                            .allowsHitTesting(false)
                        if phase == .active { ReconnectFlow(clockwise: clockwise, changeMac: changeMac) }
                    }
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .transition(.opacity)
                } else if !locked && reconnectOnActivation && session == nil {
                    Color.black.ignoresSafeArea()
                }
            }
        }
    }

    private func freezeDesktop() {
        session?.saveViewport()
        guard !secure, preview == nil, let session, session.ready, let host = session.url.host,
              let window = session.window, !window.bounds.isEmpty,
              let view = window.snapshotView(afterScreenUpdates: false) else { return }
        preview = DesktopPreview(view: view, host: host, ratio: window.bounds.width / window.bounds.height)
    }

    private func clearPreview() {
        guard preview != nil else { return }
        withAnimation(.easeOut(duration: 0.22)) { preview = nil }
    }

    private func changeMac() {
        preview = nil
        reconnectOnActivation = false
        desktop = lastMac.isEmpty ? desktop : lastMac
        disconnect()
    }

    private func disconnect() {
        session?.close()
        session = nil
    }
}

// UIKit captures the composited window, including the native video layer.
// The app holds one frozen view in memory and never writes it to a file.
private struct DesktopPreview: UIViewRepresentable {
    let view: UIView
    let host: String
    let ratio: CGFloat

    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct Connect: View {
    @Binding var desktop: String
    @Binding var savedMac: String
    let start: (URL, String?) -> Void
    @AppStorage("favourites") private var favourites = ""
    private var pins: [String] { favourites.components(separatedBy:",").filter { !$0.isEmpty } }
    private func seen(_ id:String) -> String {
        guard let date = UserDefaults.standard.dictionary(forKey:"lastSeen")?[id] as? Date else { return "" }
        return " · Last used " + date.formatted(.relative(presentation:.named))
    }
    @StateObject private var directory = Discovery()
    @State private var adding = false
    @State private var pairingMessage = ""
    @State private var refresh = 0
    @State private var about = false
    @State private var demo = false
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
                    Text("Laptop Mode").font(.largeTitle.bold())
                    Button { adding = true } label: {
                        Label("Add computer", systemImage: "qrcode.viewfinder")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                    }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
                    HStack {
                        Text("On Tailscale").font(.headline)
                        Spacer()
                        if directory.looking { ProgressView() }
                        Button { refresh += 1 } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                        }.disabled(directory.looking).accessibilityLabel("Refresh computers")
                    }
                    if directory.hosts.isEmpty {
                        Text(directory.looking ? "Looking for computers…" :
                            "No computers found. Check that both devices are connected to Tailscale, or enter your computer’s address below.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(directory.hosts.sorted { pins.contains($0.id) && !pins.contains($1.id) }) { host in
                        HStack {
                        Button {
                            favourites = (pins.contains(host.id) ? pins.filter { $0 != host.id } : pins + [host.id]).joined(separator:",")
                        } label: { Image(systemName:pins.contains(host.id) ? "star.fill" : "star").frame(width:36,height:44) }
                            .accessibilityLabel(pins.contains(host.id) ? "Unpin" : "Pin")
                        Button {
                            if let url = Endpoint.parse(host.id) { start(url, host.ip) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "desktopcomputer").font(.title2).foregroundStyle(.mint)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(host.name).font(.headline)
                                    Text("Online · HTTPS \(host.elapsed) ms" + seen(host.id)).font(.caption2).foregroundStyle(.mint)
                                    Text(host.id).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }.padding().background(.white.opacity(0.09), in: .rect(cornerRadius: 14))
                        }.buttonStyle(.plain)
                    }
                    }
                    if !directory.looking {
                        ForEach(directory.candidatesList.filter { id in
                            !directory.hosts.contains { $0.id == id } && (id == savedMac || pins.contains(id) || !seen(id).isEmpty)
                        },id:\.self) { id in
                            Label(id + " · Unreachable" + seen(id), systemImage:"desktopcomputer.trianglebadge.exclamationmark")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    Text("Connect manually").font(.headline)
                    TextField("mac.your-tailnet.ts.net", text: $desktop)
                        .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .padding().background(.white.opacity(0.09), in: .rect(cornerRadius: 14))
                    if !desktop.isEmpty && Endpoint.parse(desktop) == nil {
                        Text("Use a machine.tailnet.ts.net name or its HTTPS link on port 8443.")
                            .foregroundStyle(.orange)
                    }
                    Button {
                        if let url = Endpoint.parse(desktop), let host = url.host {
                            if HostPair.paired(host) == nil { adding = true }
                            else { start(url, nil) }
                        }
                    } label: {
                        Label("Connect", systemImage: "lock.fill").font(.headline).frame(maxWidth: .infinity)
                            .padding(6)
                    }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black).disabled(
                        Endpoint.parse(desktop) == nil)
                    if let host = Endpoint.parse(desktop)?.host {
                        DisclosureGroup("Laptop Host pairing") {
                            Text("Provision this iPhone from your Mac before importing. Import replaces the saved native pairing for this Mac.")
                                .font(.footnote).foregroundStyle(.secondary)
                            Button("Import pairing for " + host) {
                                if HostPair.paired(host,importPair:true) != nil {
                                    pairingMessage = "Paired. Connect to use Laptop Host."
                                } else { pairingMessage = "No matching pairing file found. Run pair-mode.sh on your Mac." }
                            }
                            Button("Remove native pairing from this iPhone",role:.destructive) {
                                pairingMessage = HostPair.forget(host) ? "Removed. Revoke this phone on the Mac too." : "Couldn’t remove pairing."
                            }
                            if !pairingMessage.isEmpty { Text(pairingMessage).font(.footnote) }
                        }.onChange(of:desktop) { _,_ in pairingMessage = "" }
                    }
                    Button { demo = true } label: {
                        Label("Try the offline demo", systemImage: "play.circle.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }.tint(.mint)
                    Button("Help, privacy and licences") { about = true }
                        .font(.subheadline).frame(maxWidth: .infinity).foregroundStyle(.secondary)
                    if !savedMac.isEmpty {
                        Button("Forget saved Mac", role: .destructive) {
                            if Endpoint.parse(desktop)?.host == savedMac { desktop = "" }
                            DesktopViewport.forget(savedMac)
                            savedMac = ""
                            favourites = ""
                            UserDefaults.standard.removeObject(forKey:"lastSeen")
                            UserDefaults.standard.removeObject(forKey: "hostDirectory")
                            refresh += 1
                            UserDefaults.standard.removeObject(forKey: "tailnetRoute")
                        }
                    }
                }.padding(28).padding(.top, 44).frame(maxWidth: 540)
            }.scrollDismissesKeyboard(.interactively)
        }.preferredColorScheme(.dark)
        .sheet(isPresented: $adding) {
            AddComputer(address: HostPair.paired(desktop) == nil ? desktop : "") { url, ip in
                adding = false
                start(url, ip)
            }
        }
        .sheet(isPresented: $about) { ProductInfo() }
        .fullScreenCover(isPresented: $demo) { PracticeDesk() }
        #if DEBUG && targetEnvironment(simulator)
        .onAppear {
            demo = ProcessInfo.processInfo.arguments.contains("-practice")
            about = ProcessInfo.processInfo.arguments.contains("-about")
        }
        #endif
        .task(id: phase == .active ? refresh : nil) {
            if phase == .active { await directory.refresh(saved: savedMac) }
        }
    }
}

private struct AddComputer: View {
    @Environment(\.dismiss) private var dismiss
    @State var address: String
    let connected: (URL, String) -> Void
    @State private var digits = ""
    @State private var scanning = false
    @State private var busy = false
    @State private var message = ""
    @State private var scannedIP: String?
    @State private var scannedHost: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("On your Mac, click the laptop in the menu bar and choose Pair iPhone. Keep both devices connected to Tailscale.")
                    Button { Task { await scan() } } label: {
                        Label("Scan QR code", systemImage: "qrcode.viewfinder")
                    }
                }
                Section {
                    TextField("mac.your-tailnet.ts.net", text: $address)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(.URL)
                    SecureField("000000", text: $digits)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode)
                        .onChange(of: digits) { _, value in
                            digits = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6))
                        }
                } header: { Text("Mac address and six-digit code") } footer: {
                    Text("Only pair with your own Mac. This iPhone will be able to see and control its desktop.")
                }
                if !message.isEmpty { Text(message).foregroundStyle(.orange) }
                Button { Task { await pair() } } label: {
                    HStack {
                        Text(busy ? "Pairing…" : "Pair and connect")
                        Spacer()
                        if busy { ProgressView() }
                    }
                }.disabled(Endpoint.parse(address) == nil || digits.count != 6)
            }
            .disabled(busy)
            .navigationTitle("Add computer")
            .toolbar { Button("Cancel") { dismiss() }.disabled(busy) }
            .interactiveDismissDisabled(busy)
            .sheet(isPresented: $scanning) {
                NavigationStack {
                    PairScanner { result in
                        scanning = false
                        guard let result, result.utf8.count < 512,
                              let fields = try? JSONDecoder().decode([String:String].self, from: Data(result.utf8)),
                              let host = fields["host"], Endpoint.parse(host)?.host == host,
                              let ip = fields["ip"], TailnetRoute(host: host, ip: ip) != nil,
                              let code = fields["code"], code.count == 6,
                              code.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                            message = "Couldn’t read a Laptop Mode QR code. Scan again or enter the code manually."
                            return
                        }
                        address = host
                        scannedHost = host
                        scannedIP = ip
                        digits = code
                        message = ""
                    }
                    .navigationTitle("Scan the Mac code").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Cancel") { scanning = false } }
                }
            }
        }
    }

    @MainActor private func scan() async {
        guard DataScannerViewController.isSupported,
              await AVCaptureDevice.requestAccess(for: .video), DataScannerViewController.isAvailable else {
            message = "Camera unavailable. Allow camera access in Settings or enter the code manually."
            return
        }
        scanning = true
    }

    @MainActor private func pair() async {
        guard !busy, let url = Endpoint.parse(address), let host = url.host else { return }
        if let existing = HostPair.paired(host) {
            connected(url, existing.ip)
            return
        }
        busy = true
        defer { busy = false }
        message = ""
        let ip = scannedHost == host ? scannedIP : nil
        guard let data = await Discovery.fetch(host, ip: ip, path: "v1/pair", pairingCode: digits),
              let pair = try? JSONDecoder().decode(HostPair.self, from: data),
              pair.host == host, pair.token.utf8.count == 64, pair.token.allSatisfy({ $0.isHexDigit }),
              (try? TrialRoute(pair, port: 8443)) != nil else {
            message = "Couldn’t pair. Check the Mac address, Tailscale and the code. Reopen Pair iPhone on the Mac for a fresh code."
            return
        }
        guard pair.storePairing() else {
            message = "Couldn’t save the pairing. Revoke this phone on the Mac and try again."
            return
        }
        connected(url, pair.ip)
    }
}

private struct PairScanner: UIViewControllerRepresentable {
    let scanned: (String?) -> Void
    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var callback: ((String?) -> Void)?
        init(_ callback: @escaping (String?) -> Void) { self.callback = callback }
        func finish(_ text: String?) {
            let done = callback
            callback = nil
            done?(text)
        }
        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for case .barcode(let code) in items {
                scanner.stopScanning()
                finish(code.payloadStringValue)
                return
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(scanned) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])])
        scanner.delegate = context.coordinator
        Task { @MainActor in
            do { try scanner.startScanning() } catch { context.coordinator.finish(nil) }
        }
        return scanner
    }
    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }
}
