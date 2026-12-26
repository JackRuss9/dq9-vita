The first release of the native port of *Dragon Quest IX: Sentinels of the Starry Skies* (Nintendo DS) to the PS Vita, built on [DQIX Enhanced](https://github.com/sackchief/dqix-enhanced).

**There is no VPK here, and there will not be one**: the program holds the game's code, translated from the ROM. You build your own from your own European ROM (YDQP), on Linux or Windows with WSL, with one command. The steps are in the [README](https://github.com/JackRuss9/dq9-vita#building).

## What it does

- The game at the Vita's resolution and in true 16:9, at 25 to 30 pictures a second in most places.
- Eight screen layouts. In the default one the touch screen fills the display, and the large screen changes by itself to the top one in battles.
- Experience and gold multipliers.
- Saves of the DS cartridge (64 KB) work.

## Before you start

- The console needs `ur0:data/libshacccg.suprx` ([ShaRKBR33D](https://github.com/Rinnegatamante/ShaRKBR33D)).
- [CapUnlocker](https://github.com/GrapheneCt/CapUnlocker/releases) is recommended: it opens the fourth core.

## Known limits

- It has not been played to the end yet. Save often.
- Busy towns are slower, and areas stutter while they load.
- European ROM only. No save states and no wireless play.

If something goes wrong, open an [issue](https://github.com/JackRuss9/dq9-vita/issues) with `ux0:data/dq9/dq9.log`.
