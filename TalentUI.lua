local _, ns = ...

-- Talent panel beside the list. Left click adds a point, right click removes
-- one. It only edits the simulated build in Talents.lua.

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip

local CELL = 42
local ICON = 32
local PAD = 14
local TREE_GAP = 22
local TOP = 62
local BOTTOM = 40

local OPEN = { 0.45, 0.85, 0.45 }
local LOCKED = { 0.32, 0.31, 0.30 }

local ui = ns.ui
local panel
local buttons = {}
local lines = {}
local headers = {}

local function Paint(t, c)
	t:SetColorTexture(c[1], c[2], c[3], 1)
end

local function ShowTooltip(button)
	local L = ns.L
	local node = button.node
	local rank, entryID = ns.TalentState(node)
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	GameTooltip:SetText((ns.TalentDisplay(entryID)), 1, 1, 1)
	GameTooltip:AddLine(L.TALENT_RANK:format(rank, node.max), ui.MUTED[1], ui.MUTED[2], ui.MUTED[3])
	local text = ns.TalentText(entryID, math.max(rank, 1))
	if text then
		GameTooltip:AddLine(text, ui.GOLD[1], ui.GOLD[2], ui.GOLD[3], true)
	end
	if rank > 0 and rank < node.max then
		local nextText = ns.TalentText(entryID, rank + 1)
		if nextText then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(L.TALENT_NEXT, 1, 1, 1)
			GameTooltip:AddLine(nextText, ui.GOLD[1], ui.GOLD[2], ui.GOLD[3], true)
		end
	end
	local gateMet, edgesMet = ns.TalentOpen(node)
	if not gateMet then
		GameTooltip:AddLine(L.TALENT_GATE:format(node.gate), ui.LOSS[1], ui.LOSS[2], ui.LOSS[3])
	end
	if not edgesMet then
		GameTooltip:AddLine(L.TALENT_EDGE, ui.LOSS[1], ui.LOSS[2], ui.LOSS[3])
	end
	if text and select(2, ns.ParseTalentText(text)) then
		GameTooltip:AddLine(L.TALENT_SKIPPED, ui.MUTED[1], ui.MUTED[2], ui.MUTED[3], true)
	end
	GameTooltip:Show()
end

local function CreateButton()
	local button = CreateFrame("Button", nil, panel)
	button:SetSize(ICON, ICON)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button.border = button:CreateTexture(nil, "BACKGROUND")
	button.border:SetAllPoints()
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("TOPLEFT", 2, -2)
	button.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	button.rank = ui.Font(button, 11, "OUTLINE")
	button.rank:SetPoint("BOTTOMRIGHT", 3, -4)
	button:SetScript("OnClick", function(self, mouse)
		local changed
		if mouse == "RightButton" then
			changed = ns.RemoveTalent(self.node)
		else
			changed = ns.AddTalent(self.node)
		end
		if changed then
			ui.ClickSound()
			ns.RefreshUI()
			ShowTooltip(self)
		end
	end)
	button:SetScript("OnEnter", ShowTooltip)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return button
end

local function PaintButton(button)
	local node = button.node
	local rank, entryID = ns.TalentState(node)
	local gateMet, edgesMet = ns.TalentOpen(node)
	local _, icon = ns.TalentDisplay(entryID)
	button.icon:SetTexture(icon)
	button.icon:SetDesaturated(rank == 0)
	button.icon:SetAlpha((rank > 0 or (gateMet and edgesMet)) and 1 or 0.45)
	if rank >= node.max then
		Paint(button.border, ui.GOLD)
	elseif rank > 0 or ns.CanAddTalent(node) then
		Paint(button.border, OPEN)
	else
		Paint(button.border, LOCKED)
	end
	button.rank:SetText(rank .. "/" .. node.max)
	if rank ~= node.applied then
		ui.Color(button.rank, rank > node.applied and ui.GAIN or ui.LOSS)
	else
		ui.Color(button.rank, rank > 0 and ui.TEXT or ui.MUTED)
	end
end

local function Header(index)
	local header = headers[index]
	if not header then
		header = ui.Font(panel, 12)
		ui.Color(header, ui.GOLD)
		headers[index] = header
	end
	return header
end

local function PaintLines(count, byID)
	local used = 0
	local function Connect(from, to)
		used = used + 1
		local line = lines[used]
		if not line then
			line = panel:CreateLine(nil, "BORDER")
			line:SetThickness(2)
			lines[used] = line
		end
		line:SetStartPoint("CENTER", byID[from])
		line:SetEndPoint("CENTER", byID[to])
		local source = byID[from].node
		Paint(line, ns.TalentState(source) >= source.max and ui.GOLD or LOCKED)
		line:Show()
	end
	for i = 1, count do
		local node = buttons[i].node
		for _, from in ipairs(node.required) do
			Connect(from, node.id)
		end
		for _, from in ipairs(node.sufficient) do
			Connect(from, node.id)
		end
	end
	for i = used + 1, #lines do
		lines[i]:Hide()
	end
