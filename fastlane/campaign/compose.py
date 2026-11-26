"""Compose the English Hackers campaign from portrait simulator captures."""

import argparse
import subprocess
from dataclasses import dataclass
from functools import cache
from io import BytesIO
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
DEVICE_KIT = Path("/Library/Developer/DeviceKit")
LOGO = HERE.parents[1] / "Assets/App Icon.icon/Assets/launchimage.png"
SANS = "/System/Library/Fonts/SFNS.ttf"
ITALIC = "/System/Library/Fonts/Supplemental/Georgia Italic.ttf"
LANCZOS = Image.Resampling.LANCZOS


@dataclass(frozen=True)
class Device:
    width: int
    height: int
    chrome: str
    mask: str


DEVICES = {
    "iphone": Device(1320, 2868, "phone12", "EB31C0E2-52E0-430E-B4DA-4242D2881AFF"),
    "ipad": Device(2064, 2752, "tablet5", "75FF89F9-07DA-41E1-B66E-9AC4AF726865"),
}


@dataclass(frozen=True)
class Slide:
    slug: str
    heading: tuple[str, str]
    # Paper shadow, paper face, ink, accent ink.
    colours: tuple[str, str, str, str]
    # Capture basename, frame width and top as fractions of the export.
    phone: tuple[str, float, float]
    tablet: tuple[str, float, float]


SLIDES = [
    Slide(
        "too-many-tabs",
        ("Too many", "Hacker News tabs?"),
        ("#422663", "#261830", "#FFF6E7", "#E7B8FF"),
        ("feed", 0.94, 0.255),
        ("article", 0.94, 0.297),
    ),
    Slide(
        "replies-one-tap-away",
        ("Keep the replies", "one tap away."),
        ("#EE7E3E", "#F9EBD8", "#2B1725", "#963F20"),
        ("keyboard-article", 0.94, -0.21),
        ("keyboard-article", 0.93, 0.291),
    ),
    Slide(
        "follow-one-thread",
        ("664 comments.", "Follow one thread."),
        ("#8E66C1", "#E5D8F4", "#251B30", "#5A3383"),
        ("replies", 0.93, 0.256),
        ("replies", 0.91, 0.292),
    ),
    Slide(
        "find-that-story",
        ("Find that story", "you half remember."),
        ("#F19151", "#FBF1DF", "#281B25", "#874028"),
        ("keyboard-search", 0.73, 0.260),
        ("keyboard-thread", 0.94, 0.295),
    ),
    Slide(
        "already-read",
        ("Skip what you’ve", "already read."),
        ("#593468", "#2C1D36", "#FFF6E7", "#E7B8FF"),
        ("unread", 0.94, 0.256),
        ("unread", 0.94, 0.297),
    ),
]


@cache
def pdf(path, scale=1):
    data = subprocess.check_output(
        [
            "magick",
            "-background",
            "none",
            "-density",
            str(72 * scale),
            str(path),
            "PNG32:-",
        ]
    )
    return Image.open(BytesIO(data)).convert("RGBA")


@cache
def frame_and_mask(device):
    directory = (
        DEVICE_KIT / "Chrome" / f"{device.chrome}.devicechrome/Contents/Resources"
    )
    mask = pdf(DEVICE_KIT / "FramebufferMasks" / f"{device.mask}.pdf").getchannel("A")
    if mask.size != (device.width, device.height):
        raise ValueError(f"Unexpected simulator mask geometry {mask.size}")
    if device.chrome == "phone12":
        frame = pdf(directory / "PhoneComposite.pdf", 3)
    else:
        # The simulator supplies eight frame pieces for a variable-size tablet.
        # The M4 uses a 46-point bezel at 2x and 96-point corner pieces.
        width, height = device.width + 184, device.height + 184
        frame = Image.new("RGBA", (width, height))
        edge = pdf(directory / "iPadTL.pdf", 2).width
        for suffix, x, y in [
            ("TL", 0, 0),
            ("TR", width - edge, 0),
            ("BL", 0, height - edge),
            ("BR", width - edge, height - edge),
        ]:
            frame.alpha_composite(pdf(directory / f"iPad{suffix}.pdf", 2), (x, y))
        for suffix, x, y, size in [
            ("Top", edge, 0, (width - 2 * edge, edge)),
            ("Base", edge, height - edge, (width - 2 * edge, edge)),
            ("Left", 0, edge, (edge, height - 2 * edge)),
            ("Right", width - edge, edge, (edge, height - 2 * edge)),
        ]:
            frame.alpha_composite(
                pdf(directory / f"iPad{suffix}.pdf", 2).resize(size), (x, y)
            )
        # Fill behind the screen and its curved corners.
        ImageDraw.Draw(frame).rounded_rectangle(
            (83, 83, width - 84, height - 84), 68, fill="black"
        )
    return frame, mask


