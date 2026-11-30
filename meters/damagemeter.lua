local _, ns = ...

-- Damage meter: our own window over the client's damage meter data
-- (C_DamageMeter), right of the minimap. Blizzard's meter window is turned off
-- (the damageMeterEnabled CVar; the data keeps coming). Restyling Blizzard's
-- window instead would mean driving its menus from addon code, which taints
-- its state; it then breaks on the secret values it handles in combat.
--
-- Placement: 1px right of the minimap, bottom-aligned, as tall as it and as
-- wide as the chat minus the minimap, so the two mirror the chat. The title
-- row sits above it, left-aligned, like the chat's tabs and the zone name
-- above the minimap (minimap/info.lua). Collapsed, only the title row shows,
-- at the bottom.
--
-- Drill-down, like Details: the stats list, each stat's total in the
-- picked fight -> the fights (Overall and Current on top, then the newest
-- first) -> the meter for that stat and fight -> one source's spells.
-- Left-click a row goes down, right-click on the bars goes up a level. The
-- title row names the level on the left and the fight on the right;
-- left-click it for the report menu (the meter, or the open breakdown, to
-- chat; only out of combat, when the numbers read plain), right-click to
-- clear all fights after a confirmation, shift-click to collapse or expand.
--
-- Bars fill the window from the top inside its 1px black border, each with
-- a 1px black line under it (the last one's can be the window's), the class
-- colour darkened like the unit frames' bars, its
-- background shaded by BG_SHADE and the text tinted by TEXT_TINT. Your own
-- bar takes the last row when it would be scrolled or cut off. Mouse wheel
-- scrolls. Deaths: click a bar for the death recap.
--
-- Secret values (names and amounts in combat) only ever go straight to
-- setters and AbbreviateNumbers. classFilename and isLocalPlayer stay
-- readable (EUI Damage Meters relies on the same). A source's breakdown
-- needs its GUID, which addon code can't pass while it's secret: in combat
-- only your own bar (UnitGUID) and creatures (sourceCreatureID) open. Once
-- open, the stored plain GUID keeps working through combat.

local GAP = 1 -- physical pixels from the minimap
local ROW_HEIGHT = 20 -- UI units: the title row, like the chat's tab row
local BAR_LINE = 1 -- physical pixels of black under each bar and right of its icon
local TEXT_SIZE = 12
local TITLE_SIZE = 12 -- the chat tabs'
local INSET = 4 -- UI units: text from the bar's and the row's left and right edges
local BACKGROUND = { 0, 0, 0, 0.5 } -- darker than the chat's 0.3
local FILL_SHADE = 0.55 -- bar fill relative to the class colour
local NEUTRAL = { 0.5, 0.5, 0.5 } -- bars without a class (creatures)
local TITLE_COLOR = 'ffd100' -- like the selected chat tab
local DIM_COLOR = 'b3b3b3' -- the fight and timer; the chat's row buttons
local REFRESH = 0.5 -- seconds between redraws while there's something new
local ICON_CROP = 0.08 -- spell icons' trimmed edge
local NO_ICON = 134400 -- the question mark

local BG_SHADE = ns.colors.BG_SHADE
local TEXT_TINT = ns.colors.TEXT_TINT
local TEXTURE = ns.media.texture

local T = Enum.DamageMeterType or {}
local S = Enum.DamageMeterSessionType or {}

-- The stats list's order and bar colours, by category; types this client
-- lacks drop out.
local CATEGORIES = {
	{ color = { 0.8, 0.3, 0.25 }, types = { 'DamageDone', 'Dps', 'DamageTaken', 'AvoidableDamageTaken', 'EnemyDamageTaken' } },
	{ color = { 0.35, 0.7, 0.35 }, types = { 'HealingDone', 'Hps', 'Absorbs' } },
	{ color = NEUTRAL, types = { 'Interrupts', 'Dispels', 'Deaths' } },
}

