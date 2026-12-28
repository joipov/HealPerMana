local _, ns = ...

local UIParent = UIParent
local CreateFrame = CreateFrame
local PlaySound = PlaySound
local SOUNDKIT = SOUNDKIT
local GameTooltip = GameTooltip

local GOLD = { 0.91, 0.78, 0.42 }
local TEXT = { 0.93, 0.91, 0.86 }
local MUTED = { 0.62, 0.60, 0.55 }
local GAIN = { 0.45, 0.85, 0.45 }
local LOSS = { 0.92, 0.42, 0.38 }

local FRAME_W, FRAME_H = 520, 400
local DELTA_W = 56
local ROW_H = 26
local COLS = {
	{ key = "name", w = 168 },
	{ key = "rank", w = 42 },
	{ key = "cast", w = 48 },
	{ key = "mana", w = 52 },
	{ key = "heal", w = 88 },
	{ key = "hpm", w = 64 },
}

local frame
local widgets = {}
local rows = {}
local coordBar
local applyingCoords = false

local function Color(fs, c)
	fs:SetTextColor(c[1], c[2], c[3])
end

local function Solid(parent, r, g, b, a)
	local t = parent:CreateTexture(nil, "BACKGROUND")
	t:SetColorTexture(r, g, b, a or 1)
	return t
end

local function Font(parent, size, flags)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFont("Fonts\\FRIZQT__.TTF", size or 12, flags)
	fs:SetShadowOffset(1, -1)
	fs:SetShadowColor(0, 0, 0, 0.7)
	Color(fs, TEXT)
	return fs
end

