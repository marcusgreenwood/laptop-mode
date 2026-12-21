import SwiftUI

struct ProductInfo: View {
    @Environment(\.dismiss) private var dismiss
    private let notices = [
        ("GNU AGPL v3", "AGPL"), ("Historical host notices", "Host-Notices"), ("WebRTC", "WebRTC-LICENSE"),
        ("Keyboard and language data", "JBoard-Notices"), ("English vocabulary", "English-LICENSE")
    ]
    var body: some View {
        NavigationStack {
            List {
                Section("Laptop Mode") {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                    NavigationLink("Privacy policy") { document("Privacy", "Privacy policy") }
                    NavigationLink("Setup and support") { document("Help", "Setup and support") }
                }
                Section("Source and licences") {
                    Text("This version uses the native Laptop Mode host. Earlier versions were based on TailRemote by LewisOrton and contributors. Modified for Laptop Mode on 18 December 2026. Distributed under the GNU AGPL v3 without warranty.")
                    Link("Original TailRemote project", destination: URL(string: "https://github.com/LewisOrton/tailremote")!)
                    ForEach(notices, id: \.1) { title, file in
                        NavigationLink(title) { document(file, title) }
                    }
                }
            }
            .navigationTitle("About")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func document(_ name: String, _ title: String) -> some View {
        let file = Bundle.main.url(forResource: name, withExtension: "txt")
        let body = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return ScrollView {
            Text(verbatim: body ?? "Document unavailable").textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding()
        }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
