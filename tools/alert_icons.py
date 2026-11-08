"""Draw the alert icons (ROADMAP recap-wording) and, with --preview, a sheet of mock alerts.

    py tools/alert_icons.py                 # writes apps/glance/resources/drawables/alert_*.png
    py tools/alert_icons.py --preview out.png

Each icon is 56x56 with transparency, the size tested on the vivoactive 5 (7 Nov). They are drawn
at 4x and scaled down, so the edges are smooth. Run by hand on Windows: it needs Pillow and the
Segoe UI fonts. The PNGs are committed, so nothing else needs either.
"""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 56
S = 4  # supersampling
OUT = Path(__file__).resolve().parent.parent / "apps" / "glance" / "resources" / "drawables"

GOLD = (255, 196, 0, 255)
RED = (235, 64, 64, 255)
GREEN = (60, 200, 110, 255)
AMBER = (255, 160, 30, 255)
BLUE = (70, 150, 255, 255)
WHITE = (255, 255, 255, 255)


def canvas():
    im = Image.new("RGBA", (SIZE * S, SIZE * S), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def box(*xy):
    return [v * S for v in xy]


def trophy():
    im, d = canvas()
    d.pieslice(box(12, -10, 44, 34), 0, 180, fill=GOLD)
    d.arc(box(4, 8, 20, 24), 90, 270, fill=GOLD, width=3 * S)
    d.arc(box(36, 8, 52, 24), 270, 90, fill=GOLD, width=3 * S)
    d.rectangle(box(25, 33, 31, 42), fill=GOLD)
    d.rectangle(box(16, 42, 40, 49), fill=GOLD)
    return im


def heart():
    im, d = canvas()
    d.ellipse(box(6, 10, 30, 34), fill=RED)
    d.ellipse(box(26, 10, 50, 34), fill=RED)
    d.polygon(box(7.5, 27, 48.5, 27, 28, 50), fill=RED)
    d.rectangle(box(14, 22, 42, 28), fill=RED)
    return im


def footprints():
    im, d = canvas()
    for dx, dy in ((0, 8), (20, -2)):
        d.ellipse(box(10 + dx, 18 + dy, 24 + dx, 38 + dy), fill=GREEN)          # sole
        d.ellipse(box(12 + dx, 40 + dy, 22 + dx, 48 + dy), fill=GREEN)          # heel
        for i, (tx, ty) in enumerate(((10, 12), (14.5, 9.5), (19, 10.5), (22.5, 13.5))):
            r = 2.6 if i == 0 else 2.1
            d.ellipse(box(tx + dx - r, ty + dy - r, tx + dx + r, ty + dy + r), fill=GREEN)
    return im


def question():
    im, d = canvas()
    d.ellipse(box(4, 4, 52, 52), fill=AMBER)
    font = ImageFont.truetype("segoeuib.ttf", 38 * S)
    d.text((28 * S, 29 * S), "?", font=font, fill=(0, 0, 0, 255), anchor="mm")
    return im


def calendar(ticked):
    im, d = canvas()
    d.rounded_rectangle(box(6, 10, 50, 50), radius=5 * S, fill=WHITE)
    d.rounded_rectangle(box(6, 10, 50, 22), radius=5 * S, fill=BLUE)
    d.rectangle(box(6, 17, 50, 22), fill=BLUE)
    for x in (16, 40):
        d.rounded_rectangle(box(x - 2, 5, x + 2, 15), radius=2 * S, fill=WHITE)
    if ticked:
        d.line(box(15, 35, 24, 43, 41, 27), fill=GREEN, width=5 * S, joint="curve")
    else:
        for row in (29, 39):
            for col in (14, 24, 34, 44):
                d.rectangle(box(col - 2.5, row - 2.5, col + 2.5, row + 2.5), fill=(150, 150, 150, 255))
    return im


ICONS = {
    "alert_steps": footprints,
    "alert_workout": heart,
    "alert_nudge": question,
    "alert_goal": trophy,
    "alert_recap_met": lambda: calendar(True),
    "alert_recap_missed": lambda: calendar(False),
}


def draw(name):
    return ICONS[name]().resize((SIZE, SIZE), Image.LANCZOS)


# The mock alerts, as the spec words them (Your call 2-8).
PREVIEW = [
    ("alert_steps", "+50 points\n5,000 steps today", "Steps"),
    ("alert_workout", "+100 points\n45 min workout", "Workout"),
    ("alert_nudge", "+50 or +100?\nCheck your workout", "Unsure workout"),
    ("alert_goal", "Goal reached!\n612 / 600 points", "Goal reached"),
    ("alert_nudge", "Goal in reach\nCheck your workouts", "Goal in reach"),
    ("alert_recap_met", "Last week: goal met\n612 / 600 points", "Recap, met"),
    ("alert_recap_missed", "Last week: missed\n540 / 600 points", "Recap, missed"),
]


def preview(path):
    """Each alert on a 390 px round screen laid out like the 7 Nov photo: icon, title, body."""
    screen, gap, cols = 390, 30, 4
    rows = (len(PREVIEW) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (screen + gap) + gap, rows * (screen + 70) + gap), (40, 40, 40))
    title_font = ImageFont.truetype("segoeui.ttf", 44)
    body_font = ImageFont.truetype("segoeui.ttf", 34)
    label_font = ImageFont.truetype("segoeuib.ttf", 26)
    for i, (icon, body, label) in enumerate(PREVIEW):
        x = gap + (i % cols) * (screen + gap)
        y = gap + (i // cols) * (screen + 70)
        face = Image.new("RGBA", (screen, screen), (0, 0, 0, 0))
        d = ImageDraw.Draw(face)
        d.ellipse([0, 0, screen - 1, screen - 1], fill=(0, 0, 0, 255), outline=(90, 90, 90, 255), width=4)
        face.alpha_composite(draw(icon).resize((70, 70), Image.LANCZOS), ((screen - 70) // 2, 70))
        d.text((screen // 2, 175), "PointTally", font=title_font, fill=(235, 235, 235), anchor="mm")
        d.multiline_text((screen // 2, 222), body, font=body_font, fill=(235, 235, 235), anchor="ma",
                         align="center", spacing=6)
        d.text((screen // 2, 345), "• • •", font=body_font, fill=(235, 235, 235), anchor="mm")
        sheet.paste(face, (x, y), face)
        ImageDraw.Draw(sheet).text((x + screen // 2, y + screen + 30), label, font=label_font,
                                   fill=(220, 220, 220), anchor="mm")
    sheet.save(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--preview", help="also write a sheet of mock alerts to this PNG")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    for name in ICONS:
        draw(name).save(OUT / f"{name}.png")
    if args.preview:
        preview(args.preview)


if __name__ == "__main__":
    main()
