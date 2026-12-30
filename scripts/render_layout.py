"""Render the final GDS to images/ with KLayout. Runs inside the container:

    scripts/render_layout.sh
"""
import os
import re

from klayout.dbcore import DBox
from klayout.laycore import LayoutView

LYP = f"{os.environ['PDK_ROOT']}/sky130A/libs.tech/klayout/tech/sky130A.lyp"
GDS = "results/final/gds/alu_16bit.gds"
DEVICE = {"nwell", "diff", "tap", "poly", "licon1", "li1", "mcon"}
METAL = {"met1", "via", "met2", "via2", "met3", "via3", "met4", "via4", "met5"}


def render(out, layers, box=None, width=2400):
    view = LayoutView()
    for key, value in {"grid-visible": "false", "text-visible": "false",
                       "background-color": "#000000"}.items():
        view.set_config(key, value)
    view.load_layout(GDS)
    view.max_hier()
    view.load_layer_props(LYP)
    shown = set()
    for layer in view.each_layer():
        name = re.match(r"(\w+)\.drawing\b", layer.name or layer.source_name or "")
        layer.visible = bool(name) and name[1] in layers
        if layer.visible:
            shown.add(name[1])
    missing = layers - shown
    if missing:
        raise SystemExit(f"layers missing from the layer map: {sorted(missing)}")
    die = view.active_cellview().layout().top_cell().dbbox()
    box = box(die) if box else die.enlarged(1, 1)
    height = round(width * box.height() / box.width())
    view.save_image_with_options(out, width, height, oversampling=2, target=box)
    print(f"wrote {out} ({width}x{height}), {box}")


def centre(size_x, size_y):
    def window(die):
        c = die.center()
        return DBox(c.x - size_x / 2, c.y - size_y / 2, c.x + size_x / 2, c.y + size_y / 2)
    return window


os.makedirs("images", exist_ok=True)
render("images/layout_full.png", DEVICE | METAL)
render("images/layout_zoomed.png", DEVICE | {"met1", "via", "met2"}, centre(24, 16))
render("images/routing.png", METAL)