def framed_screen(path, device, width):
    frame, mask = frame_and_mask(device)
    with Image.open(path) as screen:
        if screen.size != mask.size:
            raise ValueError(f"{path} is {screen.size}, expected {mask.size}")
        framed = frame.copy()
        inset = ((frame.width - screen.width) // 2, (frame.height - screen.height) // 2)
        framed.paste(screen.convert("RGB"), inset, mask)
    return framed.resize((width, round(width * framed.height / framed.width)), LANCZOS)


@cache
def font(path, size):
    face = ImageFont.truetype(path, size)
    if path == SANS:
        face.set_variation_by_name("Bold")
    return face


def compose(slide, family, paper, logo):
    device = DEVICES[family]
    w, h = device.width, device.height
    tablet = family == "ipad"
    capture, device_width, top = slide.tablet if tablet else slide.phone
    shadow, face, ink, accent = slide.colours
    # Map the photograph's orange corner and ivory sheet to the slide palette.
    background = ImageOps.colorize(paper, shadow, face, blackpoint=83, whitepoint=244)
    canvas = ImageOps.fit(background, (w, h), centering=(0.85, 1)).convert("RGBA")
    framed = framed_screen(
        HERE / "captures" / family / f"{capture}.webp", device, round(w * device_width)
    )
    x, y = (w - framed.width) // 2, round(h * top)
    shade = Image.new("L", canvas.size)
    shade.paste(framed.getchannel("A"), (x + round(w * 0.008), y + round(w * 0.016)))
    shade = shade.filter(ImageFilter.GaussianBlur(round(w * 0.019))).point(
        lambda a: a * 0.27
    )
    canvas.paste("#241625", (0, 0, w, h), shade)
    canvas.alpha_composite(framed, (x, y))

    draw = ImageDraw.Draw(canvas)
    margin = round(w * 0.061)
    bottom_headline = family == "iphone" and slide.slug == "replies-one-tap-away"
    brand_top = round(h * (0.738 if bottom_headline else 0.026))
    mark_size = round(w * (0.037 if tablet else 0.052))
    tile = Image.new("RGBA", (mark_size, mark_size))
    ImageDraw.Draw(tile).rounded_rectangle(
        (0, 0, mark_size - 1, mark_size - 1),
        radius=round(mark_size * 0.22),
        fill="#FFFBF5",
    )
    mark = ImageOps.contain(
        logo, (round(mark_size * 0.58), round(mark_size * 0.64)), LANCZOS
    )
    tile.alpha_composite(
        mark, ((mark_size - mark.width) // 2, (mark_size - mark.height) // 2)
    )
    canvas.alpha_composite(tile, (margin, brand_top))
    brand_font = font(SANS, round(mark_size * 0.85))
    draw.text(
        (margin + mark_size * 1.26, brand_top + mark_size * 0.49),
        "Hackers",
        font=brand_font,
        fill=ink,
        anchor="lm",
    )
    rule_y = brand_top + round(mark_size * 1.48)
    draw.line((margin, rule_y, w - margin, rule_y), fill=accent, width=max(2, w // 650))

    lines = slide.heading
    size = round(w * (0.091 if tablet else 0.126))
    while (
        max(font(p, size).getlength(t) for p, t in zip((SANS, ITALIC), lines))
        > w - 2 * margin
    ):
        size -= 1
    first_y = rule_y + round(h * (0.024 if tablet else 0.026))
    draw.text((margin, first_y), lines[0], font=font(SANS, size), fill=ink, anchor="lt")
    draw.text(
        (margin, first_y + round(size * 1.09)),
        lines[1],
        font=font(ITALIC, size),
        fill=accent,
        anchor="lt",
    )
    return canvas.convert("RGB")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    paper = Image.open(HERE / "paper.jpg").convert("L")
    mark = Image.open(LOGO).convert("RGBA")
    logo = mark.crop(mark.getchannel("A").getbbox())
    previews = []
    for family, device in DEVICES.items():
        files = []
        directory = args.output / family
        directory.mkdir(exist_ok=True)
        for i, slide in enumerate(SLIDES, 1):
            export = compose(slide, family, paper, logo)
            path = (
                directory
                / f"{i:02}-{slide.slug}-en-GB-{device.width}x{device.height}.png"
            )
            export.save(path)
            files.append(path)
            previews.append(
                export.resize((280, round(280 * export.height / export.width)), LANCZOS)
            )
        with ZipFile(
            args.output / f"hackers-{family}-en-GB.zip", "w", ZIP_STORED
        ) as archive:
            for path in files:
                archive.write(path, path.name)
    gap = 12
    first_height = previews[0].height
    sheet = Image.new(
        "RGB",
        (5 * 280 + 6 * gap, first_height + previews[-1].height + 3 * gap),
        "#E7E3DF",
    )
    for i, preview in enumerate(previews):
        sheet.paste(
            preview,
            (gap + (i % 5) * (280 + gap), gap + (i // 5) * (first_height + gap)),
        )
    sheet.save(args.output / "contact-sheet.jpg", quality=94)


if __name__ == "__main__":
    main()
