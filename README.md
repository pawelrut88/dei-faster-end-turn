# DeI Faster End Turn: Supply & Population

A submod for Divide et Impera (Total War: Rome II). It makes DeI's end turn shorter, with the same results as DeI.
It also has a small Lua API, so other submods can read DeI's supply and population numbers without replacing DeI's
files.

**Download:** [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3865421052), or [Releases](../../releases):
`@@@@@@PAW_dei_supply_pop.pack`. Put it in the game's `data` folder, or subscribe on Steam, and enable it in the
launcher.

## What it does
- **Supply:** every end turn, DeI's supply script removes up to 42 supply effects from every army of every faction,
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
- For comparison, Rome II without mods (Julii, turns 3-8): end turns of 15-23 s, of which the game's own scripts take
  under 2 s. DeI without this mod on the same turns: 31-50 s. The rest is the game's own AI and engine work.
- Earlier versions (same code without the `fast_campaign_target` line): Arverni, Roxolani, Imperator Augustus,
  late-campaign turns 29-39 and 117-120, and together with DeI Population & Supply UI.
- Not tested: multiplayer, hotseat, frame rate during end turn.

### Per end turn
**Grand Campaign, Julii, turns 3-8** (DeI with the 1.3.6 beta; save and reload after end turn 2):

| End turn | DeI scripts without the mod | DeI scripts with the mod | Whole end turn without | Whole end turn with |
|---|---|---|---|---|
| 1 (save made without the mod) | 17.5 s | 17.3 s | 40 s | 37 s |
| 2 | 12.1 s | 5.4 s | 33 s | 25 s |
| 3 (first after a reload) | 19.1 s | 7.4 s | 44 s | 29 s |
| 4 | 13.4 s | 5.7 s | 52 s | 42 s |
| 5 | 14.3 s | 6.1 s | 38 s | 27 s |
| **Total** | **76.4 s** | **41.9 s** | **207 s** | **160 s** |

**A late campaign, turn 117, many armies** (DeI 1.3.5 with another submod; save and reload after end turn 2):

| End turn | DeI scripts without the mod | DeI scripts with the mod | Whole end turn without | Whole end turn with |
|---|---|---|---|---|
| 1 (save made without the mod) | 47.6 s | 44.3 s | 117 s | 109 s |
| 2 | 39.8 s | 16.6 s | 156 s | 126 s |
| 3 (first after a reload) | 48.6 s | 20.1 s | 157 s | 121 s |
| 4 | 35.5 s | 13.2 s | 120 s | 92 s |

End turn 1 is not faster because that save was made without the mod. Script times in the late campaign were measured
with v0.3d (same script work as v0.3e).

### Long campaigns

**Long campaign, plain DeI, Ebdani, turns 12-102 (DeI with the 1.3.6 beta and a bug-fix submod, with this mod; the player faction was made strong from turn 22 so it would survive). Not measured without the mod.**

| Turn | Characters | Armies | Whole end turn (average) | DeI scripts |
|---|---|---|---|---|
| 12 | 781 | 370 | 26 s | 5-7 s |
| 22 | 802 | 391 | 28 s | 6.5-9 s |
| 32 | 841 | 400 | 33 s | 7-10 s |
| 42 | 855 | 393 | 33 s | 7-10 s |
| 52 | 837 | 379 | 34.5 s | 7.5-15 s |
| 62 | 849 | 384 | 35 s | 7-27 s (one 56 s turn) |
| 72-102 | 808-840 | 359-377 | 34 s | 7-11 s |

End turns grow from about 26 s to about 34 s by turn 30-40 and then stay flat: DeI's army limits keep the number of characters and armies steady. Script time stays at 7-10 s with the mod; the extra seconds are the game's own AI.

**Long campaign with many more armies, turns 1-117 (DeI 1.3.5 with another submod that triples army limits), without this mod:**

| Turn | Characters | Armies | Whole end turn (2 turns) | DeI scripts |
|---|---|---|---|---|
| 1 | ~680 | ~320 | 59 / 42 s | ~17 s |
| 29 | ~970 | ~470 | 65 / 61 s | ~28 s |
| 57 | ~1,090 | ~525 | 79 / 96 s | ~37 s |
| 85 | ~1,110 | ~535 | 100 / 86 s | ~41 s |
| 117 | ~1,170 | ~575 | 115 / 155 s | ~49 s |

With this mod at turn 117 (the late campaign table above): DeI's scripts take 13-20 s instead of 35-49 s. DeI's supply work grows with armies x regions, so the mod saves the most in big campaigns.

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

The files in `pack_src` are the released v0.3f pack (see CHANGELOG.md).

## Building
Windows PowerShell:
```
powershell -File tools\build_pack.ps1 -Rpfm "C:\path\to\rpfm_cli.exe" -Luac "C:\path\to\luac5.1.exe"
```
It syntax-checks the Lua, writes `build\@@@@@@PAW_dei_supply_pop.pack` and prints its md5. It installs nothing.
The md5 differs from the release because the pack header holds the build time (a few bytes). The files inside are the
same.

## Thanks
Thanks to Litharion for DeI's population and supply system. It's an amazing idea and an amazing piece of work. Thanks also to Magnar and Causeless, who made the population script together with Litharion. Thanks to GooBad/bukowa, who gave me the idea for this mod. I'm only standing on the shoulders of other great modders.

## Reporting bugs
Open an issue, or comment on the Steam page, with a screenshot and your mod list. In Lua,
`package.loaded["lua_scripts.paw_dei_supply_pop"].stats()` and `package.loaded["lua_scripts.paw_dei_api"].status` /
`.errors` show what the mod did. (Some consoles can't see the globals `PAW_DEI_SUPPLY_POP` and `PAW_DEI` by name, but
`package.loaded` works.)

## Status
This is a submod for players to test. Any suggestions and input are welcome.
