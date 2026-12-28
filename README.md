# DeI Faster End Turn: Supply & Population

A submod for Divide et Impera (Total War: Rome II). It makes DeI's end turn shorter, with the same results as DeI.
It also has a small Lua API, so other submods can read DeI's supply and population numbers without replacing DeI's
files.

**Download:** Steam Workshop (link added when the page is up), or [Releases](../../releases):
`@@@@@@PAW_dei_supply_pop.pack`. Put it in the game's `data` folder, or subscribe on Steam, and enable it in the
launcher.

## What it does
- **Supply:** every end turn, DeI's supply script removes up to 71 supply effects from every army of every faction,
  although an army holds only one or two of them. The mod skips most removals it knows are not needed. The first
  removal of each list per army is always a real call, because the game recalculates the army and its faction's
  economy on that call.
- **Population:** after loading a save made with this mod, DeI's population script rebuilds its region effects faster.
  The mod writes two small records into the save (named values `paw_dsp_regb` and `paw_dsp_supb`). DeI ignores them,
  so removing the mod is safe: the next load just does DeI's full work again.
- **Engine setting:** it sets the game's own `fast_campaign_target` to 200 ms (the default is 30 ms). This is how much
  time the AI may use per drawn frame during end turn. It's a Creative Assembly setting, normally a line in
  `user.script.txt`. The mod sets it through the game's Lua function `CliExecute` and overrides your own line, if you
  have one.
- Everything else in DeI's supply and population scripts runs as it does in DeI.

## Same results as DeI
I compared supplies, food, population, public order, treasury, army positions and army strength turn by turn against
DeI without the mod, on the same saves, with a save and reload in the middle. They were identical.
- v0.3e: Julii Grand Campaign (DeI + 1.3.6 beta, 3 end turns, and 5 with a reload): 207 s without, 160 s with.
  A late campaign with many armies (DeI 1.3.5 with another submod, 4 end turns with a reload): 550 s without, 449 s
  with.
- DeI's scripts alone: about 12 s per end turn without the mod and 5.5 s with it in early turns; 35-49 s without and
  13-20 s with it in the late campaign.
- For comparison, Rome II without mods (Julii, turns 3-8): end turns of 15-23 s, of which the game's own scripts take
  under 2 s. DeI without this mod on the same turns: 31-50 s. The rest is the game's own AI and engine work.
- Earlier versions (same code without the `fast_campaign_target` line): Arverni, Roxolani, Imperator Augustus,
  late-campaign turns 29-39 and 117-120, and together with DeI Population & Supply UI.
- Not tested: multiplayer, hotseat, frame rate during end turn.

## Requirements and load order
- Divide et Impera (Part 1, 2 and 3). The DeI 1.3.6 Public Beta is optional.
- Put this mod above Divide et Impera, and above the 1.3.6 beta if you use it.
- It replaces one DeI file, `lua_scripts/supply_system_script_header.lua`: DeI's own file with one line added at the
  end, which loads the mod. It is not compatible with other mods that replace that file.

## For modders
- [API.md](API.md): the Lua API (`PAW_DEI`): reads, previews, events and how an add-on is loaded.
- [ADDON_SLOTS.md](ADDON_SLOTS.md): the 20 reserved add-on files and who uses them. Claim a free slot there before you
  release, so two mods never ship the same file.
- [examples/paw_dsp_addon_example.lua](examples/paw_dsp_addon_example.lua): a small add-on to start from.
- [CHANGELOG.md](CHANGELOG.md): versions.

## Files
- `pack_src/lua_scripts/paw_dei_supply_pop.lua`: the speed module (supply and population skips, save records, the
  engine setting).
- `pack_src/lua_scripts/paw_dei_api.lua`: the API for other submods.
- `pack_src/lua_scripts/supply_system_script_header.lua`: DeI's header plus the one line that loads the module.
- `tools/build_pack.ps1`: builds the pack from `pack_src` (needs RPFM's `rpfm_cli` and `luac5.1`).

The files in `pack_src` have the same code as the released v0.3e pack (the compiled Lua is identical). Only some
comments changed after the release: they now link to this repo instead of my own notes.

## Building
Windows PowerShell:
```
powershell -File tools\build_pack.ps1 -Rpfm "C:\path\to\rpfm_cli.exe" -Luac "C:\path\to\luac5.1.exe"
```
It syntax-checks the Lua, writes `build\@@@@@@PAW_dei_supply_pop.pack` and prints its md5. It installs nothing.
The md5 differs from the release because the pack header holds the build time (a few bytes). The files inside are the
same.

## Reporting bugs
Open an issue, or comment on the Steam page, with a screenshot and your mod list. In Lua,
`package.loaded["lua_scripts.paw_dei_supply_pop"].stats()` and `package.loaded["lua_scripts.paw_dei_api"].status` /
`.errors` show what the mod did. (Some consoles can't see the globals `PAW_DEI_SUPPLY_POP` and `PAW_DEI` by name, but
`package.loaded` works.)

## Status
This is a submod for players to test. Any suggestions and input are welcome.
