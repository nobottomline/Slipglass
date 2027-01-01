# dmgbuild configuration for Slipglass.dmg (headless binary .DS_Store, no Finder AppleScript)

format = "UDZO"

files = [defines["app"]]
symlinks = {"Applications": "/Applications"}
hide_extensions = ["Slipglass.app"]

icon = defines["icon"]
background = defines["background"]

window_rect = ((180, 120), (600, 380))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 108
text_size = 13
icon_locations = {
    "Slipglass.app": (166, 196),
    "Applications": (434, 196),
}
