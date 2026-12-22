#!/usr/bin/env python3
"""Compose the README splits and the Play phone screenshots from captures.

Raw captures come from the headless tool:
    flutter test tool/screenshots/capture_test.dart   # writes doc/screenshots/1.0

Usage: python3 tool/compose_screenshots.py
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "doc" / "screenshots" / "1.0"
OUT = ROOT / "doc" / "screenshots"
PLAY = ROOT / "store" / "screenshots-play"

# Capture base name -> README split name (file names stay stable so the
# README links do not churn).
PAGES = {
    "today": "today",
    "habits-list": "habits",
    "stats": "stats",
    "chat": "chat",
    "settings": "settings",
}
TARGET_WIDTH = 480
MAX_BYTES = 80 * 1024
MINT = "#2DD4A8"

# Play phone screenshots (light theme; Play allows at most 8).
PLAY_SHOTS = {
    "01-today": "today-light",
    "02-habits": "habits-list-light",
    "03-habit-detail": "habit-detail-light",
    "04-stats": "stats-light",
    "05-mood": "stats-mood-light",
    "06-timer": "timer-light",
    "07-chat": "chat-light",
    "08-search": "search-light",
}
PLAY_SIZE = (1080, 2160)


def compose(page: str, name: str) -> Path:
    light = Image.open(RAW / f"{page}-light.png").convert("RGBA")
    dark = Image.open(RAW / f"{page}-dark.png").convert("RGBA")
    if light.size != dark.size:
        raise ValueError(f"{page}: light/dark capture sizes differ")
    width, height = light.size

    # Light on the upper-left triangle, dark everywhere else. The seam runs
    # from the top-right corner to the bottom-left corner.
    mask = Image.new("L", (width, height), 0)
    ImageDraw.Draw(mask).polygon([(0, 0), (width, 0), (0, height)], fill=255)
    combined = dark.copy()
    combined.paste(light, (0, 0), mask)

    # A subtle mint seam makes the diagonal read as intentional.
    draw = ImageDraw.Draw(combined)
    draw.line([(width, 0), (0, height)], fill=MINT, width=6)

    target_height = round(height * TARGET_WIDTH / width)
    combined = combined.convert("RGB").resize(
        (TARGET_WIDTH, target_height), Image.Resampling.LANCZOS
    )

    path = OUT / f"{name}-split.png"
    # 128-colour quantization keeps the flat M3 surfaces crisp while cutting
    # each asset to a fraction of its truecolour size.
    combined.quantize(colors=128, method=Image.Quantize.MEDIANCUT).save(
        path, optimize=True
    )
    if path.stat().st_size > MAX_BYTES:
        raise ValueError(f"{path.name} exceeds {MAX_BYTES // 1024} KiB")
    return path


def play(name: str, shot: str) -> Path:
    """Pad a capture to Play's 2:1 limit without cropping any UI.

    The phone capture is taller than 2:1, so it is scaled to full height and
    the leftover side bars continue the outermost pixel column of each row,
    which reads as more backdrop instead of letterboxing.
    """
    src = Image.open(RAW / f"{shot}.png").convert("RGB")
    width, height = PLAY_SIZE
    inner = src.resize(
        (round(src.width * height / src.height), height),
        Image.Resampling.LANCZOS,
    )
    x = (width - inner.width) // 2

    canvas = Image.new("RGB", PLAY_SIZE)
    canvas.paste(inner, (x, 0))
    left = inner.crop((0, 0, 1, height)).resize(
        (x, height), Image.Resampling.NEAREST
    )
    right = inner.crop((inner.width - 1, 0, inner.width, height)).resize(
        (width - x - inner.width, height), Image.Resampling.NEAREST
    )
    canvas.paste(left, (0, 0))
    canvas.paste(right, (x + inner.width, 0))

    path = PLAY / f"{name}.png"
    canvas.save(path, optimize=True)
    return path


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    PLAY.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("*-split.png"):
        old.unlink()
    for old in PLAY.glob("*.png"):
        old.unlink()
    for page, name in PAGES.items():
        path = compose(page, name)
        print(f"{path.relative_to(ROOT)}: {path.stat().st_size / 1024:.0f} KiB")
    for name, shot in PLAY_SHOTS.items():
        path = play(name, shot)
        print(f"{path.relative_to(ROOT)}: {path.stat().st_size / 1024:.0f} KiB")


if __name__ == "__main__":
    main()
