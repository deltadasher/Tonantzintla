"""The eight planets Uranus can wear: palettes, one procedural GLSL body, and baked icons.

Every planet is drawn by the same shader code. Rocky surfaces, cloud decks and
ring systems come from noise evaluated on the sphere, so nothing here is traced
by hand and the icons are simply that shader rendered once to a PNG.
"""
from __future__ import annotations

import os
from pathlib import Path
import shutil
import subprocess
import tempfile

# Order is the shader's planet id. Besides its palette, each planet carries the
# two things the shader and the launcher must agree on:
#   pose: roll and pitch of the spin axis (radians), globe size, spin rate
#   air:  colour of the limb and halo (r, g, b), then how much atmosphere there is
PLANETS: tuple[dict, ...] = (
    {"id": "mercury", "name": "Mercury", "accent": "#d3cabf", "accent_light": "#6a6157",
     "secondary": "#e2b98f", "secondary_light": "#86562a",
     "pose": (0.03, 0.10, 0.84, 0.05), "air": (0.82, 0.77, 0.70, 0.00)},
    {"id": "venus", "name": "Venus", "accent": "#f2d893", "accent_light": "#84651a",
     "secondary": "#f0a987", "secondary_light": "#9a4a2a",
     "pose": (-0.05, 0.12, 0.96, -0.04), "air": (1.00, 0.86, 0.56, 0.80)},
    {"id": "earth", "name": "Earth", "accent": "#86b8ff", "accent_light": "#1f5fb0",
     "secondary": "#8fdcb0", "secondary_light": "#1f6e4c",
     "pose": (0.41, 0.26, 1.00, 0.12), "air": (0.42, 0.70, 1.00, 1.00)},
    {"id": "mars", "name": "Mars", "accent": "#f4906a", "accent_light": "#a8431f",
     "secondary": "#ecc9a0", "secondary_light": "#86602a",
     "pose": (0.44, 0.22, 0.88, 0.11), "air": (0.98, 0.62, 0.42, 0.32)},
    {"id": "jupiter", "name": "Jupiter", "accent": "#efb287", "accent_light": "#94582a",
     "secondary": "#e78f7c", "secondary_light": "#a2402f",
     "pose": (0.05, 0.10, 1.08, 0.16), "air": (0.98, 0.80, 0.60, 0.34)},
    {"id": "saturn", "name": "Saturn", "accent": "#e6cf93", "accent_light": "#7b6420",
     "secondary": "#c9b9e8", "secondary_light": "#5d4a94",
     "pose": (-0.30, 0.47, 0.84, 0.15), "air": (0.99, 0.88, 0.62, 0.34)},
    {"id": "uranus", "name": "Uranus", "accent": "#8fe4ea", "accent_light": "#0d6f78",
     "secondary": "#b9c8ff", "secondary_light": "#4254a8",
     "pose": (1.34, 0.295, 1.00, 0.14), "air": (0.62, 0.96, 1.00, 1.00)},
    {"id": "neptune", "name": "Neptune", "accent": "#8aa4ff", "accent_light": "#3350b8",
     "secondary": "#7cd8e6", "secondary_light": "#006875",
     "pose": (0.40, 0.24, 0.98, 0.13), "air": (0.40, 0.62, 1.00, 0.90)},
)
PLANET_IDS: tuple[str, ...] = tuple(planet["id"] for planet in PLANETS)
# The body the launcher shows when no planet has been chosen. Choosing none also
# keeps Tonantzintla's own violet palette, so existing installs look the same.
DEFAULT_PLANET = "uranus"
ICON_SIZE = 256
ICON_DIR = "plasmoids/org.tonantzintla.launcher/contents/images/planets"
ICON_SHADER = "plasmoids/org.tonantzintla.launcher/contents/shaders/planet_icon.frag.qsb"


def planet_index(planet_id: str) -> int:
    return PLANET_IDS.index(planet_id)


def planet_palette(planet_id: str, mode: str = "dark") -> dict[str, str]:
    """The palette roles a planet overrides; backgrounds stay Tonantzintla's obsidian."""
    planet = PLANETS[planet_index(planet_id)]
    light = mode == "light"
    return {
        "accent": planet["accent_light" if light else "accent"],
        "secondary": planet["secondary_light" if light else "secondary"],
    }


MARKER_PATH = "widgets/tonantzintla-planet.svgz"


def marker_svg(planet_id: str | None) -> str:
    """The Plasma Style file that tells running widgets which planet the theme wears.

    It is never painted. A widget only asks which elements exist, and Plasma answers
    again whenever the style is reloaded. "planet-NAME" is the globe to show;
    "colors-NAME" is whose colors are in use, "colors-default" when no planet was
    chosen and the palette is Tonantzintla's own.
    """
    globe = PLANET_IDS[planet_index(planet_id or DEFAULT_PLANET)]
    colors = PLANET_IDS[planet_index(planet_id)] if planet_id else "default"
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="16" viewBox="0 0 32 16">'
        f'<rect id="planet-{globe}" width="16" height="16" fill="#000000"/>'
        f'<rect id="colors-{colors}" x="16" width="16" height="16" fill="#000000"/></svg>\n'
    )


