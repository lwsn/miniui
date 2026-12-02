local _, ns = ...

-- Cooldown timeline, 1px below action bar 1 and as wide: a strip with a log
-- time scale (ready at the left, 5 min and longer pinned at the right) where
-- the icon of each spell or trinket on cooldown slides left as it gets
-- closer to ready. Longer cooldowns draw on top.
--
-- Remaining time is secret in combat, so Lua never knows where an icon is.
-- Each tracked cooldown has an invisible StatusBar across the track; its
-- value is the remaining time mapped through the log scale (a curve, which
-- the client evaluates), and the icon is anchored to the fill's right edge,
-- so the client moves it. The same trick as Plater's interrupt-ready marker
-- (Plater/Plater_Interrupts.lua).
--
-- Not protected and not anchored to bar 1 (that would stop it being shown or
-- moved in combat); it follows bar 1 through ns.actionbar.onLayout. The pet
-- bar and leave-vehicle button sit below it (actionbars/petbar.lua).

local GAP = 1 -- physical pixels below bar 1
local MAX = 300 -- seconds at the right end
local MIN_COOLDOWN = 2 -- seconds: spells with a shorter base cooldown aren't tracked
local TRINKET_SLOTS = { INVSLOT_TRINKET1 or 13, INVSLOT_TRINKET2 or 14 }
local TRINKET_DEFAULT = 120 -- seconds, until a trinket's real cooldown has been seen

local BACKGROUND = { 0, 0, 0, 0.5 } -- like the damage meter
-- Tick lines: one pixel column, a vertical gradient from the border's black
-- at the strip's edges to white (60%) at the centre. Drawn as two halves.
local TICK_EDGE = CreateColor(0, 0, 0, 1)
local TICK_CENTER = CreateColor(1, 1, 1, 0.6)
local LABEL = { 0.55, 0.55, 0.55 }
local MARKS = { { 5, '5' }, { 10, '10' }, { 30, '30' }, { 60, '1m' }, { 120, '2m' } }

local bar1 = ns.actionbar

-- Scale ---------------------------------------------------------------------------

-- Seconds where the scale turns from roughly linear to logarithmic. Higher
-- slows the last seconds and squeezes the long end: at 5 an icon moves about
-- 8px/s as it reaches ready (29px/s at 1), and 1 min sits at 62%.
local KNEE = 5
local LOG_MAX = math.log(1 + MAX / KNEE)

-- Fraction of the track for `t` seconds remaining.
local function Position(t)
	return math.log(1 + math.min(math.max(t, 0), MAX) / KNEE) / LOG_MAX
end

-- Seconds sampled for the curves; the curves are linear between them.
local SAMPLES = { 0, 0.25, 0.5, 1, 1.5, 2, 3, 4, 5, 7, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, MAX }

local function NewCurve(type)
	local curve = C_CurveUtil.CreateCurve()
	curve:SetType(type or Enum.LuaCurveType.Linear)
	return curve
end

-- Remaining seconds -> track fraction.
local SECONDS = NewCurve()
for _, t in ipairs(SAMPLES) do
	SECONDS:AddPoint(t, Position(t))
end
SECONDS:AddPoint(MAX * 1000, 1)

-- Remaining fraction -> track fraction, for a cooldown `total` seconds long.
-- The fallback for when SECONDS can't take a secret input (see Advance):
-- in combat `total` is the last length seen out of combat, or the base
-- cooldown, so haste or cooldown reduction can put the icon slightly off.
local function PercentCurve(total)
	local curve = NewCurve()
	for _, t in ipairs(SAMPLES) do
		if t >= total then
			break
		end
		curve:AddPoint(t / total, Position(t))
	end
	if total > MAX then
		curve:AddPoint(MAX / total, 1)
	end
	curve:AddPoint(1, Position(total))
	return curve
end

-- Remaining fraction -> alpha: hidden once the time has run out, before the
-- next cooldown event comes to say so.
local RUNNING = NewCurve(Enum.LuaCurveType.Step)
RUNNING:AddPoint(0, 0)
RUNNING:AddPoint(0.0005, 1)

-- Frame ---------------------------------------------------------------------------

