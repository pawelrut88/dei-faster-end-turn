# Changelog

Every version was compared in game against DeI without the mod (same saves, state turn by turn). Only identical
versions were kept.

## v0.3f (2026-12-29): pack md5 3CF40DE819170E5AB443441A0CBD9E9F
- Tested in game (Julii GC, DeI + 1.3.6 beta): 3 end turns, and 5 end turns with a reload, identical to DeI; a save
  played on without the mod and loaded with it again, identical to DeI; forced checks of the four fixes below.
- Fixes found in code reviews; DeI's results are not affected:
  - The supply wrappers put their state back also when DeI's function raises an error (the error is raised again
    unchanged). Before, an error could leave a stale state behind.
  - `army_supply_set` fires after the engine applied the bundle, so listeners see the new state.
  - A listener may call `D.off` (or `D.on`) during an event. Before, removing itself could skip the next listener or
    raise an error inside DeI's pass.
  - `D.supply.fleet_can_supply` returns `false` when the army's ships can't feed it (before: `nil`, like "unknown").

## v0.3e (2026-12-27): pack md5 2B2FD184D02667357675F46D1121E185
- Sets the engine's `fast_campaign_target` to 200 ms through `CliExecute`. It overrides a `fast_campaign_target` line in
  `user.script.txt`.

## v0.3d (2026-12-26)
- The first removal of every swept list is now a real engine call. In Rome II a removal always makes the game
  recalculate the force and its faction's economy, even when the force doesn't have the effect. v0.3c skipped all such
  calls, which changed one treasury by 67 on a late-campaign save. v0.3d is identical again.

## v0.3c (2026-12-25)
- The supply record is also saved (`paw_dsp_supb`), so the first end turn after a load is faster too.

## v0.3b (2026-12-25)
- The faction leader public-order skip from v0.3 is switched off. It changed one faction's food for two turns in
  Imperator Augustus.

## v0.3 (2026-12-25)
- Population: after a load, DeI's region effect rebuild removes only the effects a garrison really has. The record is
  saved (`paw_dsp_regb`).
- Public order: skipped DeI's removals of the faction leader effect from armies that can't have it (switched off again
  in v0.3b).

## v0.2 (2026-12-25)
- The Lua API for submods (`lua_scripts/paw_dei_api.lua`, api_version 1).

## v0.1 (2026-12-24)
- Supply: skips removals of supply effects that are known to be absent from a force.