# The Wabi Sabi mark as the Plasma Style carries it for the launcher's panel button.
# The name is the theme's own, so no other Plasma Style (nor Breeze, which every
# style falls back to) answers for it.
MARK_STYLE_PATH = "widgets/tonantzintla-mark.svgz"
# The amber of the mark's stream, as its source SVG writes it.
MARK_STREAM = "#e9b872"


def tint_mark(svg_text: str, planet_id: str | None) -> str:
    """The Wabi Sabi mark with its amber stream in the planet's main color.

    Only that one color is rewritten: the black horizon and the four path
    geometries are the source's own. Without a planet the text is returned as is.
    """
    if not planet_id:
        return svg_text
    accent = PLANETS[planet_index(planet_id)]["accent"]
    return svg_text.replace(MARK_STREAM, accent).replace(MARK_STREAM.upper(), accent)


def icon_paths() -> list[str]:
    return [f"{ICON_DIR}/{planet_id}.png" for planet_id in PLANET_IDS]


def launcher_table() -> list[dict]:
    """What the launcher's QML needs to know about each planet."""
    return [
        {
            "id": planet["id"],
            "name": planet["name"],
            "size": planet["pose"][2],
            "glow": "#" + "".join(f"{round(channel * 255):02x}" for channel in planet["air"][:3]),
        }
        for planet in PLANETS
    ]


def _vec4_table(name: str, key: str) -> str:
    rows = [f"vec4 {name}(int id) {{"]
    for index, planet in enumerate(PLANETS):
        value = "vec4(" + ", ".join(f"{number:.3f}" for number in planet[key]) + ")"
        rows.append(f"    return {value};" if index == len(PLANETS) - 1 else f"    if (id == {index}) return {value};")
    rows.append("}")
    return "\n".join(rows)


