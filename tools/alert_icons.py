"""Draw the alert icons (ROADMAP recap-wording).

    py tools/alert_icons.py                 # writes each app's resources/drawables/alert_*.png

Each icon is 56x56 with transparency, the size tested on the vivoactive 5 (7 Nov). They are drawn
at 4x and scaled down, so the edges are smooth. Run by hand on Windows: it needs Pillow and the
Segoe UI fonts. The PNGs are committed, so nothing else needs either.
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 56
S = 4  # supersampling
APPS = Path(__file__).resolve().parent.parent / "apps"

GOLD = (255, 196, 0, 255)
RED = (235, 64, 64, 255)
GREEN = (60, 200, 110, 255)
AMBER = (255, 160, 30, 255)
BLUE = (70, 150, 255, 255)
WHITE = (255, 255, 255, 255)
PURPLE = (168, 110, 245, 255)
TODAY = (85, 187, 255, 255)  # Palette.TODAY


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


def moon():
    im, d = canvas()
    d.ellipse(box(6, 6, 50, 50), fill=PURPLE)
    d.ellipse(box(20, -2, 60, 38), fill=(0, 0, 0, 0))
    return im


def runner():
    """The glance's running man (WeeklyGlance.mc), his body's outline and then his head's."""
    im, d = canvas()
    for outline in ([(39, 6), (82, -10), (74, -30), (45, -18), (26, -36), (26, -51), (-40, -50), (-65, -9), (-47, 1),
                     (-28, -30), (-7, -29), (-19, 10), (-37, 46), (-82, 48), (-82, 72), (-23, 70), (-2, 28), (22, 39),
                     (12, 83), (36, 89), (50, 25), (10, 7), (19, -15)],
                    [(59, -69), (50, -57), (36, -52), (22, -57), (13, -69), (13, -83), (22, -95), (36, -100), (50, -95),
                     (59, -83)]):
        d.polygon([((28 + x * 0.26) * S, (29.5 + y * 0.26) * S) for x, y in outline], fill=TODAY)
    return im


ICONS = {
    "alert_steps": footprints,
    "alert_workout": heart,
    "alert_nudge": question,
    "alert_goal": trophy,
    "alert_recap_met": lambda: calendar(True),
    "alert_recap_missed": lambda: calendar(False),
    "alert_sleep": moon,
    "alert_run": runner,
}
#: Only Weekly Points has sleep and the running man, its AlertWorkout; it takes the others from the
#: glance app.
WEEKLY = {"alert_sleep", "alert_run"}


def draw(name):
    return ICONS[name]().resize((SIZE, SIZE), Image.LANCZOS)


def main():
    for name in ICONS:
        out = APPS / ("weekly" if name in WEEKLY else "glance") / "resources" / "drawables"
        out.mkdir(parents=True, exist_ok=True)
        draw(name).save(out / f"{name}.png")


if __name__ == "__main__":
    main()
