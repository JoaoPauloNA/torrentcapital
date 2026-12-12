"""Verify the release archive and signed feed using only the embedded public key."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import urllib.parse
import xml.etree.ElementTree as ET
root = Path(__file__).resolve().parent.parent
dist = Path(sys.argv[1]).resolve()
info = plistlib.loads((dist / 'TorrentCapital.app/Contents/Info.plist').read_bytes())
feed = (dist / 'update/appcast.xml').read_bytes()
items = ET.fromstring(feed).findall('./channel/item')
namespace = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
item = next(item for item in items if item.findtext(namespace + 'version') == info['CFBundleVersion'])
enclosure = item.find('enclosure')
archive = dist / 'update' / Path(urllib.parse.unquote(urllib.parse.urlsplit(enclosure.attrib['url']).path)).name
assert archive.stat().st_size == int(enclosure.attrib['length'])
subprocess.run(['swift', str(root / 'Tests/verify-update.swift'), info['SUPublicEDKey'], enclosure.attrib[namespace + 'edSignature'], str(archive)], check=True)
match = re.search(rb'<!-- sparkle-signatures:\nedSignature: ([A-Za-z0-9+/=]+)\nlength: (\d+)\n-->', feed)
assert match, 'Missing signed feed metadata'
length = int(match[2])
assert length == match.start(), 'Signed feed length mismatch'
with tempfile.TemporaryDirectory(prefix='torrentcapital-feed-check-') as tmp:
    payload = Path(tmp) / 'feed.xml'
    payload.write_bytes(feed[:length])
    subprocess.run(['swift', str(root / 'Tests/verify-update.swift'), info['SUPublicEDKey'], match[1].decode(), str(payload)], check=True)
print('PASS: pacote e feed verificados com a chave pública embarcada')