local TYPE_NAMES = {
	DamageDone = DAMAGE_METER_TYPE_DAMAGE_DONE or 'Damage Done',
	Dps = DAMAGE_METER_TYPE_DPS or 'DPS',
	DamageTaken = DAMAGE_METER_TYPE_DAMAGE_TAKEN or 'Damage Taken',
	AvoidableDamageTaken = DAMAGE_METER_TYPE_AVOIDABLE_DAMAGE_TAKEN or 'Avoidable Damage Taken',
	EnemyDamageTaken = DAMAGE_METER_TYPE_ENEMY_DAMAGE_TAKEN or 'Enemy Damage Taken',
	HealingDone = DAMAGE_METER_TYPE_HEALING_DONE or 'Healing Done',
	Hps = DAMAGE_METER_TYPE_HPS or 'HPS',
	Absorbs = DAMAGE_METER_TYPE_ABSORBS or 'Absorbs',
	Interrupts = DAMAGE_METER_TYPE_INTERRUPTS or 'Interrupts',
	Dispels = DAMAGE_METER_TYPE_DISPELS or 'Dispels',
	Deaths = DAMAGE_METER_TYPE_DEATHS or 'Deaths',
}

-- Shown per second, with the total after it; counts show no rate.
local PER_SECOND = { Dps = true, Hps = true }
local COUNTS = { Interrupts = true, Dispels = true }

local STATS_NAME = 'Meters'
local REPORT_NAME = 'Report'
local REPORT_LINES = { 5, 10, 25 }
local REPORT_SECRET = 'miniui: the meter can be reported after combat.'
local CLEAR_TEXT = 'Clear all damage meter fights?'
local CURRENT_NAME = DAMAGE_METER_CURRENT_SESSION or 'Current'
local OVERALL_NAME = DAMAGE_METER_OVERALL_SESSION or 'Overall'
local FIGHT_NAME = DAMAGE_METER_COMBAT_NUMBER or 'Fight %d'

