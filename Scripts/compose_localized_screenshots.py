#!/usr/bin/env python3
"""Localized copies of the live App Store screenshot set (6.9", 1290x2796).

Each English headline band is blanked to the black backdrop, creature art that
reaches into the band is restored from the original, and the translated
headline is lettered in the same two-tone white/teal style. The phone and
creature artwork below the band are reused unchanged.

Output: AppStoreScreenshots/Localized-2026-10-26/<ASC locale>/NN-name.png
"""

from pathlib import Path

import numpy as np
from fontTools.ttLib import TTCollection, TTFont
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
SHOTS = ROOT / "AppStoreScreenshots"
OUTPUT = SHOTS / "Localized-2026-10-26"
SIZE = (1290, 2796)
WHITE, TEAL = (255, 255, 255), (49, 249, 253)

LATIN_FONT = ("/Library/Fonts/SF-Pro-Rounded-Black.otf", 0)
FONTS = {
    "ja": ("/System/Library/Fonts/ヒラギノ角ゴシック W9.ttc", 0),
    "zh-Hans": ("/System/Library/Fonts/Hiragino Sans GB.ttc", 2),
    "zh-Hant": ("/System/Library/Fonts/STHeiti Medium.ttc", 0),  # Heiti TC
}

# source, band bottom (blanked above), creature boxes kept from the original,
# headline box (top, bottom), base font size, alignment
SCREENS = [
    ("01-steps-grow-your-creature", "Home-Refresh-2026-10-14/01-steps-grow-your-creature.png", 650, [], (110, 630), 150, "center"),
    ("02-evolution", "Story-Rework-2026-10-08/02-evolution.png", 486, [], (70, 480), 120, "center"),
    ("03-paint-your-city", "Story-Rework-2026-10-08/03-paint-your-city.png", 700, [], (120, 470), 130, "center"),
    ("04-dex", "Story-Rework-2026-10-08/04-dex.png", 790, [], (110, 770), 190, "center"),
    ("05-eggs", "Story-Rework-2026-10-08/05-eggs.png", 725, [(1000, 560, 1290, 725), (905, 672, 1000, 725)], (110, 680), 165, "left"),
    ("06-badges", "Story-Rework-2026-10-08/06-badges.png", 770, [], (120, 740), 160, "center"),
    ("07-insights", "Insights-Refresh-2026-10-14/07-insights.png", 820, [], (120, 800), 130, "center"),
    ("08-watch-widgets", "Story-Rework-2026-10-08/08-watch-widgets.png", 570, [], (90, 540), 120, "center"),
]

W, T = WHITE, TEAL
# One list of (text, color) lines per screen, in SCREENS order.
HEADLINES = {
    "es-ES": [
        [("Cada paso", W), ("hace crecer", T), ("a tu criatura.", T)],
        [("Mira cómo", W), ("evolucionan", T), ("tus criaturas.", W)],
        [("Pinta tu ciudad", T), ("mientras caminas.", W)],
        [("Descúbrelos", T), ("a todos,", T), ("paso a paso.", W)],
        [("Elige qué", W), ("crece", T), ("contigo.", T)],
        [("Celebra", W), ("tus logros", T), ("con insignias.", W)],
        [("Estadísticas", W), ("personalizadas", W), ("para alcanzar", T), ("tus metas", T)],
        [("Tus pasos,", W), ("en tu muñeca", T), ("y en tu pantalla.", T)],
    ],
    "fr-FR": [
        [("Chaque pas", W), ("fait grandir", T), ("ta créature.", T)],
        [("Regarde tes", W), ("créatures évoluer", T), ("avec toi.", W)],
        [("Peins ta ville", T), ("en marchant.", W)],
        [("Découvre-les", T), ("tous,", T), ("pas à pas.", W)],
        [("Choisis ce qui", W), ("grandit", T), ("avec toi.", T)],
        [("Célèbre", W), ("tes victoires", T), ("avec des badges.", W)],
        [("Des statistiques", W), ("personnalisées", W), ("pour atteindre", T), ("tes objectifs", T)],
        [("Tes pas,", W), ("à ton poignet", T), ("et sur l’écran verrouillé.", T)],
    ],
    "it": [
        [("Ogni passo", W), ("fa crescere", T), ("la tua creatura.", T)],
        [("Guarda le tue", W), ("creature evolversi", T), ("con te.", W)],
        [("Colora la città", T), ("mentre cammini.", W)],
        [("Scoprile", T), ("tutte,", T), ("un passo alla volta.", W)],
        [("Scegli cosa", W), ("cresce", T), ("con te.", T)],
        [("Festeggia", W), ("i tuoi successi", T), ("con i badge.", W)],
        [("Statistiche", W), ("personalizzate", W), ("per raggiungere", T), ("i tuoi obiettivi", T)],
        [("I tuoi passi,", W), ("al polso", T), ("e sulla schermata di blocco.", T)],
    ],
    "ja": [
        [("一歩ごとに", W), ("クリーチャーが", T), ("育っていく。", T)],
        [("あなたと一緒に", W), ("クリーチャーも", T), ("進化する。", W)],
        [("歩いた道で", T), ("街を塗ろう。", W)],
        [("ぜんぶ", T), ("見つけよう、", T), ("一歩ずつ。", W)],
        [("一緒に育つ", W), ("タマゴを", T), ("選ぼう。", T)],
        [("がんばりを", W), ("バッジで", T), ("お祝いしよう。", W)],
        [("あなただけの", W), ("インサイトで", W), ("目標を", T), ("達成しよう", T)],
        [("あなたの歩数を、", W), ("手首にも", T), ("ロック画面にも。", T)],
    ],
    "zh-Hans": [
        [("每一步", W), ("都让你的", T), ("生物成长。", T)],
        [("看你的生物", W), ("和你一起", T), ("进化。", W)],
        [("涂满你的城市", T), ("一边走一边涂。", W)],
        [("发现", T), ("所有生物，", T), ("一步一步来。", W)],
        [("选择", W), ("与你一同", T), ("成长的伙伴。", T)],
        [("用徽章", W), ("庆祝你的", T), ("每次胜利。", W)],
        [("个性化洞察", W), ("帮你", W), ("达成", T), ("每个目标", T)],
        [("你的步数，", W), ("戴在手腕上", T), ("显示在锁定屏幕。", T)],
    ],
    "zh-Hant": [
        [("每一步", W), ("都讓你的", T), ("生物成長。", T)],
        [("看你的生物", W), ("和你一起", T), ("進化。", W)],
        [("塗滿你的城市", T), ("一邊走一邊塗。", W)],
        [("發現", T), ("所有生物，", T), ("一步一步來。", W)],
        [("選擇", W), ("與你一同", T), ("成長的夥伴。", T)],
        [("用徽章", W), ("慶祝你的", T), ("每次勝利。", W)],
        [("個人化洞察", W), ("幫你", W), ("達成", T), ("每個目標", T)],
        [("你的步數，", W), ("戴在手腕上", T), ("顯示在鎖定畫面。", T)],
    ],
}
HEADLINES["es-MX"] = HEADLINES["es-ES"]


