local _, ns = ...

-- Tooltip lines:
--   * units: player names class coloured; the level line becomes the unit
--     frames' level text plus creature type or race, "48r+ beast",
--     "60 undead", and lines below that only repeat it ("Rogue") go;
--     a faction icon replaces the "Horde"/"Alliance" and "PvP" lines,
--     right-aligned on the name line, dimmed when not flagged;
--     the target and your threat share one line, "Target: Name · 85% threat"
--     (class coloured players, "You" in red)
--   * items: long "Equip:" stat lines shortened, "Equip: Improves your
--     chance to hit by 1%." -> "+1% Hit"
-- English client text only; lines that don't match stay as they are.
--
-- Unit info and tooltip lines can be secret (in combat, or from other
-- addons). A secret target name is still shown (it goes straight to the
-- font string); anything that has to be tested is skipped when secret.

local LINE_COLOR = { 1, 0.82, 0 }
local YOU = '|cffff4040You|r'
local SEPARATOR = ' · '
local LEVEL_PREFIX = '^' .. ((TOOLTIP_UNIT_LEVEL or 'Level %s'):match('^(.-)%%') or 'Level ')
local THREAT_LINE = '^(%d+)%% [Tt]hreat$' -- Blizzard's own line, where the client adds one
local CREATURE_UNKNOWN = 'Not specified'

local FACTION_ICONS = {
	Horde = [[Interface\FriendsFrame\PlusManz-Horde]],
	Alliance = [[Interface\FriendsFrame\PlusManz-Alliance]],
}
local FACTION_ICON_SIZE = 14
local FACTION_DIMMED = 0.4 -- icon brightness when not PvP flagged; markup can't desaturate

local function Secret(value)
	return issecretvalue and issecretvalue(value)
end

local function Line(tooltip, i)
	return _G[tooltip:GetName() .. 'TextLeft' .. i]
end