local bar = CreateFrame('Frame', 'miniuiCooldownBar', UIParent)
ns.cooldownbar = bar

local background = bar:CreateTexture(nil, 'BACKGROUND')
background:SetColorTexture(unpack(BACKGROUND))

local edges = {}
for i = 1, 4 do
	edges[i] = bar:CreateTexture(nil, 'BORDER')
	edges[i]:SetColorTexture(0, 0, 0, 1)
end

-- The span icons ride along: inset half an icon at each end, so an icon at
-- 0 or MAX lines up with the bar's end.
local track = CreateFrame('Frame', nil, bar)

-- Tick lines draw over the icons (raised above them in Scan); their labels
-- stay on the bar, behind.
local overlay = CreateFrame('Frame', nil, bar)
overlay:SetAllPoints()

local ticks = {}
for i, mark in ipairs(MARKS) do
	local line = {}
	for half = 1, 2 do
		local texture = overlay:CreateTexture(nil, 'OVERLAY')
		texture:SetColorTexture(1, 1, 1, 1)
		line[half] = texture
	end
	-- VERTICAL gradients run from the bottom colour to the top colour.
	line[1]:SetGradient('VERTICAL', TICK_CENTER, TICK_EDGE) -- top half
	line[2]:SetGradient('VERTICAL', TICK_EDGE, TICK_CENTER) -- bottom half
	local label = ns.CreateText(bar, 9, 'regular')
	label:SetTextColor(unpack(LABEL))
	label:SetText(mark[2])
	ticks[i] = { t = mark[1], line = line, label = label }
end

local entries = {} -- by key: 'spell:<id>' or 'slot:<inventory slot>'
local active = {} -- the tracked entries, in draw order

local function CreateEntry()
	local entry = {}

	local status = CreateFrame('StatusBar', nil, track)
	status:SetAllPoints(track)
	status:SetMinMaxValues(0, 1)
	status:SetValue(0)
	status:SetStatusBarTexture(ns.media.texture)
	status:GetStatusBarTexture():SetAlpha(0)
	entry.status = status

	-- outer: hidden while the duration is zero (set on cooldown events);
	-- inner: hidden once the time has run out (every frame).
	local outer = CreateFrame('Frame', nil, bar)
	outer:SetAlpha(0)
	entry.outer = outer

	local inner = CreateFrame('Frame', nil, outer)
	inner:SetAllPoints()
	entry.inner = inner

	local plate = inner:CreateTexture(nil, 'BACKGROUND')
	plate:SetAllPoints()
	plate:SetColorTexture(0, 0, 0, 1)

	local icon = inner:CreateTexture(nil, 'ARTWORK')
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	entry.icon = icon

	return entry
end

-- Layout --------------------------------------------------------------------------

local size = 0 -- icon side in pixels, border included

local function PlaceEntry(entry)
	local px = ns.Pixels(bar, 1)
	entry.outer:SetSize(size * px, size * px)
	entry.outer:ClearAllPoints()
	entry.outer:SetPoint('TOPLEFT', entry.status:GetStatusBarTexture(), 'TOPRIGHT', -math.floor(size / 2) * px, 0)
	entry.icon:ClearAllPoints()
	entry.icon:SetPoint('TOPLEFT', px, -px)
	entry.icon:SetPoint('BOTTOMRIGHT', -px, px)
end

