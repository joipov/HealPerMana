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
-- One tree. 1 and 2 are in the first row, 3 and 4 in the second. 4 needs 3 filled.
local ranks = { 1, 0, 0, 0 }
local maxRanks = { 5, 5, 1, 1 }
local rows = { 0, 0, 600, 600 }
local talentText = {
	[11] = function(r) return "Increases the amount healed by your Renew spell by " .. 5 * r .. "%." end,
	[12] = function(r) return "Reduces the mana cost of your Smite, Holy Fire, and instant cast spells by " .. 2 * r .. "%." end,
	[13] = function(r) return "Increases your spell healing by up to " .. 5 * r .. "% of your total Spirit." end,
	[14] = function() return "Increases your maximum mana by 5%." end,
}
C_ClassTalents = { GetActiveConfigID = function() return 7 end }
C_Traits = {
	GetConfigInfo = function() return { treeIDs = { 70 } } end,
	GetGroupDisplayInfoByTreeID = function() return { { groupID = 900, displayName = "Holy", orderIndex = 1 } } end,
	GetTreeNodes = function() return { 1, 2, 3, 4 } end,
	GetNodeInfo = function(_, id)
		return {
			entryIDs = { id + 10 }, ranksPurchased = ranks[id], maxRanks = maxRanks[id], isVisible = true,
			posX = 600 * id, posY = rows[id], groupIDs = { 5, 900 }, conditionIDs = {},
			visibleEdges = id == 3 and { { targetNode = 4, type = 3 } } or {},
		}
	end,
	ConfigHasStagedChanges = function() return false end,
	GetTraitDescription = function(entryID, rank) return talentText[entryID](rank) end,
	GetEntryInfo = function(_, entryID) return { definitionID = entryID } end,
	GetDefinitionInfo = function(id) return { overrideName = "Talent " .. id } end,
}
C_Timer = { After = function() end }
Enum = {
	SpellBookSpellBank = { Player = 0 },
	SpellBookItemType = { Spell = 0 },
	PowerType = { Mana = 0 },
	TraitEdgeType = { SufficientForAvailability = 2, RequiredForAvailability = 3 },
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
load("Talents.lua")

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
	end
end)

-- Database --------------------------------------------------------------------

test("LoadDB replaces an anchor point the client does not know", function()
	local db = ns.LoadDB({ version = ns.DB_VERSION, point = "NOWHERE", relPoint = "TOPLEFT" })
	eq(db.point, "CENTER")
	eq(db.relPoint, "TOPLEFT")
end)

test("LoadDB fills defaults", function()
	local db = ns.LoadDB(nil)
	eq(db.sortKey, "hpm")
	eq(db.sortAsc, false)
	eq(db.showUnlearned, false)
	eq(db.showMinimapButton, true)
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
		lockPosition = true,
	})
	eq(db.sortKey, "hpm")
	eq(db.deficit, nil)
	eq(db.showHUD, nil)
	eq(db.lockPosition, nil)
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

test("profile import reads data and never runs code", function()
	ns.db = ns.LoadDB(nil)
	local head = "!JPV:HealPerMana!"
	for _, payload in ipairs({
		"{[\"x\"]=(function() return 1 end)()}",
		"{[\"x\"]=(\"y\"):rep(9)}",
		"{[\"x\"]=1}, 2",
		"{[\"x\"]=1",
		"{[\"x\"]=\"open}",
		"{[\"x\"]=nan}",
		"",
	}) do
		eq(ns.ImportProfile(head .. payload), nil, payload)
	end

	local text = "quote \" slash \\ line\nreturn\r zero\0" .. "1 {[]=,}"
	local before, seen = ns.LoadDB, nil
	ns.LoadDB = function(data)
		seen = data
		return data
	end
	ns.db = { text = text, small = -0.00001, [3] = { on = true, off = false, empty = {} } }
	local ok = ns.ImportProfile(ns.ExportProfile())
	ns.LoadDB = before
	eq(ok, true, "import")
	eq(seen.text, text, "text")
	eq(seen.small, -0.00001, "small")
	eq(seen[3].on, true, "on")
	eq(seen[3].off, false, "off")
	eq(next(seen[3].empty), nil, "empty")
end)

-- Talents ---------------------------------------------------------------------