# Shared by the launcher stage and the icon shader. Pure functions, no uniforms.
_PLANET_GLSL = r"""
// ---------------------------------------------------------------------------
// THE EIGHT PLANETS, ONE PROCEDURAL BODY
// id: 0 Mercury, 1 Venus, 2 Earth, 3 Mars, 4 Jupiter, 5 Saturn, 6 Uranus, 7 Neptune
// ---------------------------------------------------------------------------
float hash31(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = mix(hash31(i), hash31(i + vec3(1.0, 0.0, 0.0)), f.x);
    float b = mix(hash31(i + vec3(0.0, 1.0, 0.0)), hash31(i + vec3(1.0, 1.0, 0.0)), f.x);
    float c = mix(hash31(i + vec3(0.0, 0.0, 1.0)), hash31(i + vec3(1.0, 0.0, 1.0)), f.x);
    float d = mix(hash31(i + vec3(0.0, 1.0, 1.0)), hash31(i + vec3(1.0, 1.0, 1.0)), f.x);
    return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

// Sampled on the sphere itself, so there is no seam and no pinching at the poles.
float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 5; i++) {
        v += a * noise3(p);
        p = p * 2.03 + vec3(11.3, 5.7, 7.1);
        a *= 0.5;
    }
    return v;
}

// Noise stretched along latitude circles: the streaks of a banded atmosphere.
float streaks(vec3 p, float along, float across) {
    return fbm3(vec3(p.x * along, p.y * across, p.z * along));
}

vec3 spinY(vec3 p, float a) {
    float c = cos(a);
    float s = sin(a);
    return vec3(c * p.x - s * p.z, p.y, s * p.x + c * p.z);
}

// Impact craters: jittered bubbles that the globe's surface cuts into circles.
// x is the shaded floor, y the bright rim.
vec2 craters(vec3 p, float scale) {
    vec3 q = p * scale;
    vec3 base = floor(q - 0.5);
    vec2 acc = vec2(0.0);
    for (int i = 0; i < 8; i++) {
        float fi = float(i);
        vec3 cell = base + vec3(mod(fi, 2.0), mod(floor(fi * 0.5), 2.0), floor(fi * 0.25));
        if (hash31(cell + 29.0) < 0.38) continue;
        float h = hash31(cell + 17.0);
        vec3 center = cell + 0.5 + (vec3(hash31(cell + 3.1), hash31(cell + 7.7), hash31(cell + 12.3)) - 0.5) * 0.5;
        float d = length(q - center) / (0.15 + 0.27 * h * h);
        acc.x = max(acc.x, smoothstep(1.0, 0.70, d));
        acc.y = max(acc.y, exp(-pow((d - 1.0) / 0.17, 2.0)));
    }
    return acc;
}

// Position inside an oval storm centered at (lat, lon), in storm radii.
vec2 stormCoord(vec3 p, float lat, float lon, vec2 size) {
    vec3 c = vec3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon));
    vec3 east = normalize(cross(vec3(0.0, 1.0, 0.0), c));
    vec3 north = cross(c, east);
    vec3 d = p - c;
    return vec2(dot(d, east) / size.x, dot(d, north) / size.y);
}

// x roll and y pitch of the spin axis, z globe size, w spin rate.
@PLANET_POSE@

// rgb is the colour of the limb and halo, a how much atmosphere there is.
@PLANET_AIR@

// Inner and outer ring radius in globe radii; zero when the planet shows none.
vec2 ringSpan(int id) {
    if (id == 5) return vec2(1.22, 2.30);
    if (id == 6) return vec2(1.32, 2.34);
    return vec2(0.0);
}

// Ring colour and density at radius r. aa is the width of a pixel in globe radii.
vec4 planetRings(int id, float r, float angle, float t, float aa, vec3 accent) {
    vec2 span = ringSpan(id);
    if (r < span.x || r > span.y) return vec4(0.0);
    float fine = clamp(0.014 / max(aa, 0.001), 0.0, 1.0);

    if (id == 5) {
        // Saturn: crepe C ring, dense B ring, the Cassini division, then the A ring.
        float e = max(aa, 0.012);
        float c = smoothstep(1.22, 1.22 + 3.0 * e, r) * smoothstep(1.53, 1.50, r);
        float b = smoothstep(1.50, 1.50 + 2.0 * e, r) * smoothstep(1.955, 1.955 - e, r);
        float a = smoothstep(2.025, 2.025 + e, r) * smoothstep(2.30, 2.30 - 1.5 * e, r);
        a *= 1.0 - 0.75 * fine * exp(-pow((r - 2.215) / 0.012, 2.0));
        float grooves = 1.0 - fine * (0.34 * (noise3(vec3(r * 46.0, 3.1, 7.7)) - 0.35) + 0.10 * sin(r * 131.0));
        float bDepth = 0.70 + 0.30 * smoothstep(1.52, 1.78, r);
        float density = (c * (0.14 + 0.16 * smoothstep(1.24, 1.52, r)) + b * 0.94 * bDepth + a * 0.66) * grooves;
        density += 0.045 * smoothstep(1.955, 1.975, r) * smoothstep(2.03, 2.01, r);
        vec3 col = mix(vec3(0.50, 0.43, 0.35), vec3(0.96, 0.87, 0.69), b);
        col = mix(col, vec3(0.83, 0.77, 0.66), a);
        col *= 0.90 + 0.14 * grooves;
        return vec4(col, clamp(density, 0.0, 0.96));
    }

    // Uranus: thirteen narrow ice rings, the bright epsilon ring outermost.
    float sparkle = 0.88 + 0.12 * sin(angle * 7.0 - t * 0.45) * cos(r * 28.0 + angle * 3.0);
    float zeta = exp(-pow((r - 1.48) / 0.11, 2.0)) * 0.14;
    float b654 = exp(-pow((r - 1.62) / 0.025, 2.0)) * 0.24
               + exp(-pow((r - 1.67) / 0.018, 2.0)) * 0.28;
    float mid = exp(-pow((r - 1.76) / 0.032, 2.0)) * 0.48
              + exp(-pow((r - 1.84) / 0.016, 2.0)) * 0.36
              + exp(-pow((r - 1.90) / 0.020, 2.0)) * 0.42;
    float eps = exp(-pow((r - 2.04) / 0.044, 2.0)) * 0.88
              + exp(-pow((r - 2.075) / 0.014, 2.0)) * 0.46;
    float outer = exp(-pow((r - 2.22) / 0.022, 2.0)) * 0.18;
    float gap1 = 1.0 - 0.85 * exp(-pow((r - 1.71) / 0.014, 2.0));
    float gap2 = 1.0 - 0.90 * exp(-pow((r - 1.965) / 0.018, 2.0));
    float density = clamp((zeta + b654 + mid + eps + outer) * gap1 * gap2 * sparkle, 0.0, 0.95);
    if (density < 0.004) return vec4(0.0);
    vec3 col = mix(vec3(0.68, 0.95, 0.99), vec3(0.93, 0.99, 1.0), clamp(eps * 0.95 + mid * 0.3, 0.0, 1.0));
    col = mix(col, accent, smoothstep(1.92, 2.28, r) * 0.32);
    return vec4(col, density);
}

// Surface colour at body-frame point p (unit length, y along the spin axis).
// gloss marks open water for the sun's glint; night is light the dark side emits.
vec3 planetSurface(int id, vec3 p, float t, out float gloss, out vec3 night) {
    gloss = 0.0;
    night = vec3(0.0);

    if (id == 0) {
        // Mercury: sun-baked regolith, old basins, young bright-rimmed craters.
        float plains = fbm3(p * 2.6 + 4.0);
        float grain = fbm3(p * 12.0 + 9.0);
        vec3 a = mix(vec3(0.33, 0.30, 0.28), vec3(0.69, 0.64, 0.58), smoothstep(0.26, 0.74, plains * 0.72 + grain * 0.42));
        a = mix(a, vec3(0.60, 0.50, 0.40), smoothstep(0.50, 0.72, fbm3(p * 1.7 + 21.0)) * 0.34);
        vec2 big = craters(p, 4.2);
        vec2 mid = craters(p + 3.7, 9.0);
        vec2 small = craters(p + 8.1, 19.0);
        a *= 1.0 - 0.40 * big.x - 0.30 * mid.x - 0.18 * small.x;
        a += vec3(0.30, 0.28, 0.25) * (big.y * 0.85 + mid.y * 0.62 + small.y * 0.34);
        return a;
    }

    if (id == 1) {
        // Venus: an unbroken sulphur cloud deck swept back into its chevron.
        vec3 q = spinY(p, 2.3 * abs(p.y) + t * 0.02);
        float flow = streaks(q + (fbm3(q * 2.1 + 5.0) - 0.5) * 0.55, 1.5, 5.2);
        float wisps = streaks(q + 13.0, 3.4, 15.0);
        vec3 a = mix(vec3(0.74, 0.54, 0.27), vec3(0.99, 0.91, 0.70), smoothstep(0.30, 0.70, flow * 0.80 + wisps * 0.26));
        a = mix(a, vec3(1.0, 0.95, 0.80), smoothstep(0.58, 0.80, wisps) * 0.30);
        return mix(a, vec3(0.96, 0.86, 0.64), smoothstep(0.66, 0.98, abs(p.y)) * 0.55);
    }

    if (id == 2) {
        // Earth: oceans, continents, deserts, ice caps and a drifting cloud layer.
        float lat = abs(p.y);
        float h = fbm3(p * 1.75 + vec3(2.6, 7.3, 1.9)) + 0.30 * fbm3(p * 5.2 + 3.0) - 0.145;
        float land = smoothstep(0.492, 0.512, h);
        vec3 sea = mix(vec3(0.015, 0.075, 0.26), vec3(0.04, 0.27, 0.50), smoothstep(0.36, 0.495, h));
        float dry = smoothstep(0.44, 0.60, fbm3(p * 2.7 + 31.0)) * (1.0 - smoothstep(0.10, 0.42, abs(lat - 0.36)));
        vec3 ground = mix(vec3(0.11, 0.33, 0.13), vec3(0.72, 0.60, 0.36), dry);
        ground = mix(ground, vec3(0.20, 0.42, 0.16), smoothstep(0.30, 0.0, lat) * (1.0 - dry) * 0.6);
        ground = mix(ground, vec3(0.44, 0.38, 0.30), smoothstep(0.60, 0.72, h));
        vec3 a = mix(sea, ground, land);
        float ice = smoothstep(0.86, 0.92, lat + (fbm3(p * 6.0 + 2.0) - 0.5) * 0.16 + land * 0.05);
        a = mix(a, vec3(0.95, 0.97, 1.0), ice);

        vec3 cp = spinY(p, t * 0.03);
        vec3 swirl = vec3(fbm3(cp * 2.3 + 5.0), fbm3(cp * 2.3 + 9.0), fbm3(cp * 2.3 + 14.0)) - 0.5;
        float cloud = smoothstep(0.50, 0.74, fbm3(cp * vec3(3.0, 4.4, 3.0) + swirl * 1.7 + 40.0));
        cloud *= 0.78 + 0.22 * smoothstep(0.0, 0.5, lat);
        gloss = (1.0 - land) * (1.0 - cloud) * (1.0 - ice);
        night = vec3(1.0, 0.78, 0.44) * land * (1.0 - ice) * (1.0 - cloud)
              * smoothstep(0.60, 0.78, noise3(p * 34.0)) * smoothstep(0.52, 0.60, h * 0.4 + fbm3(p * 4.1 + 50.0) * 0.6) * 0.9;
        return mix(a, vec3(1.0), cloud * 0.90);
    }

    if (id == 3) {
        // Mars: rust plains, dark basalt provinces, dust, two ice caps.
        float province = fbm3(p * 2.1 + vec3(7.0, 2.0, 5.0));
        float dust = fbm3(p * 6.5 + 3.0);
        vec3 a = mix(vec3(0.78, 0.39, 0.20), vec3(0.94, 0.64, 0.40), smoothstep(0.38, 0.72, dust));
        a = mix(a, vec3(0.33, 0.17, 0.12), smoothstep(0.47, 0.62, province * 0.80 + dust * 0.22) * 0.86);
        a = mix(a, vec3(0.62, 0.27, 0.15), smoothstep(0.52, 0.70, fbm3(p * 3.6 + 17.0)) * 0.30);
        vec2 pits = craters(p + 2.2, 8.0);
        a *= 1.0 - 0.20 * pits.x;
        a += vec3(0.16, 0.10, 0.07) * pits.y;
        float cap = smoothstep(0.90, 0.94, p.y + (dust - 0.5) * 0.10) + smoothstep(0.92, 0.96, -p.y + (dust - 0.5) * 0.08);
        return mix(a, vec3(0.98, 0.96, 0.94), clamp(cap, 0.0, 1.0));
    }

    if (id == 4) {
        // Jupiter: cream zones, rust belts with torn edges, the Great Red Spot.
        float turb = streaks(p, 2.2, 7.5);
        float folds = streaks(p + 31.0, 5.0, 17.0);
        vec2 grs = stormCoord(p, -0.39, 1.86, vec2(0.235, 0.135));
        float e = dot(grs, grs);
        // Belts bend around the storm instead of running through it.
        float y = p.y + (turb - 0.48) * 0.070 + (folds - 0.48) * 0.040 + grs.y * 0.055 * exp(-e * 0.42);
        float belts = exp(-pow((y - 0.215) / 0.085, 2.0))            // North Equatorial Belt
                    + exp(-pow((y + 0.240) / 0.095, 2.0)) * 0.95     // South Equatorial Belt
                    + exp(-pow((y - 0.470) / 0.036, 2.0)) * 0.62     // North Temperate Belt
                    + exp(-pow((y + 0.530) / 0.040, 2.0)) * 0.56     // South Temperate Belt
                    + exp(-pow((y - 0.650) / 0.040, 2.0)) * 0.40
                    + exp(-pow((y + 0.690) / 0.040, 2.0)) * 0.40;
        float fine = streaks(p + 5.0, 2.8, 30.0);
        float tone = smoothstep(0.24, 0.78, belts + (fine - 0.48) * 0.75);
        vec3 zone = mix(vec3(0.97, 0.91, 0.79), vec3(0.90, 0.77, 0.58), smoothstep(0.42, 0.70, streaks(p + 19.0, 1.8, 9.0)));
        vec3 belt = mix(vec3(0.70, 0.45, 0.28), vec3(0.44, 0.26, 0.18), smoothstep(0.38, 0.66, fine));
        vec3 a = mix(zone, belt, tone);
        // Blue-grey festoons trailing off the north belt into the equatorial zone.
        a = mix(a, vec3(0.60, 0.67, 0.77), smoothstep(0.56, 0.74, folds) * exp(-pow((y - 0.105) / 0.050, 2.0)) * 0.50);
        a = mix(a, vec3(0.50, 0.44, 0.42), smoothstep(0.70, 0.97, abs(p.y)) * 0.85);

        float swirl = 0.5 + 0.5 * sin(atan(grs.y, grs.x) * 2.0 + sqrt(e) * 7.0);
        a = mix(a, vec3(0.96, 0.90, 0.79), smoothstep(2.2, 1.05, e) * smoothstep(0.85, 1.15, e) * 0.55);
        vec3 spot = mix(vec3(0.83, 0.47, 0.31), vec3(0.70, 0.31, 0.20), smoothstep(0.95, 0.15, e) * 0.60 + swirl * 0.20);
        return mix(a, spot, smoothstep(1.02, 0.68, e));
    }

    if (id == 5) {
        // Saturn: butterscotch bands under haze, a bright equator, a cool north pole.
        float turb = streaks(p, 1.7, 6.0);
        float y = p.y + (turb - 0.48) * 0.040;
        float band = sin(y * 10.5 + 0.4) * 0.58 + sin(y * 23.0 + 0.9) * 0.28 + sin(y * 46.0) * 0.14;
        float fine = streaks(p + 8.0, 2.4, 26.0);
        vec3 a = mix(vec3(0.76, 0.60, 0.38), vec3(0.97, 0.89, 0.67), smoothstep(0.22, 0.78, 0.5 + 0.5 * band + (fine - 0.48) * 0.34));
        a = mix(a, vec3(0.99, 0.93, 0.76), smoothstep(0.24, 0.0, abs(p.y + 0.02)) * 0.55);
        a = mix(a, vec3(0.86, 0.66, 0.42), smoothstep(0.34, 0.46, abs(p.y)) * smoothstep(0.62, 0.48, abs(p.y)) * 0.30);
        a = mix(a, vec3(0.60, 0.66, 0.62), smoothstep(0.70, 0.96, p.y) * 0.72);
        return mix(a, vec3(0.70, 0.58, 0.42), smoothstep(0.74, 0.97, -p.y) * 0.50);
    }

    if (id == 6) {
        // Uranus: silky methane haze, faint bands, a pale hood over the sunlit pole.
        float warp = streaks(p, 1.4, 4.0) * 0.22;
        float bandCoord = asin(clamp(p.y, -1.0, 1.0)) * 5.2 + warp;
        float bands = 0.5 + 0.5 * (sin(bandCoord * 2.4) * 0.62 + cos(bandCoord * 4.7 - warp * 2.8) * 0.38);
        float fineCloud = streaks(p + 6.0, 2.6, 8.0) * 0.16;
        vec3 a = mix(vec3(0.30, 0.67, 0.78), vec3(0.52, 0.90, 0.95), clamp(bands * 0.80 + fineCloud, 0.0, 1.0));
        a = mix(a, vec3(0.90, 0.99, 1.0), smoothstep(0.66, 0.80, streaks(p + 15.0, 3.0, 22.0)) * smoothstep(0.10, 0.45, -p.y) * 0.30);
        float hood = smoothstep(0.24, 0.92, -p.y) * 0.52 + smoothstep(0.60, 0.98, p.y) * 0.18;
        return mix(a, vec3(0.86, 0.99, 1.0), hood);
    }

    // Neptune: deep azure, darker belts, the Great Dark Spot and white methane cirrus.
    float turb = streaks(p, 1.9, 6.0);
    vec2 gds = stormCoord(p, -0.36, 1.92, vec2(0.215, 0.125));
    float e = dot(gds, gds);
    float y = p.y + (turb - 0.48) * 0.070 + gds.y * 0.040 * exp(-e * 0.5);
    float band = sin(y * 8.5 + 0.5) * 0.60 + sin(y * 19.0 + 1.1) * 0.40;
    vec3 a = mix(vec3(0.06, 0.15, 0.56), vec3(0.17, 0.38, 0.90), smoothstep(0.15, 0.85, 0.5 + 0.5 * band));
    a = mix(a, vec3(0.34, 0.60, 0.99), smoothstep(0.52, 0.74, streaks(p + 3.0, 2.2, 11.0)) * 0.40);
    a = mix(a, vec3(0.05, 0.10, 0.40), smoothstep(0.70, 0.98, abs(p.y)) * 0.55);
    a = mix(a, vec3(0.025, 0.055, 0.30), smoothstep(1.05, 0.62, e) * 0.88);
    // Companion cloud hugging the storm's southern rim, plus high cirrus streaks.
    float companion = exp(-pow((gds.y + 1.12) / 0.20, 2.0)) * smoothstep(1.15, 0.2, abs(gds.x + 0.15));
    float cirrus = smoothstep(0.55, 0.66, streaks(p + 27.0, 3.2, 42.0))
                 * (exp(-pow((p.y - 0.44) / 0.085, 2.0)) + 0.8 * exp(-pow((p.y + 0.70) / 0.06, 2.0)) + 0.5 * exp(-pow((p.y + 0.10) / 0.05, 2.0)));
    vec2 scooter = stormCoord(p, -0.74, 2.5, vec2(0.085, 0.040));
    float white = clamp(companion * 0.95 + cirrus * 0.85 + smoothstep(1.0, 0.4, dot(scooter, scooter)) * 0.9, 0.0, 1.0);
    return mix(a, vec3(0.93, 0.97, 1.0), white);
}

// Soft glow just outside the limb, for bodies that have air.
float planetHalo(int id, float radial, float globeAlpha) {
    return exp(-max(0.0, radial - 0.96) * 9.0) * 0.22 * (1.0 - globeAlpha * 0.75) * smoothstep(0.0, 0.5, planetAir(id).a + 0.18);
}

// The planet as three straight-alpha layers: rings behind the globe, the globe,
// rings in front. uv is in globe radii, aa the width of a pixel in the same unit,
// sway a small extra roll and pitch. axisU and axisV span the equatorial plane.
void planetLayers(int id, vec2 uv, float t, vec2 sway, float aa, vec3 accent, float lock,
                  out vec4 back, out vec4 globe, out vec4 front, out vec3 axisU, out vec3 axisV) {
    back = vec4(0.0);
    globe = vec4(0.0);
    front = vec4(0.0);
    vec4 pose = planetPose(id);
    vec4 air = planetAir(id);
    float cr = cos(pose.x + sway.x), sr = sin(pose.x + sway.x);
    float cp = cos(pose.y + sway.y), sp = sin(pose.y + sway.y);
    axisU = vec3(cr, sr, 0.0);
    axisV = vec3(-sr * sp, cr * sp, cp);
    vec3 axisN = normalize(cross(axisU, axisV));
    vec3 sun = normalize(vec3(-0.62, -0.46, 0.64));
    vec2 span = ringSpan(id);

    float rad2 = dot(uv, uv);
    float radial = sqrt(rad2);
    float zGlobe = rad2 <= 1.0 ? sqrt(1.0 - rad2) : -1e6;

    // Orthographic view ray meets the ring plane where dot(vec3(uv, z), axisN) = 0.
    if (span.y > 0.0 && abs(axisN.z) > 1e-4) {
        vec3 rp = vec3(uv, -dot(uv, axisN.xy) / axisN.z);
        float rr = length(rp);
        if (rr >= span.x && rr <= span.y) {
            vec4 ring = planetRings(id, rr, atan(dot(rp, axisV), dot(rp, axisU)), t, aa, accent);
            if (ring.a > 0.002) {
                // The globe's own shadow falling across the rings.
                float bs = dot(rp, sun);
                float ds = bs * bs - (rr * rr - 1.0);
                float shadow = (bs < 0.0 && ds > 0.0) ? mix(id == 5 ? 0.10 : 0.24, 1.0, smoothstep(0.10, -0.02, sqrt(ds))) : 1.0;
                ring.rgb *= (0.72 + 0.34 * clamp(dot(rp / rr, sun) * 0.5 + 0.5, 0.0, 1.0)) * shadow;
                if (rp.z < zGlobe) back = ring; else front = ring;
            }
        }
    }

    float edge = smoothstep(1.0 + 1.2 * aa, 1.0 - 0.8 * aa, radial);
    if (edge > 0.001) {
        vec3 n = normalize(vec3(uv, sqrt(max(0.0001, 1.0 - min(rad2, 0.9999)))));
        vec3 p = spinY(vec3(dot(n, axisU), dot(n, axisN), dot(n, axisV)), t * pose.w);
        float gloss;
        vec3 night;
        vec3 albedo = planetSurface(id, p, t, gloss, night);

        // The rings' shadow on the cloud tops.
        float lightCut = 1.0;
        float sunN = dot(sun, axisN);
        if (span.y > 0.0 && abs(sunN) > 1e-4) {
            float ts = -dot(n, axisN) / sunN;
            if (ts > 0.0) {
                float sr2 = length(n + sun * ts);
                if (sr2 >= span.x && sr2 <= span.y) {
                    lightCut = 1.0 - planetRings(id, sr2, 0.0, t, aa, accent).a * (id == 5 ? 0.66 : 0.40);
                }
            }
        }

        float ndl = dot(n, sun);
        float ndv = max(n.z, 0.0);
        float haze = air.a;
        // Thick air wraps light past the terminator; an airless body cuts it off.
        float diff = smoothstep(mix(-0.03, -0.30, haze), mix(0.74, 0.86, haze), ndl);
        float ambient = mix(0.045, 0.20, haze);
        vec3 lit = albedo * (ambient + (1.14 - ambient) * diff * lightCut);
        if (id == 4 || id == 5) lit *= 0.66 + 0.34 * pow(ndv, 0.55);

        float glint = pow(max(dot(n, normalize(sun + vec3(0.0, 0.0, 1.0))), 0.0), 70.0) * gloss * 0.85;
        float sheen = pow(max(dot(reflect(-sun, n), vec3(0.0, 0.0, 1.0)), 0.0), 16.0) * 0.14 * haze;
        lit += mix(vec3(1.0), air.rgb, 0.45) * (glint + sheen);
        lit += night * smoothstep(0.02, -0.26, ndl);

        float fresnel = pow(1.0 - ndv, 3.0);
        lit += mix(air.rgb, accent, lock * 0.78) * fresnel * (0.48 + 0.36 * smoothstep(-0.35, 0.7, ndl)) * haze;
        globe = vec4(lit, edge);
    }
}
"""

