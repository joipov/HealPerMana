-- Unit tests for the pure parts of Heal Per Mana.
--   luajit tests/run.lua
--   lua5.1 tests/run.lua
-- Files that create frames (UI.lua, Events.lua, Options.lua) are not loaded.

local root = (arg and arg[0] or "tests/run.lua"):match("^(.*)[/\\]tests[/\\]") or "."

issecretvalue = function() return false end
canaccessvalue = function() return true end
issecrettable = function() return false end
canaccesstable = function() return true end
C_Spell = {}
C_SpellBook = {}
C_TooltipInfo = {}
C_Timer = { After = function() end }
Enum = {
	SpellBookSpellBank = { Player = 0 },
	SpellBookItemType = { Spell = 0 },
	PowerType = { Mana = 0 },
}
TooltipUtil = nil
UnitClass = function() return "Priest", "PRIEST" end
UnitPower = function() return 2000 end

local ns = {}
local function load(file)
	local chunk, err = loadfile(root .. "/" .. file)
	assert(chunk, err)
	chunk("HealPerMana", ns)
end

load("Data.lua")
load("Locales/enUS.lua")
load("Secrets.lua")
load("Database.lua")
load("Profile.lua")
load("Parse.lua")
load("Recommender.lua")

local passed, failed = 0, 0

local function eq(actual, expected, label)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label or "value", tostring(expected), tostring(actual)), 2)
	end
end

local function near(actual, expected, label)
	if type(actual) ~= "number" or math.abs(actual - expected) > 0.01 then
		error(string.format("%s: expected %s, got %s", label or "value", tostring(expected), tostring(actual)), 2)
	end
end

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

-- Parse -----------------------------------------------------------------------

test("StripInline removes colors and textures", function()
	eq(ns.StripInline("|cffff0000Heal|r"), "Heal")
	eq(ns.StripInline("|TInterface\\Icons\\x:16|tFlash"), "Flash")
end)

test("ParseHealText range", function()
	local p = ns.ParseHealText("Heals a friendly target for 295 to 341.")
	eq(p.kind, "range")
	eq(p.min, 295)
	eq(p.max, 341)
	near(p.avg, 318)
end)

test("ParseHealText HoT", function()
	local p = ns.ParseHealText("Heals 45 over 15 sec.")
	eq(p.kind, "hot")
	eq(p.avg, 45)
	eq(p.duration, 15)
end)

test("ParseHealText absorb", function()
	local p = ns.ParseHealText("Absorbs 440 damage.")
	eq(p.kind, "absorb")
	eq(p.avg, 440)
	local q = ns.ParseHealText("Shields the target, absorbing 44 damage.")
	eq(q.kind, "absorb", "absorbing")
	eq(q.avg, 44)
end)

test("ParseHealText real Renew text", function()
	local p = ns.ParseHealText("Heals the target of 45 damage over 15 sec.")
	eq(p.kind, "hot")
	eq(p.avg, 45)
	eq(p.duration, 15)
end)

test("ParseHealText ignores thousands separators", function()
	local p = ns.ParseHealText("Heals a friendly target for 1,966 to 2,195.")
	eq(p.min, 1966, "min")
	eq(p.max, 2195, "max")
end)

test("ParseHealText single heal", function()
	local p = ns.ParseHealText("Heals a friendly target for 318.")
	eq(p.min, 318)
	eq(p.max, 318)
end)

test("ParseHealText Penance is three bolts", function()
	local p = ns.ParseHealText("Launches a volley of holy light at the target, causing 92 Holy damage to an enemy, or 425 healing to an ally, instantly and every 1 sec for 2 sec.")
	eq(p.kind, "range")
	eq(p.min, 1275)
	eq(p.max, 1275)
	eq(p.avg, 1275)
end)

test("ParseHealText Holy Nova uses the heal, not the damage", function()
	local p = ns.ParseHealText("Causes an explosion of holy light around the caster, causing 139 to 159 Holy damage to all enemy targets within 10 yards and healing all party members within 10 yards for 225 to 259.")
	eq(p.min, 225)
	eq(p.max, 259)
end)

test("ParseHealText direct heal plus trailing HoT", function()
	local p = ns.ParseHealText("Heals a friendly target for 965 to 1,077 and another 994 over 21 sec.")
	eq(p.min, 1959)
	eq(p.max, 2071)
	near(p.avg, (1959 + 2071) / 2)
end)