local renew = { id = 139, name = "Renew", kind = "hot", castSec = 0, mana = 100, healMin = 210, healMax = 210, healAvg = 210 }
local lesser = { id = 2050, name = "Lesser Heal", kind = "range", castSec = 2, mana = 100, healMin = 90, healMax = 110, healAvg = 100 }
local shield = { id = 17, name = "Power Word: Shield", kind = "absorb", castSec = 0, mana = 100, healMin = 100, healMax = 100, healAvg = 100 }
local penance = { id = 402174, name = "Penance", kind = "range", castSec = 0, channel = true, mana = 100, healMin = 100, healMax = 100, healAvg = 100 }

local function preview(text)
	local effects, partial = ns.ParseTalentText(text)
	local out = ns.ApplyTalentChanges({ renew, lesser, shield, penance }, { { old = {}, new = effects } })
	return out, partial, #effects
end

test("talent text: all heals, absorbs excluded", function()
	local out, partial = preview("Increases the amount healed by your spells by 2%.")
	near(out[1].healAvg, 214.2)
	near(out[2].healAvg, 102)
	eq(out[3].healAvg, 100, "shield")
	eq(partial, false)
end)

test("talent text: named spells only, Heal is not Lesser Heal", function()
	local out = preview("Reduces the Mana cost of your Heal, Greater Heal, Penance, and Prayer of Mending spells by 15%.")
	eq(out[1].mana, 100, "renew")
	eq(out[2].mana, 100, "lesser")
	eq(out[4].mana, 85, "penance")
	eq(preview("Reduces the Mana cost of your Healing Wave and Lesser Heal ability by 5%.")[2].mana, 95, "ability")
end)

test("talent text: instant casts, not channels", function()
	local out = preview("Reduces the mana cost of your Smite, Holy Fire, and instant cast spells by 10%.")
	eq(out[1].mana, 90, "renew")
	eq(out[2].mana, 100, "lesser")
	eq(out[3].mana, 90, "shield")
	eq(out[4].mana, 100, "penance")
	eq(preview("Reduces the Mana cost of all instant cast spells and abilities by 10%.")[1].mana, 90, "all instant")
	near(preview("Increases the damage and healing of your instant cast spells by 5%.")[1].healAvg, 220.5)
end)

test("talent text: absorb, periodic, effect wording", function()
	local out = preview("Increases the damage absorbed by your Power Word: Shield by 20%.")
	near(out[3].healAvg, 120)
	eq(out[1].healAvg, 210)
	out = preview("Increases the periodic damage and healing done by your spells and abilities by 1%.")
	near(out[1].healAvg, 212.1)
	eq(out[2].healAvg, 100)
	near(preview("Increases the effect of all healing spells by 10%.")[2].healAvg, 110)
end)

test("talent text: each number keeps its own verb and target", function()
	local out = preview("Reduces the cast time of your Smite spell by 0.1 sec and the Mana cost of your Renew spell by 50%.")
	eq(out[1].mana, 50)
	out = preview("Increases the amount healed by your Renew spell by 10% and reduces the mana cost of your Renew spell by 20%.")
	near(out[1].healAvg, 231)
	eq(out[1].mana, 80)
end)

test("talent text: its mana cost is the spell named before", function()
	local out, partial = preview("Reduces the cooldown on your Power Word: Shield spell by 4 sec and reduces its mana cost by 60%.")
	eq(out[3].mana, 40, "shield")
	near(ns.HealPerMana(out[3]) / out[3].baseHPM, 2.5, "hpm")
	eq(out[1].mana, 100, "renew")
	eq(partial, false)
	out = preview("Reduces the casting time of your Lesser Heal and Heal spells by 0.5 sec and the Mana cost by 40%.")
	eq(out[2].mana, 60, "lesser")
	eq(out[3].mana, 100, "other")
	local _, unclear, count = preview("Reduces its mana cost by 60%.")
	eq(count, 0, "nothing named")
	eq(unclear, true)
end)

test("talent text: conditional and scaling bonuses are reported, not applied", function()
	local texts = {
		"When activated, reduces the Mana cost of your next spell by 100% and increases its critical effect chance by 25%.",
		"Increases your spell healing by up to 25% of your total Spirit and your spell damage by up to 8% of your total Spirit.",
		"Increases the initial healing of Regrowth by 5% when cast on a target affected by your Rejuvenation.",
		"Increases the critical strike healing bonus of your Holy spells by 10%.",
	}
	for i = 1, #texts do
		local _, partial, count = preview(texts[i])
		eq(count, 0, "effects " .. i)
		eq(partial, true, "partial " .. i)
	end
	local _, partial = preview("Increases your maximum health by 10%.")
	eq(partial, false, "health")
end)

