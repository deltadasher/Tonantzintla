<p align="center">
  <img src="src/assets/illustrations/wabi-sabi-black-hole.svg" alt="Tonantzintla black hole logo" width="108">
</p>
<h1 align="center">Uranus</h1>
<p align="center"><strong>Standalone Tonantzintla theme for KDE Plasma 6</strong></p>
<p align="center">
  <a href="#install">Install</a> ·
  <a href="#choose-a-planet">Planet themes</a> ·
  <a href="docs/uranus.md">Uranus guide</a> ·
  <a href="https://github.com/deltadasher/Tonantzintla/blob/main/README.md">Tonantzintla desktop</a>
</p>
<p align="center">
  <img src="docs/assets/uranus-desktop.png" alt="Uranus running on KDE Plasma with the clock and calendar open above the dock" width="760">
</p>

The theme includes a Global Theme, Plasma Style, dark and light color schemes, matching window decorations, a wallpaper, an animated splash screen, and five panel widgets.

## Install

You'll need KDE Plasma 6.3 or newer, Python 3, and Git. JetBrains Mono is optional. The installer runs as your user.

```bash
git clone --branch Uranus https://github.com/deltadasher/Tonantzintla.git &&
cd Tonantzintla &&
uranus/install.sh
```

Apply the theme and keep your current panels:

```bash
~/.local/bin/uranus apply --keep-layout
```

For the full layout with a top bar and dock, run `~/.local/bin/uranus apply`. It saves your current panels first. Use `~/.local/bin/uranus restore-layout` to bring them back. Add `--mode light` to either apply command for the light variant.

## Choose a planet

<p align="center">
  <img src="plasma/plasmoids/org.tonantzintla.launcher/contents/images/planets/mercury.png" alt="Mercury" width="56">
  <img src="plasma/plasmoids/org.tonantzintla.launcher/contents/images/planets/venus.png" alt="Venus" width="56">
  <img src="plasma/plasmoids/org.tonantzintla.launcher/contents/images/planets/earth.png" alt="Earth" width="56">
  <img src="plasma/plasmoids/org.tonantzintla.launcher/contents/images/planets/mars.png" alt="Mars" width="56">
  <img src="plasma/plasmoids/org.tonantzintla.launcher/contents/images/planets/jupiter.png" alt="Jupiter" width="56">
  <img src="plasma/plasmoids/org.tonantzintla.launcher/contents/images/planets/saturn.png" alt="Saturn" width="56">
  <img src="plasma/plasmoids/org.tonantzintla.launcher/contents/images/planets/uranus.png" alt="Uranus" width="56">
  <img src="plasma/plasmoids/org.tonantzintla.launcher/contents/images/planets/neptune.png" alt="Neptune" width="56">
</p>

Right-click the Event Horizon launcher, choose **Configure Tonantzintla Launcher…**, and pick a planet to change the accent colors and the launcher globe. You can also switch from the terminal:

```bash
~/.local/bin/uranus planet saturn
```

See the [Uranus guide](docs/uranus.md) for more commands, planet options, and uninstall instructions.

## Tonantzintla for Niri and Hyprland

For the Quickshell desktop, see the [Tonantzintla README on main](https://github.com/deltadasher/Tonantzintla/blob/main/README.md).

---

GPL-3.0-or-later. Copyright © 2026 deltadasher.
See [LICENSE](LICENSE). Third-party work retains its own attribution and license.
