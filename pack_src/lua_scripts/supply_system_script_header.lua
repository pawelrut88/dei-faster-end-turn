-- ========================================================================================================
--
-- Supply System Script Header
--
-- Load all the libraries needed for the supply scripts
--
-- ========================================================================================================


if not package.path:find(";data/script/_lib/?.lua") then
	package.path = package.path..";data/script/_lib/?.lua";
end

SCRIPTING = require "lua_scripts.EpisodicScripting";
LIB_BUILDINGS = require "script._lib.supply_system.supply_system_buildings";
LIB_EFFECTS = require "script._lib.supply_system.supply_system_effects";
LIB_REGIONS = require "script._lib.supply_system.supply_system_regions";
LIB_UNITS = require "script._lib.supply_system.supply_system_units";
LIB_VALUES = require "script._lib.supply_system.supply_system_values";
LIB_SETUP = require "script._lib.supply_system.supply_system_setup";
LIB_FUNCTIONS = require "script._lib.supply_system.supply_system_functions";
LIB_PRODUCTION = require "script._lib.supply_system.supply_system_production";
LIB_SUPPLY_UI = require "script._lib.supply_system.supply_system_UI_functions";
LIB_SUPPLY_EVENTS = require "script._lib.supply_system.supply_system_events";
require "DeI_utility_functions";

-- @@@@@@PAW_dei_supply_pop (end-turn speed submod): everything above is DeI's own header, unchanged.
-- The line below loads the speed module; it changes no DeI result. If the module is missing, nothing happens.
pcall(require, "lua_scripts.paw_dei_supply_pop")
