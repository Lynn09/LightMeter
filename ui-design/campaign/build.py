"""Generate local, standalone poster from the approved visual study. No network assets."""
from pathlib import Path
import subprocess
import sys
import tempfile
here = Path(__file__).resolve().parent
src = here.parent/'calm'
html = (src/'index.html').read_text()
css = html.split('<style>')[1].split('</style>')[0]
paint = html.split('function paint(')[1].split('const stops=')[0]
js = (src/'studio.js').read_text().replace('const now=new Date()', 'const now=new Date(2026, 9, 18, 17, 26)')
template = (here/'layout.html').read_text()
for height in (1350,1920):
    dest = here/f'LightMeter-1080x{height}.png'
    content = template.replace('/*CSS*/',css+(src/'finder.css').read_text()+(src/'studio.css').read_text()).replace('/*JS*/',js+'\nfunction paint('+paint).replace('HEIGHT',str(height))
    with tempfile.TemporaryDirectory() as tmp:
        page=Path(tmp)/'index.html'
        page.write_text(content)
        subprocess.run([sys.argv[1] if len(sys.argv)>1 else '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome','--headless','--disable-gpu','--no-first-run','--hide-scrollbars','--force-device-scale-factor=1','--user-data-dir='+tmp+'/user','--window-size=1080,'+str(height),'--screenshot='+str(dest),page.as_uri()],check=True)
