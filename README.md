# DQ9 Vita

Native PS Vita port of [DQIX Enhanced](https://github.com/sackchief/dqix-enhanced).
The current build targets the European DS release (game code `YDQP`).
It generates both CPUs' code and extracts overlays from your own cartridge dump.

## Build

Install VitaSDK, GNU Make, Python 3 and PyYAML. Set `VITASDK` to the SDK installation and run:

```sh
git clone https://github.com/JackRuss9/dq9-vita.git
git clone https://github.com/sackchief/dqix-enhanced.git
cd dqix-enhanced
git checkout 65fe2b5b2693741044d84fe27a731dcd510936de
git apply ../dq9-vita/patches/dqix-vita-v008.patch
git apply ../dq9-vita/patches/dqix-vita-v009-fix.patch
git apply ../dq9-vita/patches/dqix-vita-v010-textures.patch
bash vita/build.sh /path/to/your/dq9.nds
```

Install `build/dq9-vita-m4-v010.vpk` with VitaShell. Copy the same ROM to
`ux0:data/dq9/dq9.nds`. The game writes `dq9.sav` and `dq9.log` in that directory.
An existing `boot-test.sav` is renamed on first launch if `dq9.sav` is absent.

## Controls

- Left stick for directional game input.
- D-pad Right + Square opens the display options, including optional 3D texture smoothing.
- D-pad Left + Circle opens the experience and gold multipliers.
- Start + Select exits.

The scale control changes the display canvas. The software renderer still draws
at DS resolution. The log records sampled CPU, audio and rendering timings for
performance testing on hardware.

The [Vita patch](patches/dqix-vita-v008.patch) is provided under the upstream
[GPLv3 license](LICENSES/GPL-3.0.txt). This repository carries the source patch
and build instructions. The build generates the ROM-derived files locally.
