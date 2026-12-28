# PAW_DEI: Lua API for DeI's supply and population (api_version 1)

The API lets a submod read DeI's supply and population numbers, preview the next growth or an army's supply, and react
after DeI's passes, **without replacing DeI's files**. Two submods that use it can run together, and they keep working
when DeI changes its big script files.

It comes with `@@@@@@PAW_dei_supply_pop.pack` (file `lua_scripts/paw_dei_api.lua`). Without that pack the API doesn't
exist, so list the pack as a Required Item on Steam.

Everything in api_version 1 is read-only. Reads return copies, and changing them changes nothing in the game. Previews
run DeI's own functions and put DeI's tables back afterwards. Events fire after DeI's work is done and can't change
it. With only this API in use, results are identical to plain DeI (tested in game, see README).

## Getting the table
```lua
local D = PAW_DEI                                        -- global, set when the API file loads
-- or: local D = package.loaded["lua_scripts.paw_dei_api"]
if not D then return end                                 -- the speed pack isn't installed
```
- `D.api_version`: `1`. It goes up only when something changes in a way that matters to add-ons.
- `D.active`: `true` once the API has found DeI's functions (after the campaign has loaded).
- `D.status`: a text, e.g. `"active: api 1; start true select true battle true growth true; addons 1"`.
- `D.errors`: a list of texts (up to 50). Errors in your listeners and missing DeI names end up here.
- `D.addons`: the add-on modules that were loaded.

**Ids are strings.** Lua numbers in Rome II are 32-bit floats, so a large cqi can't be kept exact as a number. Pass
`tostring(char:cqi())`. You get strings back.

## Add-ons: how your file is loaded
The API loads the files `lua_scripts/paw_dsp_addon_01.lua` to `paw_dsp_addon_20.lua` once, when it loads. A missing
file is skipped quietly. Your submod ships one of these files in its own pack. Take a free slot from
[ADDON_SLOTS.md](ADDON_SLOTS.md), because two packs with the same file can't both load.

The add-on file runs very early, before the campaign exists. **Don't touch the game at load time.** Register for
events and start from `loaded`:
```lua
local D = PAW_DEI
if not D then return end
D.on("loaded", function()
  -- the campaign is up and the API is active: reads work from here
end, "my_mod")
```
See [examples/paw_dsp_addon_example.lua](examples/paw_dsp_addon_example.lua).

## Events
```lua
D.on(event, fn, owner)     -- owner: any text, used in error messages
D.off(event, fn)
```
| Event | Arguments | When |
|---|---|---|
| `loaded` | none | Once each time a campaign is loaded (new or from a save), after the API is active (UICreated / first tick). |
| `supply_faction_done` | `faction_key` | After DeI's supply pass for a faction (every faction, AI included). |
| `army_supply_set` | `cqi`, `{bundle, turn}` | After DeI applied a supply state bundle to one of the player's forces (turn passes, army selection, after a battle). |
| `pop_growth_done` | `region_key`, `{old, new, turn}` | After DeI's real population growth for a region. `old` and `new` are `{upper, middle, lower, foreign}` as lists of 4 numbers. |

A listener may call `D.on` / `D.off` while an event runs; a listener removed during the event isn't called any more.
An unknown event name raises an error at `D.on`. An error inside your function is caught, logged in `D.errors`, and
DeI's pass goes on.

## Supply reads
```lua
D.supply.region(region_key)        -- {stock, storage, owner} from DeI's Supply_Region_Table / Supply_Storage_Table
D.supply.tables()                  -- {region = copy of Supply_Region_Table, storage = copy of Supply_Storage_Table}
D.supply.faction(faction_key)      -- {kind = "civ" | "bar" | "nomadic", human = true/false}
D.supply.values()                  -- copy of DeI's global_supply_variables.supply_values_table
D.supply.treaties(faction_key)     -- {allies = {...}, enemies = {...}} from DeI's SupplyGetFactionTreaties
D.supply.army(cqi)                 -- {bundle, turn, state_text, region}, or nil
D.supply.armies()                  -- {[cqi] = {bundle, turn}} for every recorded force
D.supply.state_keys()              -- set of the bundle keys that count as a supply state
D.supply.preview(cqi_or_character) -- DeI's supply tooltip data for that general, on demand
D.supply.fleet_can_supply(cqi)     -- true / false: can the army's own ships feed it (DeI's Unit_Is_In_Army with supply_ship_list); nil if unknown
```
- **`army` / `armies`** record the last supply state bundle that DeI applied to each of the **player's** forces, in the
  player's supply passes, on army selection and after battles. The record is cleared at the player's turn-start
  pass, and a bundle DeI removes after a battle or when a fleet leaves port is forgotten. AI forces are not recorded.
  `state_text` and `region` come from a fresh preview.