PLANET_GLSL = (
    _PLANET_GLSL
    .replace("@PLANET_POSE@", _vec4_table("planetPose", "pose"))
    .replace("@PLANET_AIR@", _vec4_table("planetAir", "air"))
)


PLANET_ICON_FRAG = r"""#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float uPlanet;
    float uTime;
    vec2 uResolution;
};
""" + PLANET_GLSL + r"""
// One planet filling a square tile, on a transparent ground.
void main() {
    int id = int(uPlanet + 0.5);
    vec2 res = max(uResolution, vec2(1.0));
    vec2 span = ringSpan(id);
    float reach = span.y > 0.0 ? span.y * 1.03 : 1.12;
    float globePx = 0.5 * min(res.x, res.y) / reach;
    vec2 uv = (qt_TexCoord0 * res - 0.5 * res) / globePx;
    vec4 air = planetAir(id);

    vec4 back;
    vec4 globe;
    vec4 front;
    vec3 axisU;
    vec3 axisV;
    planetLayers(id, uv, uTime, vec2(0.0), 1.0 / globePx, air.rgb, 0.0, back, globe, front, axisU, axisV);

    float halo = planetHalo(id, length(uv), globe.a);
    vec3 col = air.rgb * halo;
    float alpha = halo * 0.85;
    col = mix(col, back.rgb, back.a);
    alpha = max(alpha, back.a);
    col = mix(col, globe.rgb, globe.a);
    alpha = max(alpha, globe.a);
    col = mix(col, front.rgb, front.a);
    alpha = max(alpha, front.a);
    fragColor = vec4(col, clamp(alpha, 0.0, 1.0)) * qt_Opacity;
}
"""


