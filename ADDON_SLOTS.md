# Add-on slots

The API loads `lua_scripts/paw_dsp_addon_01.lua` ... `paw_dsp_addon_20.lua` (see [API.md](API.md)). Each file can come
from only one pack: if two packs ship the same file, the game loads only one of them. So every add-on takes its own
slot.

**To claim a slot:** open an issue, or a pull request that adds your line below, before you release. Give the mod's name,
its pack name and a link. First come, first served.

| Slot | File | Mod | Pack |
|---|---|---|---|
| 01 | `lua_scripts/paw_dsp_addon_01.lua` | DeI Population & Supply UI (reserved; not using it yet) | `@@@@@PAW_dei_population_supply.pack` |
| 02-20 | `lua_scripts/paw_dsp_addon_02.lua` ... `_20.lua` | free | |
