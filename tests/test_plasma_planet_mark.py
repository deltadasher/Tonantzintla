"""Tests for the Wabi Sabi mark taking the main color of the planet the theme wears."""
from __future__ import annotations

import gzip
import hashlib
import importlib.util
from pathlib import Path
import re
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]
MARK = REPO / "src/quickshell/assets/theme-marks/wabi-sabi.svg"
AMBER = "#e9b872"
HORIZON = "#000000"
STYLE = "desktoptheme/tonantzintla/widgets"
ICON = "icons/hicolor/scalable/apps/tonantzintla-mark.svg"
SPLASH = "look-and-feel/org.tonantzintla.desktop/contents/splash/images/wabi-sabi.svg"
HEX = re.compile(r"#[0-9a-fA-F]{6}\b")


def load(name: str, filename: str):
    spec = importlib.util.spec_from_file_location(name, REPO / "src/libexec" / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def colors(svg: str) -> dict[str, int]:
    """How often each color is written in an SVG, case folded."""
    found: dict[str, int] = {}
    for color in HEX.findall(svg):
        found[color.lower()] = found.get(color.lower(), 0) + 1
    return found


def emitted_marks(root: Path) -> dict[str, bytes]:
    """Every copy of the mark a built theme tree carries, uncompressed."""
    return {
        "icon": (root / ICON).read_bytes(),
        "splash": (root / SPLASH).read_bytes(),
        "branding": gzip.decompress((root / STYLE / "branding.svgz").read_bytes()),
        "style mark": gzip.decompress((root / STYLE / "tonantzintla-mark.svgz").read_bytes()),
    }


def tree_digest(root: Path) -> str:
    digest = hashlib.sha256()
    for path in sorted(root.rglob("*")):
        if path.is_file():
            digest.update(str(path.relative_to(root)).encode())
            digest.update(b"\0")
            digest.update(path.read_bytes())
    return digest.hexdigest()


class PlanetMarkTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.planets = load("plasma_planets", "plasma_planets.py")
        cls.theme = load("plasma_theme_for_mark_tests", "plasma-theme.py")
        cls.source = MARK.read_text(encoding="utf-8")

    def test_the_source_mark_is_an_amber_stream_around_a_black_horizon(self):
        # tint_mark rewrites this one amber. A mark with other colors needs a decision, not a silent partial tint.
        self.assertEqual(colors(self.source), {AMBER: 5, HORIZON: 1})
        self.assertEqual(self.planets.MARK_STREAM, AMBER)
        self.assertEqual(self.source.count("<path "), 4)

    def test_no_planet_leaves_the_mark_untouched(self):
        self.assertEqual(self.planets.tint_mark(self.source, None), self.source)

    def test_each_planet_tints_the_stream_and_nothing_else(self):
        for planet in self.planets.PLANETS:
            with self.subTest(planet=planet["id"]):
                tinted = self.planets.tint_mark(self.source, planet["id"])
                self.assertEqual(colors(tinted), {planet["accent"].lower(): 5, HORIZON: 1})
                # The horizon is still the second path, and still black.
                self.assertIn('82-37 73C-69 66-79 36-75 5C-72-24-63-47-49-56Z" fill="#000000"/>', tinted)
                # Take the colors away and the two files are the same: geometry, order, everything.
                self.assertEqual(HEX.sub("#", tinted), HEX.sub("#", self.source))
        with self.assertRaises(ValueError):
            self.planets.tint_mark(self.source, "pluto")

    def test_a_build_without_a_planet_emits_the_original_mark(self):
        with tempfile.TemporaryDirectory(prefix="tona-mark-") as tmp:
            self.theme.build_tree(Path(tmp))
            for where, content in emitted_marks(Path(tmp)).items():
                self.assertEqual(content, MARK.read_bytes(), where)
            self.assertEqual(self.theme.validate_tree(Path(tmp))["missing"], [])

    def test_a_planet_build_emits_its_color_everywhere_the_mark_goes(self):
        mars = next(planet for planet in self.planets.PLANETS if planet["id"] == "mars")
        self.assertEqual(mars["accent"], "#f4906a")
        with tempfile.TemporaryDirectory(prefix="tona-mark-") as tmp:
            self.theme.build_tree(Path(tmp), planet="mars")
            expected = self.planets.tint_mark(self.source, "mars").encode("utf-8")
            for where, content in emitted_marks(Path(tmp)).items():
                self.assertEqual(content, expected, where)
                self.assertEqual(colors(content.decode("utf-8")), {"#f4906a": 5, HORIZON: 1}, where)

    def test_the_launcher_button_takes_the_mark_from_the_style_not_from_its_own_code(self):
        with tempfile.TemporaryDirectory(prefix="tona-mark-") as tmp:
            trees = {}
            for planet in (None, "mars", "neptune"):
                trees[planet] = Path(tmp) / (planet or "default")
                self.theme.build_tree(trees[planet], planet=planet)
            # Widgets are the same for every planet: that is what lets a switch skip the shell reload.
            digests = {tree_digest(root / "plasmoids") for root in trees.values()}
            self.assertEqual(len(digests), 1)

            main = (trees["mars"] / "plasmoids/org.tonantzintla.launcher/contents/ui/main.qml").read_text(encoding="utf-8")
            button = main.split("compactRepresentation: Item {")[1].split("fullRepresentation: Item {")[0]
            # Drawn from the Plasma Style, which a planet switch reloads in a running shell.
            self.assertIn('imagePath: "widgets/tonantzintla-mark"', button)
            self.assertIn("svg: styleMark", button)
            self.assertEqual(self.planets.MARK_STYLE_PATH, "widgets/tonantzintla-mark.svgz")
            # Another Plasma Style has no such image: the installed icon stands in.
            self.assertIn("visible: styleMark.fromCurrentImageSet", button)
            self.assertIn("visible: !styleMark.fromCurrentImageSet", button)
            self.assertIn('source: "tonantzintla-mark"', button)
            # widgets/branding would fall back to Breeze's KDE logo under another style.
            self.assertNotIn("widgets/branding", main)
            for planet in self.planets.PLANETS:
                self.assertNotIn(planet["accent"].lower(), button.lower(), planet["id"])
            self.assertNotIn(AMBER, button.lower())


if __name__ == "__main__":
    unittest.main()
