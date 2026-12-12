"""Finder layout: same left-to-right installation flow used in WallPeer_local."""
import sys
from pathlib import Path
from ds_store import DSStore
from mac_alias import Alias
volume = Path(sys.argv[1])
background = Alias.for_file(str(volume / '.background/installer.png'))
background.volume.posix_path = b'/Volumes/TorrentCapital'
with DSStore.open(str(volume / '.DS_Store'), 'w+') as store:
    store['.']['bwsp'] = {
        'ContainerShowSidebar': False, 'ShowPathbar': False, 'ShowSidebar': False,
        'ShowStatusBar': False, 'ShowTabView': False, 'ShowToolbar': False,
        'WindowBounds': '{{180, 160}, {680, 430}}'
    }
    store['.']['icvp'] = {
        'arrangeBy': 'none', 'backgroundType': 2,
        'backgroundColorRed': 1.0, 'backgroundColorGreen': 1.0, 'backgroundColorBlue': 1.0,
        'scrollPositionX': 0.0, 'scrollPositionY': 0.0,
        'backgroundImageAlias': background.to_bytes(),
        'gridOffsetX': 0.0, 'gridOffsetY': 0.0, 'gridSpacing': 100.0,
        'iconSize': 96.0, 'labelOnBottom': True, 'showIconPreview': True,
        'showItemInfo': False, 'textSize': 13.0, 'viewOptionsVersion': 1
    }
    store['.']['vSrn'] = ('long', 1)
    store['.']['icvl'] = ('type', b'icnv')
    store['TorrentCapital.app']['Iloc'] = (175, 210)
    store['Applications']['Iloc'] = (505, 210)
