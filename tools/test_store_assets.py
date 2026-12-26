"""Tests for the store page's images:  py tools/test_store_assets.py

Checks the committed images in tools/store/assets/ against the store form's limits, and the
drawing and the screen cut-outs on their own (fast, no regeneration of the banner).
"""
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "store"))
sys.path.insert(0, os.path.join(HERE, "screens"))
import assets  # noqa: E402
import launcher_icon  # noqa: E402
import rings_icon  # noqa: E402
import png  # noqa: E402

KB = 1024


def path(name):
    return os.path.join(assets.OUT, name)


def dimensions(file):
    with open(file, "rb") as f:
        header = f.read(33)
    return int.from_bytes(header[16:20], "big"), int.from_bytes(header[20:24], "big")


class CommittedImages(unittest.TestCase):

    def test_icon_is_500_square_under_300_kb(self):
        self.assertEqual(dimensions(path("icon.png")), (500, 500))
        self.assertLessEqual(os.path.getsize(path("icon.png")), 300 * KB)

    def test_icon_is_opaque_with_a_solid_non_black_background(self):
        with open(path("icon.png"), "rb") as f:
            self.assertEqual(f.read(26)[25], 2, "colour type 2 is RGB: no alpha channel")
        size, _, pixels = png.read_png(path("icon.png"))
        corners = {pixels[i:i + 3] for i in (0, (size - 1) * 3, (size * (size - 1)) * 3,
                                             (size * size - 1) * 3)}
        self.assertEqual(corners, {bytes(assets.ICON_BACKGROUND)})
        self.assertNotEqual(assets.ICON_BACKGROUND, (0, 0, 0))

    def test_icon_keeps_10_px_padding(self):
        size, _, pixels = png.read_png(path("icon.png"))
        background = bytes(assets.ICON_BACKGROUND)
        edge = [pixels[(y * size + x) * 3:(y * size + x) * 3 + 3]
                for y in range(size) for x in range(size) if min(x, y, size - 1 - x, size - 1 - y) < 10]
        self.assertTrue(all(p == background for p in edge))

    def test_beta_icon_is_the_store_icon_with_a_green_badge(self):
        # beta-badge: the beta listing's icon.
        self.assertEqual(dimensions(path("icon-beta.png")), (500, 500))
        self.assertLessEqual(os.path.getsize(path("icon-beta.png")), 300 * KB)
        with open(path("icon-beta.png"), "rb") as f:
            self.assertEqual(f.read(26)[25], 2, "colour type 2 is RGB: no alpha channel")
        beta = png.read_png(path("icon-beta.png"))
        self.assertEqual(beta, assets.beta_store_icon(), "run py tools/store/assets.py to rewrite it")
        size, _, pixels = beta
        _, _, plain = png.read_png(path("icon.png"))
        corner = ((size - assets.BETA_BADGE_MARGIN - assets.BETA_BADGE_DOT) * size
                  + size - assets.BETA_BADGE_MARGIN - assets.BETA_BADGE_DOT // 2) * 3
        self.assertEqual(pixels[corner:corner + 3], bytes(launcher_icon.BETA_BADGE))
        self.assertEqual(pixels[:size * 3 * 200], plain[:size * 3 * 200], "the top should be the store icon's")

    def test_watch_icon_is_128_square_on_a_black_disc(self):
        self.assertEqual(dimensions(path("watch-icon-24bit.png")), (128, 128))
        size, _, pixels = png.read_png(path("watch-icon-24bit.png"), alpha=True)
        self.assertEqual(pixels[3], 0, "transparent outside the disc")
        inside = (6 * size + 64) * 4  # inside the disc, above the ring
        self.assertEqual(pixels[inside:inside + 4], bytes((0, 0, 0, 255)))

    def test_watch_icons_are_under_300_kb(self):
        for name in ("watch-icon-24bit.png", "watch-icon-64color.png"):
            self.assertLessEqual(os.path.getsize(path(name)), 300 * KB, name)

    def test_64_colour_watch_icon_is_opaque_and_only_uses_the_palette(self):
        self.assertEqual(dimensions(path("watch-icon-64color.png")), (128, 128))
        with open(path("watch-icon-64color.png"), "rb") as f:
            self.assertEqual(f.read(26)[25], 2, "colour type 2 is RGB: no alpha channel")
        size, _, pixels = png.read_png(path("watch-icon-64color.png"))
        self.assertEqual(set(pixels) - set(assets.MIP_LEVELS), set())
        self.assertEqual(pixels[:3], bytes(3), "black outside the disc")
        self.assertEqual((size, size, pixels), assets.watch_icon_64(), "run py tools/store/assets.py to rewrite it")

    def test_64_colour_watch_icon_is_flat(self):
        # Only black and the icon's own flat colours: no bands from a gradient, no edge fringes.
        size, _, pixels = png.read_png(path("watch-icon-64color.png"))
        colours = {pixels[i:i + 3] for i in range(0, len(pixels), 3)}
        self.assertEqual(colours, {bytes(3)} | {bytes(c) for c in assets.MIP_COLOURS.values()})
        top = (19 * size + size // 2 + 4) * 3  # on the ring, just after its start at the top
        self.assertEqual(pixels[top:top + 3], bytes(assets.MIP_COLOURS[launcher_icon.PINK]))

    def test_banner_is_1440_by_720_under_2_mb(self):
        self.assertEqual(dimensions(path("banner.png")), (1440, 720))
        self.assertLessEqual(os.path.getsize(path("banner.png")), 2000 * KB)

    def test_screenshots_are_square_png_of_one_size_under_150_kb(self):
        self.assertEqual(len(assets.SCREENSHOTS), 5)
        for file, _, _, _ in assets.SCREENSHOTS:
            name = f"screenshot-{file}.png"
            width, height = dimensions(path(name))
            self.assertEqual((width, height), (assets.SHOT_SIZE, assets.SHOT_SIZE), name)
            self.assertLessEqual(os.path.getsize(path(name)), 150 * KB, name)


class Drawing(unittest.TestCase):

    def test_store_icon_fills_its_square_with_the_background(self):
        size, height, pixels = launcher_icon.store_icon(100, 4, (20, 15, 38))
        self.assertEqual((size, height, len(pixels)), (100, 100, 100 * 100 * 3))
        self.assertEqual(pixels[:3], bytes((20, 15, 38)))

    def test_launcher_icon_is_transparent_in_the_corner_and_solid_in_the_ring(self):
        size, _, pixels = launcher_icon.draw(56)
        self.assertEqual(pixels[3], 0)
        top = (5 * size + 28) * 4  # the ring's start, at the top
        for got, want in zip(pixels[top:top + 4], (*launcher_icon.PINK, 255)):
            self.assertLessEqual(abs(got - want), 2)

    def test_badged_icons_match_the_committed_ones(self):
        # dev-channel and beta-badge: the dev build's and the store beta's icons.
        for icons, drawing, flag in ((launcher_icon.DEV_ICONS, launcher_icon.draw_dev, "--dev"),
                                     (launcher_icon.BETA_ICONS, launcher_icon.draw_beta, "--beta")):
            for size, file in icons.items():
                self.assertEqual(png.read_png(file, alpha=True), drawing(size),
                                 f"run py tools/store/launcher_icon.py {flag} to rewrite {file}")

    def test_the_beta_badge_is_green_and_mip_safe_and_apart_from_dev(self):
        self.assertNotEqual(launcher_icon.BETA_BADGE, launcher_icon.BADGE)
        self.assertTrue(all(c % 85 == 0 for c in launcher_icon.BETA_BADGE), "outside the 64-colour palette")
        r, g, b = launcher_icon.BETA_BADGE
        self.assertGreater(g, max(r, b))
        for size in (*launcher_icon.BETA_ICONS, *rings_icon.WEEKLY_ICONS):
            pixels = launcher_icon.badge_pixels(size, "beta")
            self.assertTrue(all(0 <= x < size and 0 <= y < size for x, y in pixels), size)
            self.assertIn(launcher_icon.BADGE_INK, pixels.values())

    def test_the_rings_match_the_committed_icons(self):
        # new-logo: Weekly Points' and its widget's icons, on the watch and in the store.
        for file, drawing, alpha in rings_icon.icon_files():
            self.assertEqual(png.read_png(file, alpha=alpha), drawing(),
                             f"run py tools/store/rings_icon.py --write to rewrite {file}")

    def test_the_sleep_ring_ends_further_round_than_the_exercise_ring(self):
        self.assertGreater(rings_icon.SLEEP[0], rings_icon.EXERCISE[0])
        self.assertGreater(rings_icon.SLEEP[1], rings_icon.EXERCISE[1])

    def test_only_the_store_icon_has_the_running_man_and_the_moon(self):
        size, _, watch = rings_icon.draw(60)
        self.assertEqual(watch[(30 * size + 30) * 4 + 3], 0, "the middle is empty on the watch")
        size, _, store = rings_icon.draw(100, rings_icon.BACKGROUND, detail=True)
        for x, y, colour in ((42, 44, rings_icon.RUNNER_COLOUR), (55, 60, rings_icon.MOON_COLOUR)):
            i = (y * size + x) * 3
            self.assertEqual(store[i:i + 3], bytes(colour))

    def test_watch_icon_matches_the_committed_one_and_draws_the_ring(self):
        icon = assets.watch_icon()
        self.assertEqual(icon, png.read_png(path("watch-icon-24bit.png"), alpha=True),
                         "run py tools/store/assets.py to rewrite it")
        size, _, pixels = icon
        side = size * assets.GLANCE_ICON_BOX[2] / (2 * assets.GLANCE_ICON_REACH)
        y = round((size - side) / 2 + 5 * side / launcher_icon.DESIGN)  # the ring's start, at the top
        top = (y * size + size // 2) * 4
        for got, want in zip(pixels[top:top + 4], (*launcher_icon.PINK, 255)):
            self.assertLessEqual(abs(got - want), 2)

    def test_glance_screenshot_is_on_plain_black_and_fills_the_width(self):
        pixels = assets.glance_face(assets.APPROVED, "midweek-glance")
        size = assets.SHOT_SIZE
        lit = [x for y in range(size) for x in range(size) if any(pixels[(y * size + x) * 3:(y * size + x) * 3 + 3])]
        self.assertGreaterEqual((max(lit) - min(lit)) / size, 0.85)
        # Nothing of the card's flat purple is left.
        self.assertFalse(any(assets._is_card(*pixels[i:i + 3]) and pixels[i] >= 16
                             for i in range(0, len(pixels), 3)))

    def test_a_missing_screen_says_which(self):
        with self.assertRaisesRegex(FileNotFoundError, "midweek-glance"):
            assets._load(os.path.join(HERE, "nowhere"), "vivoactive5", "midweek-glance")


class Banner(unittest.TestCase):
    """The committed banner never names the programme (D-042); only --upload's copy does."""

    def test_tagline_names_the_programme_only_when_given_one(self):
        self.assertEqual(assets.tagline(), "Weekly points tracker")
        self.assertEqual(assets.tagline("Acme"), "Acme weekly points tracker")

    def test_the_banner_to_upload_goes_where_git_ignores_it(self):
        relative = os.path.relpath(assets.UPLOAD, assets.REPO).replace(os.sep, "/")
        self.assertTrue(relative.startswith("dist/"), relative)
        with open(os.path.join(assets.REPO, ".gitignore"), encoding="utf-8") as f:
            self.assertIn("dist/", f.read().split())

    def test_programme_name_comes_from_the_vars_file(self):
        import tempfile
        with tempfile.TemporaryDirectory() as folder:
            vars_path = os.path.join(folder, "store-vars.env")
            with self.assertRaises(FileNotFoundError):
                assets.programme_name(vars_path)
            with open(vars_path, "w", encoding="utf-8") as f:
                f.write("# test\nOTHER=x\n")
            with self.assertRaises(KeyError):
                assets.programme_name(vars_path)
            with open(vars_path, "a", encoding="utf-8") as f:
                f.write('PROGRAMME="Acme Rewards"\n')
            self.assertEqual(assets.programme_name(vars_path), "Acme Rewards")
            with open(vars_path, "a", encoding="utf-8") as f:
                f.write("PROGRAMME_SHORT=Acme\n")
            self.assertEqual(assets.programme_name(vars_path), "Acme", "the short name wins")

    def test_the_wrist_photo_carries_no_metadata(self):
        import wrist
        with open(wrist.PHOTO, "rb") as f:
            data = f.read()
        self.assertTrue(data.startswith(b"\xff\xd8"), "a JPEG")
        for marker in (b"Exif\x00\x00", b"Photoshop 3.0", b"http://ns.adobe.com/xap", b"ICC_PROFILE"):
            self.assertNotIn(marker, data, marker)

    def test_the_arms_underside_is_smoothed_without_trimming_beside_a_gap(self):
        try:
            import numpy as np
        except ImportError:
            self.skipTest("needs numpy, like the banner itself")
        import wrist
        # An arm whose underside steps up by 30 rows under the strap (columns 300-400), stops at
        # column 500, and slopes gently far to the left of the strap.
        mask = np.zeros((200, 900), bool)
        mask[20:150, 200:300] = True
        mask[20:120, 300:500] = True
        for x in range(200):
            mask[20:110 + x // 5, x] = True
        out = wrist._smooth_underside(mask, (300, 400))
        self.assertFalse((out & ~mask).any(), "it only ever removes")
        self.assertLess(out[:, 290].nonzero()[0].max(), 149, "the step is eased on the low side")
        self.assertTrue((out[:, :170] == mask[:, :170]).all(), "a slope away from the strap keeps its shape")
        self.assertEqual(out[:, 499].nonzero()[0].max(), 119, "the arm's end isn't trimmed by the gap")


if __name__ == "__main__":
    unittest.main()
