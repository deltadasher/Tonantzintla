# Gravity panel material

A procedural signed-distance edge field drawn directly by Qt Quick ShaderEffect.
This is an artistic approximation, not a ray-traced gravitational simulation and
not refraction of application windows. Six curved light paths collect into a
moving caustic as the existing panel geometry opens; they settle to a static rim.

Build with Qt 6 Shader Tools:

```sh
/usr/lib/qt6/bin/qsb --glsl '100 es,120,150' --hlsl 50 --msl 12 -o gravity.frag.qsb gravity.frag
```

The source and baked shader are shipped together. No sampler, captured desktop,
ShaderEffectSource, offscreen layer, framebuffer pyramid, or private animation
clock is used. The quad extends 72 logical pixels around the current panel and
is clipped to Ephemeris's Aperture-safe viewport. Interior pixels take an early
opaque-fill path. Shader/driver memory and the existing window buffers still
cost memory; this is not a zero-VRAM claim.

Activity comes from SurfaceTransition. Reduced motion removes the sweep. Hidden
panels unload the material; settled panels do not schedule their own frames.
Software rendering or a shader error retains InstrumentBridge. Classic is also
available under Settings → Appearance → Panel material. The environment override
TONANTZINTLA_DISABLE_GRAVITY=1 prevents loading the material.

The software host uses rectangular content clipping because Quickshell’s rounded
mask also needs a shader. Rounded containment remains in use on the GPU.

## Bounded control optics

`optical.frag` is an independently authored rounded-distance shader sampling one
small shared wallpaper still. `OpticalBackdrop` supplies a direct Image texture
(maximum 768 × 768 decoded request) to controls within its explicit host. There is
no screen capture, item capture, per-control texture, mipmap or recurring frame
clock. The host supplies output dimensions and origin so edge bars and clipped
instrument viewports sample the correct wallpaper region. Ancestor geometry
signals update sampling during movement and scrolling.

The shader provides edge displacement, separated RGB samples, fixed five-point
frosting, a directional rim and inner glint. Hover/press use the normal finite
motion policy. Instruments retain their opaque backings. This is wallpaper-based
control optics, not refraction of application windows or a physically exact lens.
Video uses an existing indexed still, with an explicit unavailable state if none
exists. Etched, hidden and disabled providers do not create the Image. Software
rendering and shader/image errors retain primitive etched shading.

Build the shipped source and baked output together:

```sh
/usr/lib/qt6/bin/qsb --glsl '100 es,120,150' --hlsl 50 --msl 12 -o optical.frag.qsb optical.frag
```

`tests/instruments/optics.qml` checks provider lifetime, geometry mapping and the
GPU path when hosted on a real renderer. `test_optical_material.py` runs the same
lifecycle under isolated software rendering. These checks do not establish the
full-shell 450 MB RSS requirement; that requires the coordinator's native session
measurement, including Niri and any transient helpers.

## Bar and panel liquid glass

`LiquidSurface.qml` and `liquid-surface.frag` implement optional wallpaper-based
bar/panel glass. The shader uses curved normals, ray refraction,
local-pixel frost, color dispersion and angle-dependent reflection. Its image
request is bounded at 1024 × 1024 and enables mipmaps. No frame timer is added.

Build the source and shipped output together (modern OpenGL/ES variants):

```sh
/usr/lib/qt6/bin/qsb --glsl '150,300 es,330' --hlsl 50 --msl 12 -o liquid-surface.frag.qsb liquid-surface.frag
```

The shader was written independently. Design references include Serpantinum’s
[LiquidGlass.qml](https://github.com/ilyamiro/serpantinum/blob/a62f82500a68f8c6026309dcf035bab347ec5ff0/src/quickshell/reusables/display/LiquidGlass.qml),
[liquid_glass.frag](https://github.com/ilyamiro/serpantinum/blob/a62f82500a68f8c6026309dcf035bab347ec5ff0/src/assets/shaders/effects/liquid_glass.frag)
and [WallpaperBlur.qml](https://github.com/ilyamiro/serpantinum/blob/a62f82500a68f8c6026309dcf035bab347ec5ff0/src/quickshell/reusables/display/WallpaperBlur.qml).