def font_path(locale):
    return FONTS.get(locale, LATIN_FONT)


def check_coverage(locale):
    path, index = font_path(locale)
    font = TTCollection(path).fonts[index] if path.endswith(".ttc") else TTFont(path)
    cmap = font.getBestCmap()
    missing = {ch for lines in HEADLINES[locale] for text, _ in lines for ch in text
               if not ch.isspace() and ord(ch) not in cmap}
    if missing:
        raise SystemExit(f"{locale}: font lacks {''.join(sorted(missing))}")


def layout(lines, locale, box, base, width):
    """Shrink lines to fit the width, then the block to fit the band."""
    path, index = font_path(locale)
    top, bottom = box
    scale = 1.0
    while True:
        sizes = []
        for text, _ in lines:
            size = int(base * scale)
            while ImageFont.truetype(path, size, index=index).getlength(text) > width and size > 20:
                size -= 2
            sizes.append(size)
        height = sum(int(s * 0.98) for s in sizes)
        if height <= bottom - top or scale < 0.4:
            return path, index, sizes, top + (bottom - top - height) // 2
        scale -= 0.04


def letter(image, lines, locale, box, base, align):
    margin = 50
    path, index, sizes, y = layout(lines, locale, box, base, SIZE[0] - 2 * margin)
    text_layer = Image.new("RGBA", SIZE, (0, 0, 0, 0))
    glow_layer = Image.new("RGBA", SIZE, (0, 0, 0, 0))
    draw, glow = ImageDraw.Draw(text_layer), ImageDraw.Draw(glow_layer)
    for (text, color), size in zip(lines, sizes):
        font = ImageFont.truetype(path, size, index=index)
        width = font.getlength(text)
        x = margin if align == "left" else (SIZE[0] - width) / 2
        ascent = font.getmetrics()[0]
        baseline_y = y + int(size * 0.98) - int(size * 0.2)
        draw.text((x, baseline_y), text, font=font, fill=color, anchor="ls")
        glow.text((x, baseline_y), text, font=font, fill=color + (150 if color == TEAL else 70,), anchor="ls")
        y += int(size * 0.98)
        del ascent
    glow_layer = glow_layer.filter(ImageFilter.GaussianBlur(14))
    shadow = text_layer.split()[3].filter(ImageFilter.GaussianBlur(5))
    out = image.convert("RGBA")
    out.alpha_composite(glow_layer)
    out.alpha_composite(Image.merge("RGBA", (*[Image.new("L", SIZE, 0)] * 3, shadow.point(lambda v: v * 0.6))))
    out.alpha_composite(text_layer)
    return out.convert("RGB")


def blank_band(image, band_bottom, keep):
    pixels = np.asarray(image.convert("RGB")).astype(np.float32)
    weight = np.zeros(pixels.shape[:2], np.float32)
    fade = 12
    weight[:band_bottom - fade] = 1
    weight[band_bottom - fade:band_bottom] = np.linspace(1, 0, fade)[:, None]
    if keep:
        mask = Image.new("L", SIZE, 0)
        for box in keep:
            ImageDraw.Draw(mask).rectangle(box, fill=255)
        # Feathered so the kept glow blends into the blanked backdrop.
        weight *= 1 - np.asarray(mask.filter(ImageFilter.GaussianBlur(18)), np.float32) / 255
    out = pixels * (1 - weight[..., None])  # backdrop is black
    return Image.fromarray(out.clip(0, 255).astype(np.uint8))


def main():
    for locale in HEADLINES:
        check_coverage(locale)
        folder = OUTPUT / locale
        folder.mkdir(parents=True, exist_ok=True)
        for (name, source, band, keep, box, base, align), lines in zip(SCREENS, HEADLINES[locale]):
            image = Image.open(SHOTS / source).convert("RGB")
            assert image.size == SIZE, source
            letter(blank_band(image, band, keep), lines, locale, box, base, align).save(folder / f"{name}.png")
        print("wrote", folder.relative_to(ROOT))


if __name__ == "__main__":
    main()