local function add(node, times)
	for _ = 1, times do
		eq(ns.AddTalent(node), true, "add " .. node.id)
	end
end

test("simulated build scales from the applied rank and names skipped talents", function()
	local nodes = ns.GetTalentTree().nodes
	eq(ns.PreviewSpells({ renew }), nil, "own build")
	add(nodes[1], 2)
	add(nodes[2], 5)
	add(nodes[3], 1)
	local out, skipped = ns.PreviewSpells({ renew })
	near(out[1].healAvg, 210 * 1.15 / 1.05)
	eq(out[1].mana, 90)
	near(out[1].baseHPM, 2.1)
	eq(table.concat(skipped, ","), "Talent 13")
	eq(renew.mana, 100, "own list untouched")
	ns.ClearTalents()
	near(ns.PreviewSpells({ renew })[1].healAvg, 200, "cleared")
	ns.ResetTalents()
	eq(ns.PreviewSpells({ renew }), nil, "reset")
end)

test("rows, prerequisites, and ranks limit the points", function()
	local nodes = ns.GetTalentTree().nodes
	eq(ns.AddTalent(nodes[3]), false, "row closed")
	add(nodes[1], 4)
	eq(ns.AddTalent(nodes[1]), false, "full")
	eq(ns.AddTalent(nodes[4]), false, "prerequisite")
	add(nodes[3], 1)
	add(nodes[4], 1)
	eq(ns.RemoveTalent(nodes[3]), false, "needed by 4")
	eq(ns.RemoveTalent(nodes[1]), false, "needed by the row")
	eq(ns.TalentPoints(900), 7)
	eq(ns.RemoveTalent(nodes[4]), true)
	eq(ns.RemoveTalent(nodes[3]), true)
	eq(ns.RemoveTalent(nodes[1]), true)
	ns.ResetTalents()
end)

test("rows come from positions, with stray units and an extra zero", function()
	local saved = rows
	rows = { 1000, 1004, 1600, 22000 }
	ns.InvalidateTalents()
	local nodes = ns.GetTalentTree().nodes
	eq(nodes[1].row, 0)
	eq(nodes[2].row, 0, "a few units off")
	eq(nodes[3].row, 1)
	eq(nodes[4].row, 2, "extra zero")
	eq(nodes[4].gate, 10)
	eq(nodes[3].col - nodes[1].col, 2)
	rows = saved
	ns.InvalidateTalents()
	ns.GetTalentTree()
end)

test("a row stays closed one point short", function()
	local nodes = ns.GetTalentTree().nodes
	add(nodes[1], 3)
	eq(ns.TalentPoints(900), 4)
	eq(ns.AddTalent(nodes[3]), false, "4 points")
	add(nodes[2], 1)
	eq(ns.AddTalent(nodes[3]), true, "5 points")
	ns.ResetTalents()
end)

test("simulating starts with a point or an empty tree and ends on reset", function()
	local nodes = ns.GetTalentTree().nodes
	eq(ns.IsSimulating(), false)
	eq(ns.AddTalent(nodes[3]), false)
	eq(ns.IsSimulating(), false, "refused click")
	add(nodes[1], 1)
	eq(ns.IsSimulating(), true, "point")
	ns.ResetTalents()
	eq(ns.IsSimulating(), false, "reset")
	ns.ClearTalents()
	eq(ns.IsSimulating(), true, "empty tree")
	ns.InvalidateTalents()
	ns.GetTalentTree()
	eq(ns.TalentPoints(), 0, "kept on refresh")
	ns.ResetTalents()
end)

test("a refresh keeps a simulated build and follows an untouched one", function()
	ranks[1] = 2
	ns.InvalidateTalents()
	local node = ns.GetTalentTree().nodes[1]
	eq((ns.TalentState(node)), 2, "follows")
	add(node, 1)
	ranks[1] = 1
	ns.InvalidateTalents()
	node = ns.GetTalentTree().nodes[1]
	eq((ns.TalentState(node)), 3, "kept")
	eq(node.applied, 1)
	ns.ResetTalents()
end)

test("IsChannel", function()
	eq(ns.IsChannel("Channeled Heals all nearby allies"), true)
	eq(ns.IsChannel("425 healing to an ally, instantly and every 1 sec for 2 sec."), true)
	eq(ns.IsChannel("Heals the target of 45 damage over 15 sec."), false)
end)

if failed > 0 then
	print(string.format("%d passed, %d failed", passed, failed))
	os.exit(1)
end
print(string.format("%d passed", passed))
