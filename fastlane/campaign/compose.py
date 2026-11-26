"""Package native screenshots and render the optional captioned set."""

import argparse
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile

from PIL import Image, ImageDraw, ImageFont
from PIL.PngImagePlugin import PngInfo

HERE = Path(__file__).resolve().parent
DEVICES = {"iphone": (1320, 2868), "ipad": (2064, 2752)}
SLIDES = [
    ("01-show-hn", "See what people are building."),
    ("02-discussion", "Read the discussion behind the demo."),
    ("03-collapse", "Skip a branch with a tap."),
    ("04-search", "Find the story you half remember."),
    ("05-read-status", "See what you’ve already read."),
]


def read_capture(path, size):
    with Image.open(path) as original:
        if original.size != size or original.format != "PNG":
            raise ValueError(f"Unexpected simulator capture: {path}")
        if original.mode == "RGBA" and original.getchannel("A").getextrema() != (
            255,
            255,
        ):
            raise ValueError(f"Capture contains transparent pixels: {path}")
        if original.mode not in {"RGB", "RGBA"}:
            raise ValueError(f"Unexpected capture mode {original.mode}: {path}")
        return original.convert("RGB")


def add_caption(screen, headline):
    width, height = screen.size
    dark = screen.getpixel((width // 2, 2))[0] < 70
    page = Image.new("RGB", screen.size, "#211A28" if dark else "#F2EDF7")
    ink = "#FFFFFF" if dark else "#271B32"
    top = round(height * 0.10)
    bottom = round(height * 0.016)
    fitted_height = height - top - bottom
    fitted_width = round(width * fitted_height / height)
    page.paste(
        screen.resize((fitted_width, fitted_height), Image.Resampling.LANCZOS),
        ((width - fitted_width) // 2, top),
    )
    available = width * 0.92
    size = round(width * 0.069)
    while True:
        font = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", size)
        font.set_variation_by_name("Bold")
        if font.getlength(headline) <= available:
            break
        size -= 1
    ImageDraw.Draw(page).text(
        (width / 2, top / 2), headline, font=font, fill=ink, anchor="mm"
    )
    return page


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    output = parser.parse_args().output
    srgb = PngInfo()
    srgb.add(b"sRGB", b"\0")
    for style in ("screenshots", "captioned"):
        previews = []
        for family, size in DEVICES.items():
            folder = output / style / family
            folder.mkdir(parents=True, exist_ok=True)
            with ZipFile(
                folder.parent / f"hackers-{family}-en-GB.zip", "w", ZIP_STORED
            ) as archive:
                for slug, heading in SLIDES:
                    screen = read_capture(
                        HERE / "captures" / family / f"{slug}.png", size
                    )
                    export = (
                        screen
                        if style == "screenshots"
                        else add_caption(screen, heading)
                    )
                    filename = f"{slug}-en-GB-{size[0]}x{size[1]}.png"
                    export.save(folder / filename, pnginfo=srgb)
                    archive.write(folder / filename, filename)
                    export.thumbnail((300, 700), Image.Resampling.LANCZOS)
                    previews.append(export)
        gap = 14
        row_height = previews[0].height
        sheet = Image.new(
            "RGB",
            (
                len(SLIDES) * (300 + gap) + gap,
                row_height + previews[-1].height + 3 * gap,
            ),
            "#D9D5DA",
        )
        for index, preview in enumerate(previews):
            row, column = divmod(index, len(SLIDES))
            sheet.paste(
                preview, (gap + column * (300 + gap), gap + row * (row_height + gap))
            )
        sheet.save(output / style / "contact-sheet.jpg", quality=95)


if __name__ == "__main__":
    main()
