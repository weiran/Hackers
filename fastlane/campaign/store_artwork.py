"""Render finished Hackers App Store artwork from live iPhone and iPad captures."""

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


# Screen names also determine their upload order.
SCENES = ("front-page", "source", "fold", "weekend", "night")
EDITION = HERE / "edition"
DISPLAY = "/Library/Fonts/SF-Pro-Display-Bold.otf"
BOOK = "/Library/Fonts/NewYorkExtraLarge-Medium.otf"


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
def face(path, size):
    return ImageFont.truetype(path, size)


def title(canvas, lines, x, y, desired_size, max_width, ink, typeface=DISPLAY):
    # Common left edge and baseline rhythm, including lines with descenders.
    size = desired_size
    while max(face(typeface, size).getlength(line) for line in lines) > max_width:
        size -= 1
    draw = ImageDraw.Draw(canvas)
    for i, line in enumerate(lines):
        draw.text(
            (x, y + size * (0.76 + 0.95 * i)),
            line,
            font=face(typeface, size),
            anchor="ls",
            fill=ink,
        )


def place_device(canvas, capture, family, width, x, y, angle=0):
    device = DEVICES[family]
    framed = framed_screen(capture, device, round(width))
    if angle:
        framed = framed.rotate(angle, Image.Resampling.BICUBIC, expand=True)
    x, y = round(x), round(y)
    shadow = Image.new("L", canvas.size)
    shadow.paste(framed.getchannel("A"), (x + 8, y + 24))
    shadow = shadow.filter(ImageFilter.GaussianBlur(27)).point(lambda a: a * 0.25)
    canvas.paste("#1B1024", (0, 0, *canvas.size), shadow)
    canvas.alpha_composite(framed, (x, y))


