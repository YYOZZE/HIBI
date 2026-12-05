# -*- coding: utf-8 -*-
"""把青合作社 Logo 收成安装包和任务栏用的方图标。纸底 #f8fbfb，Logo 保持透明字标。"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "brand" / "logo.png"
OUT = ROOT / "brand" / "app_icon.ico"
PAPER = (248, 251, 251, 255)
SIZES = (16, 20, 24, 32, 40, 48, 64, 128, 256)


def frame(size: int) -> Image.Image:
    canvas = Image.new("RGBA", (size, size), PAPER)
    logo = Image.open(SRC).convert("RGBA")
    pad = max(1, size // 12)
    logo.thumbnail((size - pad * 2, size - pad * 2), Image.Resampling.LANCZOS)
    canvas.paste(logo, ((size - logo.width) // 2, (size - logo.height) // 2), logo)
    return canvas


def logo_canvas(size: int, background) -> Image.Image:
    canvas = Image.new("RGBA", (size, size), background)
    logo = Image.open(SRC).convert("RGBA")
    pad = max(1, size // 8)
    logo.thumbnail((size - pad * 2, size - pad * 2), Image.Resampling.LANCZOS)
    canvas.paste(logo, ((size - logo.width) // 2, (size - logo.height) // 2), logo)
    return canvas


def write_android_icons() -> None:
    """桌面图标。自适应前景用透明底，旧版 mipmap 用纸底。"""
    res = ROOT / "brand" / "android-res"
    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    foreground = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    for density, size in legacy.items():
        folder = res / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        logo_canvas(size, PAPER).save(folder / "ic_launcher.png")
    for density, size in foreground.items():
        image = logo_canvas(size, (0, 0, 0, 0))
        day = res / f"drawable-{density}"
        night = res / f"drawable-night-{density}"
        day.mkdir(parents=True, exist_ok=True)
        night.mkdir(parents=True, exist_ok=True)
        image.save(day / "ic_launcher_foreground.png")
        image.save(day / "ic_launcher_monochrome.png")
        image.save(night / "ic_launcher_foreground.png")


def main() -> None:
    images = [frame(size) for size in SIZES]
    OUT.parent.mkdir(parents=True, exist_ok=True)
    images[-1].save(OUT, format="ICO", sizes=[(s, s) for s in SIZES], append_images=images[:-1])
    images[-1].save(ROOT / "brand" / "app_icon_256.png")
    write_android_icons()
    print(OUT)


if __name__ == "__main__":
    main()