local function Place()
	local px = ns.Pixels(bar, 1)
	local cx, cy = UIParent:GetCenter()
	local x = math.floor((bar1:GetLeft() - cx) / px + 0.5)
	local y = math.floor((bar1:GetBottom() - cy) / px + 0.5) - GAP
	local width = math.floor(bar1:GetWidth() / px + 0.5)
	size = ns.layout.CooldownPixels(bar)

	bar:SetSize(width * px, size * px)
	bar:ClearAllPoints()
	bar:SetPoint('TOPLEFT', UIParent, 'CENTER', x * px, y * px)

	background:SetPoint('TOPLEFT', px, -px)
	background:SetPoint('BOTTOMRIGHT', -px, px)
	local t, l, b, r = unpack(edges)
	t:SetPoint('TOPLEFT') t:SetPoint('TOPRIGHT') t:SetHeight(px)
	b:SetPoint('BOTTOMLEFT') b:SetPoint('BOTTOMRIGHT') b:SetHeight(px)
	l:SetPoint('TOPLEFT') l:SetPoint('BOTTOMLEFT') l:SetWidth(px)
	r:SetPoint('TOPRIGHT') r:SetPoint('BOTTOMRIGHT') r:SetWidth(px)

	local left = math.floor(size / 2)
	local span = width - size
	track:ClearAllPoints()
	track:SetPoint('TOPLEFT', bar, 'TOPLEFT', left * px, 0)
	track:SetSize(span * px, size * px)

	for _, tick in ipairs(ticks) do
		local tx = left + math.floor(Position(tick.t) * span + 0.5)
		-- Between the top and bottom border; the top half gets the odd pixel.
		local inner = size - 2
		local upper = math.ceil(inner / 2)
		local top, bottom = tick.line[1], tick.line[2]
		top:ClearAllPoints()
		top:SetPoint('TOPLEFT', bar, 'TOPLEFT', tx * px, -px)
		top:SetSize(px, upper * px)
		bottom:ClearAllPoints()
		bottom:SetPoint('TOPLEFT', bar, 'TOPLEFT', tx * px, -(1 + upper) * px)
		bottom:SetSize(px, (inner - upper) * px)
		tick.label:ClearAllPoints()
		tick.label:SetPoint('LEFT', bar, 'TOPLEFT', (tx + 2) * px, -math.floor(size / 2) * px)
	end

	for _, entry in pairs(entries) do
		PlaceEntry(entry)
	end
end

-- Cooldowns -----------------------------------------------------------------------

local function IsSecret(value)
	return issecretvalue and issecretvalue(value)
end

-- Remembers a cooldown's real length while it can be read.
local function SetTotal(entry, total)
	if total and not IsSecret(total) and total > 1.5 and total ~= entry.total then
		entry.total = total
		entry.curve = PercentCurve(total)
	end
end

local function UpdateEntry(entry)
	local duration
	if entry.spellID then
		duration = C_Spell.GetSpellCooldownDuration(entry.spellID, true)
		local info = C_Spell.GetSpellCooldown(entry.spellID)
		if info and not IsSecret(info.isOnGCD) and not info.isOnGCD then
			SetTotal(entry, info.duration)
		end
	else
		local start, length, enable = GetInventoryItemCooldown('player', entry.slot)
		if not IsSecret(enable) and (not enable or enable == 0) then
			start, length = 0, 0
		end
		SetTotal(entry, length)
		entry.timer = entry.timer or C_DurationUtil.CreateDuration()
		entry.timer:SetTimeFromStart(start or 0, length or 0)
		duration = entry.timer
	end

	entry.duration = duration
	if duration then
		entry.outer:SetAlphaFromBoolean(duration:IsZero(), 0, 1)
	else
		entry.outer:SetAlpha(0)
	end
end

local function UpdateAll()
	for _, entry in ipairs(active) do
		UpdateEntry(entry)
	end
end

-- Whether SECONDS:Evaluate takes a secret input: nil until the first try in
-- combat, then true or false. False switches to the per-cooldown percent
-- curves.
local secretSeconds

local function Advance(entry)
	local duration = entry.duration
	local remaining = duration:GetRemainingDuration()
	if not IsSecret(remaining) then
		entry.status:SetValue(Position(remaining))
		entry.inner:SetAlpha(remaining > 0 and 1 or 0)
		return
	end
	if secretSeconds == nil then
		secretSeconds = pcall(SECONDS.Evaluate, SECONDS, remaining)
	end
	if secretSeconds then
		entry.status:SetValue(SECONDS:Evaluate(remaining))
	else
		entry.status:SetValue(duration:EvaluateRemainingPercent(entry.curve))
	end
	entry.inner:SetAlpha(duration:EvaluateRemainingPercent(RUNNING))
end

bar:SetScript('OnUpdate', function()
	for _, entry in ipairs(active) do
		if entry.duration then
			Advance(entry)
		end
	end
end)

