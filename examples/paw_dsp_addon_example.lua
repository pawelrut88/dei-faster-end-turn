-- Example add-on for the PAW_DEI API (api_version 1).
--
-- To use it: copy this file into your own pack as lua_scripts/paw_dsp_addon_NN.lua, with NN being the slot you claimed
-- in ADDON_SLOTS.md, and list @@@@@@PAW_dei_supply_pop.pack as a Required Item.
-- It only reads: it keeps a few numbers in the global table MY_DSP_ADDON, which a Lua console can show.
-- Status: syntax-checked only, NOT tested in game yet. Test your own add-on in game before you release it.

local D = PAW_DEI
if not D or D.api_version ~= 1 then return end   -- the speed pack isn't installed, or another API version

MY_DSP_ADDON = {status = "waiting for the campaign", growth = {}, armies = {}, supply_passes = 0}
local M = MY_DSP_ADDON
local OWNER = "my_dsp_addon"

-- Nothing above touches the game: this file runs before the campaign exists. Start here.
D.on("loaded", function()
  M.status = "loaded; API status: " .. tostring(D.status)
end, OWNER)

-- After DeI's real growth for a region: old and new are {upper, middle, lower, foreign}.
D.on("pop_growth_done", function(region_key, g)
  M.growth[region_key] = g
end, OWNER)

-- After DeI's supply pass for a faction (AI factions too). Here: count the passes and copy the player's army states.
D.on("supply_faction_done", function(faction_key)
  M.supply_passes = M.supply_passes + 1
  local f = D.supply.faction(faction_key)
  if f and f.human then
    M.armies = D.supply.armies()   -- {[cqi string] = {bundle, turn}}
  end
end, OWNER)

-- On demand (e.g. from a console or your own UI): the next turn's growth of one region, without changing anything.
function M.next_growth(region_key)
  local g = D.pop.growth(region_key)
  if not g then return nil end
  return g.old, g.new, g.total_growth_percentage
end