local function Edge(parent, r, g, b, a)
	local function Line(p1, p2, w, h)
		local t = parent:CreateTexture(nil, "BORDER")
		t:SetColorTexture(r, g, b, a or 0.9)
		t:SetPoint(p1)
		t:SetPoint(p2)
		if w then t:SetWidth(w) end
		if h then t:SetHeight(h) end
	end
	Line("TOPLEFT", "TOPRIGHT", nil, 1)
	Line("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
	Line("TOPLEFT", "BOTTOMLEFT", 1, nil)
	Line("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
end

local function ClickSound()
	if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
end

local function TextButton(parent, label, tip, onClick)
	local btn = CreateFrame("Button", nil, parent)
	btn.label = Font(btn, 11)
	btn.label:SetPoint("CENTER")
	btn.label:SetText(label)
	btn:SetSize(btn.label:GetStringWidth() + 16, 20)
	Solid(btn, 0.16, 0.15, 0.13, 1):SetAllPoints()
	btn:SetScript("OnClick", function()
		ClickSound()
		onClick()
	end)
	btn:SetScript("OnEnter", function(self)
		Color(self.label, GOLD)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(tip)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function(self)
		Color(self.label, TEXT)
		GameTooltip:Hide()
	end)
	return btn
end

-- Shared look for TalentUI.lua.
ns.ui = {
	GOLD = GOLD, TEXT = TEXT, MUTED = MUTED, GAIN = GAIN, LOSS = LOSS,
	Color = Color, Solid = Solid, Font = Font, Edge = Edge,
	ClickSound = ClickSound, TextButton = TextButton,
}

local function FormatCast(sec)
	if type(sec) ~= "number" then
		return ns.L.NA
	end
	if sec <= 0 then
		return ns.L.INSTANT
	end
	return string.format("%.1f", sec)
end

local function FormatHeal(spell)
	if type(spell.healMin) ~= "number" or type(spell.healMax) ~= "number" then
		return ns.L.NA
	end
	if spell.healMin == spell.healMax then
		return tostring(math.floor(spell.healMin + 0.5))
	end
	return math.floor(spell.healMin + 0.5) .. "-" .. math.floor(spell.healMax + 0.5)
end

local function FormatMana(mana)
	if type(mana) ~= "number" then
		return ns.L.NA
	end
	return tostring(mana)
end

local function FormatHPM(spell)
	local hpm = ns.HealPerMana(spell)
	if hpm == nil then
		return ns.L.NA
	end
	return string.format("%.2f", hpm)
end

-- Change in heal per mana against the applied build. Only a preview has one.
local function PaintDelta(fs, spell)
	local hpm = ns.HealPerMana(spell)
	if not spell.baseHPM or not hpm then
		fs:SetText("")
		return
	end
	local delta = hpm - spell.baseHPM
	if math.abs(delta) < 0.005 then
		fs:SetText("-")
		Color(fs, MUTED)
		return
	end
	fs:SetText(string.format("%+.2f", delta))
	Color(fs, delta > 0 and GAIN or LOSS)
end

local function Pixel(value, fallback)
	value = tonumber(value)
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	value = math.floor(value + 0.5)
	if value < -2000 then
		return -2000
	end
	if value > 2000 then
		return 2000
	end
	return value
end

local function BoxHasFocus()
	if not coordBar then
		return false
	end
	return (coordBar.xBox and coordBar.xBox:HasFocus()) or (coordBar.yBox and coordBar.yBox:HasFocus())
end

local function PaintCoordBar()
	local db = ns.db
	if not db or not coordBar or BoxHasFocus() then
		return
	end
	local x, y = db.x, db.y
	if frame and frame.isMoving then
		local _, _, _, fx, fy = frame:GetPoint(1)
		if type(fx) == "number" then
			x = fx
		end
		if type(fy) == "number" then
			y = fy
		end
	end
	coordBar.xBox:SetText(tostring(Pixel(x, 0)))
	coordBar.yBox:SetText(tostring(Pixel(y, 0)))
end

local function SyncCoordSettings()
	local db = ns.db
	if not db or applyingCoords then
		return
	end
	applyingCoords = true
	if ns.xSetting then
		ns.xSetting:SetValue(db.x)
	end
	if ns.ySetting then
		ns.ySetting:SetValue(db.y)
	end
	applyingCoords = false
end

function ns.ApplyPosition()
	local db = ns.db
	if not db or not frame then
		return
	end
	db.x = Pixel(db.x, 0)
	db.y = Pixel(db.y, 0)
	frame:ClearAllPoints()
	frame:SetPoint(db.point or "CENTER", UIParent, db.relPoint or "CENTER", db.x, db.y)
	PaintCoordBar()
end

local function CommitCoordBar()
	local db = ns.db
	if not db or not coordBar then
		return
	end
	db.x = Pixel(coordBar.xBox:GetText(), db.x)
	db.y = Pixel(coordBar.yBox:GetText(), db.y)
	ns.ApplyPosition()
	SyncCoordSettings()
end

local function SavePosition()
	local db = ns.db
	if not db or not frame then
		return
	end
	local point, _, relPoint, x, y = frame:GetPoint(1)
	if point then
		db.point, db.relPoint, db.x, db.y = point, relPoint, Pixel(x, db.x), Pixel(y, db.y)
		PaintCoordBar()
		SyncCoordSettings()
	end
end

-- Lets a part of the window move all of it, talent panel included.
local function AddDragHandle(handle)
	handle:RegisterForDrag("LeftButton")
	handle:SetScript("OnDragStart", function()
		frame:StartMoving()
		frame.isMoving = true
		frame:SetScript("OnUpdate", PaintCoordBar)
	end)
	handle:SetScript("OnDragStop", function()
		frame:SetScript("OnUpdate", nil)
		frame:StopMovingOrSizing()
		frame.isMoving = false
		SavePosition()
	end)
end
ns.ui.AddDragHandle = AddDragHandle

local function CreateRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_H)
	row.bg = Solid(row, 0.10, 0.10, 0.12, 0.95)
	row.bg:SetAllPoints()
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(16, 16)
	row.icon:SetPoint("LEFT", 8, 0)
	row.name = Font(row, 11)
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.name:SetWidth(140)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	local x = 176
	row.rank = Font(row, 11)
	row.rank:SetPoint("LEFT", x, 0)
	row.rank:SetWidth(42)
	row.rank:SetJustifyH("CENTER")
	x = x + 42
	row.cast = Font(row, 11)
	row.cast:SetPoint("LEFT", x, 0)
	row.cast:SetWidth(48)
	row.cast:SetJustifyH("CENTER")
	x = x + 48
	row.mana = Font(row, 11)
	row.mana:SetPoint("LEFT", x, 0)
	row.mana:SetWidth(52)
	row.mana:SetJustifyH("RIGHT")
	x = x + 52
	row.heal = Font(row, 11)
	row.heal:SetPoint("LEFT", x, 0)
	row.heal:SetWidth(88)
	row.heal:SetJustifyH("RIGHT")
	x = x + 88
	row.hpm = Font(row, 12)
	row.hpm:SetPoint("LEFT", x, 0)
	row.hpm:SetWidth(64)
	row.hpm:SetJustifyH("RIGHT")
	Color(row.hpm, GOLD)
	x = x + 64
	row.delta = Font(row, 11)
	row.delta:SetPoint("LEFT", x, 0)
	row.delta:SetWidth(DELTA_W)
	row.delta:SetJustifyH("RIGHT")
	row:SetScript("OnClick", function(self)
		if self.spell and widgets.macro then
			widgets.macro:SetText(ns.MacroText(self.spell))
			widgets.macro:HighlightText()
			widgets.macro:SetFocus()
		end
	end)
	AddDragHandle(row)
	return row
end

local function PaintRow(row, spell, alt)
	row.spell = spell
	row:Show()
	if alt then
		row.bg:SetColorTexture(0.12, 0.11, 0.13, 0.95)
	else
		row.bg:SetColorTexture(0.10, 0.10, 0.12, 0.95)
	end
	if spell.icon then
		row.icon:SetTexture(spell.icon)
		row.icon:Show()
	else
		row.icon:Hide()
	end
	row.name:SetText(spell.name or ns.L.NA)
	if spell.known then
		Color(row.name, TEXT)
	else
		Color(row.name, MUTED)
	end
	if type(spell.rank) == "number" then
		row.rank:SetText(tostring(spell.rank))
	else
		row.rank:SetText(ns.L.NA)
	end
	row.cast:SetText(FormatCast(spell.castSec))
	row.mana:SetText(FormatMana(spell.mana))
	row.heal:SetText(FormatHeal(spell))
	row.hpm:SetText(FormatHPM(spell))
	PaintDelta(row.delta, spell)
end

local function UpdateTable(spells)
	local db = ns.db
	local list = {}
	for i = 1, #spells do
		local spell = spells[i]
		if spell.known or db.showUnlearned then
			list[#list + 1] = spell
		end
	end
	ns.SortSpellsBy(list, db.sortKey, db.sortAsc)
	local child = widgets.scrollChild
	local shown = #list
	for i = 1, shown do
		local row = rows[i]
		if not row then
			row = CreateRow(child)
			rows[i] = row
		end
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
		row:SetPoint("RIGHT", child, "RIGHT", 0, 0)
		PaintRow(row, list[i], i % 2 == 0)
	end
	for i = shown + 1, #rows do
		rows[i]:Hide()
		rows[i].spell = nil
	end
	child:SetSize(widgets.scroll:GetWidth() or 490, math.max(shown * ROW_H, 1))
	if shown > 0 and widgets.macro then
		widgets.macro:SetText(ns.MacroText(list[1]))
	elseif widgets.macro then
		widgets.macro:SetText("")
	end
end

local function MakeHeaderButton(parent, col, label)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(col.w, 20)
	btn.label = Font(btn, 10)
	btn.label:SetAllPoints()
	btn.label:SetJustifyH("CENTER")
	btn.label:SetText(label)
	if col.key == "hpm" then
		Color(btn.label, GOLD)
	else
		Color(btn.label, MUTED)
	end
	btn:SetScript("OnClick", function()
		local db = ns.db
		if db.sortKey == col.key then
			db.sortAsc = not db.sortAsc
		else
			db.sortKey = col.key
			db.sortAsc = col.key == "name"
		end
		ClickSound()
		ns.RefreshUI()
	end)
	return btn
end

-- The window grows by one column and one note line while a build is simulated.
local function LayoutPreview(active, skipped)
	frame:SetWidth(active and FRAME_W + DELTA_W or FRAME_W)
	widgets.scroll:SetPoint("BOTTOMRIGHT", 0, active and 62 or 44)
	widgets.deltaHeader:SetShown(active)
	widgets.note:SetShown(active)
	if active and #skipped > 0 then
		widgets.note:SetText(string.format(ns.L.PREVIEW_SKIPPED, table.concat(skipped, ", ")))
	elseif active then
		widgets.note:SetText(ns.L.PREVIEW)
	end
end

function ns.RefreshUI()
	if not frame or not ns.db then
		return
	end
	local spells = ns.GetSpells()
	if #spells == 0 then
		widgets.empty:Show()
		widgets.empty:SetText(ns.L.NO_SPELLS)
	else
		widgets.empty:Hide()
	end
	local preview, skipped = ns.PreviewSpells(spells)
	LayoutPreview(preview ~= nil, skipped)
	UpdateTable(preview or spells)
	ns.RefreshTalentPanel()
end

function ns.CreateMainFrame()
	if frame then
		return frame
	end
	local L = ns.L
	local db = ns.db
	frame = CreateFrame("Frame", "HealPerManaFrame", UIParent)
	frame:SetSize(FRAME_W, FRAME_H)
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:Hide()
	frame:SetPoint(db.point or "CENTER", UIParent, db.relPoint or "CENTER", db.x or 0, db.y or 0)
	Solid(frame, 0.07, 0.07, 0.09, 0.97):SetAllPoints()
	Edge(frame, GOLD[1], GOLD[2], GOLD[3], 0.55)

	local titleBar = CreateFrame("Frame", nil, frame)
	titleBar:SetPoint("TOPLEFT")
	titleBar:SetPoint("TOPRIGHT")
	titleBar:SetHeight(32)
	Solid(titleBar, 0.10, 0.09, 0.08, 1):SetAllPoints()
	titleBar:EnableMouse(true)
	AddDragHandle(titleBar)
	AddDragHandle(frame)
	local title = Font(titleBar, 14)
	title:SetPoint("LEFT", 14, 0)
	title:SetText(ns.TITLE)
	Color(title, GOLD)
	local talents = TextButton(titleBar, L.TALENTS, L.TALENTS_TIP, function()
		ns.db.showTalents = not ns.db.showTalents
		ns.RefreshUI()
	end)
	talents:SetPoint("LEFT", title, "RIGHT", 12, 0)

	local close = CreateFrame("Button", nil, titleBar)
	close:SetSize(22, 22)
	close:SetPoint("RIGHT", -8, 0)
	close.label = Font(close, 14)
	close.label:SetPoint("CENTER", 1, 1)
	close.label:SetText("×")
	Color(close.label, MUTED)
	close:SetScript("OnClick", function()
		frame:Hide()
		ClickSound()
	end)

	coordBar = CreateFrame("Frame", nil, titleBar)
	coordBar:SetSize(136, 18)
	coordBar:SetPoint("RIGHT", close, "LEFT", -8, 0)
	coordBar:EnableMouse(true)
	local function MakeCoordBox(labelText)
		local label = Font(coordBar, 10)
		label:SetText(labelText)
		Color(label, MUTED)
		local box = CreateFrame("EditBox", nil, coordBar)
		box:SetSize(52, 16)
		box:SetAutoFocus(false)
		box:SetMaxLetters(7)
		box:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
		box:SetJustifyH("CENTER")
		box:SetTextInsets(2, 2, 0, 0)
		box:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
		local bg = Solid(box, 0, 0, 0, 0.65)
		bg:SetAllPoints()
		box:SetScript("OnEnterPressed", function(self)
			CommitCoordBar()
			self:ClearFocus()
		end)
		box:SetScript("OnEscapePressed", function(self)
			self.reverting = true
			self:ClearFocus()
			self.reverting = false
			PaintCoordBar()
		end)
		box:SetScript("OnEditFocusLost", function(self)
			if self.reverting then
				return
			end
			CommitCoordBar()
		end)
		return label, box
	end
	local xLabel, xBox = MakeCoordBox("X")
	local yLabel, yBox = MakeCoordBox("Y")
	xLabel:SetPoint("LEFT", coordBar, "LEFT", 0, 0)
	xBox:SetPoint("LEFT", xLabel, "RIGHT", 4, 0)
	yLabel:SetPoint("LEFT", xBox, "RIGHT", 8, 0)
	yBox:SetPoint("LEFT", yLabel, "RIGHT", 4, 0)
	coordBar.xBox = xBox
	coordBar.yBox = yBox
	PaintCoordBar()

	local body = CreateFrame("Frame", nil, frame)
	body:SetPoint("TOPLEFT", 12, -40)
	body:SetPoint("BOTTOMRIGHT", -12, 12)
	widgets.body = body

	local header = CreateFrame("Frame", nil, body)
	header:SetPoint("TOPLEFT", 0, 0)
	header:SetPoint("TOPRIGHT", 0, 0)
	header:SetHeight(20)
	Solid(header, 0.09, 0.09, 0.10, 1):SetAllPoints()
	local hx = 8
	local labels = {
		name = L.COL_SPELL,
		rank = L.COL_RANK,
		cast = L.COL_CAST,
		mana = L.COL_MANA,
		heal = L.COL_HEAL,
		hpm = L.COL_HPM,
	}
	for i = 1, #COLS do
		local col = COLS[i]
		local btn = MakeHeaderButton(header, col, labels[col.key])
		btn:SetPoint("LEFT", hx, 0)
		hx = hx + col.w
	end
	widgets.deltaHeader = Font(header, 10)
	widgets.deltaHeader:SetPoint("LEFT", hx, 0)
	widgets.deltaHeader:SetWidth(DELTA_W)
	widgets.deltaHeader:SetJustifyH("RIGHT")
	widgets.deltaHeader:SetText(L.COL_DELTA)
	Color(widgets.deltaHeader, MUTED)
	widgets.deltaHeader:Hide()

	local scroll = CreateFrame("ScrollFrame", nil, body)
	scroll:SetPoint("TOPLEFT", 0, -22)
	scroll:SetPoint("BOTTOMRIGHT", 0, 44)
	scroll:EnableMouseWheel(true)
	local child = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(child)
	child:SetWidth(490)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local cur = self:GetVerticalScroll()
		local max = self:GetVerticalScrollRange() or 0
		local nextScroll = cur - delta * ROW_H * 3
		if nextScroll < 0 then
			nextScroll = 0
		elseif nextScroll > max then
			nextScroll = max
		end
		self:SetVerticalScroll(nextScroll)
	end)
	widgets.scroll = scroll
	widgets.scrollChild = child

	widgets.empty = Font(body, 12)
	widgets.empty:SetPoint("CENTER", scroll, "CENTER")
	widgets.empty:Hide()
	Color(widgets.empty, MUTED)

	widgets.note = Font(body, 10)
	widgets.note:SetPoint("BOTTOMLEFT", 2, 45)
	widgets.note:SetPoint("BOTTOMRIGHT", -2, 45)
	widgets.note:SetJustifyH("LEFT")
	widgets.note:SetWordWrap(false)
	Color(widgets.note, GAIN)
	widgets.note:Hide()

	widgets.macro = CreateFrame("EditBox", nil, body)
	widgets.macro:SetMultiLine(true)
	widgets.macro:SetHeight(40)
	widgets.macro:SetPoint("BOTTOMLEFT", 0, 0)
	widgets.macro:SetPoint("BOTTOMRIGHT", 0, 0)
	widgets.macro:SetAutoFocus(false)
	widgets.macro:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
	widgets.macro:SetTextInsets(6, 6, 4, 4)
	widgets.macro:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
	widgets.macro:SetMaxLetters(255)
	local macroBg = Solid(widgets.macro, 0.06, 0.06, 0.07, 1)
	macroBg:SetAllPoints()
	widgets.macro:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	widgets.macro:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	widgets.macro:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)

	ns.mainFrame = frame
	ns.CreateTalentPanel(frame)
	return frame
end

function ns.ToggleMainFrame()
	ns.CreateMainFrame()
	if frame:IsShown() then
		frame:Hide()
	else
		frame:Show()
		ns.RefreshUI()
	end
end