ICON_RENDER_QML = r"""import QtQuick

// Renders each planet with the icon shader and saves it. Driven by environment
// variables so the same file serves the build and the tests.
Window {
    id: bake
    width: size
    height: size
    visible: true
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus

    readonly property int size: Number(Qt.application.arguments[Qt.application.arguments.length - 3])
    readonly property url shaderUrl: Qt.application.arguments[Qt.application.arguments.length - 2]
    readonly property var targets: Qt.application.arguments[Qt.application.arguments.length - 1].split("|")
    property int index: 0

    ShaderEffect {
        id: planet
        width: bake.size
        height: bake.size
        property real uPlanet: bake.index
        property real uTime: 0.0
        property vector2d uResolution: Qt.vector2d(width, height)
        fragmentShader: bake.shaderUrl
        onStatusChanged: if (status === ShaderEffect.Error) { console.error(log); Qt.exit(3); }
    }

    function next() {
        planet.grabToImage(function(result) {
            if (!result.saveToFile(bake.targets[bake.index])) { Qt.exit(4); return; }
            if (bake.index + 1 >= bake.targets.length) { Qt.exit(0); return; }
            bake.index += 1;
            settle.restart();
        });
    }

    Timer { id: settle; interval: 60; running: true; onTriggered: bake.next() }
    Timer { interval: 20000; running: true; onTriggered: Qt.exit(5) }
}
"""


