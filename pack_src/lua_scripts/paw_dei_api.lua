-- @@@@@@PAW_dei_supply_pop: API for submods that want DeI's supply and population numbers without replacing DeI's
-- files. api_version 1. Guide: https://github.com/pawelrut88/dei-faster-end-turn/blob/main/API.md
--
-- Reads and previews call DeI's own functions and tables; events fire after DeI's work is done; nothing here changes a
-- DeI result unless a submod registers a modifier (none exist in api_version 1, see the end of API.md).
-- Loaded by lua_scripts/paw_dei_supply_pop.lua. The game interface wrapper there calls P.on_apply / P.on_remove.
--
-- Submods start from one of the reserved files lua_scripts/paw_dsp_addon_01.lua ... _20.lua (owners and how to claim
-- one: https://github.com/pawelrut88/dei-faster-end-turn/blob/main/ADDON_SLOTS.md); required once, when this file loads. An add-on must not
-- touch DeI at load time: start from D.on("loaded", fn).
-- Ids (cqi) are strings: Lua numbers are 32-bit floats in game.

local D = rawget(_G, "PAW_DEI")
if D then return D end
D = {api_version = 1, active = false, status = "loaded, waiting for the campaign", errors = {}, addons = {}}
PAW_DEI = D
local P = package.loaded["lua_scripts.paw_dei_supply_pop"] or rawget(_G, "PAW_DEI_SUPPLY_POP")

local function note_error(where, e)
  if #D.errors < 50 then D.errors[#D.errors + 1] = where .. ": " .. tostring(e) end
end

---------------------------------------------------------------------------------------------------------------------
-- events
local L = {}            -- name -> list of {fn, owner}
local KNOWN = {supply_faction_done = true, army_supply_set = true, pop_growth_done = true, loaded = true}
function D.on(name, fn, owner)
  if not KNOWN[name] then error("PAW_DEI.on: unknown event " .. tostring(name), 2) end
  if type(fn) ~= "function" then error("PAW_DEI.on: fn must be a function", 2) end
  local l = L[name]; if not l then l = {}; L[name] = l end
  l[#l + 1] = {fn = fn, owner = owner}
end
function D.off(name, fn)
  local l = L[name]; if not l then return end
  for i = #l, 1, -1 do if l[i].fn == fn then l[i].off = true; table.remove(l, i) end end
  if #l == 0 then L[name] = nil end
end
-- v0.3f: calls a copy of the list, so a listener may call D.on / D.off while the event runs; one removed during the
-- event is not called any more.
local function fire(name, a, b)
  local l = L[name]
  if not l then return end
  local snap = {}
  for i = 1, #l do snap[i] = l[i] end
  for i = 1, #snap do
    local e = snap[i]
    if not e.off then
      local ok, err = pcall(e.fn, a, b)
      if not ok then note_error(name .. " listener " .. tostring(e.owner or i), err) end
    end
  end
end
-- v0.3f: puts the wrapper's state back also when DeI's function raises an error, then raises it again unchanged
local function finish(restore, ok, ...)
  restore()
  if not ok then error((...), 0) end
  return ...
end

---------------------------------------------------------------------------------------------------------------------
-- finding DeI's functions and tables (they live in the supply module, the population module or _G)
local sup, pop, G
local function find(name)
  local v
  if sup then v = rawget(sup, name); if v ~= nil then return v end end
  if pop then v = rawget(pop, name); if v ~= nil then return v end end
  v = rawget(_G, name); if v ~= nil then return v end
  if G and G ~= _G then v = rawget(G, name); if v ~= nil then return v end end
  return nil
end
-- population.lua keeps region_table, region_flag and the flag indexes as file locals: read them as upvalues of
-- DeI's RegionPopGrowth (the original function; the index of each name is looked up once)
local UPV = {}
local function upv(name)
  local f = D._orig_rpg
  if not (f and debug and debug.getupvalue) then return nil end
  local i = UPV[name]
  if i then
    local n, v = debug.getupvalue(f, i)
    if n == name then return v end
  end
  for j = 1, 60 do
    local n, v = debug.getupvalue(f, j)
    if not n then break end
    if n == name then UPV[name] = j; return v end
  end
  return nil
end
-- Known dependency on DeI's population.lua: these names must stay locals used by RegionPopGrowth (or globals). If one
-- is missing, the population reads return nil and this is logged once (D.errors), never an error.
local missing_noted = {}
local function popval(name)
  local v = upv(name)
  if v == nil then v = find(name) end
  if v == nil and not missing_noted[name] then missing_noted[name] = true; note_error("population name not found", name) end
  return v
end
D.find = find   -- for submods that need a DeI name the API doesn't cover yet (read only, please)

local function copy(t, seen)
  if type(t) ~= "table" then return t end
  seen = seen or {}
  if seen[t] then return seen[t] end
  local c = {}; seen[t] = c
  for k, v in pairs(t) do c[k] = copy(v, seen) end
  return c
end

local function world() return D.gi and D.gi:model():world() end
local function char_of(x)
  if type(x) ~= "string" and type(x) ~= "number" then return x end   -- already a character
  local key = tostring(x)
  local fl = world():faction_list()
  for i = 0, fl:num_items() - 1 do
    local cl = fl:item_at(i):character_list()
    for j = 0, cl:num_items() - 1 do
      local c = cl:item_at(j)
      if tostring(c:cqi()) == key then return c end
    end
  end
  return nil
end
local function region_of(x)
  if type(x) ~= "string" then return x end
  local ok, r = pcall(function() return world():region_manager():region_by_key(x) end)
  return ok and r or nil
end

---------------------------------------------------------------------------------------------------------------------
-- army supply state: the last supply bundle DeI applied to a force in the player's passes. Same rule as the
-- DeI Population & Supply UI mod had in its copy of DeI's files (SupplyApplyArmyState / SupplyForgetArmyState, 2026-12):
-- recorded during the human faction's supply passes (turn start/end), army selection and after battles, cleared at
-- the human turn-start (consumption) pass, forgotten when DeI removes it after a battle or when a fleet leaves port.
-- STATE = the supply bundles DeI Population & Supply UI's window knows (its BUNDLE_LEVEL list, generated from DeI's effect
-- data; copied 2026-12-25 from that mod's popsupply_ui.lua).
local STATE = {}
for _, k in ipairs({
  "Allied_Supply", "Army_from_Fleet_Supply", "Baggage_Train_Summer", "Baggage_Train_Supply_Line_1",
  "Baggage_Train_Supply_Line_2", "Baggage_Train_Supply_Line_3", "Baggage_Train_Winter", "Bar_Baggage_Train",
  "Bar_Foraging_1", "Bar_Foraging_2", "Bar_Foraging_3", "Bar_Foraging_4", "Bar_Foraging_No_Supply",
  "Bar_Home_Foraging_1", "Bar_Home_Foraging_2", "Bar_Home_Foraging_3", "Bar_Home_Foraging_4",
  "Bar_Home_Foraging_No_Supply", "Bar_Home_Supply_allies_same", "Bar_Home_Supply_city_good",
  "Bar_Home_Supply_city_poor", "Bar_Home_Supply_land_good", "Bar_Home_Supply_land_poor",
  "Bar_Supply_close_to_own_city_enemy_region", "CIV_Naval_Resupply", "CIV_Naval_Resupply_2", "CIV_Navy_in_port",
  "Fleet_to_Army_Supply", "Foraging_1", "Foraging_2", "Foraging_3", "Foraging_4", "Foraging_No_Supply",
  "Home_Foraging_1", "Home_No_Supply", "Home_Supply", "Home_Supply_forced", "Naval_Resupply", "Naval_Resupply_2",
  "Navy_Supply_1", "Navy_Supply_2", "Navy_Supply_3", "Navy_Supply_4", "Navy_Supply_5", "Navy_Supply_6",
  "Navy_Supply_7", "Navy_Supply_8", "Navy_in_port", "No_Supply_Navy", "Nomads_Baggage_Train",
  "Nomads_Baggage_Train_Home", "Nomads_Baggage_Train_Summer", "Nomads_Baggage_Train_Winter", "Nomads_Foraging_1",
  "Nomads_Foraging_2", "Nomads_Foraging_3", "Nomads_Foraging_4", "Nomads_Home_Supply", "Nomads_Home_too_long",
  "Nomads_No_Supply", "Nomads_Supply_Cut_Summer", "Nomads_Supply_Cut_Winter", "Sea_Sickness", "Sea_Sickness_AI",
  "Sea_Sickness_Player", "Sea_Sickness_Player_Barb", "Sea_Sickness_Player_Barb_att", "Supply_Cut_Summer",
  "Supply_Cut_Winter", "Supply_Line_1", "Supply_Line_2", "Supply_Line_3", "Supply_Line_4",
  "Supply_Line_home_region_siege", "Supply_Line_local", "Trade_Port_Supply", "Transport_from_Fleet_Supply",
  "Sea_sickness_AI"}) do STATE[k] = true end
local NAVAL = {"Naval_Resupply", "Naval_Resupply_2", "CIV_Naval_Resupply_2", "CIV_Naval_Resupply"}

local army = {}          -- cqi string -> {bundle =, turn =}
local recording = false
local forgetting = nil   -- list of bundles whose removal forgets the state (after a battle)
local function turn_now() local ok, t = pcall(function() return D.gi:model():turn_number() end); return ok and t or nil end

-- called by paw_dei_supply_pop.lua's game interface wrapper (every apply/remove to a character's force)
local function on_apply(b, cqi)
  if recording and STATE[b] then
    local k = tostring(cqi)
    local s = {bundle = b, turn = turn_now()}
    army[k] = s
    if L.army_supply_set then fire("army_supply_set", k, copy(s)) end
  end
end
local function on_remove(b, cqi)
  if forgetting then
    local k = tostring(cqi)
    local s = army[k]
    if s and s.bundle == b then
      for _, x in ipairs(forgetting) do if x == b then army[k] = nil; return end end
    end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- reads
D.supply, D.pop = {}, {}

function D.supply.state_keys() return copy(STATE) end

function D.supply.region(region_key)
  local rt, st = find("Supply_Region_Table"), find("Supply_Storage_Table")
  if not (rt and st) then return nil end
  local r = region_of(region_key)
  local owner
  if r then pcall(function() owner = r:owning_faction():name() end) end
  return {stock = rt[region_key], storage = st[region_key], owner = owner}
end

-- what DeI last applied to this force in the player's passes, plus DeI's state text now (from the preview)
function D.supply.army(cqi)
  local k = tostring(cqi)
  local s = army[k]
  local out = s and copy(s) or {}
  local pv = D.supply.preview(k)
  if pv then out.state_text = pv.Current_Char_Supply_State; out.region = pv.Current_Char_Region_Name end
  if not s and not pv then return nil end
  return out
end
function D.supply.armies() return copy(army) end

-- DeI's supply tooltip data for any general, on demand. DeI's own Supply_System_UI is restored afterwards, so its
-- tooltip shows what it showed before. Fields absent for a force type stay absent (fleets, armies at sea).
function D.supply.preview(cqi_or_char)
  local ui, f = find("Supply_System_UI"), find("Get_Current_Char_Supply_Info")
  if not (ui and f) then return nil end
  local ok_c, ch = pcall(char_of, cqi_or_char)
  if not (ok_c and ch) then return nil end
  local saved = {}
  for k, v in pairs(ui) do saved[k] = v end
  for k in pairs(ui) do ui[k] = nil end
  local ok, e = pcall(f, ch)
  local info = {}
  for k, v in pairs(ui) do info[k] = v end
  for k in pairs(ui) do ui[k] = nil end
  for k, v in pairs(saved) do ui[k] = v end
  if not ok then note_error("supply.preview", e); return nil end
  return info
end

function D.supply.faction(faction_key)
  local f
  pcall(function() f = world():faction_by_key(faction_key) end)
  if not f then return nil end
  local kind = "bar"
  local nom, civ = find("SupplyFactionisNOMADIC"), find("SupplyFactionisCIV")
  if nom and nom(f:name(), f:subculture()) then kind = "nomadic" elseif civ and civ(f:culture()) then kind = "civ" end
  return {kind = kind, human = f:is_human()}
end

function D.supply.values()
  local g = find("global_supply_variables")
  return g and copy(g.supply_values_table) or nil
end

-- can this army's own ships feed it (DeI: Unit_Is_In_Army(char, supply_ship_list), as civ_fleet_to_army_supply checks)
function D.supply.fleet_can_supply(cqi_or_char)
  local f, list = find("Unit_Is_In_Army"), find("supply_ship_list")
  local ch = char_of(cqi_or_char)
  if not (f and list and ch) then return nil end
  local ok, r = pcall(f, ch, list)
  if not ok then return nil end
  return r and true or false   -- v0.3f: false (cannot supply) is no longer turned into nil (unknown)
end

-- DeI's allied and enemy faction keys for a faction (SupplyGetFactionTreaties)
function D.supply.treaties(faction_key)
  local f, fac = find("SupplyGetFactionTreaties"), nil
  pcall(function() fac = world():faction_by_key(faction_key) end)
  if not (f and fac) then return nil end
  local ok, allies, enemies = pcall(f, fac:treaty_details())
  if not ok then note_error("supply.treaties", allies); return nil end
  return {allies = copy(allies), enemies = copy(enemies)}
end

function D.supply.tables()
  return {region = copy(find("Supply_Region_Table")), storage = copy(find("Supply_Storage_Table"))}
end

function D.pop.region(region_key)
  local rt = popval("region_table")
  local p = type(rt) == "table" and rt[region_key]
  if not p then return nil end
  return {upper = p[1], middle = p[2], lower = p[3], foreign = p[4]}
end

-- NEXT turn's growth for a region, on demand: DeI's own RegionPopGrowth runs with SetRegionPop caught and the
-- region's flags put back, so nothing in the game changes. new = what DeI would set; old = now.
-- ui = DeI's growth tooltip numbers (UIRegionPopGrowth into UI_data_table, restored afterwards).
-- factors = per class, in the order DeI Population & Supply UI uses; foreign_army, looted, occupied and difficulty are DeI's
-- population_modifier values for the flags RegionPopGrowth found (they are not in DeI's tooltip).
local FACTORS = {
  {"base", "base_growth"}, {"food", "food"}, {"majority_religion", "majority_religion"},
  {"technology", "technology"}, {"buildings", "buidlings"}, {"culture", "culture_bonuses"},
  {"public_order", "public_order"}, {"taxation", "taxation"}, {"faction_capital", "faction_capital"},
  {"province_capital", "province_capital"}, {"foreign_army"}, {"under_siege", "under_siege"}, {"looted"},
  {"occupied"}, {"difficulty"}}
local UI_FIELDS = {"total_growth", "total_growth_percentage", "minimum_growth",
  "predicted_noble_growth_number", "predicted_citizen_growth_number", "predicted_poor_growth_number",
  "predicted_foreign_growth_number", "total_noble_growth", "total_citizen_growth", "total_poor_growth",
  "total_foreign_growth"}

local function ui_growth(region)
  local udt, f, uip = find("UI_data_table"), find("UIRegionPopGrowth"), find("UIPopulation")
  if not (udt and f and uip and uip[region:name()]) then return nil end
  local saved = {}
  for k, v in pairs(udt) do saved[k] = v end
  udt.curr_region = region
  local ok, e = pcall(f)
  local out = {}
  if ok then for k, v in pairs(udt) do if k ~= "curr_region" then out[k] = copy(v) end end end
  for k in pairs(udt) do udt[k] = nil end
  for k, v in pairs(saved) do udt[k] = v end
  if not ok then note_error("pop.growth ui", e); return nil end
  return out
end

function D.pop.growth(region_key)
  local region = region_of(region_key)
  local real_rpg = D._orig_rpg
  local rflag, rtab = popval("region_flag"), popval("region_table")
  if not (region and real_rpg and type(rflag) == "table" and type(rtab) == "table" and rtab[region_key]) then return nil end
  local flags = rflag[region_key]
  local saved_flags = {}
  if flags then for k, v in pairs(flags) do saved_flags[k] = v end end
  local found = {}
  for k, v in pairs(saved_flags) do found[k] = v end
  local old = {rtab[region_key][1], rtab[region_key][2], rtab[region_key][3], rtab[region_key][4]}
  local captured
  local o_set = rawget(pop, "SetRegionPop")
  rawset(pop, "SetRegionPop", function(name, a, b, c, d) if name == region_key then captured = {a, b, c, d} end end)
  local ok, e = pcall(real_rpg, region)
  rawset(pop, "SetRegionPop", o_set)
  if flags then
    for k in pairs(flags) do flags[k] = nil end
    for k, v in pairs(saved_flags) do flags[k] = v end
  end
  if not ok then note_error("pop.growth", e); return nil end
  local out = {old = old, new = captured, ui = ui_growth(region)}
  -- factors per class
  local pm = find("population_modifier")
  local EP, SL, SO = popval("ENEMIES_PRESENT"), popval("SETTLEMENT_LOOTED"), popval("SETTLEMENT_OCCUPIED")
  if out.ui and pm then
    local human, mp = false, false
    pcall(function() human = region:owning_faction():is_human() end)
    local CUI = rawget(_G, "CampaignUI")
    pcall(function() mp = CUI and CUI.IsMultiplayer() end)
    local diff
    pcall(function() diff = D.gi:model():difficulty_level() end)
    local classes = {}
    for i = 1, 4 do
      local fac, sum = {}, 0
      for _, fdef in ipairs(FACTORS) do
        local v = 0
        if fdef[2] then
          local t = out.ui[fdef[2]]; v = (type(t) == "table" and t[i]) or 0
        elseif fdef[1] == "foreign_army" then
          if EP and found[EP] == true then v = pm["foreign_army_growth_modifier"][i] end
        elseif fdef[1] == "looted" then
          if SL and found[SL] == true then v = pm["looted_growth_modifier"][i] end
        elseif fdef[1] == "occupied" then
          if SO and found[SO] == true then v = pm["occupied_growth_modifier"][i] end
        elseif fdef[1] == "difficulty" then
          if human and not mp and diff then v = pm["difficulty_growth_modifier"][diff + 4] or 0 end
        end
        fac[#fac + 1] = {key = fdef[1], value = v}
        sum = sum + v
      end
      local divisor = popval("growthDivisor")
      local used = sum <= -1 and -0.95 or sum
      -- check against DeI's own result: the modifier RegionPopGrowth really used, from old and new (no settlers case)
      local implied
      if captured and divisor and old[i] and old[i] > 1 then implied = (captured[i] / old[i] - 1) * divisor end
      classes[i] = {factors = fac, modifier = sum, used = used, clamped = sum <= -1, divisor = divisor,
        new_pop = captured and captured[i], old_pop = old[i], implied_modifier = implied}
    end
    out.classes = classes
  end
  for _, k in ipairs(UI_FIELDS) do if out.ui then out[k] = out.ui[k] end end
  return out
end

local last = {}           -- region key -> {old = {4}, new = {4}, turn}
function D.pop.last_growth(region_key) return copy(last[region_key]) end

---------------------------------------------------------------------------------------------------------------------
-- install: wrap DeI's pass functions (results unchanged: the original runs first with the same arguments and its
-- return values and errors pass through)
local function install()
  if D.active then return true end
  local ES = package.loaded["lua_scripts.EpisodicScripting"]
  D.gi = ES and ES.game_interface
  sup = package.loaded["lua_scripts.supply_system"]
  pop = package.loaded["lua_scripts.population"]
  local smt = type(sup) == "table" and getmetatable(sup)
  G = smt and type(smt.__index) == "table" and smt.__index or _G
  if not (D.gi and type(sup) == "table") then D.status = "not active: DeI supply not found"; return false end
  P = P or package.loaded["lua_scripts.paw_dei_supply_pop"]
  if not (P and P.active) then D.status = "not active: waiting for the speed module's interface wrapper"; return false end
  P.on_apply, P.on_remove = on_apply, on_remove

  local o_start = rawget(sup, "SupplySystemStart")
  if o_start then
    sup.SupplySystemStart = function(context, consumption, production)
      local human = false
      pcall(function() human = context:faction():is_human() end)
      if human and consumption then army = {} end
      local prev = recording
      recording = human
      local function done(ok, ...)
        recording = prev
        if not ok then error((...), 0) end
        if L.supply_faction_done then
          local okn, n = pcall(function() return context:faction():name() end)
          if okn then fire("supply_faction_done", n) end
        end
        return ...
      end
      return done(pcall(o_start, context, consumption, production))
    end
  end
  local o_sel = rawget(sup, "SupplyOnCharSelected")
  if o_sel then
    sup.SupplyOnCharSelected = function(context, ...)
      local human = false
      pcall(function() human = context:character():faction():is_human() end)
      local prev = recording
      recording = human
      return finish(function() recording = prev end, pcall(o_sel, context, ...))
    end
  end
  local o_bat = rawget(sup, "SupplyCharacterCompletedBattle")
  if o_bat then
    sup.SupplyCharacterCompletedBattle = function(context, ...)
      local human = false
      pcall(function() human = context:character():faction():is_human() end)
      local prev, prevf = recording, forgetting
      recording = human
      forgetting = human and find("attrition_effects") or nil
      return finish(function() recording, forgetting = prev, prevf end, pcall(o_bat, context, ...))
    end
  end
  local o_rpg = pop and rawget(pop, "RegionPopGrowth")
  if o_rpg then
    D._orig_rpg = o_rpg
    pop.RegionPopGrowth = function(region, ...)
      local key, rt, before
      pcall(function()
        key = region:name(); rt = popval("region_table")
        local p = type(rt) == "table" and rt[key]; if p then before = {p[1], p[2], p[3], p[4]} end
      end)
      local function done(...)
        if before then
          local p = rt[key]
          local rec = {old = before, new = p and {p[1], p[2], p[3], p[4]}, turn = turn_now()}
          last[key] = rec
          if L.pop_growth_done then fire("pop_growth_done", key, copy(rec)) end
        end
        return ...
      end
      return done(o_rpg(region, ...))
    end
  end
  D.active = true
  D.status = "active: api " .. D.api_version .. "; start " .. tostring(o_start ~= nil) .. " select " ..
    tostring(o_sel ~= nil) .. " battle " .. tostring(o_bat ~= nil) .. " growth " .. tostring(o_rpg ~= nil) ..
    "; addons " .. #D.addons
  return true
end
D.install = install

---------------------------------------------------------------------------------------------------------------------
-- events from the game, add-ons
local ok_es, scripting = pcall(require, "lua_scripts.EpisodicScripting")
if ok_es and scripting and scripting.AddEventCallBack then
  local fired_loaded = false
  local function try()
    if not D.active then pcall(install) end
  end
  local function ready()
    try()
    if D.active and not fired_loaded then fired_loaded = true; fire("loaded") end
  end
  scripting.AddEventCallBack("WorldCreated", try)
  scripting.AddEventCallBack("UICreated", ready)
  scripting.AddEventCallBack("FirstTickAfterWorldCreated", ready)
  -- a fleet leaving port: DeI removes the naval resupply bundles (its handler is local); forget them here too
  scripting.AddEventCallBack("CharacterLeavesGarrison", function(context)
    local ok, e = pcall(function()
      local ch = context:character()
      if not ch:faction():is_human() or not ch:has_military_force() then return end
      local navy = find("char_is_general_with_navy")
      if navy and not navy(ch) then return end
      local k = tostring(ch:cqi())
      local s = army[k]
      if s then for _, b in ipairs(NAVAL) do if s.bundle == b then army[k] = nil; return end end end
    end)
    if not ok then note_error("CharacterLeavesGarrison", e) end
  end)
else
  D.status = "not active: EpisodicScripting not found"
end

for i = 1, 20 do
  local name = string.format("lua_scripts.paw_dsp_addon_%02d", i)
  local ok, e = pcall(require, name)
  if ok then
    D.addons[#D.addons + 1] = name
  elseif not tostring(e):match("not found") then   -- the game's string.find with plain=true is unreliable
    note_error("addon " .. name, e)
  end
end

return D
