"""Keep the app's offline privacy statement and the support site in sync."""
from html import escape
from pathlib import Path

root = Path(__file__).resolve().parents[1]
text = (root / "ios/Duo/Privacy.txt").read_text().strip().split("\n\n")
parts = ['''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Privacy · Laptop Mode</title><link rel="stylesheet" href="style.css"><link rel="icon" href="assets/icon.png"></head>
<body><header class="wrap"><a class="brand" href="index.html"><img src="assets/icon.png" width="38" height="38" alt="">Laptop Mode</a><a href="support.html">Support</a></header>
<main class="reading"><div class="eyebrow">''' + escape(text[0].splitlines()[-1]) + '</div><h1>Privacy <em>policy.</em></h1>']
if "support@laptopmode.example" in text[-1]:
    parts.append("<p><strong>Developer preview</strong> — The contact address below is a placeholder. Email support is not yet available.</p>")
for block in text[1:]:
    head, sep, body = block.partition("\n")
    if sep:
        parts.append(f"<h2>{escape(head)}</h2>")
    parts.append(f"<p>{escape(body if sep else head)}</p>")
parts.append('</main><footer class="wrap"><a href="index.html">Home</a><a href="support.html">Support</a><a href="licences.html">Licences</a><a href="https://github.com/marcusgreenwood/laptop-mode">GitHub</a></footer></body></html>')
(root / "site/privacy.html").write_text("\n".join(parts) + "\n")

from social import refresh
refresh("privacy")
