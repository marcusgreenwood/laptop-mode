import Foundation

@main enum InputChecks {
  static func main() throws {
    func map(_ action:String, _ code:String = "", _ modifiers:[String] = [], button:Int = 0) -> [LabInput] {
      LabInput.commands(action,code:code,delta:CGPoint(x:500,y:-500),button:button,mods:modifiers)
    }
    let point = PointerPacket(42, position: CGPoint(x:-1,y:2))
    precondition(point.bytes == Data([0,0,0,42,0,0,255,255]))
    precondition(PointerPacket(point.bytes) == point)
    precondition(point.position == CGPoint(x:0,y:1))
    precondition(PointerPacket(Data(count:7)) == nil && PointerPacket(Data(count:9)) == nil)
    precondition(point.isNewer(than:41) && !point.isNewer(than:42) && !point.isNewer(than:43))
    precondition(PointerPacket(0,position:.zero).isNewer(than:UInt32.max))
    precondition(map("tap") == [.press(0,[])])
    precondition(map("click",button:2) == [.press(2,[])])
    precondition(map("release") == [.up])
    precondition(map("move") == [.move(300,-300)])
    precondition(map("wheel") == [.wheel(300,-300)])
    precondition(map("key","KeyC",["MetaLeft"]) == [.key("KeyC",["MetaLeft"])])
    precondition(LabInput.keyCodes["KeyC"] != LabInput.keyCodes["KeyV"])
    precondition(!LabInput.key("KeyC",["bad"]).acceptable)
    precondition(!LabInput.key("bad",[]).acceptable)
    precondition(!LabInput.move(301,0).acceptable)
    precondition(!LabInput.press(4,[]).acceptable)
    let chunk = String(repeating:"🌍", count:64)
    let parts = map("text",chunk+"hello\nworld\t!")
    precondition(parts == [.text(chunk),.text("hello"),.enter,.text("world"),.key("Tab",[]),.text("!")])
    for input in parts + [.down,.move(9,-3),.up,.press(2,[]),.wheel(4,1),.key("ArrowUp",["ControlLeft"])] {
      let copy = try JSONDecoder().decode(LabInput.self,from:JSONEncoder().encode(input))
      precondition(copy == input && input.acceptable)
    }
    print("Input validation, shortcut, drag, scroll and Unicode round trips passed")
  }
}
