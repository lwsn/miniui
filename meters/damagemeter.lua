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
-- Title row: the meter type on the left, the fight and its duration on the
-- right. Left-click either to pick it; right-click anywhere collapses or
-- expands.
--
-- Bars fill the window from the top: 1px black borders shared between
-- neighbours, the class colour darkened like the unit frames' bars, its
-- background shaded by BG_SHADE and the text tinted by TEXT_TINT. Your own
-- bar takes the last row when it would be scrolled or cut off. Mouse wheel
-- scrolls. Deaths: click a bar for the death recap.
--
-- Secret values (names and amounts in combat) only ever go straight to
-- setters and AbbreviateNumbers. classFilename and isLocalPlayer stay
-- readable (EUI Damage Meters relies on the same).

local GAP = 1 -- physical pixels from the minimap
local ROW_HEIGHT = 20 -- UI units: the title row, like the chat's tab row
local BAR_HEIGHT = 16 -- UI units inside the border; the power and XP bars' height
local TEXT_SIZE = 12
local TITLE_SIZE = 12 -- the chat tabs'
local INSET = 4 -- UI units: text from the bar's and the row's left and right edges
local BACKGROUND = { 0, 0, 0, 0.3 } -- the chat's
local FILL_SHADE = 0.55 -- bar fill relative to the class colour
local NEUTRAL = { 0.5, 0.5, 0.5 } -- bars without a class (creatures)
local TITLE_COLOR = 'ffd100' -- like the selected chat tab
local DIM_COLOR = 'b3b3b3' -- the fight and timer; the chat's row buttons
local REFRESH = 0.5 -- seconds between redraws while there's something new

local BG_SHADE = ns.colors.BG_SHADE
local TEXT_TINT = ns.colors.TEXT_TINT
local TEXTURE = ns.media.texture

local T = Enum.DamageMeterType or {}
local S = Enum.DamageMeterSessionType or {}