def compose(scene, family, metal, logo):
    device = DEVICES[family]
    w, h = device.width, device.height
    tablet = family == "ipad"
    path = EDITION / family / f"{scene}.png"
    margin = round(w * 0.063)
    if scene == "front-page":
        canvas = ImageOps.fit(metal, (w, h), centering=(0.78, 1)).convert("RGBA")
        icon_size = round(h * 0.025)
        icon = ImageOps.contain(logo, (icon_size, icon_size), LANCZOS)
        # A single app signature on the opening cover.
        tile = Image.new("RGBA", (icon_size + 12, icon_size + 12))
        ImageDraw.Draw(tile).rounded_rectangle(
            (0, 0, tile.width - 1, tile.height - 1),
            radius=icon_size // 4,
            fill="#FFF8ED",
        )
        icon.thumbnail((round(icon_size * 0.69), round(icon_size * 0.69)), LANCZOS)
        tile.alpha_composite(
            icon, ((tile.width - icon.width) // 2, (tile.height - icon.height) // 2)
        )
        canvas.alpha_composite(tile, (margin, round(h * 0.037)))
        ImageDraw.Draw(canvas).text(
            (margin + tile.width + 21, h * 0.037 + tile.height / 2),
            "Hackers",
            font=face(DISPLAY, round(h * 0.022)),
            anchor="lm",
            fill="#FFF8EF",
        )
        title(
            canvas,
            ("Hacker News,", "opened up."),
            margin,
            h * 0.086,
            round(w * (0.103 if tablet else 0.154)),
            w - 2 * margin,
            "#FFF8EF",
        )
        place_device(
            canvas,
            path,
            family,
            w * (0.84 if tablet else 0.716),
            w * (0.125 if tablet else 0.090),
            h * (0.275 if tablet else 0.262),
            -3.5,
        )
    elif scene == "source":
        canvas = Image.new("RGBA", (w, h), "#DFCFC0")
        # Pull the story header, author and opening reply up to reading size.
        width = w * (1.45 if tablet else 0.94)
        place_device(
            canvas, path, family, width, w * (-0.445 if tablet else 0.030), h * 0.053
        )
        cut = round(h * 0.615)
        ImageDraw.Draw(canvas).rectangle((0, cut, w, h), fill="#F9EFE3")
        lines = ("Of course", "someone read", "the source.")
        title(
            canvas,
            lines,
            margin,
            cut + h * 0.039,
            round(w * (0.131 if tablet else 0.169)),
            w - 2 * margin,
            "#361D22",
        )
    elif scene == "fold":
        canvas = Image.new("RGBA", (w, h), "#BED3EF")
        title(
            canvas,
            ("Fold the tangent.", "Keep reading."),
            margin,
            h * 0.059,
            round(w * (0.106 if tablet else 0.148)),
            w - 2 * margin,
            "#122B4A",
        )
        # Crop the same area in both original screenshots. The iPad bounds
        # select the detail pane, where the comment actually collapses.
        bounds = (652, 385, 2064, 1125) if tablet else (0, 655, 1320, 1525)
        card_width = w - 2 * margin
        for i, (label, capture) in enumerate(
            (
                ("Expanded", path.with_name("source.png")),
                ("Collapsed", path),
            )
        ):
            y = round(
                h * ((0.261 if tablet else 0.247) + i * (0.365 if tablet else 0.347))
            )
            ImageDraw.Draw(canvas).text(
                (margin, y),
                label,
                fill="#274867",
                font=face(DISPLAY, round(w * 0.039)),
                anchor="lt",
            )
            with Image.open(capture) as screen:
                crop = screen.convert("RGB").crop(bounds)
            card = crop.resize(
                (card_width, round(crop.height * card_width / crop.width)), LANCZOS
            )
            if tablet:
                card = card.crop((0, 0, card.width, min(card.height, round(h * 0.276))))
            mask = Image.new("L", card.size)
            ImageDraw.Draw(mask).rounded_rectangle(
                (0, 0, card.width - 1, card.height - 1),
                radius=round(w * 0.022),
                fill=255,
            )
            canvas.paste(card, (margin, y + round(w * 0.063)), mask)
    elif scene == "weekend":
        canvas = Image.new("RGBA", (w, h), "#F2A875")
        # A real long-press menu, magnified together with the selected story.
        place_device(
            canvas,
            path,
            family,
            w * (1.92 if tablet else 0.91),
            w * 0.045,
            -h * (0.063 if tablet else 0.035),
        )
        cut = round(h * 0.595)
        ImageDraw.Draw(canvas).rectangle((0, cut, w, h), fill="#F2A875")
        title(
            canvas,
            ("Save it for", "Sunday."),
            margin,
            cut + h * 0.075,
            round(w * (0.13 if tablet else 0.178)),
            w - 2 * margin,
            "#3C1B23",
            BOOK,
        )
    else:
        photo = ImageOps.fit(ImageOps.mirror(metal), (w, h), centering=(0.1, 0.9))
        photo = ImageOps.colorize(photo.convert("L"), "#101323", "#8077B0")
        canvas = photo.convert("RGBA")
        title(
            canvas,
            ("One more thread", "before bed."),
            margin,
            h * 0.061,
            round(w * (0.105 if tablet else 0.15)),
            w - 2 * margin,
            "#F0EAFB",
        )
        place_device(
            canvas,
            path,
            family,
            w * (0.93 if tablet else 0.88),
            w * (0.034 if tablet else 0.055),
            h * (0.25 if tablet else 0.223),
            0,
        )
    return canvas.convert("RGB")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    metal = Image.open(EDITION / "metal.jpg").convert("RGB")
    mark = Image.open(LOGO).convert("RGBA")
    logo = mark.crop(mark.getchannel("A").getbbox())
    previews = []
    for family, device in DEVICES.items():
        files = []
        directory = args.output / family
        directory.mkdir(exist_ok=True)
        for i, scene in enumerate(SCENES, 1):
            export = compose(scene, family, metal, logo)
            path = (
                directory / f"{i:02}-{scene}-en-GB-{device.width}x{device.height}.png"
            )
            export.save(path)
            files.append(path)
            previews.append(
                export.resize((280, round(280 * export.height / export.width)), LANCZOS)
            )
        with ZipFile(
            args.output / f"Hackers-App-Store-{family}-en-GB.zip", "w", ZIP_STORED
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
    sheet.crop((0, 0, sheet.width, first_height + 2 * gap)).save(
        args.output / "iphone-preview.jpg", quality=94
    )


if __name__ == "__main__":
    main()