test("ParseHealText additional HoT is part of the cast", function()
	local p = ns.ParseHealText("Heals a friendly target for 799 to 883, an additional 805 over 15 sec, and increases the effectiveness of your Chain Heal casts directly on that target by 25%.")
	eq(p.min, 1604)
	eq(p.max, 1688)
end)

test("ParseHealText Holy Binding heals two targets", function()
	local p = ns.ParseHealText("Heal yourself and a friendly target for 295 to 353. This causes low threat.")
	eq(p.min, 590)
	eq(p.max, 706)
end)

test("ParseHealText Chain Heal adds the falloff", function()
	local p = ns.ParseHealText("Heals the friendly target for 245 to 281, then jumps to heal additional nearby targets. Each jump is 50% as effective as the previous target. Heals 3 total targets.")
	near(p.min, 245 * 1.75)
	near(p.max, 281 * 1.75)
end)

test("ParseHealText channel ticks over the stated duration", function()
	local p = ns.ParseHealText("Heals all nearby allies for 90 every 2 sec over 10 sec.")
	eq(p.min, 450)
	eq(p.max, 450)
end)

test("ParseHealText Mend Pet is the channel total", function()
	local p = ns.ParseHealText("Heals your pet 245 health every second while you focus. Lasts 5 sec.")
	eq(p.min, 1225)
	eq(p.max, 1225)
end)

test("ParseHealText absorb plus HoT", function()
	local p = ns.ParseHealText("Place a Holy ward on an ally for 30 sec. The next time this ally takes damage dropping their Health below 35%, they will gain a shield absorbing 155 damage and begin healing for 125 Health over 15 sec.")
	eq(p.min, 280)
	eq(p.max, 280)
end)

test("ParseHealText percent of health is not a flat heal", function()
	eq(ns.ParseHealText("Instantly heals the caster for 10% of their maximum health."), nil)
	eq(ns.ParseHealText("Heals a friendly target for an amount equal to the Paladin's maximum health and restores 550 of their mana."), nil)
end)

test("ParseHealText resurrection is not a living heal", function()
	eq(ns.ParseHealText("Returns the spirit to the body, restoring a dead target to life with 2200 health and 2800 mana."), nil)
end)

test("ParseHealText Prayer of Mending is every jump", function()
	local p = ns.ParseHealText("Places a spell on the target that heals them for 413 the next time they take damage. Jumps up to 5 times and lasts 30 sec after each jump.")
	eq(p.min, 2065)
	eq(p.max, 2065)
end)

test("ParseHealText shield wording absorbs the stated maximum", function()
	local p = ns.ParseHealText("Wraps an ally in a shield that lasts up to 30 sec., absorbing a maximum of 480 Physical or magical damage.")
	eq(p.kind, "absorb")
	eq(p.avg, 480)
end)

test("ParseHealText rejects empty", function()
	eq(ns.ParseHealText(""), nil)
	eq(ns.ParseHealText(nil), nil)
end)

test("ParseRankSubtext", function()
	eq(ns.ParseRankSubtext("Rank 3"), 3)
	eq(ns.ParseRankSubtext("|cffaaaaaaRank 10|r"), 10)
	eq(ns.ParseRankSubtext(""), nil)
end)

-- Secrets ---------------------------------------------------------------------

test("ReadableNumber and ReadableString", function()
	eq(ns.ReadableNumber(12), 12)
	eq(ns.ReadableNumber("12"), nil)
	eq(ns.ReadableString("Heal"), "Heal")
	eq(ns.ReadableString(""), nil)
end)

test("PlayerClassToken reads the class token", function()
	eq(ns.PlayerClassToken(), "PRIEST")
end)

