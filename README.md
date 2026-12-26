# Dragon Quest IX: Sentinels of the Starry Skies for the PS Vita

A native PS Vita port of *Dragon Quest IX* (Nintendo DS), built on
[DQIX Enhanced](https://github.com/sackchief/dqix-enhanced), a static
recompilation of the game: the code of both of the DS's processors is
translated from your ROM into C and compiled for the Vita's own processor.
There is no emulator.

> **There is no VPK to download, and there will not be one**: the program
> holds the game's code, translated from the ROM. You build it from **your own
> dump**, and nothing from the game is in this repository.

**Status: playable, still being made faster.** At the Vita's own resolution
and in 16:9 it shows 25 to 30 pictures a second in most places, with drops in
busy towns and while an area loads. It has not been played to the end yet:
save often.

- [What you need](#what-you-need)
- [Building](#building)
- [Installing](#installing)
- [Controls](#controls)
- [Settings](#settings-d-pad-right--square)
- [Cheats](#cheats-d-pad-left--circle)
- [Saving](#saving)
- [How it works](#how-it-works)
- [Known limits](#known-limits)
- [Reporting a problem](#reporting-a-problem)
- [Licence](#licence)

## What you need

| | |
| --- | --- |
| A PS Vita / PS TV with HENkaku/Ensō | with VitaShell |
| `ur0:data/libshacccg.suprx` | The system's shader compiler: install it with [ShaRKBR33D](https://github.com/Rinnegatamante/ShaRKBR33D). |
| [CapUnlocker](https://github.com/GrapheneCt/CapUnlocker/releases) | Recommended: it opens the fourth core, used here for the sound. |
| **Your own European ROM (game code YDQP)** | To build the program and to play. Other regions are not supported yet. |

## Building

On Linux, or Windows with WSL, with [VitaSDK](https://vitasdk.org) installed,
`VITASDK` set, and `git`, `cmake`, `make`, `python3` and `python3-yaml`:

```sh
git clone https://github.com/JackRuss9/dq9-vita.git
cd dq9-vita
./build.sh /path/to/dq9.nds
```

The VPK is `out/dq9-vita.vpk`. The first run downloads DQIX Enhanced at the
version this port was made for, applies `patches/`, builds vitaGL and
translates the game: 30 to 60 minutes, most of it compiling. Later runs only
build what changed. Please do not share the VPK: it holds the game's code.

For your own bubble pictures, put `icon0.png` (128x128), `bg.png` (840x500),
`startup.png` (280x158), all of 256 colours, and `template.xml` in a folder and
give it as well: `./build.sh /path/to/dq9.nds /path/to/pictures`.

## Installing

1. Copy your ROM to `ux0:data/dq9/dq9.nds`.
2. Install the VPK with VitaShell and start it. The first start compiles the
   shaders and takes longer.

| File in `ux0:data/dq9/` | What it is |
| --- | --- |
| `dq9.nds` | Your ROM |
| `dq9.sav` | Your save (64 KB, as on the cartridge) |
| `dq9-options.cfg` | The choices of the menus. Delete it to go back to the defaults. |
| `dq9.log` | The log of the last run |

## Controls

| Vita | DS |
| --- | --- |
| Circle / Cross / Triangle / Square | A / B / X / Y |
| Left stick | D-pad |
| L / R | L / R (turn the camera) |
| Start / Select | Start / Select |
| Front touch screen | Touch screen, where it is shown |
| Tap on the rear panel | Next screen layout (right half) or the previous one (left half) |
| D-pad Right + Square | Settings |
| D-pad Left + Circle | Cheats |
| Start + Select | Close the game |

Holding L while the game starts draws everything with the CPU, at the DS's
resolution (slow, only to check a problem).

## Settings (D-pad Right + Square)

Up/Down choose, Cross or Right change, Left changes back, Circle goes back or
closes. The game is paused meanwhile. A value in **grey** is the default, in
**green** one you changed.

| Setting | Default | What it does |
| --- | --- | --- |
| Screen layout | Large touch screen 16:9 | Side by side · Stacked · Large top · Large touch screen · Top only · Bottom only · Large top 16:9 · Large touch screen 16:9. In the 16:9 ones the large screen fills the display, with a wider 3D view, and the other one is small in a corner. |
| Auto-change screens | On | The game is played on the touch screen and its battles on the top one. With this on, the large screen changes by itself when a battle starts and ends, while the picture is black. It works with the four "Large" layouts. |
| Small screen corner | Bottom left | Where the small screen goes in the 16:9 layouts |
| 16:9 widescreen (single screen) | On | The 3D view is drawn wider, not stretched |
| Resolution | Vita native | The size the 3D is drawn at: the size it is shown, or 1x to 4x the DS's |
| 3D resolution | 100% | A part of that size, for more speed |
| Show FPS | Off | Game speed / pictures drawn / pictures shown |
| Advanced settings | | The switches below |

**Advanced settings** has a switch for each improvement of speed, sound and
picture, in alphabetical order. There should be no need to change them: they
are there to compare, or to turn one off if it causes a problem. The ones a
player may want are *Frame skip*, *Rear touch changes layout*, *Smooth 3D
textures* and *Smooth movies*. [NOTES.md](NOTES.md) (in Spanish) has the
history of each version and what each switch gained.

## Cheats (D-pad Left + Circle)

| Cheat | Values |
| --- | --- |
| Experience | x1 to x256, MAX |
| Gold | x1 to x256, MAX |

## Saving

The game saves as on the DS: at a church, or with Quick Save in the menu's
Misc. section. There are no save states yet.

## How it works

- The build takes the code out of the ROM, and `recomp/` (in DQIX Enhanced)
  translates it to C, some 60 MB of it.
- The game runs on one core of the Vita. The DS's 2D and its 3D geometry are
  worked out on two others, and the sound on the fourth.
- The 3D is drawn by the GPU through vitaGL, and so is the mix of the 2D
  layers of both screens.
- `patches/` has every change, in the order of `patches/series`, one or more
  for each version. `patches/vitagl-no-cache-on-failed-compile.patch` is for
  vitaGL.

## Known limits

- Busy towns drop below 25 pictures a second, and areas stutter while loading.
- White lines can show on the loading screens.
- No wireless play and no online services.

## Reporting a problem

Open an [issue](https://github.com/JackRuss9/dq9-vita/issues) with
`ux0:data/dq9/dq9.log` and, after a crash, the `psp2core-*.psp2dmp` file in
`ux0:data/`. Please do not attach the VPK or the ROM.

## Licence

DQIX Enhanced and the patches here are under the
[GPLv3](LICENSES/GPL-3.0.txt). This is an unofficial fan project, not
affiliated with or endorsed by Square Enix, Level-5 or Nintendo.
