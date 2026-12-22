local _, ns = ...

-- Simulated talent build. The tree, ranks, rules, and texts all come from
-- C_Traits, so there is no talent data here. Points are only counted in this
-- file. Nothing is spent, staged, or applied in the game.
--
-- The client only reports spells for the applied build, so each talent that
-- differs scales the list by (simulated rank effect / applied rank effect).
-- Talents that did not change cancel out.

local C_Traits = C_Traits
local C_ClassTalents = C_ClassTalents
local C_SpecializationInfo = C_SpecializationInfo
local Enum = Enum

-- One point per level from 10 to 60.
local MAX_POINTS = 51
-- Each row opens after this many more points in its tree. The client only
-- reports the points the character still lacks, which says nothing about a
-- simulated build, so this is a rule here.
local POINTS_PER_ROW = 5
-- Positions closer than this are the same row or column. The client's data has
-- talents a few units off their line. Real lines are several hundred apart.
local SAME_LINE = 100

-- Text ------------------------------------------------------------------------

-- Wording that makes a bonus situational. Those are reported, not guessed.
local CONDITIONAL = {
	"chance", "after ", "when ", "next ", "each time", "while ", "if ",
	"affected by", "for %d+ sec", "stack", "initial", "critical",
}

-- Order matters: the first match names the stat and leaves the target.
local HEAL_PATTERNS = {
	{ "absorbed by (.+)$", "absorb" },
	{ "amount healed by (.+)$", "heal" },
	{ "healing done by (.+)$", "heal" },
	{ "healing done$", "heal" },
	{ "healing of (.+)$", "heal" },
	{ "healing effects? of (.+)$", "heal" },
	{ "effects? of (.+)$", "effect" },
	{ "effectiveness of (.+)$", "effect" },
}

-- Whole-school targets. Every heal of the class that has such a talent is in it.
local BROAD = {
	[""] = true, all = true, healing = true, holy = true, nature = true, restoration = true,
}

local function IsConditional(sentence)
	for i = 1, #CONDITIONAL do
		if sentence:find(CONDITIONAL[i]) then
			return true
		end
	end
	return false
end

local function MentionsHealing(sentence)
	return sentence:gsub("health", ""):find("heal", 1, true) ~= nil
		or sentence:find("absorb", 1, true) ~= nil
		or sentence:find("mana cost", 1, true) ~= nil
end

local function ParseTarget(effect, target)
	target = target:gsub("^all of ", ""):gsub("^all ", ""):gsub("^your ", "")
	target = target:gsub(" and effects$", ""):gsub(" and abilities$", "")
	target = target:gsub("%s*spells?$", ""):gsub("%s*abilit%a+$", "")
	target = target:gsub(", and ", ","):gsub(" and ", ",")
	if BROAD[target] then
		effect.all = true
		return
	end
	effect.names = {}
	for part in target:gmatch("[^,]+") do
		part = part:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^your ", ""):gsub(" spells?$", "")
		if part == "instant cast" or part == "instant" then
			effect.instant = true
		else
			effect.names[part] = true
		end
	end
end

-- "Reduces the cooldown on your X spell by 4 sec and reduces its mana cost by
-- N%" names the spell once. The stat then belongs to the last one named.
local BACK_REFERENCES = {
	{ "mana cost$", "mana" },
	{ "%f[%a]its healing$", "heal" },
	{ "%f[%a]their healing$", "heal" },
	{ "amount healed$", "heal" },
	{ "%f[%a]its healing done$", "heal" },
	{ "%f[%a]their healing done$", "heal" },
	{ "absorbed$", "absorb" },
}

local function ParseBackReference(clause, before, factor)
	for i = 1, #BACK_REFERENCES do
		if clause:find(BACK_REFERENCES[i][1]) then
			local target
			for named in before:gmatch("your (.-) by ") do
				target = named
			end
			if not target then
				return nil
			end
			local effect = { stat = BACK_REFERENCES[i][2], factor = factor }
			ParseTarget(effect, target)
			return effect
		end
	end
	return nil
end

-- before is the sentence up to the number.
local function ParseClause(clause, before, factor)
	local referenced = ParseBackReference(clause, before, factor)
	if referenced then
		return referenced
	end
	local target = clause:match(".*mana cost of (.+)$")
	if target then
		local effect = { stat = "mana", factor = factor }
		ParseTarget(effect, target)
		return effect
	end
	for i = 1, #HEAL_PATTERNS do
		local pattern, stat = HEAL_PATTERNS[i][1], HEAL_PATTERNS[i][2]
		local from, _, capture = clause:find(pattern)
		if from then
			local effect = { stat = stat, factor = factor }
			effect.periodic = clause:find("periodic", 1, true) ~= nil
			ParseTarget(effect, capture or "")
			return effect
		end
	end
	return nil
