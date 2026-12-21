"""Export the five 4:5 carousel cards using Chrome on macOS."""
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parent
chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
with TemporaryDirectory() as temp:
    for index, name in enumerate(['formats', 'spots', 'zones', 'bulb', 'compare'], 1):
        run([chrome, '--headless', '--no-first-run', '--hide-scrollbars',
             '--force-device-scale-factor=1', '--disable-background-networking',
             f'--user-data-dir={temp}/profile', '--window-size=1080,1350',
             f'--screenshot={root}/{index:02}-{name}.png',
             (root / 'index.html').as_uri() + f'#{index}'], check=True)
