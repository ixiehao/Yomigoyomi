"""Finder icon view for the Yomigoyomi installer, used by dmgbuild."""
from os import path

application = defines["app"]
format = "UDZO"
filesystem = "HFS+"
compression_level = 9
files = [application]
symlinks = {"Applications": "/Applications"}
icon = path.join(application, "Contents", "Resources", "Yomigoyomi.icns")
background = defines["background"]
window_rect = ((180, 120), (640, 390))
default_view = "icon-view"
show_toolbar = False
show_sidebar = False
show_status_bar = False
show_pathbar = False
show_tab_view = False
arrange_by = None
icon_size = 112
text_size = 13
label_pos = "bottom"
icon_locations = {"Yomigoyomi.app": (176, 187), "Applications": (464, 187)}
