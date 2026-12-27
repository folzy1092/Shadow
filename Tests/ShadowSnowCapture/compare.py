"""Compare actual simulator pixels, not just model-layer presence."""
import json
from pathlib import Path
import sys
from PIL import Image, ImageChops

root = Path(sys.argv[1])
for theme in (0, 1):
    def manifest(mode):
        result = json.loads((root / f"{theme}-{mode}.json").read_text())
        assert result["ok"] and not result["reduceMotion"], (theme, mode, result)
        return result["particles"]
    def difference(a, b):
        with Image.open(root / f"{theme}-{a}.png") as first, Image.open(root / f"{theme}-{b}.png") as second:
            w, h = first.size
            crop = (int(w*.05), int(h*.13), int(w*.95), int(h*.85))
            diff = ImageChops.difference(first.convert("RGB").crop(crop), second.convert("RGB").crop(crop))
            return sum(max(pixel) >= 12 for pixel in diff.getdata())
    heavy = manifest("on")
    assert heavy > 0 and manifest("reattached") == heavy and manifest("changed") == heavy
    assert manifest("off") == 0 and manifest("detached") == 0
    low = manifest("energy")
    assert 0 < low < heavy and manifest("energy-changed") == low, (theme, heavy, low)
    for mode in ("on", "reattached", "changed", "energy", "energy-changed"):
        changed = difference("off", mode)
        assert changed > 100, (theme, mode, changed)
        print(f"theme={theme} {mode}: {changed} differing pixels")
    assert difference("off", "detached") <= 100
    assert difference("on", "motion") > 100