end

-- Returns the effects a talent text states, and true when part of the text is
-- about healing but is not a flat percentage.
function ns.ParseTalentText(text)
	local effects = {}
	local partial = false
	text = ns.StripInline(text):lower():gsub("%s+", " ")
	for sentence in (text:gsub("%.%s", "\n") .. "\n"):gmatch("([^\n]+)\n") do
		local found = false
		if not IsConditional(sentence) then
			local sign
			local pos = 1
			while true do
				local from, to, pct = sentence:find(" by (%d+%.?%d*)%%", pos)
				if not from then
					break
				end
				local clause = sentence:sub(pos, from - 1)
				-- The verb closest to the number owns it. "and the X by N%" keeps the last one.
				local up = clause:match(".*()increase")
				local down = clause:match(".*()reduce") or clause:match(".*()decrease")
				if up or down then
					sign = (up or 0) > (down or 0) and 1 or -1
				end
				local effect = sign and ParseClause(clause, sentence:sub(1, from - 1), 1 + sign * tonumber(pct) / 100)
				if effect then
					effects[#effects + 1] = effect
					found = true
				elseif MentionsHealing(clause) then
					partial = true
				end
				pos = to + 1
			end
		end
		if not found and MentionsHealing(sentence) then
			partial = true
		end
	end
	return effects, partial
end

-- Math ------------------------------------------------------------------------

local function Applies(effect, spell)
	if effect.periodic and spell.kind ~= "hot" then
		return false
	end
	if effect.stat == "absorb" and spell.kind ~= "absorb" then
		return false
	end
	if effect.stat == "heal" and spell.kind == "absorb" then
		return false
	end
	if effect.all then
		return true
	end
	if effect.instant and spell.castSec == 0 and not spell.channel then
		return true
	end
	return effect.names[spell.name:lower()] == true
end

local function Factors(effects, spell)
	local mana, heal = 1, 1
	for i = 1, #effects do
		local effect = effects[i]
		if Applies(effect, spell) then
			if effect.stat == "mana" then
				mana = mana * effect.factor
			else
				heal = heal * effect.factor
			end
		end
	end
	return mana, heal
end

-- changes: list of { old = effects, new = effects }. Returns copies of the
-- spells with the preview applied. baseHPM is the applied build's value.
function ns.ApplyTalentChanges(spells, changes)
	local out = {}
	for i = 1, #spells do
		local spell = spells[i]
		local copy = {}
		for key, value in pairs(spell) do
			copy[key] = value
		end
		local mana, heal = 1, 1
		for c = 1, #changes do
			local oldMana, oldHeal = Factors(changes[c].old, spell)
			local newMana, newHeal = Factors(changes[c].new, spell)
			if oldMana > 0 then
				mana = mana * newMana / oldMana
			end
			if oldHeal > 0 then
				heal = heal * newHeal / oldHeal
			end
		end
		copy.baseHPM = ns.HealPerMana(spell)
		if copy.mana and mana ~= 1 then
			copy.mana = math.floor(copy.mana * mana + 0.5)
		end
		if heal ~= 1 then
			copy.healMin = copy.healMin * heal
			copy.healMax = copy.healMax * heal
			copy.healAvg = copy.healAvg * heal
		end
		out[i] = copy
	end
	return out
end

-- Rules -----------------------------------------------------------------------

-- tree: { configID, groups = { { id, name, icon } }, nodes = { [nodeID] = node } }
-- node: { id, group, col, row, max, entries, entryID, applied, gate, required, sufficient }
-- build: { [nodeID] = { rank, entryID } }

local tree
local build
-- False while the panel shows the character's own talents.
local simulating = false

local function Rank(nodeID)
	return build[nodeID].rank
end

-- Points in one talent tree, or in all of them. above limits it to rows before it.
function ns.TalentPoints(group, above)
	local sum = 0
	for id, node in pairs(tree.nodes) do
		if (group == nil or node.group == group) and (above == nil or node.row < above) then
			sum = sum + Rank(id)
		end
	end
	return sum
end

function ns.MaxTalentPoints()
	local applied = 0
	for _, node in pairs(tree.nodes) do
		applied = applied + node.applied
	end
	return math.max(MAX_POINTS, applied)
end

local function Maxed(nodeID)
	local node = tree.nodes[nodeID]
	return node ~= nil and Rank(nodeID) >= node.max
end

-- Returns whether the row is open, and whether the prerequisites are filled.
function ns.TalentOpen(node)
	local gateMet = ns.TalentPoints(node.group, node.row) >= node.gate
	for i = 1, #node.required do
		if not Maxed(node.required[i]) then
			return gateMet, false
		end
	end
	local edgesMet = #node.sufficient == 0
	for i = 1, #node.sufficient do
		edgesMet = edgesMet or Maxed(node.sufficient[i])
	end
	return gateMet, edgesMet
end

local function IsOpen(node)
	local gateMet, edgesMet = ns.TalentOpen(node)
	return gateMet and edgesMet
end

function ns.CanAddTalent(node)
	return Rank(node.id) < node.max and ns.TalentPoints() < ns.MaxTalentPoints() and IsOpen(node)
end

-- A left click adds a rank. On a filled choice talent it picks the next choice.
function ns.AddTalent(node)
	local state = build[node.id]
	if ns.CanAddTalent(node) then
		state.rank = state.rank + 1
		simulating = true
		return true
	end
	if state.rank > 0 and #node.entries > 1 then
		for i = 1, #node.entries do
			if node.entries[i] == state.entryID then
				state.entryID = node.entries[i % #node.entries + 1]
				simulating = true
				return true
			end
		end
	end
	return false
end

-- A rank stays when a deeper talent needs it.
function ns.RemoveTalent(node)
	local state = build[node.id]
	if state.rank <= 0 then
		return false
	end
	local open = {}
	for id, other in pairs(tree.nodes) do
		open[id] = Rank(id) > 0 and IsOpen(other)
	end
	state.rank = state.rank - 1
	for id, other in pairs(tree.nodes) do
		if open[id] and Rank(id) > 0 and not IsOpen(other) then
			state.rank = state.rank + 1
			return false
		end
	end
	simulating = true
	return true
end

function ns.IsSimulating()
	return simulating
end

function ns.TalentState(node)
	local state = build[node.id]
	return state.rank, state.entryID
end

-- Ends the simulation.
function ns.ResetTalents()
	simulating = false
	build = {}
	for id, node in pairs(tree.nodes) do
		build[id] = { rank = node.applied, entryID = node.entryID }
	end
end

-- Starts a simulation from an empty tree, or empties the running one.
function ns.ClearTalents()
	simulating = true
	for _, state in pairs(build) do
		state.rank = 0
	end
end

function ns.TalentChanged(node)
	local state = build[node.id]
	return state.rank ~= node.applied or (state.rank > 0 and state.entryID ~= node.entryID)
end

-- Client ----------------------------------------------------------------------

local stale = true

local function ActiveConfigID()
	if not C_Traits then
		return nil
	end
	local configID
	if C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup then
		configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup())
	end
	if not configID and C_ClassTalents then
		configID = C_ClassTalents.GetActiveConfigID()
	end
	return ns.ReadableNumber(configID)
end

-- Turns positions into line numbers from 0. nodes share one axis.
local function SetLines(nodes, from, to, step)
	table.sort(nodes, function(a, b) return a[from] < b[from] end)
	local first = nodes[1][from]
	local offGrid = false
	for i, node in ipairs(nodes) do
		-- Some talents carry an extra zero, far past the last line.
		offGrid = offGrid or (i > 1 and node[from] - nodes[i - 1][from] > 4 * step)
		local value = offGrid and node[from] / 10 or node[from]
		node[to] = math.max(0, math.floor((value - first) / step + 0.5))
	end
end

local function Step(nodes, axis, step)
	table.sort(nodes, function(a, b) return a[axis] < b[axis] end)
	for i = 2, #nodes do
		local gap = nodes[i][axis] - nodes[i - 1][axis]
		if gap > SAME_LINE and (not step or gap < step) then
			step = gap
		end
	end
	return step
end

local function PlaceNodes(target)
	local all, byGroup = {}, {}
	for _, node in pairs(target.nodes) do
		local key = node.group or 0
		byGroup[key] = byGroup[key] or {}
		table.insert(byGroup[key], node)
		all[#all + 1] = node
	end
	if #all == 0 then
		return
	end
	SetLines(all, "y", "row", Step(all, "y") or 1)
	local step
	for _, nodes in pairs(byGroup) do
		step = Step(nodes, "x", step)
	end
	for _, nodes in pairs(byGroup) do
		SetLines(nodes, "x", "col", step or 1)
	end
	for _, node in ipairs(all) do
		node.gate = node.row * POINTS_PER_ROW
	end
end

local function ReadTree(configID)
	local config = C_Traits.GetConfigInfo(configID)
	if not ns.CanIndex(config) then
		return nil
	end
	local result = { configID = configID, groups = {}, nodes = {} }
	local isGroup, edges = {}, {}
	for _, treeID in ipairs(config.treeIDs) do
		for _, display in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(treeID)) do
			isGroup[display.groupID] = true
			result.groups[#result.groups + 1] = {
				id = display.groupID, name = display.displayName, icon = display.icon, order = display.orderIndex,
			}
		end
		for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID)) do
			local info = C_Traits.GetNodeInfo(configID, nodeID)
			if ns.CanIndex(info) and info.isVisible and info.maxRanks > 0 and #info.entryIDs > 0 then
				local group
				for _, groupID in ipairs(info.groupIDs) do
					if isGroup[groupID] then
						group = groupID
					end
				end
				result.nodes[nodeID] = {
					id = nodeID,
					group = group,
					x = info.posX,
					y = info.posY,
					max = info.maxRanks,
					entries = info.entryIDs,
					entryID = info.activeEntry and info.activeEntry.entryID or info.entryIDs[1],
					applied = info.ranksPurchased,
					required = {},
					sufficient = {},
				}
				for _, edge in ipairs(info.visibleEdges) do
					edges[#edges + 1] = { from = nodeID, to = edge.targetNode, type = edge.type }
				end
			end
		end
	end
	for i = 1, #edges do
		local edge = edges[i]
		local target = result.nodes[edge.to]
		if target and edge.type == Enum.TraitEdgeType.RequiredForAvailability then
			target.required[#target.required + 1] = edge.from
		elseif target and edge.type == Enum.TraitEdgeType.SufficientForAvailability then
			target.sufficient[#target.sufficient + 1] = edge.from
		end
	end
	PlaceNodes(result)
	table.sort(result.groups, function(a, b) return a.order < b.order end)
	return next(result.nodes) and result or nil
end

function ns.InvalidateTalents()
	stale = true
end

-- The simulated build survives a refresh unless the character's tree changed.
-- Without a simulation the build follows the applied one.
function ns.GetTalentTree()
	if not stale then
		return tree
	end
	local configID = ActiveConfigID()
	-- Unapplied points in Blizzard's window would be read as applied.
	if configID and tree and tree.configID == configID and C_Traits.ConfigHasStagedChanges(configID) then
		return tree
	end
	local fresh = configID and ReadTree(configID) or nil
	local sameNodes = tree ~= nil and fresh ~= nil and tree.configID == fresh.configID
	if sameNodes then
		for id in pairs(fresh.nodes) do
			sameNodes = sameNodes and build[id] ~= nil
		end
	end
	tree = fresh
	stale = false
	if tree and not (simulating and sameNodes) then
		ns.ResetTalents()
	end
	return tree
end

local function TalentText(entryID, rank)
	return ns.ReadableString(C_Traits.GetTraitDescription(entryID, rank))
end
ns.TalentText = TalentText

local function RankEffects(entryID, rank)
	if rank <= 0 then
		return {}, false
	end
	local text = TalentText(entryID, rank)
	if not text then
		return {}, true
	end
	return ns.ParseTalentText(text)
end

-- Returns the talent's name and icon.
function ns.TalentDisplay(entryID)
	local entry = C_Traits.GetEntryInfo(tree.configID, entryID)
	local definition = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
	if not definition then
		return ns.L.NA, nil
	end
	local name, icon = definition.overrideName, definition.overrideIcon
	if definition.spellID then
		if not name or name == "" then
			name = ns.ReadableString(C_Spell.GetSpellName(definition.spellID))
		end
		icon = icon or C_Spell.GetSpellTexture(definition.spellID)
	end
	return name or ns.L.NA, icon
end

-- Returns the list for the simulated build and the names of changed healing
-- talents that could not be simulated, or nil when it matches the applied one.
function ns.PreviewSpells(spells)
	if not ns.GetTalentTree() then
		return nil
	end
	local changes, skipped = {}, {}
	for id, node in pairs(tree.nodes) do
		if ns.TalentChanged(node) then
			local state = build[id]
			local old, oldPartial = RankEffects(node.entryID, node.applied)
			local new, newPartial = RankEffects(state.entryID, state.rank)
			changes[#changes + 1] = { old = old, new = new }
			if oldPartial or newPartial then
				skipped[#skipped + 1] = (ns.TalentDisplay(state.entryID))
			end
		end
	end
	if #changes == 0 then
		return nil
	end
	table.sort(skipped)
	return ns.ApplyTalentChanges(spells, changes), skipped
end
