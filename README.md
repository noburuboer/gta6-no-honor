<p align="center"><img src="assets/banner.png" alt="No Honor for GTA VI" width="100%"></p>

<h3 align="center">Kill whoever you want. Jason and Lucia stay Professional.</h3>

<p align="center">A <a href="https://github.com/letilav0/VISE">VISE</a> mod for GTA VI's honor system, the <b>criminal profile</b>.<br>It works with every PC port runner VISE supports and comes with a one-click Easy Setup.</p>

<p align="center"><a href="https://github.com/noburuboer/gta6-no-honor/releases/latest"><b>Download the latest release</b></a></p>

## What it does

<img src="assets/social-preview.png" alt="No Honor" width="100%">

- Jason and Lucia always have the **Professional** criminal profile.
- Killing someone, or anything else the game counts against you, never changes it.
- Breaking points are cleared, Irredeemable included. A save the game had already made Irredeemable comes back too.
- There is nothing to set up: install it and play.

Want to pick a different profile for each character yourself? Use **[Honor Editor](https://github.com/noburuboer/gta6-honor-editor)** instead.

## The five profiles

<table align="center">
<tr>
<td align="center" width="20%"><img src="assets/faces/professional.png" width="80" alt=""><br><b>Professional</b><br><sub>score −10 to 4</sub></td>
<td align="center" width="20%"><img src="assets/faces/hardened.png" width="80" alt=""><br><b>Hardened</b><br><sub>score −40 to −11</sub></td>
<td align="center" width="20%"><img src="assets/faces/violent.png" width="80" alt=""><br><b>Violent</b><br><sub>score −70 to −41</sub></td>
<td align="center" width="20%"><img src="assets/faces/psycho.png" width="80" alt=""><br><b>Psycho</b><br><sub>score −100 to −71</sub></td>
<td align="center" width="20%"><img src="assets/faces/irredeemable.png" width="80" alt=""><br><b>Irredeemable</b><br><sub>3 breaking points</sub></td>
</tr>
</table>

In the game, a high score is good. Killing someone in front of witnesses lowers it, and the profile drops a step at −10, −40 and −70. The third breaking point makes the profile Irredeemable for good. No Honor holds both characters at the top.

## Install

### Easy Setup (recommended)

1. Download `NoHonor-…-EasySetup.zip` from the [latest release](https://github.com/noburuboer/gta6-no-honor/releases/latest).
2. Extract it (right-click it, then **Extract All**).
3. Double-click **Install No Honor.cmd**.
4. Pick your runner when the setup asks, then start the game.

The setup:
- finds your runner (VODKA, Larp, GIMZZY, Darner, Foxhound, ReVIctory and the others) wherever your launcher keeps it;
- installs or updates [VISE](https://github.com/letilav0/VISE) from its official releases, after checking the download's SHA-256 against VISE's own list;
- puts the mod in place.

It needs no admin rights and changes nothing outside the runner's folder. **Uninstall No Honor.cmd** removes the mod again.

> If Windows shows "Windows protected your PC", click **More info**, then **Run anyway**. The setup is a plain-text PowerShell script (`setup.ps1`) that you can read first.

### By hand

1. Install VISE: download `VISE-Runner-Bundle-…-windows-x64.zip` from [its releases](https://github.com/letilav0/VISE/releases), extract it and run `Install-VISE.cmd`.
2. Copy `scripts/no_honor.luau` from `NoHonor-….zip` into the `scripts` folder next to your runner's exe.
3. Start the game. A notice says No Honor is on.

## In the game

Open **F4 › Extensions & Custom Menus › No Honor**:
- **Keep both Professional**: on or off. When it is off, the game's own system takes over from where the profile is.
- **Show the profiles**: shows both characters' profile, score and breaking points.

## FAQ

**Which launchers and builds does it work with?**
All runners VISE supports, with any launcher or with none. All you need is GTA VI **1.0.2.1** and VISE.

**Does it change my save?**
The game saves the Professional profile. If you uninstall the mod, your saves stay Professional and the game takes over from there.

**What if Honor Editor is installed too?**
Honor Editor decides and No Honor waits. Keep only the one you want.

**Is it single-player only?**
Yes. It only touches your own story save.

## How it works

Each story character's criminal profile is made of two numbers in the game's player manager: a **score** from −100 to 4, and **breaking points** from 0 to 3. Many of the game's scripts lower the score. No Honor writes score 4 and 0 breaking points back on the next frame. It does not patch the game or its files.

| Native (rage.tools name) | Hash | Use |
| --- | --- | --- |
| `PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_VALUE` | `0xDBC5FD94E329B1B7` | reads the score |
| `PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_VALUE` | `0x4FA3A918D3A62600` | writes the score |
| `PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_CONDITION` | `0x8E7E5529D775CC9F` | reads the breaking points |
| `PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_CONDITION` | `0xB99BA0E3611EFFBB` | writes the breaking points |
| `PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_LEVEL` | `0x6FD083FFCF8D1155` | the game's profile level for a score |

The score bands were measured in the game with its own level function. The character ids are `joaat("jason")` and `joaat("lucia")`.

To build: `src/honor.luau` is the script body, which it shares with Honor Editor, and `setup/` holds the Easy Setup. `python tools/build.py` writes `scripts/no_honor.luau`, the release ZIPs and `SHA256SUMS.txt` to `dist/`.

## Credits

- **noburu**: the mod. Fluxer: `noburu#5904`. GitHub: [@noburuboer](https://github.com/noburuboer)
- [VISE](https://github.com/letilav0/VISE) by letilav0 and contributors: the script runtime, its menu and its installer
- [rage.tools GTA VI natives](https://github.com/ragetools/vi-natives): the research behind the natives
- [Save Garage](https://github.com/NotHGM/save-garage): the score scale

## License

MIT, see [LICENSE](LICENSE).

This repository holds no game files. It is not affiliated with or endorsed by Rockstar Games or Take-Two Interactive. Grand Theft Auto VI and its logo are trademarks of Take-Two Interactive Software, Inc.
