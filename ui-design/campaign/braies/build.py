"""Render the feed and story editions using local Chrome on macOS."""
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parent
chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
layout = (root / 'layout.html').read_text()
for height in (1350, 1920):
    page = layout.replace('photo.jpg', (root / 'photo.jpg').as_uri())
    if height == 1920:
        page = page.replace('<body>', '<body class="story">')
    with TemporaryDirectory() as temp:
        source = Path(temp) / 'index.html'
        source.write_text(page)
        run([chrome, '--headless', '--no-first-run', '--hide-scrollbars',
             '--force-device-scale-factor=1', '--disable-background-networking',
             f'--user-data-dir={temp}/profile', f'--window-size=1080,{height}',
             f'--screenshot={root}/LightMeter-1080x{height}.png', source.as_uri()], check=True)