def find_qml_runtime() -> Path | None:
    for cand in (Path("/usr/lib/qt6/bin/qml"), Path("/usr/lib64/qt6/bin/qml"), Path("/usr/bin/qml6")):
        if cand.is_file() and os.access(cand, os.X_OK):
            return cand
    found = shutil.which("qml6") or shutil.which("qml-qt6")
    return Path(found) if found else None


def _bake(shader: Path, targets: list[Path], size: int) -> str | None:
    """Render the icons on a private virtual display, so no window ever appears on
    the desktop. Returns an error, or None on success."""
    runtime = find_qml_runtime()
    if runtime is None:
        return "the Qt 6 'qml' runtime was not found"
    xvfb = shutil.which("xvfb-run")
    if xvfb is None:
        return "xvfb-run was not found"
    with tempfile.TemporaryDirectory(prefix="tonantzintla-planets-") as tmp:
        scene = Path(tmp) / "bake.qml"
        scene.write_text(ICON_RENDER_QML, encoding="utf-8")
        env = dict(os.environ, QT_QPA_PLATFORM="xcb", QSG_RHI_BACKEND="opengl", QT_SCALE_FACTOR="1")
        for inherited in ("QT_QUICK_BACKEND", "WAYLAND_DISPLAY", "QT_AUTO_SCREEN_SCALE_FACTOR", "QT_SCREEN_SCALE_FACTORS"):
            env.pop(inherited, None)
        try:
            res = subprocess.run(
                [xvfb, "-a", "-s", "-screen 0 1280x1024x24", str(runtime), str(scene), "--", str(size),
                 shader.resolve().as_uri(), "|".join(str(target) for target in targets)],
                capture_output=True, text=True, timeout=90, check=False, env=env,
            )
        except (OSError, subprocess.TimeoutExpired) as error:
            return str(error)
    # A scene graph without shader support still saves a file, but an empty one.
    blank = [target.name for target in targets if not target.is_file() or target.stat().st_size < 4096]
    if res.returncode != 0 or blank:
        return (res.stderr.strip().splitlines() or [f"nothing was drawn (qml exited with {res.returncode})"])[-1]
    return None


