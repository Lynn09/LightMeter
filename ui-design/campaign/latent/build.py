"""Render social cards in Chrome on macOS. Pass --zip to package the PNGs."""
import sys
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory
from zipfile import ZipFile

root = Path(__file__).resolve().parent
chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
names = ['cover', 'finder', 'zones', 'record', 'compare']
files = []
with TemporaryDirectory() as temp:
    for number, name in enumerate(names + ['story'], 1):
        height = 1920 if name == 'story' else 1350
        page = 1 if name == 'story' else number
        dest = root / f'latent-{number:02}-{name}.png'
        run([chrome, '--headless', '--no-first-run', '--hide-scrollbars',
             '--force-device-scale-factor=1', '--disable-background-networking',
             f'--user-data-dir={temp}/profile', f'--window-size=1080,{height}',
             f'--screenshot={dest}', (root / 'index.html').as_uri() + f'#{page}'], check=True)
        files.append(dest)

if '--zip' in sys.argv:
    with ZipFile(Path.home() / 'Downloads/latent-social.zip', 'w') as archive:
        for file in files:
            archive.write(file, file.name)
