import Foundation

@main enum ToolTests {
  static func main() throws {
    for path in [
      "", "../test", "folder/file", ".hidden", "file:name", "a\nb", "a\\b",
      String(repeating: "a", count: 181),
    ] {
      precondition(!DesktopTool.validName(path))
    }
    precondition(DesktopTool.validName("Notes 1.txt"))
    let bytes = Data(repeating: 255, count: DesktopTool.limit)
    let request = DesktopTool(action: "upload", name: "Notes 1.txt", data: bytes)
    let encoded = try request.encoded()
    precondition(encoded.count < DesktopTool.envelope)
    let copy = try JSONDecoder().decode(DesktopTool.self, from: encoded)
    precondition(copy.data == bytes)
    print("File names and full-size transfer round trip passed")
  }
}