def render_planet_icons(output_root: Path, fallback_root: Path | None = None, size: int = ICON_SIZE,
                        bake: bool = True) -> dict:
    """Bake one PNG per planet from the compiled icon shader under output_root.

    Baking needs a GPU-capable Qt Quick. Where that is missing, the icons that
    ship in the prebuilt tree are copied instead, exactly as the shaders are.
    """
    icon_dir = output_root / ICON_DIR
    icon_dir.mkdir(parents=True, exist_ok=True)
    targets = [icon_dir / f"{planet_id}.png" for planet_id in PLANET_IDS]
    shader = output_root / ICON_SHADER

    error = "baking was not requested" if not bake else "the compiled icon shader is missing"
    if bake and shader.is_file():
        with tempfile.TemporaryDirectory(prefix="tonantzintla-planet-icons-") as tmp:
            staged = [Path(tmp) / target.name for target in targets]
            error = _bake(shader, staged, size)
            if error is None:
                for src, dst in zip(staged, targets):
                    shutil.copyfile(src, dst)
                return {"rendered": True, "icons": [str(target) for target in targets]}

    if fallback_root is not None:
        prebuilt = [fallback_root / ICON_DIR / target.name for target in targets]
        if all(src.is_file() for src in prebuilt):
            for src, dst in zip(prebuilt, targets):
                if src.resolve() != dst.resolve():
                    shutil.copyfile(src, dst)
            return {"rendered": False, "icons": [str(target) for target in targets], "reason": error}
    raise RuntimeError(f"Planet icons could not be rendered ({error}) and no prebuilt icons are available.")