-- Scan ----------------------------------------------------------------------------

local function Track(found, key, total, texture)
	local entry = entries[key]
	if not entry then
		entry = CreateEntry()
		entries[key] = entry
		PlaceEntry(entry)
	end
	entry.base = total
	if not entry.total then
		entry.total = total
		entry.curve = PercentCurve(total)
	end
	entry.icon:SetTexture(texture)
	found[#found + 1] = entry
	return entry
end

local function ScanSpells(found)
	local bank = Enum.SpellBookSpellBank.Player
	local names = {}
	for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
		local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
		if info and not info.isGuild and not info.shouldHide and (info.offSpecID or 0) == 0 then
			for index = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
				local item = C_SpellBook.GetSpellBookItemInfo(index, bank)
				local spellID = item and item.spellID
				if spellID and item.itemType == Enum.SpellBookItemType.Spell and not item.isPassive
					and not item.isOffSpec and not names[item.name or spellID] then
					local ms = GetSpellBaseCooldown(spellID)
					if ms and ms >= MIN_COOLDOWN * 1000 then
						names[item.name or spellID] = true -- ranks share a cooldown
						local entry = Track(found, 'spell:' .. spellID, ms / 1000, C_Spell.GetSpellTexture(spellID) or item.iconID)
						entry.spellID = spellID
					end
				end
			end
		end
	end
end

local function ScanTrinkets(found)
	for _, slot in ipairs(TRINKET_SLOTS) do
		local link = GetInventoryItemLink('player', slot)
		local _, spellID = link and C_Item.GetItemSpell(link)
		if spellID then
			local entry = Track(found, 'slot:' .. slot, TRINKET_DEFAULT, GetInventoryItemTexture('player', slot))
			entry.slot = slot
			if entry.link ~= link then
				-- Another trinket in the slot: forget the old one's length.
				entry.link = link
				entry.total = TRINKET_DEFAULT
				entry.curve = PercentCurve(TRINKET_DEFAULT)
			end
			entry.base = entry.total -- sorts by the length seen, once seen
		end
	end
end

local function Scan()
	local found = {}
	ScanSpells(found)
	ScanTrinkets(found)

	for _, entry in pairs(entries) do
		entry.tracked = false
	end
	-- Longer cooldowns on top.
	table.sort(found, function(a, b)
		return a.base < b.base
	end)
	local level = track:GetFrameLevel() + 1
	for i, entry in ipairs(found) do
		entry.tracked = true
		entry.outer:SetFrameLevel(level + i * 2)
		entry.outer:Show()
	end
	for _, entry in pairs(entries) do
		if not entry.tracked then
			entry.outer:Hide()
			entry.duration = nil
		end
	end
	overlay:SetFrameLevel(level + (#found + 1) * 2)
	active = found
	UpdateAll()
end

-- Spell and talent changes come in bursts; scan once after them.
local scanQueued = false
local function QueueScan()
	if not scanQueued then
		scanQueued = true
		C_Timer.After(0.2, function()
			scanQueued = false
			Scan()
		end)
	end
end

-- Events --------------------------------------------------------------------------

local EVENTS = {
	SPELL_UPDATE_COOLDOWN = UpdateAll,
	BAG_UPDATE_COOLDOWN = UpdateAll,
	PLAYER_REGEN_ENABLED = UpdateAll, -- re-read lengths now they're visible
	SPELLS_CHANGED = QueueScan,
	PLAYER_TALENT_UPDATE = QueueScan,
	ACTIVE_TALENT_GROUP_CHANGED = QueueScan,
	TRAIT_CONFIG_UPDATED = QueueScan,
	PLAYER_EQUIPMENT_CHANGED = function(slot)
		for _, trinket in ipairs(TRINKET_SLOTS) do
			if slot == trinket then
				QueueScan()
			end
		end
	end,
	PLAYER_ENTERING_WORLD = QueueScan,
}

for event in next, EVENTS do
	if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
		bar:RegisterEvent(event)
	end
end
bar:SetScript('OnEvent', function(_, event, ...)
	EVENTS[event](...)
end)

table.insert(bar1.onLayout, Place)
