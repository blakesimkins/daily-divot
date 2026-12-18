"""Shrinks the rendered golfer PNGs (256-colour palette with alpha). Run after render.cjs."""
import glob, os
from PIL import Image
root = os.path.join(os.path.dirname(__file__), '../../App/DailyDivot/Assets.xcassets/Golfers')
for p in glob.glob(os.path.join(root, '*.imageset/*.png')):
    im = Image.open(p).convert('RGBA')
    im.quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE).save(p, optimize=True)
