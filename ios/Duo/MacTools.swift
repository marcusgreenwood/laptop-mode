import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private struct SharedDownload: Transferable {
    let name: String
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .data) { item in item.data }
            .suggestedFileName { item in item.name }
    }
}

private struct ReceivedFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    var data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct MacTools: View {
    @ObservedObject var remote: Remote
    @Environment(\.dismiss) private var dismiss
    @State private var apps = [String: Data]()
    @State private var message = ""
    @State private var busy = false
    @State private var importing = false
    @State private var exporting = false
    @State private var file: ReceivedFile?
    @State private var filename = ""
    @State private var camera = false
    @State private var refresh = 0
    @State private var photo: PhotosPickerItem?

    private func execute(_ action: String, _ name: String = "", _ data: Data? = nil) {
        guard !busy else { return }
        guard (data?.count ?? 0) <= DesktopTool.limit else {
            message = "Choose a file under 4 MB."
            return
        }
        busy = true
        message = ""
        Task {
            defer { busy = false }
            guard let reply = await remote.requestTool(DesktopTool(action: action, name: name, data: data)) else {
                message = "Mac declined. Check permissions, size, clipboard contents or duplicate filenames."
                return
            }
            message = reply.detail
            if action == "read",let bytes = reply.data {remote.workspace.remember(reply.name,bytes);refresh += 1}
            if action == "write",let data {remote.workspace.remember(name,data);refresh += 1}
            if let icons = reply.apps { apps = icons }
            if action == "launch" { dismiss() }
            if action == "read", let bytes = reply.data {
                UIPasteboard.general.setItems(
                    [[reply.name == "png" ? UTType.png.identifier : UTType.utf8PlainText.identifier: bytes]],
                    options: [.localOnly: true])
                message = "Copied to this phone."
            }
            if action == "download", let bytes = reply.data, DesktopTool.validName(reply.name) {
                filename = reply.name
                file = ReceivedFile(bytes)
                message = "Ready to save or share."
            }
        }
    }

    var body: some View {
        Form {
            Section("Applications") {
                Button("Load Mac apps", systemImage: "square.grid.2x2") { execute("apps") }
                if !apps.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76))]) {
                        ForEach(apps.keys.sorted(), id: \.self) { name in
                            Button {
                                execute("launch", name)
                            } label: {
                                VStack {
                                    if let data = apps[name], let image = UIImage(data: data) {
                                        Image(uiImage: image).resizable().frame(width: 40, height: 40)
                                    }
                                    Text(name).font(.caption).lineLimit(1)
                                }.padding(.vertical, 5)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            if !remote.workspace.clips.isEmpty {
                Section("Recent transfers") {
                    ForEach(Array(remote.workspace.clips.enumerated()),id:\.offset) {_,item in
                        HStack {
                            if item.0 == "png",let image = UIImage(data:item.1) {
                                Image(uiImage:image).resizable().scaledToFit().frame(height:50)
                            } else {Text(String(decoding:item.1,as:UTF8.self)).lineLimit(2)}
                            Spacer()
                            Button("Mac"){execute("write",item.0,item.1)}
                            Button("Phone"){UIPasteboard.general.setItems([[item.0 == "png" ? UTType.png.identifier:UTType.utf8PlainText.identifier:item.1]],options:[.localOnly:true])}
                        }.buttonStyle(.borderless)
                    }
                    Button("Clear history",role:.destructive){remote.workspace.clips=[];refresh+=1}
                }.id(refresh)
            }
            Section("Clipboard") {
                Button("Copy from Mac") { execute("read") }
                Button("Send phone clipboard") {
                    if let image = UIPasteboard.general.image?.pngData() {
                        execute("write", "png", image)
                    } else if let text = UIPasteboard.general.string {
                        execute("write", "text", Data(text.utf8))
                    } else {
                        message = "Copy text or an image first."
                    }
                }
            }
            Section {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Camera to Mac",systemImage:"camera"){camera=true}
                }
                Button("Send file to Downloads") { importing = true }
                PhotosPicker("Send photo to Downloads", selection: $photo, matching: .images)
                Button("Get file copied in Finder") {
                    file = nil
                    execute("download")
                }
                if let file {
                    Text(filename).font(.footnote)
                    Button("Save to Files", systemImage: "folder") { exporting = true }
                    ShareLink(
                        item: SharedDownload(name: filename, data: file.data),
                        preview: SharePreview(filename))
                    Button("Discard", role: .destructive) {
                        self.file = nil
                        message = ""
                    }
                }
            } footer: {
                Text(
                    "One file up to 4 MB. Existing files are kept. Copy a file in Finder with ⌘C before saving it here."
                )
            }
            Section("Window layout") {
                Button("Remember open windows") { execute("save") }
                Button("Restore positions and sizes") { execute("restore") }
            }
        }
        .navigationTitle("Mac tools")
        .disabled(busy || remote.ticket == nil)
        .safeAreaInset(edge: .bottom) {
            if busy {
                ProgressView().padding()
            } else if !message.isEmpty {
                Text(message).font(.footnote).padding().background(.regularMaterial, in: .rect(cornerRadius: 14))
            }
        }
        .fullScreenCover(isPresented:$camera) {
            TransferCamera { ext,data in
                camera=false
                guard let data else {message="Capture failed.";return}
                execute("upload","Camera-\(UUID().uuidString)."+ext,data)
            }.ignoresSafeArea()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard let url = try? result.get() else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let file = try? FileHandle(forReadingFrom: url) else {
                message = "Cannot open file."
                return
            }
            defer { try? file.close() }
            do {
                execute("upload", url.lastPathComponent, try file.read(upToCount: DesktopTool.limit + 1) ?? Data())
            } catch { message = "Cannot read file." }
        }
        .fileExporter(isPresented: $exporting, document: file, contentType: .data, defaultFilename: filename) {
            result in
            file = nil
            message = (try? result.get()) == nil ? "File wasn’t saved." : "Saved."
        }
        .task(id: photo) {
            guard let photo else { return }
            defer { self.photo = nil }
            guard let data = try? await photo.loadTransferable(type: Data.self),
                let jpg = UIImage(data: data)?.jpegData(compressionQuality: 0.84)
            else {
                message = "Cannot load photo."
                return
            }
            execute("upload", "Photo-\(UUID().uuidString.prefix(8)).jpg", jpg)
        }
    }
}

extension Remote {
    func requestTool(_ tool: DesktopTool) async -> DesktopTool? {
        guard self.inputAllowed, let ticket = self.ticket, let pair = self.pair,
            let body = try? tool.encoded(),
            let (code, data) = try? await pair.post("tool", body: body, ticket: ticket),
            !Task.isCancelled, self.ticket == ticket, self.inputAllowed, code == 200,
            let reply = try? JSONDecoder().decode(DesktopTool.self, from: data),
            reply.action == tool.action
        else { return nil }
        return reply
    }

}