-- Text without colour codes or surrounding spaces, for comparing. Lines can
-- carry colour markup ("|cfffff569Rogue|r").
local function Plain(text)
	return (text:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', ''):match('^%s*(.-)%s*$'))
end

-- Level line -------------------------------------------------------------------------

-- Class colour as r, g, b, from the unit frames' markup ('|cffrrggbb').
local function ClassRGB(class)
	local hex = ns.colors.class[class]
	if not hex then return end
	local r, g, b = hex:match('^|cff(%x%x)(%x%x)(%x%x)')
	if r then
		return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
	end
end

-- Words Blizzard may repeat on lines of their own below the level line.
local CLASSIFICATION_WORDS = { elite = true, rare = true, boss = true }

local function AddWords(set, text)
	for word in text:lower():gmatch('[^%s%(%)]+') do
		set[word] = true
	end
end

-- '48r+ beast', '60 human', and the set of words it covers (a player's
-- class too: the name carries it as colour). nil when anything needed is
-- secret.
local function LevelText(unit)
	local level = ns.colors.LevelText(unit, true)
	local isPlayer = UnitIsPlayer(unit)
	if Secret(level) or Secret(isPlayer) then return end
	local parts, words = { level }, CopyTable(CLASSIFICATION_WORDS)
	if isPlayer then
		local race = UnitRace(unit)
		local className, class = UnitClass(unit)
		if Secret(race) or Secret(className) or Secret(class) then return end
		if race then
			tinsert(parts, race:lower())
			AddWords(words, race)
		end
		if className then
			AddWords(words, className)
		end
	else
		local kind = UnitCreatureType(unit)
		if Secret(kind) then return end
		if kind and kind ~= CREATURE_UNKNOWN then
			tinsert(parts, kind:lower())
			AddWords(words, kind)
		end
	end
	return table.concat(parts, ' '), words
end

-- True when every word of the text is already in the set.
local function Covered(text, words)
	local any = false
	for word in Plain(text):lower():gmatch('[^%s%(%)]+') do
		if not words[word] then return false end
		any = true
	end
	return any
end

-- Tooltips can't drop a line, and an emptied one still takes a little room:
-- the target line reuses the first one, and FitBottom trims those left at
-- the end. Emptied rather than shifting the lines below up: the game may
-- still write to its lines by index (quest progress), as TipTac notes.
local function RemoveLine(tooltip, index)
	local name = tooltip:GetName()
	_G[name .. 'TextLeft' .. index]:SetText(nil)
	_G[name .. 'TextRight' .. index]:SetText(nil)
end

-- Rewrites the level line; returns its index and the words it covers, or
-- nil if not rewritten.
local function RewriteLevel(tooltip, unit)
	for i = 2, math.min(tooltip:NumLines(), 5) do
		local line = Line(tooltip, i)
		local text = line and line:GetText()
		if text and not Secret(text) and text:find(LEVEL_PREFIX) then
			local new, words = LevelText(unit)
			if not new then return end
			local isPlayer = UnitIsPlayer(unit) -- known: LevelText checked it
			if isPlayer then
				local r, g, b = ClassRGB(select(2, UnitClass(unit)))
				if r then
					Line(tooltip, 1):SetTextColor(r, g, b)
				end
			end
			line:SetText(new)
			line:SetTextColor(1, 1, 1)
			return i, words
		end
	end
end

-- Faction ----------------------------------------------------------------------------

local function FactionIcon(faction, flagged)
	local shade = flagged and 255 or math.floor(255 * FACTION_DIMMED)
	return string.format('|T%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t',
		FACTION_ICONS[faction], FACTION_ICON_SIZE, FACTION_ICON_SIZE, shade, shade, shade)
end

-- Puts the icon on the name line's right side. Returns the faction's name,
-- whose line goes (see Cleanup).
local function Faction(tooltip, unit)
	local faction, localized = UnitFactionGroup(unit)
	if Secret(faction) or Secret(localized) or not FACTION_ICONS[faction] then return end

	local flagged = UnitIsPVP(unit)
	flagged = Secret(flagged) or flagged -- unknown: shown as flagged

	local right = _G[tooltip:GetName() .. 'TextRight1']
	right:SetText(FactionIcon(faction, flagged))
	right:Show()
	return localized
end

-- Cleanup ----------------------------------------------------------------------------

-- Empties lines that repeat what the rewritten lines show: class, race,
-- creature type, "Elite" (all words in the set), the faction and "PvP".
-- Safe to run again; it runs once more when the tooltip is shown, since the
-- game may add lines after the post-call. Returns whether anything went.
local function Cleanup(tooltip)
	local state = tooltip.miniuiUnit
	if not state then return false end
	local removed = false
	for i = state.guilded and 3 or 2, tooltip:NumLines() do
		local text = Line(tooltip, i):GetText()
		if i ~= state.levelLine and text and not Secret(text) then
			local plain = Plain(text)
			if plain == state.faction or plain == PVP_ENABLED or plain == PVP
				or (state.words and Covered(plain, state.words)) then
				RemoveLine(tooltip, i)
				state.free = state.free or i -- first emptied line, for the target
				removed = true
			end
		end
	end
	return removed
end

-- Target and threat ------------------------------------------------------------------

-- "Target: Name", possibly a secret string. nil without a target.
local function TargetText(unit)
	local target = unit .. 'target'
	if not UnitExists(target) then return end
	local canCompare = not (C_Secrets and C_Secrets.CanCompareUnitTokens) or C_Secrets.CanCompareUnitTokens(target, 'player')
	local isYou = canCompare and UnitIsUnit(target, 'player')
	if not Secret(isYou) and isYou then
		return 'Target: ' .. YOU
	end
	local name = UnitName(target)
	if not Secret(name) and name == nil then return end
	local isPlayer = UnitIsPlayer(target)
	local class = UnitClassBase and UnitClassBase(target) or select(2, UnitClass(target))
	if not Secret(name) and not Secret(isPlayer) and isPlayer and class and not Secret(class) and ns.colors.class[class] then
		name = ns.colors.class[class] .. name .. '|r'
	end
	return 'Target: ' .. name
end

-- Your threat on the unit: Blizzard's own threat line (its index and %)
-- when the client adds one, else the % worked out here.
local function Threat(tooltip, unit)
	for i = 2, tooltip:NumLines() do
		local line = Line(tooltip, i)
		local text = line and line:GetText()
		local percent = text and not Secret(text) and text:match(THREAT_LINE)
		if percent then
			return i, tonumber(percent)
		end
	end
	local _, _, percent = UnitDetailedThreatSituation('player', unit)
	if not Secret(percent) and percent ~= nil then
		return nil, math.floor(percent + 0.5)
	end
end

local function TargetLine(tooltip, unit)
	local target = TargetText(unit)
	local threatLine, threat = Threat(tooltip, unit)
	local threatText = threat and (threat .. '% threat')
	local text
	if target and threatText then
		text = target .. SEPARATOR .. threatText
	else
		text = target or threatText
	end
	if not text then return false end

	-- An emptied line, else one added blank, then filled: the text may be
	-- secret.
	local state = tooltip.miniuiUnit
	if not threatLine and state and state.free then
		threatLine = state.free
		state.free = nil
	elseif not threatLine then
		tooltip:AddLine(' ')
		threatLine = tooltip:NumLines()
	end
	local line = Line(tooltip, threatLine)
	line:SetText(text)
	line:SetTextColor(unpack(LINE_COLOR))
	return true
end

-- Unit tooltip -----------------------------------------------------------------------

-- /mtip prints the last unit tooltip's lines twice: as Blizzard made them
-- (before any change here), and as they were when the tooltip was next
-- shown, which shows lines the game adds late. Markup escaped, secret lines
-- marked.
local snapshots = { made = {}, shown = {} }

local function Snapshot(tooltip, key)
	local snapshot = snapshots[key]
	wipe(snapshot)
	for i = 1, tooltip:NumLines() do
		local text = Line(tooltip, i):GetText()
		if Secret(text) then
			snapshot[i] = '<secret>'
		else
			snapshot[i] = text and text:gsub('|', '||') or '<nil>'
		end
	end
end

SLASH_MINIUITOOLTIP1 = '/mtip'
SlashCmdList.MINIUITOOLTIP = function()
	for _, key in ipairs({ 'made', 'shown' }) do
		print('|cff9a9a9a' .. key .. ':|r')
		for i, text in ipairs(snapshots[key]) do
			print(i, text)
		end
	end
end

-- Blizzard keeps refreshing a world unit's tooltip while it fades out, and
-- with the mouse gone the refresh shows some other unit, unchanged. Such a
-- rebuild hides the tooltip instead: on its next Show, or a frame later if
-- none comes. Not for frames (unit frames own their tooltip, and on entering
-- one the mouseover unit isn't set yet).
local function Stale(tooltip)
	return tooltip:GetOwner() == UIParent and not UnitExists('mouseover')
end

local function HideIfStale(tooltip)
	if tooltip.miniuiStale and Stale(tooltip) then
		tooltip:Hide()
	end
end

local function OnUnit(tooltip)
	if tooltip ~= GameTooltip then return end
	if Stale(tooltip) then
		tooltip.miniuiStale = true
		C_Timer.After(0, function() HideIfStale(tooltip) end)
		return
	end
	local _, unit = tooltip:GetUnit()
	if not unit or Secret(unit) then return end

	Snapshot(tooltip, 'made')
	local guild = GetGuildInfo(unit)
	local guilded = Secret(guild) or guild ~= nil
	local levelLine, words = RewriteLevel(tooltip, unit)
	local faction = Faction(tooltip, unit)
	tooltip.miniuiUnit = { levelLine = levelLine, words = words, faction = faction, guilded = guilded }
	Cleanup(tooltip)
	TargetLine(tooltip, unit)
	tooltip:Show()
end

-- Bottom padding ---------------------------------------------------------------------

local function HasText(fontString)
	local text = fontString:GetText()
	return Secret(text) or (text ~= nil and text ~= '')
end

-- Sets the bottom padding so the space under the last line with text equals
-- the space above the first: emptied lines at the end and the room Blizzard
-- keeps for the health bar (hung below the tooltip here) both go. The
-- original padding comes back when the tooltip is cleared.
local function FitBottom(tooltip)
	local name = tooltip:GetName()
	local last
	for i = tooltip:NumLines(), 1, -1 do
		if HasText(_G[name .. 'TextLeft' .. i]) or HasText(_G[name .. 'TextRight' .. i]) then
			last = _G[name .. 'TextLeft' .. i]
			break
		end
	end
	if not last then return end
	local top, bottom = tooltip:GetTop(), tooltip:GetBottom()
	local firstTop, lastBottom = Line(tooltip, 1):GetTop(), last:GetBottom()
	-- A line with secret text has a secret rect (a unit name in combat).
	if Secret(top) or Secret(bottom) or Secret(firstTop) or Secret(lastBottom) then return end
	if not (top and bottom and firstTop and lastBottom) then return end
	local excess = (lastBottom - bottom) - (top - firstTop)
	if math.abs(excess) * tooltip:GetEffectiveScale() < 0.5 then return end

	local right, padBottom, left, padTop = tooltip:GetPadding()
	if not tooltip.miniuiPadding then
		tooltip.miniuiPadding = { right, padBottom, left, padTop }
	end
	tooltip:SetPadding(right, padBottom - excess, left, padTop)
end

local function RestorePadding(tooltip)
	local padding = tooltip.miniuiPadding
	if padding then
		tooltip.miniuiPadding = nil
		tooltip:SetPadding(unpack(padding))
	end
end

local showing = false
local function OnShow(tooltip)
	if tooltip.miniuiStale then
		HideIfStale(tooltip)
		return
	end
	if showing or not tooltip.miniuiUnit then return end
	Snapshot(tooltip, 'shown')
	showing = true
	if Cleanup(tooltip) then
		tooltip:Show() -- resize
	end
	FitBottom(tooltip)
	showing = false
end

-- Short stats ------------------------------------------------------------------------

-- { pattern, replacement }, tried in order on the text after "Equip: ".
local STATS = {
	{ '^Increases healing done by up to (%d+) and damage done by up to (%d+) for all magical spells and effects%.$', '+%2 Spell Damage, +%1 Healing' },
	{ '^Increases damage and healing done by magical spells and effects by up to (%d+)%.$', '+%1 Spell Power' },
	{ '^Increases healing done by spells and effects by up to (%d+)%.$', '+%1 Healing' },
	{ '^Increases healing done by magical spells and effects by up to (%d+)%.$', '+%1 Healing' },
	{ '^Increases damage done to (%a+) by magical spells and effects by up to (%d+)%.$', '+%2 Spell Damage vs %1' },
	{ '^Increases damage done by (%a+) spells and effects by up to (%d+)%.$', '+%2 %1 Damage' },
	{ '^Improves your chance to get a critical strike with spells by ([%d%.]+)%%%.$', '+%1%% Spell Crit' },
	{ '^Improves your chance to get a critical strike by ([%d%.]+)%%%.$', '+%1%% Crit' },
	{ '^Improves your chance to hit with spells by ([%d%.]+)%%%.$', '+%1%% Spell Hit' },
	{ '^Improves your chance to hit by ([%d%.]+)%%%.$', '+%1%% Hit' },
	{ '^%+(%d+) ranged Attack Power%.$', '+%1 Ranged Attack Power' },
	{ '^%+(%d+) Attack Power when fighting (%a+)%.$', '+%1 Attack Power vs %2' },
	{ '^%+(%d+) Attack Power in Cat, Bear, and Dire Bear forms only%.$', '+%1 Feral Attack Power' },
	{ '^%+(%d+) Attack Power%.$', '+%1 Attack Power' },
	{ '^Increases attack power by (%d+)%.$', '+%1 Attack Power' },
	{ '^Increases melee and ranged attack power by (%d+)%.$', '+%1 Attack Power' },
	{ '^Restores (%d+) [Mm]ana per 5 sec%.$', '+%1 Mp5' },
	{ '^Restores (%d+) [Hh]ealth per 5 sec%.$', '+%1 Hp5' },
	{ '^Increased Defense %+(%d+)%.$', '+%1 Defense' },
	{ '^Increases your chance to dodge an attack by ([%d%.]+)%%%.$', '+%1%% Dodge' },
	{ '^Increases your chance to parry an attack by ([%d%.]+)%%%.$', '+%1%% Parry' },
	{ '^Increases your chance to block attacks with a shield by ([%d%.]+)%%%.$', '+%1%% Block' },
	{ '^Increases the [Bb]lock [Vv]alue of your shield by (%d+)%.$', '+%1 Block Value' },
	{ '^Decreases the magical resistances of your spell targets by (%d+)%.$', '+%1 Spell Penetration' },
	{ '^Increases your attack speed by ([%d%.]+)%%%.$', '+%1%% Attack Speed' },
	{ '^Increases all threat generated by ([%d%.]+)%%%.$', '+%1%% Threat' },
	{ '^Decreases all threat generated by ([%d%.]+)%%%.$', '-%1%% Threat' },
	{ '^Increased ([%a%- ]+) %+(%d+)%.$', '+%2 %1' }, -- weapon skills
	{ '^%+(%d+) (%a+)%.$', '+%1 %2' },
}

local function Shorten(text)
	local body = text:match('^Equip: (.+)$')
	if not body then return end
	for _, rule in ipairs(STATS) do
		local out, n = body:gsub(rule[1], rule[2])
		if n > 0 then
			return (out:gsub('(%d)%.0%%', '%1%%')) -- "1.0%" -> "1%"
		end
	end
end

-- Blizzard's item tooltips only: other addons' hidden scanning tooltips
-- read the original text.
local ITEM_TOOLTIPS = {
	GameTooltip = true, ItemRefTooltip = true,
	ShoppingTooltip1 = true, ShoppingTooltip2 = true,
	ItemRefShoppingTooltip1 = true, ItemRefShoppingTooltip2 = true,
}

local function ShortenStats(tooltip)
	local name = tooltip.GetName and tooltip:GetName()
	if not (name and ITEM_TOOLTIPS[name]) then return end
	local changed = false
	for i = 2, tooltip:NumLines() do
		local line = _G[name .. 'TextLeft' .. i]
		local text = line and line:GetText()
		if text and not Secret(text) then
			local short = Shorten(text)
			if short then
				line:SetText(short)
				changed = true
			end
		end
	end
	if changed then
		tooltip:Show() -- resize to the shorter lines
	end
end

-- Setup ------------------------------------------------------------------------------

if TooltipDataProcessor and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnit)
	hooksecurefunc(GameTooltip, 'Show', OnShow)
	GameTooltip:HookScript('OnTooltipCleared', function(self)
		self.miniuiUnit = nil
		self.miniuiStale = nil
		RestorePadding(self)
	end)
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, ShortenStats)
end
