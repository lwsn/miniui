local _, ns = ...
local oUF = ns.oUF

local colors = ns.colors -- shared colours from core.lua; unit frame colours added below

-- Text sits on dark surfaces, so lift dark colours toward white until they
-- reach a minimum perceived brightness. Bright colours are left untouched.
local MIN_LUMINANCE = 0.45

local function Readable(r, g, b)
	local l = 0.2126 * r + 0.7152 * g + 0.0722 * b
	if l >= MIN_LUMINANCE then
		return r, g, b
	end
	local t = (MIN_LUMINANCE - l) / (1 - l)
	return r + (1 - r) * t, g + (1 - g) * t, b + (1 - b) * t
end

local function Hex(r, g, b)
	return string.format('|cff%02x%02x%02x', r * 255, g * 255, b * 255)
end

-- Difficulty colours (NPC names, level text), softened so they sit with the
-- muted palette: partly desaturated, then brightened toward white.
local DIFFICULTY_DESATURATE = 0.35 -- 0 = Blizzard's colour, 1 = grey
local DIFFICULTY_LIGHTEN = 0.3 -- mix toward white

local function SoftDifficulty(r, g, b)
	local l = 0.2126 * r + 0.7152 * g + 0.0722 * b
	r, g, b = r + (l - r) * DIFFICULTY_DESATURATE, g + (l - g) * DIFFICULTY_DESATURATE, b + (l - b) * DIFFICULTY_DESATURATE
	return r + (1 - r) * DIFFICULTY_LIGHTEN, g + (1 - g) * DIFFICULTY_LIGHTEN, b + (1 - b) * DIFFICULTY_LIGHTEN
end


-- Health: one hue per health percentage, in three brightnesses. The bar uses
-- the base colour, its background a darker shade, and the health text a lighter
-- tint. Each is its own curve, because health may be a secret value that can
-- only be resolved to a colour by the client, never read in Lua.
local HEALTH_STOPS = {
	[0.0] = { 0.55, 0.13, 0.11 }, -- dark red
	[0.5] = { 0.48, 0.30, 0.08 }, -- dark orange
	[1.0] = { 0.23, 0.37, 0.11 }, -- slightly yellowed dark green
}
local BG_SHADE = colors.BG_SHADE -- core.lua
local TEXT_TINT = colors.TEXT_TINT

local function Curve(transform)
	local curve = C_CurveUtil.CreateColorCurve()
	for x, c in next, HEALTH_STOPS do
		curve:AddPoint(x, CreateColor(transform(c[1], c[2], c[3])))
	end
	return curve
end

colors.health = {
	bar = Curve(function(r, g, b) return r, g, b end),
	bg = Curve(function(r, g, b) return r * BG_SHADE, g * BG_SHADE, b * BG_SHADE end),
	text = Curve(function(r, g, b)
		return r + (1 - r) * TEXT_TINT, g + (1 - g) * TEXT_TINT, b + (1 - b) * TEXT_TINT
	end),
}

-- Units with no meaningful health colour (offline, tapped by someone else) get a
-- flat grey in the same three brightnesses.
colors.inactive = {
	bar = CreateColor(0.35, 0.35, 0.35),
	bg = CreateColor(0.35 * BG_SHADE, 0.35 * BG_SHADE, 0.35 * BG_SHADE),
	text = CreateColor(0.75, 0.75, 0.75),
}

-- Hostile and neutral units on the target frame and nameplates: a flat colour
-- by reaction instead of the health curve, in the same three brightnesses.
-- Hostile is darker and greyer than the curve's low-health red, so the two
-- don't read alike and red names (death knights, high-level mobs) stay
-- readable on it.
local function Flat(r, g, b)
	return {
		bar = CreateColor(r, g, b),
		bg = CreateColor(r * BG_SHADE, g * BG_SHADE, b * BG_SHADE),
		text = CreateColor(r + (1 - r) * TEXT_TINT, g + (1 - g) * TEXT_TINT, b + (1 - b) * TEXT_TINT),
	}
end

