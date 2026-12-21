import AppKit

@main enum WorkspaceInputTests {
  @MainActor static func main() {
    for code in ["ArrowUp","ArrowDown","ArrowLeft","ArrowRight"] {
      let key = LabInput.keyCodes[code]!
      let expected: CGEventFlags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
      precondition(Input.keyboardFlags(key, modifiers: .maskControl) == expected)
      precondition(Input.keyboardFlags(key, modifiers: []).isSuperset(of: [.maskSecondaryFn,.maskNumericPad]))
    }
    precondition(Input.keyboardFlags(3, modifiers: [.maskControl,.maskCommand]) == [.maskControl,.maskCommand])
    precondition(Input.keyboardFlags(0, modifiers: []) == [])
    print("All four Mac arrow classifications and ordinary key flags passed")
  }
}