-- K/M/B with up to two decimals and no space ("463K", "1.66M"); whole
-- numbers below 10,000.
local NUMBERS = CreateAbbreviateConfig and {
	config = CreateAbbreviateConfig({
		{ breakpoint = 1000000000, abbreviation = 'B', significandDivisor = 10000000, fractionDivisor = 100, abbreviationIsGlobal = false },
		{ breakpoint = 1000000, abbreviation = 'M', significandDivisor = 10000, fractionDivisor = 100, abbreviationIsGlobal = false },
		{ breakpoint = 10000, abbreviation = 'K', significandDivisor = 100, fractionDivisor = 10, abbreviationIsGlobal = false },
		{ breakpoint = 1, abbreviation = '', significandDivisor = 1, fractionDivisor = 1, abbreviationIsGlobal = false },
		-- Below 1 nothing matched and the raw value showed (a long overall
		-- fight's per-second rate: 0.0885478...). Breakpoints must be above
		-- zero; 0 itself prints as "0" anyway.
		{ breakpoint = 1e-9, abbreviation = '', significandDivisor = 1, fractionDivisor = 1, abbreviationIsGlobal = false },
	}),
}

local function Secret(value)
	return issecretvalue and issecretvalue(value) or false
end

-- Whether a value is there; a secret one is, and is never tested.
local function Present(value)
	return Secret(value) or value ~= nil
end

local function Number(value)
	if not Present(value) then
		value = 0
	end
	return AbbreviateNumbers(value, NUMBERS)
end

local function Clock(seconds)
	if SecondsToClock then
		return SecondsToClock(seconds)
	end
	seconds = math.floor(seconds)
	return ('%d:%02d'):format(math.floor(seconds / 60), seconds % 60)
end

-- State: the stat, fight kind, level and collapse are kept per character.
-- Levels, top down: 'types', 'sessions', 'sources', 'spells'.
local state = { type = 'DamageDone', sessionType = 'Current', view = 'sources', collapsed = false }
local reportLines = 5 -- not kept
local UP = { sessions = 'types', sources = 'sessions', spells = 'sources' }
local KEPT_VIEWS = { types = true, sessions = true, sources = true }
local sessionID -- a past fight, when one is picked; not kept
local source -- the source whose spells show: { guid, creatureID, name, class }

-- Frames -------------------------------------------------------------------------------

local holder = CreateFrame('Frame', 'miniuiMeter', UIParent)
holder:SetFrameStrata('LOW')
ns.meter = holder

local body = CreateFrame('Frame', nil, holder)
body:SetAllPoints()
body:EnableMouse(true)
body:EnableMouseWheel(true)
local background = body:CreateTexture(nil, 'BACKGROUND')
background:SetAllPoints()
background:SetColorTexture(unpack(BACKGROUND))
-- The window's border, sized in LayoutRows.
local edges = {}
for i = 1, 4 do
	edges[i] = body:CreateTexture(nil, 'BORDER')
	edges[i]:SetColorTexture(0, 0, 0, 1)
end

local title = CreateFrame('Button', nil, holder)
title:RegisterForClicks('LeftButtonUp', 'RightButtonUp')
-- The fight, over the right end of the row, as wide as its text
-- (UpdateTitle). Clicks go through to the title.
local segment = CreateFrame('Frame', nil, title)
segment:SetPoint('TOPRIGHT')
segment:SetPoint('BOTTOMRIGHT')
local segmentText = ns.CreateText(segment, TITLE_SIZE, 'semibold', 'OUTLINE')
segmentText:SetPoint('RIGHT', -INSET, 0)
segmentText:SetJustifyH('RIGHT')
local titleText = ns.CreateText(title, TITLE_SIZE, 'semibold', 'OUTLINE')
titleText:SetPoint('LEFT', INSET, 0)
titleText:SetPoint('RIGHT', segmentText, 'LEFT', -INSET, 0)
titleText:SetJustifyH('LEFT')
titleText:SetWordWrap(false)

local rows = {}
local offset = 0 -- rows scrolled past
local visible = 0 -- rows that fit
local rowPixels = 0 -- a bar's height, without its line

local OnRowClick -- Input

local function CreateRow(i)
	local row = CreateFrame('Button', nil, body)
	row:RegisterForClicks('LeftButtonUp', 'RightButtonUp')

	local line = row:CreateTexture(nil, 'BACKGROUND', nil, -8)
	line:SetAllPoints()
	line:SetColorTexture(0, 0, 0, 1)
	row.bg = row:CreateTexture(nil, 'BACKGROUND', nil, -7)
	row.icon = row:CreateTexture(nil, 'ARTWORK')
	row.icon:SetTexCoord(ICON_CROP, 1 - ICON_CROP, ICON_CROP, 1 - ICON_CROP)
	row.icon:Hide()

	local bar = CreateFrame('StatusBar', nil, row)
	bar:SetStatusBarTexture(TEXTURE)
	row.bar = bar
	row.highlight = bar:CreateTexture(nil, 'ARTWORK', nil, 7)
	row.highlight:SetAllPoints()
	row.highlight:SetColorTexture(1, 1, 1, 0.08)
	row.highlight:Hide()

	row.value = ns.CreateText(bar, TEXT_SIZE)
	row.value:SetJustifyH('RIGHT')
	row.value:SetPoint('RIGHT', -INSET, 0)
	row.name = ns.CreateText(bar, TEXT_SIZE)
	row.name:SetJustifyH('LEFT')
	row.name:SetWordWrap(false)
	row.name:SetPoint('LEFT', INSET, 0)
	row.name:SetPoint('RIGHT', row.value, 'LEFT', -INSET, 0)

	row:SetScript('OnClick', function(self, button) OnRowClick(self, button) end)
	row:SetScript('OnEnter', function(self) self.highlight:Show() end)
	row:SetScript('OnLeave', function(self) self.highlight:Hide() end)
	rows[i] = row
	return row
end

-- The bar and its background leave the line below, and start right of the
-- icon, past a line, when there is one.
local function PlaceInner(row, withIcon)
	local px = ns.Pixels(body, 1)
	local left = 0
	if withIcon then
		left = (rowPixels + BAR_LINE) * px
		row.icon:SetSize(rowPixels * px, rowPixels * px)
		row.icon:SetPoint('TOPLEFT')
	end
	row.icon:SetShown(withIcon)
	for _, inner in ipairs({ row.bg, row.bar }) do
		inner:ClearAllPoints()
		inner:SetPoint('TOPLEFT', left, 0)
		inner:SetPoint('BOTTOMRIGHT', 0, BAR_LINE * px)
	end
end

-- The border, and as many rows as fit inside it.
local function LayoutRows()
	local px = ns.Pixels(body, 1)
	local top, bottom, left, right = unpack(edges)
	top:SetPoint('TOPLEFT')
	top:SetPoint('TOPRIGHT')
	top:SetHeight(px)
	bottom:SetPoint('BOTTOMLEFT')
	bottom:SetPoint('BOTTOMRIGHT')
	bottom:SetHeight(px)
	left:SetPoint('TOPLEFT')
	left:SetPoint('BOTTOMLEFT')
	left:SetWidth(px)
	right:SetPoint('TOPRIGHT')
	right:SetPoint('BOTTOMRIGHT')
	right:SetWidth(px)

	-- The minimap is as tall as a whole number of rows (ns.layout.MeterPixels).
	rowPixels = ns.layout.MeterBarPixels(body)
	local height = math.floor(body:GetHeight() / px + 0.5) - 2
	-- The last bar's line may be the window's bottom border.
	visible = math.max(0, math.floor((height + 1) / (rowPixels + BAR_LINE)))
	for i = 1, visible do
		local row = rows[i] or CreateRow(i)
		local y = -(1 + (i - 1) * (rowPixels + BAR_LINE)) * px
		row:ClearAllPoints()
		row:SetPoint('TOPLEFT', body, 'TOPLEFT', px, y)
		row:SetPoint('TOPRIGHT', body, 'TOPRIGHT', -px, y)
		row:SetHeight((rowPixels + BAR_LINE) * px)
		PlaceInner(row, row.icon:IsShown())
	end
	for i = visible + 1, #rows do
		rows[i]:Hide()
	end
end

-- Data ---------------------------------------------------------------------------------

local function FetchSession(kind, id, sessionType)
	local api = C_DamageMeter
	if not (api and T[kind]) then return end
	local ok, session
	if id then
		ok, session = pcall(api.GetCombatSessionFromID, id, T[kind])
	else
		ok, session = pcall(api.GetCombatSessionFromType, S[sessionType], T[kind])
	end
	return ok and session or nil
end

local function GetSession()
	return FetchSession(state.type, sessionID, state.sessionType)
end

-- The open source's spells in the picked stat and fight.
local function GetSource()
	local api = C_DamageMeter
	if not (api and source) then return end
	local kind = T[state.type]
	local ok, data
	if sessionID then
		ok, data = pcall(api.GetCombatSessionSourceFromID, sessionID, kind, source.guid, source.creatureID)
	else
		ok, data = pcall(api.GetCombatSessionSourceFromType, S[state.sessionType], kind, source.guid, source.creatureID)
	end
	return ok and data or nil
end

local function PastSessions()
	local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
	return ok and list or {}
end

local function PastName(past)
	local name = past.name
	if Secret(name) or not name or name == '' then
		return FIGHT_NAME:format(past.sessionID)
	end
	return name
end

local function TypeDuration(sessionType)
	if not C_DamageMeter.GetSessionDurationSeconds then return end
	local ok, seconds = pcall(C_DamageMeter.GetSessionDurationSeconds, S[sessionType])
	if ok then return seconds end
end

-- Overall and Current, then past fights, newest first. Entries:
-- { sessionType or id, name, seconds }.
local function SessionEntries()
	local list = {
		{ sessionType = 'Overall', name = OVERALL_NAME, seconds = TypeDuration('Overall') },
		{ sessionType = 'Current', name = CURRENT_NAME, seconds = TypeDuration('Current') },
	}
	local past = PastSessions()
	for i = #past, 1, -1 do
		local id = past[i].sessionID
		if not Secret(id) and id then
			list[#list + 1] = { id = id, name = PastName(past[i]), seconds = past[i].durationSeconds }
		end
	end
	return list
end

local function IsPicked(entry)
	if entry.id then return entry.id == sessionID end
	return not sessionID and entry.sessionType == state.sessionType
end

local function SessionName()
	if not sessionID then
		return state.sessionType == 'Overall' and OVERALL_NAME or CURRENT_NAME
	end
	for _, past in ipairs(PastSessions()) do
		if not Secret(past.sessionID) and past.sessionID == sessionID then
			return PastName(past)
		end
	end
	return FIGHT_NAME:format(sessionID)
end

local function Duration(session)
	local seconds = session and session.durationSeconds
	if not Present(seconds) and not sessionID then
		seconds = TypeDuration(state.sessionType)
	end
	if Secret(seconds) or not seconds or seconds <= 0 then return end
	return Clock(seconds)
end

-- A stat's total in a fight: the count of deaths, nothing for rates.
local function SessionTotal(kind, session)
	if not session or PER_SECOND[kind] then return '' end
	if kind == 'Deaths' then
		return tostring(#(session.combatSources or {}))
	end
	return Number(session.totalAmount)
end

local function ValueText(src)
	if state.type == 'Deaths' then
		return ''
	elseif PER_SECOND[state.type] then
		return Number(src.amountPerSecond) .. ' (' .. Number(src.totalAmount) .. ')'
	elseif COUNTS[state.type] then
		return Number(src.totalAmount)
	end
	return Number(src.totalAmount) .. ' (' .. Number(src.amountPerSecond) .. ')'
end

local function IsOwn(src)
	local own = src.isLocalPlayer
	return not Secret(own) and own == true
end

local function ClassColor(class)
	local color = not Secret(class) and class and RAID_CLASS_COLORS[class]
	if color then
		return color.r, color.g, color.b
	end
	return unpack(NEUTRAL)
end

local function SpellName(id)
	if not Present(id) or not C_Spell then return end
	local ok, name = pcall(C_Spell.GetSpellName, id)
	if ok and Present(name) then return name end
end

local function SpellIcon(id)
	if not Present(id) or not C_Spell then return NO_ICON end
	local ok, icon = pcall(C_Spell.GetSpellTexture, id)
	if ok and Present(icon) then return icon end
	return NO_ICON
end

local TYPE_LIST = {} -- { kind, color }, in CATEGORIES order
for _, category in ipairs(CATEGORIES) do
	for _, kind in ipairs(category.types) do
		if T[kind] then
			TYPE_LIST[#TYPE_LIST + 1] = { kind = kind, color = category.color }
		end
	end
end

-- Rows ---------------------------------------------------------------------------------

-- Colour, fill and text of one row; amount, max and icon may be secret.
local function FillRow(row, r, g, b, name, value, amount, max, icon)
	local withIcon = Present(icon)
	r, g, b = r * FILL_SHADE, g * FILL_SHADE, b * FILL_SHADE
	row.bar:SetStatusBarColor(r, g, b)
	row.bg:SetColorTexture(r * BG_SHADE, g * BG_SHADE, b * BG_SHADE)
	local tr, tg, tb = r + (1 - r) * TEXT_TINT, g + (1 - g) * TEXT_TINT, b + (1 - b) * TEXT_TINT
	row.name:SetTextColor(tr, tg, tb)
	row.value:SetTextColor(tr, tg, tb)

	if not Present(max) then max = 1 end
	if not Present(amount) then amount = 0 end
	row.bar:SetMinMaxValues(0, max)
	row.bar:SetValue(amount)

	if withIcon ~= row.icon:IsShown() then
		PlaceInner(row, withIcon)
	end
	if withIcon then
		row.icon:SetTexture(icon)
	end
	row.name:SetText(name)
	row.value:SetText(value)
	row:Show()
end

local function Picked(text)
	return ('|cff%s%s|r'):format(TITLE_COLOR, text)
end

-- Shows `count` rows from the scroll offset; fill(row, index) fills one.
local function ShowRows(count, fill, pinned)
	offset = math.max(0, math.min(offset, count - visible))
	for i = 1, visible do
		local index = offset + i
		-- A pinned entry (your own bar) takes the last row when it's out of view.
		if i == visible and pinned and (pinned > offset + visible or pinned <= offset) then
			index = pinned
		end
		local row = rows[i]
		row.data = nil
		if index <= count then
			fill(row, index)
		else
			row:Hide()
		end
	end
end

local function ShowTypes()
	ShowRows(#TYPE_LIST, function(row, index)
		local entry = TYPE_LIST[index]
		local name = TYPE_NAMES[entry.kind]
		if entry.kind == state.type then name = Picked(name) end
		local session = FetchSession(entry.kind, sessionID, state.sessionType)
		local r, g, b = unpack(entry.color)
		FillRow(row, r, g, b, name, SessionTotal(entry.kind, session), 1, 1)
		row.data = entry.kind
	end)
end

local function ShowSessions()
	local entries = SessionEntries()
	local longest = 0
	for _, entry in ipairs(entries) do
		local seconds = entry.seconds
		if not Secret(seconds) and seconds and seconds > longest then
			longest = seconds
		end
	end
	ShowRows(#entries, function(row, index)
		local entry = entries[index]
		local seconds = entry.seconds
		if Secret(seconds) or not seconds then seconds = 0 end
		local name = entry.name
		if IsPicked(entry) then name = Picked(name) end
		local session = FetchSession(state.type, entry.id, entry.sessionType)
		-- The total may be a secret string: never compared, only joined.
		local value = SessionTotal(state.type, session)
		if seconds > 0 then
			local blank = not session or PER_SECOND[state.type]
			value = blank and Clock(seconds) or value .. '  ' .. Clock(seconds)
		end
		local r, g, b = unpack(NEUTRAL)
		FillRow(row, r, g, b, name, value, seconds, math.max(longest, 1))
		row.data = entry
	end)
end

local function ShowSources(session)
	local sources = session and session.combatSources or {}
	local own
	for i, src in ipairs(sources) do
		if IsOwn(src) then
			own = i
			break
		end
	end
	local deaths = state.type == 'Deaths'
	ShowRows(#sources, function(row, index)
		local src = sources[index]
		local name = src.name
		if not Present(name) then
			name = UNKNOWN or '?'
		elseif not Secret(name) and Ambiguate then
			name = Ambiguate(name, 'short')
		end
		local r, g, b = ClassColor(src.classFilename)
		FillRow(row, r, g, b, index .. '. ' .. name, ValueText(src),
			deaths and 1 or src.totalAmount, deaths and 1 or session.maxAmount)
		row.data = src
	end, own)
end

local function ShowSpells()
	local data = GetSource()
	local spells = data and data.combatSpells or {}
	local max = data and data.maxAmount
	if not Present(max) and spells[1] then max = spells[1].totalAmount end
	ShowRows(#spells, function(row, index)
		local spell = spells[index]
		local details = spell.combatSpellDetails
		local unit
		if state.type == 'EnemyDamageTaken' and details then
			unit = details.unitName
		end
		local name, r, g, b
		if Present(unit) then
			-- Enemy damage taken: an attacker, not a spell.
			name = unit
			r, g, b = ClassColor(details.unitClassFilename)
		else
			name = SpellName(spell.spellID)
			if not Present(name) then name = MELEE or UNKNOWN or '?' end
			local pet = spell.creatureName
			if Secret(pet) or (pet and pet ~= '') then
				name = name .. ' (' .. pet .. ')'
			end
			r, g, b = ClassColor(source.class)
		end
		FillRow(row, r, g, b, name, ValueText(spell), spell.totalAmount, max, SpellIcon(spell.spellID))
	end)
end

-- Title ----------------------------------------------------------------------------------

local function UpdateTitle(session)
	local view = state.view
	local left
	if view == 'types' then
		left = STATS_NAME
	elseif view == 'spells' then
		left = source and source.name
		if not Present(left) then left = UNKNOWN or '?' end
		left = left .. ' · ' .. TYPE_NAMES[state.type]
	else
		left = TYPE_NAMES[state.type]
	end
	titleText:SetText(Picked(left))

	local right = SessionName()
	local duration = Duration(session)
	if duration then
		right = right .. ' ' .. duration
	end
	segmentText:SetText(('|cff%s%s|r'):format(DIM_COLOR, right))
	segment:SetWidth(segmentText:GetStringWidth() + 2 * INSET)
end

local function Refresh()
	local session = GetSession()
	UpdateTitle(session)
	if state.collapsed then return end

	local view = state.view
	if view == 'types' then
		ShowTypes()
	elseif view == 'sessions' then
		ShowSessions()
	elseif view == 'spells' then
		ShowSpells()
	else
		ShowSources(session)
	end
end

-- Layout -------------------------------------------------------------------------------

-- Above the window, or at its bottom when collapsed.
local function PlaceTitle()
	title:ClearAllPoints()
	title:SetHeight(ns.Snap(title, ROW_HEIGHT))
	local point = state.collapsed and 'BOTTOM' or 'TOP'
	title:SetPoint('BOTTOMLEFT', holder, point .. 'LEFT')
	title:SetPoint('BOTTOMRIGHT', holder, point .. 'RIGHT')
	body:SetShown(not state.collapsed)
end

-- Anchored to the minimap holder; the width follows the chat.
local function Place()
	local chat, minimap = ns.chat, ns.minimap
	if not (chat and minimap and chat:GetWidth() > 0 and minimap:GetWidth() > 0) then return end
	local gap = ns.Pixels(minimap, GAP)
	local width = chat:GetWidth() - minimap:GetWidth() - gap
	if width < 1 then return end
	holder:ClearAllPoints()
	holder:SetPoint('TOPLEFT', minimap, 'TOPRIGHT', gap, 0)
	holder:SetPoint('BOTTOMRIGHT', minimap, 'BOTTOMRIGHT', gap + width, 0)
	PlaceTitle()
	LayoutRows()
	Refresh()
end

-- Input --------------------------------------------------------------------------------

local function SetView(view)
	state.view = view
	if view ~= 'spells' then
		source = nil
	end
	offset = 0
	Refresh()
end

local function Up()
	if UP[state.view] then
		SetView(UP[state.view])
	end
end

-- A source's spells; its GUID must be plain (see the top).
local function OpenSource(src)
	local guid = src.sourceGUID
	if Secret(guid) then
		guid = IsOwn(src) and UnitGUID('player') or nil
	end
	local creatureID = src.sourceCreatureID
	if Secret(creatureID) then
		creatureID = nil
	end
	if not (guid or creatureID) then return end
	local name = src.name
	if Present(name) and not Secret(name) and Ambiguate then
		name = Ambiguate(name, 'short')
	end
	local class = src.classFilename
	source = { guid = guid, creatureID = creatureID, name = name,
		class = not Secret(class) and class or nil }
	SetView('spells')
end

local SELECT = {
	types = function(kind)
		state.type = kind
		SetView('sessions')
	end,
	sessions = function(entry)
		if entry.id then
			sessionID = entry.id
		else
			sessionID = nil
			state.sessionType = entry.sessionType
		end
		SetView('sources')
	end,
	sources = function(src)
		if state.type == 'Deaths' then
			local id = src.deathRecapID
			if Present(id) and not Secret(id) and id > 0 and OpenDeathRecapUI then
				OpenDeathRecapUI(id)
			end
		else
			OpenSource(src)
		end
	end,
}

function OnRowClick(row, button)
	if button == 'RightButton' then
		Up()
	elseif row.data ~= nil and SELECT[state.view] then
		SELECT[state.view](row.data)
	end
end

-- Report -------------------------------------------------------------------------------

-- The heading and up to `count` lines for the open meter or breakdown, or
-- nil while any of it is secret.
local function ReportLines(count)
	local session = GetSession()
	local heading = TYPE_NAMES[state.type]
	local list = {}
	if state.view == 'spells' and source then
		local name = source.name
		if not Present(name) then name = UNKNOWN or '?' end
		heading = name .. ': ' .. heading
		local data = GetSource()
		for i, spell in ipairs(data and data.combatSpells or {}) do
			if i > count then break end
			local name = SpellName(spell.spellID)
			if not Present(name) then name = MELEE or UNKNOWN or '?' end
			list[i] = i .. '. ' .. name .. ' ' .. ValueText(spell)
		end
	else
		for i, src in ipairs(session and session.combatSources or {}) do
			if i > count then break end
			local name = src.name
			if not Present(name) then
				name = UNKNOWN or '?'
			elseif not Secret(name) and Ambiguate then
				name = Ambiguate(name, 'short')
			end
			list[i] = i .. '. ' .. name .. ' ' .. ValueText(src)
		end
	end
	local fight = SessionName()
	local duration = Duration(session)
	if duration then
		fight = fight .. ' ' .. duration
	end
	table.insert(list, 1, ('%s (%s)'):format(heading, fight))
	for _, line in ipairs(list) do
		if Secret(line) then return end
	end
	return list
end

local function Report(channel, target)
	local lines = ReportLines(reportLines)
	if not lines then
		DEFAULT_CHAT_FRAME:AddMessage(REPORT_SECRET)
		return
	end
	local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
	for _, line in ipairs(lines) do
		send(strtrim(line), channel, nil, target)
	end
end

local function ReportMenu(_, root)
	root:CreateTitle(REPORT_NAME)
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
		root:CreateButton(INSTANCE_CHAT or 'Instance', function() Report('INSTANCE_CHAT') end)
	end
	if IsInRaid() then
		root:CreateButton(RAID or 'Raid', function() Report('RAID') end)
	elseif IsInGroup(LE_PARTY_CATEGORY_HOME) then
		root:CreateButton(PARTY or 'Party', function() Report('PARTY') end)
	end
	if IsInGuild() then
		root:CreateButton(GUILD or 'Guild', function() Report('GUILD') end)
	end
	root:CreateButton(SAY or 'Say', function() Report('SAY') end)
	if UnitIsPlayer('target') and not UnitIsUnit('target', 'player') then
		local name = GetUnitName('target', true)
		if not Secret(name) and name then
			root:CreateButton((WHISPER or 'Whisper') .. ' ' .. name, function() Report('WHISPER', name) end)
		end
	end
	root:CreateDivider()
	for _, count in ipairs(REPORT_LINES) do
		root:CreateRadio(('%d lines'):format(count), function() return reportLines == count end,
			function() reportLines = count end)
	end
end

StaticPopupDialogs.MINIUI_METER_CLEAR = {
	text = CLEAR_TEXT,
	button1 = YES,
	button2 = NO,
	OnAccept = function() C_DamageMeter.ResetAllCombatSessions() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

title:SetScript('OnClick', function(self, button)
	if IsShiftKeyDown() then
		state.collapsed = not state.collapsed
		PlaceTitle()
		Refresh()
	elseif button == 'RightButton' then
		StaticPopup_Show('MINIUI_METER_CLEAR')
	else
		MenuUtil.CreateContextMenu(self, ReportMenu)
	end
end)

body:SetScript('OnMouseUp', function(_, button)
	if button == 'RightButton' then
		Up()
	end
end)

body:SetScript('OnMouseWheel', function(_, delta)
	offset = math.max(0, offset - delta)
	Refresh()
end)

-- Updates ------------------------------------------------------------------------------

local dirty, elapsed = true, 0
holder:SetScript('OnUpdate', function(_, delta)
	elapsed = elapsed + delta
	if elapsed < REFRESH then return end
	elapsed = 0
	-- In combat the timer runs and the numbers change between events.
	if dirty or UnitAffectingCombat('player') then
		dirty = false
		Refresh()
	end
end)

local EVENTS = {
	'DAMAGE_METER_COMBAT_SESSION_UPDATED',
	'DAMAGE_METER_CURRENT_SESSION_UPDATED',
	'DAMAGE_METER_RESET',
	'PLAYER_REGEN_ENABLED', -- one last redraw with the final numbers
}

holder:RegisterEvent('PLAYER_LOGIN')
holder:RegisterEvent('PLAYER_LOGOUT')
holder:SetScript('OnEvent', function(_, event)
	if event == 'PLAYER_LOGIN' then
		local saved = miniuiMeterDB
		if type(saved) == 'table' then
			if T[saved.type] then state.type = saved.type end
			if S[saved.sessionType] then state.sessionType = saved.sessionType end
			if KEPT_VIEWS[saved.view] then state.view = saved.view end
			state.collapsed = saved.collapsed == true
		end
		SetCVar('damageMeterEnabled', 0) -- Blizzard's window; the data stays
		for _, name in ipairs(EVENTS) do
			if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(name) then
				holder:RegisterEvent(name)
			end
		end
		Place()
	elseif event == 'PLAYER_LOGOUT' then
		miniuiMeterDB = {
			type = state.type,
			sessionType = state.sessionType,
			view = KEPT_VIEWS[state.view] and state.view or 'sources',
			collapsed = state.collapsed,
		}
	else
		if event == 'DAMAGE_METER_RESET' then
			sessionID = nil
			if state.view == 'spells' then
				state.view = 'sources'
				source = nil
			end
		end
		dirty = true
	end
end)

-- The chat and minimap set their sizes whenever they're placed.
hooksecurefunc(ns.chat, 'SetSize', Place)
hooksecurefunc(ns.minimap, 'SetSize', Place)
