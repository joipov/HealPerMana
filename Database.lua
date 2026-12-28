local _, ns = ...

-- Saved variables: defaults, one-time migrations, load-time validation.
-- Plain Lua so tests/run.lua can exercise it without a client.

local DB_VERSION = 6
local MINIMAP_POS = 160

local POINTS = {
	CENTER = true,
	LEFT = true,
	RIGHT = true,
	TOP = true,
	BOTTOM = true,
	TOPLEFT = true,
	TOPRIGHT = true,
	BOTTOMLEFT = true,
	BOTTOMRIGHT = true,
}

-- Scalars only. Tables are built fresh in EnsureTables.
local defaults = {
	enabled = true,
	showMinimapButton = true,
	showUnlearned = false,
	showTalents = true,
	debug = false,
	sortKey = "hpm",
	sortAsc = false,
	point = "CENTER",
	relPoint = "CENTER",
	x = 0,
	y = 0,
}

local allowedSort = {
	name = true,
	rank = true,
	cast = true,
	mana = true,
	heal = true,
	hpm = true,
}

local function ClampNumber(value, lo, hi, fallback)
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	if value < lo then
		return lo
	end
	if value > hi then
		return hi
	end
	return value
end

local function EnsureTables(db)
	if type(db.minimapIcon) ~= "table" then
		db.minimapIcon = {}
	end
	db.minimapIcon.minimapPos = ClampNumber(db.minimapIcon.minimapPos, 0, 360, MINIMAP_POS)
end

local function CopyDefaults(db)
	for key, value in pairs(defaults) do
		if type(db[key]) ~= type(value) then
			db[key] = value
		end
	end
	EnsureTables(db)
end

local function Validate(db)
	if not allowedSort[db.sortKey] then
		db.sortKey = defaults.sortKey
	end
	db.x = math.floor(ClampNumber(db.x, -2000, 2000, 0) + 0.5)
	db.y = math.floor(ClampNumber(db.y, -2000, 2000, 0) + 0.5)
	if not POINTS[db.point] then
		db.point = defaults.point
	end
	if not POINTS[db.relPoint] then
		db.relPoint = defaults.relPoint
	end
end

local leftover = {
	"showHUD", "includeHoT", "includeAoE", "includeAbsorb", "usePlayerMana",
	"deficit", "windowSec", "manaBudget", "goal", "filter",
	"hudPoint", "hudRelPoint", "hudX", "hudY",
	"lastCustomDeficit", "lastCustomWindow",
}

local function MigrateDB(db)
	local version = type(db.version) == "number" and db.version or 0
	if version < 2 then
		if db.sortKey == "fit" or db.sortKey == "hps" then
			db.sortKey = "hpm"
			db.sortAsc = false
		end
		for i = 1, #leftover do
			db[leftover[i]] = nil
		end
	end
	if version < 3 then
		-- The button starts on. Existing saves did not have the key.
		db.showMinimapButton = true
	end
	if version < 4 then
		-- The built-in button kept its own angle. LibDBIcon's table holds it now.
		if type(db.minimapIcon) ~= "table" then
			db.minimapIcon = {}
		end
		if type(db.minimapIcon.minimapPos) ~= "number" and type(db.minimapAngle) == "number" then
			db.minimapIcon.minimapPos = db.minimapAngle % 360
		end
		db.minimapAngle = nil
	end
	if version < 6 then
		-- The window is always movable. The lock is gone.
		db.lockPosition = nil
	end
	db.version = DB_VERSION
end

function ns.LoadDB(saved)
	local db = type(saved) == "table" and saved or {}
	MigrateDB(db)
	CopyDefaults(db)
	Validate(db)
	return db
end

ns.defaults = defaults
ns.DB_VERSION = DB_VERSION