-- Menu order, by category; types this client lacks drop out.
local CATEGORIES = {
	{ name = DAMAGE_METER_CATEGORY_DAMAGE or 'Damage', types = { 'DamageDone', 'Dps', 'DamageTaken', 'AvoidableDamageTaken', 'EnemyDamageTaken' } },
	{ name = DAMAGE_METER_CATEGORY_HEALING or 'Healing', types = { 'HealingDone', 'Hps', 'Absorbs' } },
	{ name = DAMAGE_METER_CATEGORY_ACTIONS or 'Actions', types = { 'Interrupts', 'Dispels', 'Deaths' } },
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

-- State: kept per character.
local state = { type = 'DamageDone', sessionType = 'Current', collapsed = false }
local sessionID -- a past fight, when one is picked; not kept

-- Frames -------------------------------------------------------------------------------

local holder = CreateFrame('Frame', 'miniuiMeter', UIParent)
holder:SetFrameStrata('LOW')
ns.meter = holder

local body = CreateFrame('Frame', nil, holder)
body:SetAllPoints()
body:EnableMouseWheel(true)
local background = body:CreateTexture(nil, 'BACKGROUND')
background:SetAllPoints()
background:SetColorTexture(unpack(BACKGROUND))

local title = CreateFrame('Button', nil, holder)
title:RegisterForClicks('LeftButtonUp', 'RightButtonUp')
-- The fight: its own button over the right end of the row, as wide as its
-- text (UpdateTitle).
local segment = CreateFrame('Button', nil, title)
segment:RegisterForClicks('LeftButtonUp', 'RightButtonUp')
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

local function CreateRow(i)
	local row = CreateFrame('Button', nil, body)
	row:RegisterForClicks('LeftButtonUp')

	local border = row:CreateTexture(nil, 'BACKGROUND', nil, -8)
	border:SetAllPoints()
	border:SetColorTexture(0, 0, 0, 1)
	row.bg = row:CreateTexture(nil, 'BACKGROUND', nil, -7)

	local bar = CreateFrame('StatusBar', nil, row)
	bar:SetStatusBarTexture(TEXTURE)
	row.bar = bar

	row.value = ns.CreateText(bar, TEXT_SIZE)
	row.value:SetJustifyH('RIGHT')
	row.value:SetPoint('RIGHT', -INSET, 0)
	row.name = ns.CreateText(bar, TEXT_SIZE)
	row.name:SetJustifyH('LEFT')
	row.name:SetWordWrap(false)
	row.name:SetPoint('LEFT', INSET, 0)
	row.name:SetPoint('RIGHT', row.value, 'LEFT', -INSET, 0)

	row:SetScript('OnClick', function(self)
		local id = self.deathRecapID
		if Present(id) and not Secret(id) and id > 0 and OpenDeathRecapUI then
			OpenDeathRecapUI(id)
		end
	end)
	rows[i] = row
	return row
end

-- As many rows as fit, each sharing its top border with the one above.
local function LayoutRows()
	local px = ns.Pixels(body, 1)
	local rowPixels = math.max(1, math.floor(BAR_HEIGHT / px + 0.5)) + 2
	local height = math.floor(body:GetHeight() / px + 0.5)
	visible = math.max(0, math.floor((height - 1) / (rowPixels - 1)))
	for i = 1, visible do
		local row = rows[i] or CreateRow(i)
		local y = -(i - 1) * (rowPixels - 1) * px
		row:ClearAllPoints()
		row:SetPoint('TOPLEFT', body, 'TOPLEFT', 0, y)
		row:SetPoint('TOPRIGHT', body, 'TOPRIGHT', 0, y)
		row:SetHeight(rowPixels * px)
		for _, inner in ipairs({ row.bg, row.bar }) do
			inner:ClearAllPoints()
			inner:SetPoint('TOPLEFT', px, -px)
			inner:SetPoint('BOTTOMRIGHT', -px, px)
		end
	end
	for i = visible + 1, #rows do
		rows[i]:Hide()
	end
end

-- Data ---------------------------------------------------------------------------------

local function GetSession()
	local api = C_DamageMeter
	if not api then return end
	local kind = T[state.type]
	local ok, session
	if sessionID then
		ok, session = pcall(api.GetCombatSessionFromID, sessionID, kind)
	else
		ok, session = pcall(api.GetCombatSessionFromType, S[state.sessionType], kind)
	end
	return ok and session or nil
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
	if not Present(seconds) and not sessionID and C_DamageMeter.GetSessionDurationSeconds then
		seconds = C_DamageMeter.GetSessionDurationSeconds(S[state.sessionType])
	end
	if Secret(seconds) or not seconds or seconds <= 0 then return end
	return Clock(seconds)
end

local function UpdateTitle(session)
	titleText:SetText(('|cff%s%s|r'):format(TITLE_COLOR, TYPE_NAMES[state.type]))
	local text = SessionName()
	local duration = Duration(session)
	if duration then
		text = text .. ' ' .. duration
	end
	segmentText:SetText(('|cff%s%s|r'):format(DIM_COLOR, text))
	segment:SetWidth(segmentText:GetStringWidth() + 2 * INSET)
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

local function FillRow(row, src, index, maxAmount)
	local class = src.classFilename
	local color = not Secret(class) and class and RAID_CLASS_COLORS[class]
	local r, g, b
	if color then
		r, g, b = color.r, color.g, color.b
	else
		r, g, b = unpack(NEUTRAL)
	end
	r, g, b = r * FILL_SHADE, g * FILL_SHADE, b * FILL_SHADE
	row.bar:SetStatusBarColor(r, g, b)
	row.bg:SetColorTexture(r * BG_SHADE, g * BG_SHADE, b * BG_SHADE)
	local tr, tg, tb = r + (1 - r) * TEXT_TINT, g + (1 - g) * TEXT_TINT, b + (1 - b) * TEXT_TINT
	row.name:SetTextColor(tr, tg, tb)
	row.value:SetTextColor(tr, tg, tb)

	if state.type == 'Deaths' then
		row.bar:SetMinMaxValues(0, 1)
		row.bar:SetValue(1)
	else
		if not Present(maxAmount) then maxAmount = 1 end
		local amount = src.totalAmount
		if not Present(amount) then amount = 0 end
		row.bar:SetMinMaxValues(0, maxAmount)
		row.bar:SetValue(amount)
	end

	local name = src.name
	if not Present(name) then
		name = UNKNOWN or '?'
	elseif not Secret(name) and Ambiguate then
		name = Ambiguate(name, 'short')
	end
	row.name:SetText(index .. '. ' .. name)
	row.value:SetText(ValueText(src))
	row.deathRecapID = src.deathRecapID
	row:Show()
end

local function IsOwn(src)
	local own = src.isLocalPlayer
	return not Secret(own) and own == true
end

local function Refresh()
	local session = GetSession()
	UpdateTitle(session)
	if state.collapsed then return end

	local sources = session and session.combatSources or {}
	offset = math.max(0, math.min(offset, #sources - visible))

	local own
	for i, src in ipairs(sources) do
		if IsOwn(src) then
			own = i
			break
		end
	end

	for i = 1, visible do
		local index = offset + i
		-- Your own bar takes the last row when it's out of view.
		if i == visible and own and (own > offset + visible or own <= offset) then
			index = own
		end
		local src = sources[index]
		if src then
			FillRow(rows[i], src, index, session.maxAmount)
		else
			rows[i]:Hide()
		end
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

local function SetType(kind)
	state.type = kind
	offset = 0
	Refresh()
end

local function SetSession(kind, id)
	state.sessionType = kind or state.sessionType
	sessionID = id
	offset = 0
	Refresh()
end

local function TypeMenu(_, root)
	for _, category in ipairs(CATEGORIES) do
		local titled = false
		for _, kind in ipairs(category.types) do
			if T[kind] then
				if not titled then
					root:CreateTitle(category.name)
					titled = true
				end
				root:CreateRadio(TYPE_NAMES[kind], function() return state.type == kind end, function() SetType(kind) end)
			end
		end
	end
end

local function SessionMenu(_, root)
	local any = false
	for _, past in ipairs(PastSessions()) do
		local id = past.sessionID
		if not Secret(id) and id then
			local name = PastName(past)
			local seconds = past.durationSeconds
			if not Secret(seconds) and seconds then
				name = ('%s [%s]'):format(name, Clock(seconds))
			end
			root:CreateRadio(name, function() return sessionID == id end, function() SetSession(nil, id) end)
			any = true
		end
	end
	if any then
		root:CreateDivider()
	end
	root:CreateRadio(CURRENT_NAME, function() return not sessionID and state.sessionType == 'Current' end,
		function() SetSession('Current') end)
	root:CreateRadio(OVERALL_NAME, function() return not sessionID and state.sessionType == 'Overall' end,
		function() SetSession('Overall') end)
	root:CreateDivider()
	root:CreateButton(DAMAGE_METER_RESET_ALL_SESSIONS or 'Reset all fights', function()
		C_DamageMeter.ResetAllCombatSessions()
	end)
end

local function ToggleCollapsed()
	state.collapsed = not state.collapsed
	PlaceTitle()
	Refresh()
end

title:SetScript('OnClick', function(self, button)
	if button == 'RightButton' then
		ToggleCollapsed()
	else
		MenuUtil.CreateContextMenu(self, TypeMenu)
	end
end)

segment:SetScript('OnClick', function(self, button)
	if button == 'RightButton' then
		ToggleCollapsed()
	else
		MenuUtil.CreateContextMenu(self, SessionMenu)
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
		miniuiMeterDB = { type = state.type, sessionType = state.sessionType, collapsed = state.collapsed }
	else
		if event == 'DAMAGE_METER_RESET' then
			sessionID = nil
		end
		dirty = true
	end
end)

-- The chat and minimap set their sizes whenever they're placed.
hooksecurefunc(ns.chat, 'SetSize', Place)
hooksecurefunc(ns.minimap, 'SetSize', Place)