test("Catalog ids are unique and class tagged", function()
	local classes = {
		PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true,
		WARLOCK = true, MAGE = true,
	}
	local seen = {}
	eq(#ns.CATALOG > 0, true, "catalog")
	for i = 1, #ns.CATALOG do
		local entry = ns.CATALOG[i]
		eq(type(entry.id), "number", "id")
		eq(classes[entry.class], true, entry.class)
		eq(seen[entry.id], nil, "duplicate")
		seen[entry.id] = true
		eq(ns.CATALOG_BY_ID[entry.id], entry, "by id")
	end
end)

-- Database --------------------------------------------------------------------

test("LoadDB fills defaults", function()
	local db = ns.LoadDB(nil)
	eq(db.sortKey, "hpm")
	eq(db.sortAsc, false)
	eq(db.showUnlearned, false)
	eq(db.showMinimapButton, true)
	eq(db.lockPosition, true, "lockPosition")
	eq(db.x, 0, "x")
	eq(db.y, 0, "y")
	eq(db.version, ns.DB_VERSION)
end)

test("LoadDB clamps offsets to whole pixels", function()
	local db = ns.LoadDB({ x = 9000, y = -12.6 })
	eq(db.x, 2000, "x")
	eq(db.y, -13, "y")
end)

test("LoadDB rejects bad sort keys", function()
	local db = ns.LoadDB({ sortKey = "fit" })
	eq(db.sortKey, "hpm")
end)

test("LoadDB migrates leftover planner keys", function()
	local db = ns.LoadDB({
		version = 1,
		sortKey = "hps",
		deficit = 800,
		showHUD = true,
	})
	eq(db.sortKey, "hpm")
	eq(db.deficit, nil)
	eq(db.showHUD, nil)
	eq(db.version, ns.DB_VERSION)
end)

-- HPM / sort ------------------------------------------------------------------

local flash4 = { id = 9474, name = "Flash Heal", rank = 4, castSec = 1.5, mana = 215, healAvg = 426 }
local heal3 = { id = 6063, name = "Heal", rank = 3, castSec = 3, mana = 305, healAvg = 643 }
local gh1 = { id = 2060, name = "Greater Heal", rank = 1, castSec = 3, mana = 370, healAvg = 956 }

test("HealPerMana is heal / mana", function()
	near(ns.HealPerMana(flash4), 426 / 215)
	near(ns.HealPerMana(heal3), 643 / 305)
	eq(ns.HealPerMana({ mana = 0, healAvg = 100 }), nil)
	eq(ns.HealPerMana({ healAvg = 100 }), nil)
	eq(ns.HealPerMana(nil), nil)
end)

test("SortSpellsBy HPM descending puts Greater Heal first", function()
	local list = { heal3, flash4, gh1 }
	ns.SortSpellsBy(list, "hpm", false)
	eq(list[1].id, 2060)
	eq(list[3].id, 9474)
end)

test("SortSpellsBy mana ascending", function()
	local list = { gh1, heal3, flash4 }
	ns.SortSpellsBy(list, "mana", true)
	eq(list[1].id, 9474)
	eq(list[3].id, 2060)
end)

test("SortSpellsBy puts a missing heal per mana last", function()
	local missing = { id = 1, name = "Lesser Heal", rank = 1 }
	local list = { missing, heal3, gh1 }
	ns.SortSpellsBy(list, "hpm", false)
	eq(list[1].id, 2060)
	eq(list[3].id, 1)
	ns.SortSpellsBy(list, "hpm", true)
	eq(list[3].id, 1)
end)

test("SortSpellsBy keeps a live cast of 0 and puts a missing cast last", function()
	local instant = { id = 139, name = "Renew", rank = 1, castSec = 0, mana = 30, healAvg = 45 }
	local missingCast = { id = 2054, name = "Heal", rank = 1, mana = 10, healAvg = 20 }
	local list = { heal3, missingCast, instant }
	ns.SortSpellsBy(list, "cast", true)
	eq(list[1].id, 139)
	eq(list[2].id, 6063)
	eq(list[3].id, 2054)
end)

test("MacroText is a mouseover macro", function()
	eq(ns.MacroText(heal3), "#showtooltip Heal(Rank 3)\n/cast [@mouseover] Heal(Rank 3); Heal(Rank 3)")
	eq(ns.MacroText({ name = "Renew", rank = 0 }), "#showtooltip Renew\n/cast [@mouseover] Renew; Renew")
end)

test("profile export roundtrips settings and position", function()
	ns.db = ns.LoadDB({ x = 40, y = -80, showUnlearned = true })
	local str = ns.ExportProfile()
	eq(str:sub(1, 16), "!JPV:HealPerMana", "prefix")
	ns.db = ns.LoadDB(nil)
	eq(ns.db.x, 0, "reset")
	eq(ns.ImportProfile(str), true, "import")
	eq(ns.db.x, 40, "x")
	eq(ns.db.y, -80, "y")
	eq(ns.db.showUnlearned, true, "showUnlearned")
end)

test("profile import rejects another addon", function()
	ns.db = ns.LoadDB(nil)
	eq(ns.ImportProfile("!JPV:GearStats!{x=40}"), nil, "other")
end)

if failed > 0 then
	print(string.format("%d passed, %d failed", passed, failed))
	os.exit(1)
end
print(string.format("%d passed", passed))