- **`preview`** runs DeI's `Get_Current_Char_Supply_Info` and returns the fields it puts into DeI's `Supply_System_UI`
  (for example `Current_Char_Supply_State`, `Current_Char_Region_Name`, `Supply_Usage`, `Season`, `Region_Fertility`).
  Which fields are there depends on the force: fleets and armies at sea have fewer. DeI's own `Supply_System_UI` is
  restored afterwards, so its tooltip is not affected.

## Population reads
```lua
D.pop.region(region_key)           -- {upper, middle, lower, foreign}
D.pop.growth(region_key)           -- NEXT turn's growth, on demand (see below)
D.pop.last_growth(region_key)      -- {old, new, turn} of the last real growth, or nil
```
`D.pop.growth(region_key)` runs DeI's own `RegionPopGrowth` for that region with the result caught (nothing is set) and
the region's flags put back. It returns:
- `old`, `new`: the 4 classes now, and what DeI would set.
- `ui`: the numbers of DeI's growth tooltip (`UIRegionPopGrowth`). DeI's `UI_data_table` is restored afterwards.
- `total_growth`, `total_growth_percentage`, `minimum_growth`, `predicted_noble_growth_number`,
  `predicted_citizen_growth_number`, `predicted_poor_growth_number`, `predicted_foreign_growth_number`,
  `total_noble_growth`, `total_citizen_growth`, `total_poor_growth`, `total_foreign_growth`: copied from `ui`.
- `classes[1..4]` (upper, middle, lower, foreign), each with:
  - `factors`: a list of `{key, value}`, in this order: `base`, `food`, `majority_religion`, `technology`, `buildings`,
    `culture`, `public_order`, `taxation`, `faction_capital`, `province_capital`, `foreign_army`, `under_siege`,
    `looted`, `occupied`, `difficulty`. The last four aren't in DeI's tooltip: they are DeI's `population_modifier`
    values for the flags the region has.
  - `modifier`: the sum of the factors.
  - `used`: what DeI uses (-0.95 if the sum is -1 or less), and `clamped` (true in that case).
  - `divisor`, `old_pop`, `new_pop`, and `implied_modifier`: the modifier worked out from `old_pop` and `new_pop`, as a
    check. In game it matched `modifier` to float precision.

It returns `nil` if the region or DeI's functions aren't found.

## Other
```lua
D.find(name)   -- a DeI function or table by name (supply module, population module, then globals). Read only, please.
```

## Known dependencies on DeI's files
- **Population:** DeI keeps `region_table`, `region_flag`, `ENEMIES_PRESENT`, `SETTLEMENT_LOOTED`,
  `SETTLEMENT_OCCUPIED` and `growthDivisor` as locals in `population.lua`. The API reads them through DeI's
  `RegionPopGrowth`, by name. If DeI (or a mod that replaces `population.lua`) renames or moves one, the population
  reads return `nil` and `"population name not found"` is logged once in `D.errors`. It never raises an error.
  Example: with DeI Population & Supply UI's own `population.lua`, `growthDivisor` isn't found, so `divisor` and
  `implied_modifier` are `nil`. The rest works.
- **Supply:** the API wraps DeI's `SupplySystemStart`, `SupplyOnCharSelected`, `SupplyCharacterCompletedBattle` and
  `RegionPopGrowth`. Each original runs first with the same arguments, and its results and errors pass through
  unchanged. `D.status` says which of them were found.

## Rome II Lua pitfalls I hit
- `string.find` with a start position or the plain flag (`s:find(p, 1, true)`) breaks the game's whole script state:
  every value reads back as a function and timers stop. Use the two-argument form with an escaped pattern, or
  `s:sub(1, #x) == x`.
- `s:sub(-n)` with a negative start can give a different result in game than in plain Lua 5.1.
- Test every change in the game. A syntax check or a plain-Lua run isn't proof.

## Not in api_version 1
There are no modifiers (functions that change DeI's numbers) and no switchable bug fixes. If you need one, open an
issue and say what for. A modifier would be a gameplay change, so it would only run for submods that register one.

Multiplayer is not tested. Events run on every machine in the same order. A UI add-on must not change game state.
