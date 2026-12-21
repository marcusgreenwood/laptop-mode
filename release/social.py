"""Refresh the static tags read by link preview crawlers."""
from pathlib import Path
from html import escape, unescape
import re

site = Path(__file__).resolve().parents[1] / 'site'
base = 'https://laptopmode.ubio.dev/'
image = base + 'assets/social-preview.png'
alt = 'Laptop Mode showing the Mac desktop, trackpad and keyboard on iPhone.'
descriptions = {
    'index': 'Control your Mac from your iPhone over Tailscale. See the desktop, swipe to type and use a trackpad on your phone.',
    'privacy': 'Learn what stays on your devices and how Laptop Mode handles remote sessions, voice commands and optional AI features.',
    'support': 'Download the free Mac host, pair your iPhone and troubleshoot your Laptop Mode connection over Tailscale.',
    'licences': 'Explore the open source components in Laptop Mode and download the source for iPhone, Apple Watch and Mac.',
}


def refresh(name):
    path = site / (name + '.html')
    html = path.read_text()
    title = unescape(re.search('<title>(.*?)</title>', html)[1])
    url = base + ('' if name == 'index' else name)
    description = descriptions[name]
    html = re.sub(r'\s*<!-- Social preview -->.*?<!-- End preview -->', '', html, flags=re.S)
    html = re.sub(r'\s*<meta name="description"[^>]*>', '', html)
    tags = ['<!-- Social preview -->', f'<link rel="canonical" href="{url}">']
    for key, value in {
        'description': description, 'og:type': 'website', 'og:site_name': 'Laptop Mode',
        'og:locale': 'en_GB', 'og:url': url, 'og:title': title, 'og:description': description,
        'og:image': image, 'og:image:type': 'image/png', 'og:image:width': '1200',
        'og:image:height': '630', 'og:image:alt': alt,
        'twitter:card': 'summary_large_image', 'twitter:title': title,
        'twitter:description': description, 'twitter:image': image, 'twitter:image:alt': alt,
    }.items():
        attr = 'property' if key.startswith('og:') else 'name'
        tags.append(f'<meta {attr}="{key}" content="{escape(value)}">')
    tags.append('<!-- End preview -->')
    path.write_text(html.replace('</title>', '</title>\n' + '\n'.join(tags)))


if __name__ == '__main__':
    for page in descriptions:
        refresh(page)
