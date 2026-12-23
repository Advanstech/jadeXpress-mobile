"""Generate the 1024x500 JadeXpress Manager Play Store feature graphic."""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "release" / "play-store" / "feature-graphic-1024x500.png"
LOGO = ROOT / "assets" / "branding" / "logo-leaf.png"

WIDTH, HEIGHT = 1024, 500
DEEP_JADE = (8, 76, 58)
JADE = (14, 107, 79)
BRIGHT_JADE = (18, 133, 95)
CREAM = (247, 243, 234)
GOLD = (201, 162, 75)


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    path = Path("/System/Library/Fonts/Supplemental") / name
    return ImageFont.truetype(str(path), size)


def tracked_text(
    draw: ImageDraw.ImageDraw,
    position: tuple[int, int],
    text: str,
    typeface: ImageFont.FreeTypeFont,
    fill: tuple[int, int, int],
    tracking: int,
) -> None:
    x, y = position
    for character in text:
        draw.text((x, y), character, font=typeface, fill=fill)
        x += draw.textlength(character, font=typeface) + tracking


def transparent_logo() -> Image.Image:
    source = Image.open(LOGO).convert("RGBA")
    pixels = source.load()
    for y in range(source.height):
        for x in range(source.width):
            red, green, blue, _ = pixels[x, y]
            distance = 255 - min(red, green, blue)
            alpha = max(0, min(255, round(distance * 255 / 80)))
            pixels[x, y] = (red, green, blue, alpha)
    return source.crop(source.getchannel("A").getbbox())


def main() -> None:
    image = Image.new("RGB", (WIDTH, HEIGHT))
    draw = ImageDraw.Draw(image)
    for x in range(WIDTH):
        ratio = x / (WIDTH - 1)
        if ratio <= 0.55:
            local = ratio / 0.55
            start, end = DEEP_JADE, JADE
        else:
            local = (ratio - 0.55) / 0.45
            start, end = JADE, BRIGHT_JADE
        color = tuple(
            round(start[channel] + (end[channel] - start[channel]) * local)
            for channel in range(3)
        )
        draw.line((x, 0, x, HEIGHT), fill=color)

    overlay = Image.new("RGBA", image.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    draw.ellipse((690, -185, 1190, 315), outline=(*GOLD, 42), width=2)
    draw.ellipse((760, -115, 1120, 245), outline=(*CREAM, 24), width=2)
    draw.ellipse((-210, 300, 300, 810), outline=(*GOLD, 28), width=2)
    image = Image.alpha_composite(image.convert("RGBA"), overlay)

    mark = transparent_logo()
    mark.thumbnail((228, 228), Image.Resampling.LANCZOS)
    image.alpha_composite(mark, (82, 132))

    draw = ImageDraw.Draw(image)
    tracked_text(
        draw,
        (352, 94),
        "OWNERS  /  MANAGERS  /  SUPERVISORS",
        font("Arial Bold.ttf", 16),
        GOLD,
        2,
    )
    draw.text(
        (348, 137),
        "JadeXpress Manager",
        font=font("Georgia Bold.ttf", 61),
        fill=CREAM,
    )
    draw.rounded_rectangle((352, 224, 452, 229), radius=2, fill=GOLD)
    draw.text(
        (352, 256),
        "Every branch. Every decision. One clear view.",
        font=font("Arial.ttf", 27),
        fill=CREAM,
    )
    tracked_text(
        draw,
        (352, 341),
        "APPROVALS  /  SALES  /  INVENTORY  /  FINANCE",
        font("Arial Bold.ttf", 15),
        (220, 235, 226),
        1,
    )

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    image.convert("RGB").save(OUTPUT, format="PNG", optimize=True)
    print(f"Generated {OUTPUT}")


if __name__ == "__main__":
    main()
