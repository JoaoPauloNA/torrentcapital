"""Generate reproducible attributions from Cargo metadata, without machine paths."""
import json
import subprocess
from pathlib import Path
root = Path(__file__).resolve().parent.parent
metadata = json.loads(subprocess.check_output(['cargo', 'metadata', '--locked', '--format-version', '1', '--manifest-path', str(root / 'engine/Cargo.toml')]))
text = ['TorrentCapital — avisos de terceiros\n']
index = ['# Dependências e licenças\n', 'O código do TorrentCapital usa Apache-2.0. As bibliotecas mantêm suas próprias licenças. Os textos abaixo acompanham também o aplicativo em `Contents/Resources/third-party-notices.txt`.\n', '| Dependência | Versão | Licença declarada |', '| --- | --- | --- |']
for package in sorted(metadata['packages'], key=lambda p: (p['name'],p['version'])):
    if package['name'] == 'torrentcapital-engine': continue
    license = package['license'] or 'ver arquivo da biblioteca'
    index.append(f"| {package['name']} | {package['version']} | {license} |")
    text.append(f"\n{'=' * 72}\n{package['name']} {package['version']} — {license}\n")
    folder = Path(package['manifest_path']).parent
    files = sorted(p for p in folder.iterdir() if p.is_file() and (p.name.upper().startswith(('LICENSE','LICENCE','COPYING','NOTICE'))))
    for file in files:
        text.append(f'\n{file.name}\n{file.read_text(errors="replace")}\n')
(root / 'THIRD_PARTY.md').write_text('\n'.join(index) + '\n\nSparkle 2.10.1 usa licença MIT. Seu aviso completo está incluído no framework distribuído e em `assets/sparkle-LICENSE`.\n')
sparkle = root / 'assets/sparkle-LICENSE'
if sparkle.exists(): text.append('\nSparkle 2.10.1\n' + sparkle.read_text())
(root / 'assets/third-party-notices.txt').write_text('\n'.join(text))
