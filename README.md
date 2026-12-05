<p align="center">
  <img src="src/assets/illustrations/wabi-sabi-black-hole.svg" alt="Tonantzintla black hole logo" width="108">
</p>
<h1 align="center">Tonantzintla</h1>
<p align="center"><strong>Quickshell desktop for Niri and Hyprland · v1.0</strong></p>
<p align="center">
  <a href="#install">Install</a> ·
  <a href="#instruments">Instruments</a> ·
  <a href="https://deltadasher.github.io/Tonantzintla/">Project site</a> ·
  <a href="https://github.com/deltadasher/Tonantzintla/blob/Uranus/README.md">Uranus for KDE Plasma</a>
</p>
<p align="center">
  <img src="docs/assets/desktop.webp" alt="Tonantzintla desktop with the Aperture bar over an orbital wallpaper" width="760">
</p>

Support for more Wayland compositors is planned.

## Install

The installer supports Arch Linux and compatible Arch derivatives, including Obarun. On Fedora and Debian the installer can report the configuration but does not install the shell.

> [!IMPORTANT]
> Artix is intentionally unsupported.

```bash
sudo pacman -S --needed git rust base-devel &&
git clone https://github.com/deltadasher/Tonantzintla.git Tonantzintla &&
cd Tonantzintla &&
bin/blackhole install --profile recommended --niri keep --umbra lock --yes &&
~/.local/bin/blackhole start
```

The repository URL above remains valid during the rename.
On Obarun, enable its `obcommunity` repository before installing.
Use `--niri replace` only if you want the bundled Niri configuration (highly recommended).

**Settings → Experimental → Directional cursor** offers a per-user Niri 26.04
experiment. The regular installer leaves it off. In Settings, review the details
and confirm **Prepare for next login** to build or reuse the pinned patched Niri.
When it is ready, the usual Niri login starts the prepared build. The switch can
undo preparation before or after logging in. Uninstall removes Tonantzintla’s
managed login override.

The first build needs Git, Cargo, a C compiler, pkg-config, Clang, network access,
and [Niri’s build libraries](https://github.com/niri-wm/niri/wiki/Getting-Started).
The effect eases the default arrow toward its movement direction around the click
hotspot. App-drawn cursors, text cursors and resize cursors still use their normal
appearance. Preparation applies to Niri sessions launched by the systemd user unit.

## Instruments

| Instrument | What it does |
| --- | --- |
| [Aperture](https://deltadasher.github.io/Tonantzintla/suite/aperture.html) | Desktop bar for workspaces, media, and system controls |
| [Ephemeris](https://deltadasher.github.io/Tonantzintla/suite/ephemeris.html) | Search, settings, calendar, and on-demand tools |
| [Parallax](https://deltadasher.github.io/Tonantzintla/suite/parallax.html) | Orbiting wallpaper library with previews |
| [Resonance](https://deltadasher.github.io/Tonantzintla/suite/resonance.html) | Media playback, lyrics, and audio routing |
| [Umbra](https://deltadasher.github.io/Tonantzintla/suite/umbra.html) | Customizable Wayland lock screen and preview |

## Productivity commands

```bash
blackhole help
blackhole version
blackhole update
blackhole restart
blackhole doctor
```

Add `~/.local/bin` to your PATH if your shell cannot find the commands.
The shell is supervised within your Wayland session on both Arch and Obarun.
`blackhole daemon logs` shows its recent log.

## KDE Plasma 6

Tonantzintla also ships as a native **KDE Plasma 6 Global Theme** (Look & Feel, Plasma Style, Dark/Light color schemes, Aurorae window decorations, wallpaper, splash screen, and four native Plasma 6 Plasmoids):

```bash
bin/blackhole plasma install
bin/blackhole plasma apply
```

See [KDE Plasma 6](docs/kde-plasma.md) for `--keep-layout`, `--mode light`, and `sync`.

## Make it yours

Choose your applications, weather location, fonts, and motion in Settings.
Put wallpapers in `~/Pictures/Wallpapers`. Screenshots stay entirely separate.

## Documentation

[Architecture](docs/architecture.md) · [Dependencies](docs/dependencies.md) ·
[KDE Plasma 6](docs/kde-plasma.md) · [Machines](docs/machines.md) · [Umbra](docs/umbra.md) · [Contributing](CONTRIBUTING.md)

---

GPL-3.0-or-later. Copyright © 2026 deltadasher.
See [LICENSE](LICENSE). Third-party work retains its own attribution and license.