end

-- Lays the trees out side by side on one grid. Returns the panel size.
local function Layout(tree)
	local groups = tree.groups
	if #groups == 0 then
		groups = { { name = ns.L.TALENTS } }
	end
	local byID = {}
	local count, left, bottom = 0, PAD, 0
	for g = 1, #groups do
		local group = groups[g]
		local lastCol
		for _, node in pairs(tree.nodes) do
			if node.group == group.id then
				lastCol = math.max(lastCol or 0, node.col)
			end
		end
		local header = Header(g)
		header:SetShown(lastCol ~= nil)
		if lastCol then
			header:ClearAllPoints()
			header:SetPoint("TOPLEFT", left, -40)
			header:SetText(group.name .. "  " .. ns.TalentPoints(group.id))
			for _, node in pairs(tree.nodes) do
				if node.group == group.id then
					count = count + 1
					local button = buttons[count] or CreateButton()
					buttons[count] = button
					button.node = node
					byID[node.id] = button
					local y = node.row * CELL
					bottom = math.max(bottom, y)
					button:ClearAllPoints()
					button:SetPoint("TOPLEFT", left + node.col * CELL, -(TOP + y))
					PaintButton(button)
					button:Show()
				end
			end
			left = left + math.max(lastCol * CELL + ICON, header:GetStringWidth()) + TREE_GAP
		end
	end
	for i = count + 1, #buttons do
		buttons[i]:Hide()
	end
	for i = #groups + 1, #headers do
		headers[i]:Hide()
	end
	PaintLines(count, byID)
	return left - TREE_GAP + PAD, TOP + bottom + ICON + BOTTOM
end

function ns.CreateTalentPanel(parent)
	local L = ns.L
	panel = CreateFrame("Frame", nil, parent)
	panel:SetPoint("TOPLEFT", parent, "TOPRIGHT", 6, 0)
	panel:EnableMouse(true)
	ui.AddDragHandle(panel)
	ui.Solid(panel, 0.07, 0.07, 0.09, 0.97):SetAllPoints()
	ui.Edge(panel, ui.GOLD[1], ui.GOLD[2], ui.GOLD[3], 0.55)
	panel.title = ui.Font(panel, 14)
	panel.title:SetPoint("TOPLEFT", PAD, -10)
	panel.points = ui.Font(panel, 12)
	panel.points:SetPoint("BOTTOMLEFT", PAD, 14)
	panel.empty = ui.Font(panel, 12)
	panel.empty:SetPoint("CENTER")
	panel.empty:SetText(L.NO_TALENTS)
	ui.Color(panel.empty, ui.MUTED)
	-- Simulate and Clear share a spot and an action. Only the wording differs, so
	-- nobody reads Clear as removing their real talents.
	panel.simulate = ui.TextButton(panel, L.TALENT_SIMULATE, L.TALENT_SIMULATE_TIP, function()
		ns.ClearTalents()
		ns.RefreshUI()
	end)
	panel.simulate:SetPoint("BOTTOMRIGHT", -PAD, 10)
	panel.clear = ui.TextButton(panel, L.TALENT_CLEAR, L.TALENT_CLEAR_TIP, function()
		ns.ClearTalents()
		ns.RefreshUI()
	end)
	panel.clear:SetPoint("BOTTOMRIGHT", -PAD, 10)
	panel.reset = ui.TextButton(panel, L.TALENT_RESET, L.TALENT_RESET_TIP, function()
		ns.ResetTalents()
		ns.RefreshUI()
	end)
	panel.reset:SetPoint("RIGHT", panel.clear, "LEFT", -8, 0)
end

function ns.RefreshTalentPanel()
	local shown = ns.db.showTalents
	panel:SetShown(shown)
	if not shown then
		ns.mainFrame:SetClampRectInsets(0, 0, 0, 0)
		return
	end
	local tree = ns.GetTalentTree()
	local width, height = 300, 160
	if tree then
		width, height = Layout(tree)
		width = math.max(width, 300)
		panel.points:SetText(ns.L.TALENT_POINTS:format(ns.TalentPoints(), ns.MaxTalentPoints()))
	else
		for _, pool in ipairs({ buttons, lines, headers }) do
			for i = 1, #pool do
				pool[i]:Hide()
			end
		end
	end
	panel.points:SetShown(tree ~= nil)
	local simulating = tree ~= nil and ns.IsSimulating()
	panel.title:SetText(simulating and ns.L.TALENTS_SIMULATED or ns.L.TALENTS_OWN)
	ui.Color(panel.title, simulating and ui.GAIN or ui.GOLD)
	panel.simulate:SetShown(tree ~= nil and not simulating)
	panel.clear:SetShown(simulating)
	panel.reset:SetShown(simulating)
	panel.empty:SetShown(tree == nil)
	panel:SetSize(width, height)
	-- Keeps the panel on screen together with the list.
	ns.mainFrame:SetClampRectInsets(0, width + 6, 0, math.min(0, ns.mainFrame:GetHeight() - height))
end
