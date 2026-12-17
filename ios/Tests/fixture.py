"""Generate a self-contained simulator input target using the real viewer modules."""
from pathlib import Path
import re
import sys

web = Path(__file__).resolve().parents[2] / "web"
print("""<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
<style>body {margin:0;background:#131923;color:white;font:14px system-ui}
#stage {position:absolute;inset:0;overflow:hidden;touch-action:none}
video {position:absolute;top:0;left:0;transform-origin:0 0;pointer-events:none}
#touchCursor {position:absolute;top:0;left:0;transform-origin:0 0;pointer-events:none}
pre {pointer-events:none;position:absolute;left:10px;top:58px;white-space:pre-wrap}</style>
<div id="connection"></div><textarea hidden id="softKeyboard"></textarea>
<div id="stage" tabindex="0"><video playsinline autoplay muted id="screen"></video><div id="touchCursor" hidden>↖</div></div>
<pre>TailRemote • Negotiating WebRTC…</pre><script>""")
for file in ["zoom.js", "input-sender.js", "input-touch.js", "input.js"]:
    code = (web / file).read_text()
    code = re.sub(r'^(?:import |export [{]).*$', '', code, flags=re.M).replace("export function", "function")
    print("{" + code + "}")
if "--display-stall" in sys.argv:
    print("window.testDisplayStall = true;")
if "--heartbeat" in sys.argv:
    print("window.testHeartbeat = true;")
if "--long-freeze" in sys.argv:
    print("window.testLongFreeze = window.testSenderFreeze = true;")
if "--freeze" in sys.argv:
    print("window.testSenderFreeze = true;")
if "--stall" in sys.argv:
    print("window.testPlaybackStall = true;")
print(Path(__file__).with_name("loopback.js").read_text())
print("</script>")
