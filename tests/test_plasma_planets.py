"""Tests for the eight planets the Plasma theme can wear."""
from __future__ import annotations

import gzip
import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]
HELPER = REPO / "src/libexec/plasma-theme.py"
LAUNCHER = "plasmoids/org.tonantzintla.launcher"
SOLAR_ORDER = ["mercury", "venus", "earth", "mars", "jupiter", "saturn", "uranus", "neptune"]


def load_planets():
    spec = importlib.util.spec_from_file_location("plasma_planets", REPO / "src/libexec/plasma_planets.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def png_shape(path: Path) -> tuple[int, int, int]:
    """Width, height and color type from a PNG header."""
    data = path.read_bytes()[:26]
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise AssertionError(f"{path} is not a PNG")
    width, height, _depth, color_type = struct.unpack(">IIBB", data[16:26])
    return width, height, color_type


def style_planet(root: Path) -> str:
    """The planet a Plasma Style under root tells the launcher to show."""
    with gzip.open(root / "desktoptheme/tonantzintla/widgets/tonantzintla-planet.svgz", "rt", encoding="utf-8") as stream:
        return stream.read().split('id="planet-')[1].split('"')[0]


def style_colors(root: Path) -> str:
    """Whose colors a Plasma Style under root says are in use; 'default' for Tonantzintla's own."""
    with gzip.open(root / "desktoptheme/tonantzintla/widgets/tonantzintla-planet.svgz", "rt", encoding="utf-8") as stream:
        return stream.read().split('id="colors-')[1].split('"')[0]


def sandbox(tmp: Path) -> dict[str, str]:
    env = dict(
        os.environ,
        HOME=str(tmp / "home"),
        XDG_DATA_HOME=str(tmp / "share"),
        XDG_CONFIG_HOME=str(tmp / "config"),
        XDG_CACHE_HOME=str(tmp / "cache"),
        XDG_STATE_HOME=str(tmp / "state"),
        PYTHONDONTWRITEBYTECODE="1",
    )
    (tmp / "home").mkdir()
    return env


def helper(env: dict[str, str], *arguments: str) -> subprocess.CompletedProcess:
    return subprocess.run(["python3", str(HELPER), *arguments], env=env, capture_output=True, text=True, check=False)


class PlanetTests(unittest.TestCase):
    def test_shader_and_launcher_read_the_same_eight_planets(self):
        planets = load_planets()
        self.assertEqual(list(planets.PLANET_IDS), SOLAR_ORDER)

        # Pose and air are generated into the shader from the registry, one row per planet.
        self.assertNotIn("@PLANET_", planets.PLANET_GLSL)
        for function in ("planetPose", "planetAir"):
            body = planets.PLANET_GLSL.split(f"vec4 {function}(int id) {{")[1].split("}")[0]
            self.assertEqual(body.count("return vec4("), 8, function)

        main = (REPO / "plasma" / LAUNCHER / "contents/ui/main.qml").read_text(encoding="utf-8")
        self.assertNotIn("@", main.split("readonly property var planets:")[1].split("readonly property var planet:")[0])
        page = (REPO / "plasma" / LAUNCHER / "contents/ui/ConfigPlanet.qml").read_text(encoding="utf-8")
        self.assertFalse("@PLANET_" in page or "@DEFAULT_" in page, "unfilled placeholder in the settings page")
        table = json.loads(main.split("readonly property var planets: ")[1].splitlines()[0])
        self.assertEqual([entry["id"] for entry in table], SOLAR_ORDER)
        self.assertEqual(table, planets.launcher_table())
        # The launcher asks the Plasma Style which planet the theme wears, so a switch
        # reaches it while it runs. Nothing chosen: Uranus, as before planets existed.
        self.assertIn('planetMarker.hasElement("planet-" + planets[i].id)', main)
        self.assertEqual(style_planet(REPO / "plasma"), "uranus")
        self.assertEqual(style_colors(REPO / "plasma"), "default")

    def test_every_planet_ships_a_drawn_icon(self):
        planets = load_planets()
        for rel in planets.icon_paths():
            icon = REPO / "plasma" / rel
            self.assertTrue(icon.is_file(), rel)
            self.assertEqual(png_shape(icon), (planets.ICON_SIZE, planets.ICON_SIZE, 6), rel)
            # A scene graph that could not run the shader saves an empty, tiny file.
            self.assertGreater(icon.stat().st_size, 12 * 1024, rel)

    def test_icons_are_copied_when_they_cannot_be_baked(self):
        planets = load_planets()
        with tempfile.TemporaryDirectory(prefix="tona-planets-") as tmp:
            result = planets.render_planet_icons(Path(tmp), fallback_root=REPO / "plasma", bake=False)
            self.assertFalse(result["rendered"])
            for rel in planets.icon_paths():
                self.assertEqual((Path(tmp) / rel).read_bytes(), (REPO / "plasma" / rel).read_bytes())
            with self.assertRaises(RuntimeError):
                planets.render_planet_icons(Path(tmp) / "empty", fallback_root=Path(tmp) / "nothing", bake=False)

    def test_choosing_a_planet_recolors_the_theme_and_is_remembered(self):
        with tempfile.TemporaryDirectory(prefix="tona-planets-") as tmp:
            root = Path(tmp)
            env = sandbox(root)
            data_home = root / "share"
            scheme = data_home / "color-schemes/TonantzintlaDark.colors"
            main = data_home / "plasma" / LAUNCHER / "contents/ui/main.qml"
            remembered = root / "config/tonantzintla/plasma-planet.json"

            install = helper(env, "install", "--planet", "mars")
            self.assertEqual(install.returncode, 0, install.stderr)
            self.assertEqual(json.loads(install.stdout)["planet"], "mars")
            self.assertIn("244,144,106", scheme.read_text(encoding="utf-8"))
            self.assertEqual(style_planet(data_home / "plasma"), "mars")
            self.assertEqual(style_colors(data_home / "plasma"), "mars")
            widgets = main.read_bytes()
            self.assertEqual(json.loads(remembered.read_text(encoding="utf-8")), {"planet": "mars"})
            for name in SOLAR_ORDER:
                self.assertTrue((data_home / "plasma" / LAUNCHER / f"contents/images/planets/{name}.png").is_file(), name)
            self.assertTrue((data_home / "plasma" / LAUNCHER / "contents/ui/ConfigPlanet.qml").is_file())

            # A plain refresh keeps the planet instead of quietly reverting to the default.
            again = helper(env, "install")
            self.assertEqual(again.returncode, 0)
            self.assertEqual(style_planet(data_home / "plasma"), "mars")
            self.assertFalse(json.loads(again.stdout)["widgets_changed"])
            listing = json.loads(helper(env, "planet").stdout)
            self.assertEqual(listing["planet"], "mars")
            self.assertEqual([entry["id"] for entry in listing["planets"]], SOLAR_ORDER)

            reset = helper(env, "install", "--planet", "default")
            self.assertEqual(reset.returncode, 0, reset.stderr)
            self.assertIn("196,181,255", scheme.read_text(encoding="utf-8"))
            self.assertEqual(style_planet(data_home / "plasma"), "uranus")
            self.assertEqual(style_colors(data_home / "plasma"), "default")
            # Widgets are identical for every planet, which is what lets a switch skip the shell reload.
            self.assertEqual(main.read_bytes(), widgets)
            self.assertFalse(json.loads(reset.stdout)["widgets_changed"])
            self.assertFalse(remembered.exists())

    def test_the_settings_page_switches_through_one_fixed_systemd_unit(self):
        page = (REPO / "plasma" / LAUNCHER / "contents/ui/ConfigPlanet.qml").read_text(encoding="utf-8")
        # The page asks systemd for a unit; it has no way to run a command of its own.
        self.assertIn('readonly property string switchUnit: "tonantzintla-planet@"', page)
        self.assertIn('systemd("StartUnit", switchUnit + planetId + ".service"', page)
        for forbidden in ('engine: "executable"', "plasma5support", "Qt.openUrlExternally"):
            self.assertNotIn(forbidden, page)
        # It reports a switch as done only once the Plasma Style says so, and says when it cannot.
        self.assertIn("themeColors === pendingColors", page)
        self.assertIn("page.probed && !page.canSwitch", page)
        self.assertIn("page.failedColors !== \"\"", page)

        with tempfile.TemporaryDirectory(prefix="tona-planets-") as tmp:
            root = Path(tmp)
            env = sandbox(root)
            unit = root / "share/systemd/user/tonantzintla-planet@.service"
            self.assertEqual(helper(env, "install").returncode, 0)
            text = unit.read_text(encoding="utf-8")
            self.assertIn("Type=oneshot", text)
            # The instance name is the only thing a caller chooses, and the helper checks it.
            self.assertTrue(text.rstrip().endswith(f'"{HELPER}" planet %i'), text)
            self.assertEqual(text.count("%i"), 2)
            self.assertEqual(helper(env, "uninstall").returncode, 0)
            self.assertFalse(unit.exists())

    def test_a_staging_prefix_does_not_change_the_remembered_planet(self):
        with tempfile.TemporaryDirectory(prefix="tona-planets-") as tmp:
            root = Path(tmp)
            env = sandbox(root)
            install = helper(env, "install", "--planet", "neptune", "--data-home", str(root / "elsewhere"))
            self.assertEqual(install.returncode, 0, install.stderr)
            self.assertFalse((root / "config/tonantzintla/plasma-planet.json").exists())

    def test_unknown_planets_are_refused(self):
        with tempfile.TemporaryDirectory(prefix="tona-planets-") as tmp:
            env = sandbox(Path(tmp))
            self.assertEqual(helper(env, "install", "--planet", "pluto").returncode, 2)
            self.assertEqual(helper(env, "planet", "pluto").returncode, 2)
            self.assertFalse((Path(tmp) / "share").exists())

    def test_planet_accents_stay_readable_on_their_backgrounds(self):
        planets = load_planets()

        def luminance(value: str) -> float:
            channels = [int(value[i:i + 2], 16) / 255.0 for i in (1, 3, 5)]
            linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]

        def contrast(first: str, second: str) -> float:
            high, low = sorted((luminance(first), luminance(second)), reverse=True)
            return (high + 0.05) / (low + 0.05)

        for planet in planets.PLANETS:
            # Dark and light window backgrounds from the theme's defaults; 4.5 is WCAG AA for text.
            self.assertGreaterEqual(contrast(planet["accent"], "#16161d"), 4.5, planet["id"])
            self.assertGreaterEqual(contrast(planet["secondary"], "#16161d"), 4.5, planet["id"])
            self.assertGreaterEqual(contrast(planet["accent_light"], "#eeedf5"), 4.5, planet["id"])
            self.assertGreaterEqual(contrast(planet["secondary_light"], "#eeedf5"), 4.5, planet["id"])


if __name__ == "__main__":
    sys.exit(unittest.main())