colors.hostile = Flat(0.41, 0.15, 0.13) -- dark, greyed red
colors.neutral = Flat(0.55, 0.47, 0.12) -- dark yellow

-- Party and raid role corners (style.lua), keyed by UnitGroupRolesAssigned.
colors.role = {
	TANK = CreateColor(0.14, 0.38, 0.80), -- blue, bluer than mana
	HEALER = CreateColor(0.42, 0.66, 0.10), -- yellow-green, brighter than full health
	DAMAGER = CreateColor(0.72, 0.18, 0.14), -- red
}

-- Power bar colours, replacing oUF's defaults in place so both the token
-- (colors.power.MANA) and power type index (colors.power[0]) aliases change.
-- An { r, g, b } replaces the colour; a number scales the client's default.
local POWER_OVERRIDES = {
	MANA = { 0.12, 0.42, 0.60 }, -- teal-leaning blue, about as bright as full health
	RAGE = { 0.70, 0.18, 0.15 }, -- red can't reach mana's brightness without turning pink; slightly darker
	ENERGY = { 0.58, 0.52, 0.11 }, -- brighter than mana; yellow any darker reads as mustard
}

for token, c in next, POWER_OVERRIDES do
	local color = oUF.colors.power[token]
	if color then
		if type(c) == 'number' then
			local r, g, b = color:GetRGB()
			color:SetRGB(r * c, g * c, b * c)
		else
			color:SetRGB(c[1], c[2], c[3])
		end
	end
end

-- Cast bar fill. Background and text are derived like power's.
colors.cast = {
	normal = CreateColor(0.42, 0.40, 0.52), -- muted slate, distinct from every power colour
	locked = CreateColor(0.26, 0.26, 0.26), -- can't be interrupted: dark grey, still clear of the background
}

-- Hand-tuned class colours where the automatic lift isn't enough. Used as is.
local CLASS_OVERRIDES = {
	SHAMAN = { 0.35, 0.60, 0.86 }, -- lifted (0.12, 0.51, 0.89), then brighter and less saturated
}

-- Class colours as text markup, lifted for contrast.
colors.class = {}
for class, c in next, oUF.colors.class do
	local override = CLASS_OVERRIDES[class]
	if override then
		colors.class[class] = Hex(override[1], override[2], override[3])
	else
		colors.class[class] = Hex(Readable(c:GetRGB()))
	end
end

-- [miniui:namecolor]: class colour for players, difficulty colour for NPCs.
-- Tags can't branch on hidden (secret) values, which some unit info may be
-- in combat. Every tested value is checked first; a hidden one falls back to
-- a plainer result instead of erroring.

-- NPC difficulty comes from the client's content difficulty
-- (Enum.RelativeContentDifficulty), which accounts for level scaling. Each is
-- mapped to the QuestDifficultyColors entry that colours it.
local CONTENT_DIFFICULTY_KEYS = {
	Trivial = 'trivial',
	Easy = 'standard',
	Fair = 'difficult',
	Difficult = 'verydifficult',
	Impossible = 'impossible',
}

-- Hand-tuned difficulty colours, by QuestDifficultyColors key, used as is.
-- Softening turns Blizzard's red pink, so the hardest two share a redder one.
local DIFFICULTY_OVERRIDES = {
	impossible = { 0.86, 0.36, 0.33 },
	verydifficult = { 0.86, 0.36, 0.33 },
}

local function SameColor(a, b)
	return a == b or (type(a) == 'table' and a.r == b.r and a.g == b.g and a.b == b.b)
end

local function ContentDifficultyKey(unit)
	local GetDifficulty = C_PlayerInfo and C_PlayerInfo.GetContentDifficultyCreatureForPlayer
	local enum = Enum.RelativeContentDifficulty
	if not GetDifficulty or not enum then
		return
	end
	local value = GetDifficulty(unit)
	if not ns.IsKnown(value) or value == nil then
		return
	end
	for name, v in next, enum do
		if v == value then
			return CONTENT_DIFFICULTY_KEYS[name]
		end
	end
