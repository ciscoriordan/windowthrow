#!/usr/bin/env python3
"""Render the transparent website mark from the Icon Composer SVG layers."""

from pathlib import Path
import subprocess
from xml.etree import ElementTree


ROOT = Path(__file__).resolve().parents[1]
LAYERS = ROOT / "Mosaic/AppIcon.icon/Assets"
SVG_NAMESPACE = "http://www.w3.org/2000/svg"


def render_svg() -> bytes:
    ElementTree.register_namespace("", SVG_NAMESPACE)
    svg = ElementTree.Element(f"{{{SVG_NAMESPACE}}}svg", viewBox="0 0 1024 1024")
    for layer in sorted(LAYERS.glob("*.svg")):
        svg.extend(ElementTree.parse(layer).getroot())
    return ElementTree.tostring(svg)


def main():
    image = ROOT / "docs/assets/mosaic-icon.png"
    subprocess.run(
        ["rsvg-convert", "--width", "256", "--height", "256", "--output", str(image)],
        input=render_svg(),
        check=True,
    )


if __name__ == "__main__":
    main()