end

-- Fallback: the level gap, as GetCreatureDifficultyColor judges it. Level 0
-- or below (??) counts as far above you.
local function LevelDifficultyKey(unit)
	local level = UnitEffectiveLevel(unit)
	if not ns.IsKnown(level) or not QuestDifficultyColors then
		return
	end
	local c = GetCreatureDifficultyColor(level > 0 and level or 999)
	for key, blizzard in next, QuestDifficultyColors do
		if SameColor(blizzard, c) then
			return key
		end
	end
end

-- The unit's QuestDifficultyColors key: content difficulty, else the level
-- gap when that's missing or hidden. nil if neither is known.
function colors.DifficultyKey(unit)
	return ContentDifficultyKey(unit) or LevelDifficultyKey(unit)
end

-- Difficulty colour as text markup, by QuestDifficultyColors key: an override,
-- else Blizzard's colour softened. nil for an unknown key.
function colors.DifficultyHex(key)
	local override = DIFFICULTY_OVERRIDES[key]
	if override then
		return Hex(override[1], override[2], override[3])
	end
	local c = key and QuestDifficultyColors and QuestDifficultyColors[key]
	if c then
		return Hex(SoftDifficulty(c.r, c.g, c.b))
	end
end

oUF.Tags.Methods['miniui:namecolor'] = function(unit)
	local isPlayer = UnitIsPlayer(unit)
	local isAI = UnitInPartyIsAI(unit)
	if ns.IsSecret(isPlayer, isAI) then
		return
	end
	if isPlayer or isAI then
		local _, class = UnitClass(unit)
		if not ns.IsKnown(class) then
			-- Secret class tokens can't index our table; fall back to the
			-- client's colour, unadjusted.
			return C_ClassColor.GetClassColor(class):GenerateHexColorMarkup()
		elseif class == nil then
			return
		end
		return colors.class[class]
	end

	return colors.DifficultyHex(colors.DifficultyKey(unit))
end
oUF.Tags.Events['miniui:namecolor'] = 'UNIT_NAME_UPDATE UNIT_FACTION UNIT_LEVEL PLAYER_LEVEL_UP'

-- Classification suffix. There is no "rare boss" classification; bosses
-- come from UnitIsBossMob or 'worldboss'.
local CLASSIFICATION = {
	elite = '+',
	rare = 'r',
	rareelite = 'r+',
	worldboss = 'b',
}

-- '60', '60+', '61r+', '??b', coloured by difficulty (see DifficultyKey).
-- Fair (yellow) units are coloured only with colorFair. With hideSameLevel,
-- a plain unit at your own level gives nil (elites, rares and bosses still
-- show). A secret level comes back as is, uncoloured.
function colors.LevelText(unit, colorFair, hideSameLevel)
	local level = UnitEffectiveLevel(unit)
	if not ns.IsKnown(level) then
		return level
	end

	local suffix = ''
	local isBoss = UnitIsBossMob and UnitIsBossMob(unit)
	local classification = UnitClassification(unit)
	if ns.IsKnown(isBoss) and isBoss then
		suffix = 'b'
	elseif ns.IsKnown(classification) then
		suffix = CLASSIFICATION[classification] or ''
	end

	if hideSameLevel and suffix == '' then
		local own = UnitEffectiveLevel('player')
		if ns.IsKnown(own) and level == own then
			return
		end
	end

	local text = (level > 0 and level or '??') .. suffix
	local key = colors.DifficultyKey(unit)
	local hex = (colorFair or key ~= 'difficult') and colors.DifficultyHex(key)
	if not hex then
		return text
	end
	return hex .. text .. '|r'
end

-- Before the target's name, coloured like it (fair included); left out for
-- plain units at your own level.
oUF.Tags.Methods['miniui:level'] = function(unit)
	return colors.LevelText(unit, true, true)
end
oUF.Tags.Events['miniui:level'] = 'UNIT_LEVEL PLAYER_LEVEL_UP UNIT_CLASSIFICATION_CHANGED UNIT_FACTION'
