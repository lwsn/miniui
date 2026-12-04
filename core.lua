local _, ns = ...
local oUF = ns.oUF
assert(oUF, 'miniui: embedded oUF failed to load')

local addonName = ...
local FONTS = [[Interface\AddOns\]] .. addonName .. [[\media\fonts\]]

ns.media = {
	font = {
		regular = FONTS .. [[IBM_Plex_Sans_Condensed\IBMPlexSansCondensed-Regular.ttf]],
		semibold = FONTS .. [[IBM_Plex_Sans_Condensed\IBMPlexSansCondensed-SemiBold.ttf]],
	},
}

ns.media.texture = [[Interface\Buttons\WHITE8x8]]

-- Sizes shared between modules, in UI units.
ns.layout = {
	-- Unit frame health fill. Action button icons match it, so the buttons
	-- line up with the health bar and the divider below it.
	healthHeight = 31,
	-- Physical pixels between action buttons: -1 makes neighbours share
	-- their 1px border.
	buttonSpacing = -1,
	-- Physical pixels between separate groups: stacked bars, the chat and
	-- minimap beside bars 2 and 3, the stance and bag bars on top of them.
	gap = 1,
	-- UI units kept free at the screen's edges (EdgePixels): the bottom row,
	-- the chat and minimap clusters on narrow screens, the tracker's corner.
	edge = 10,
	-- Action bar 1's columns. Its width is shared by the unit frames, the
	-- minimap and the pet bar.
	mainColumns = 6,
	-- Aura columns above the player and target frames: debuffs on the side
	-- next to bar 1, buffs on the outer side (unitframes/auras.lua). The unit
	-- frames widen to fit both.
	auraColumns = {
		player = { buffs = 4, debuffs = 2 },
		target = { buffs = 3, debuffs = 3 },
	},
}

-- Action button size in pixels: icon as tall as the health fill, plus a 1px
-- border on each side.
function ns.layout.ButtonPixels(frame)
	return math.max(1, math.floor(ns.layout.healthHeight / ns.Pixels(frame, 1) + 0.5)) + 2
end

-- The screen-edge margin in whole pixels.
function ns.layout.EdgePixels(frame)
	return math.floor(ns.layout.edge / ns.Pixels(frame, 1) + 0.5)
end

-- The chat (left of bar 2) and the minimap cluster (minimap and damage meter,
-- right of bar 3) share one width, in UI units: sideWidth, or less where
-- either side would come within the edge margin of the screen. Both sides
-- use the narrower side's room, so they always match. Nil until bars 2 and 3
-- are placed.
ns.layout.sideWidth = 436

function ns.layout.SideWidth(frame)
	local bars = ns.actionbar
	local bar2, bar3 = bars and bars.bar2, bars and bars.bar3
	if not (bar2 and bar2:GetLeft() and bar3 and bar3:GetRight()) then
		return nil
	end
	local px = ns.Pixels(frame, 1)
	local margin = (ns.layout.gap + ns.layout.EdgePixels(frame)) * px
	local room = math.min(bar2:GetLeft(), UIParent:GetRight() - bar3:GetRight()) - margin
	return math.min(math.floor(ns.layout.sideWidth / px) * px, room)
end

-- Length in pixels of a run of `count` action buttons.
function ns.layout.GridPixels(frame, count)
	return count * ns.layout.ButtonPixels(frame) + (count - 1) * ns.layout.buttonSpacing
end

-- Action bar 1's width in pixels.
function ns.layout.MainPixels(frame)
	return ns.layout.GridPixels(frame, ns.layout.mainColumns)
end

-- Cooldown timeline below bar 1 (actionbars/cooldowns.lua): icon height in
-- UI units. Its pixel height, border included, is CooldownPixels.
ns.layout.cooldownHeight = 23

function ns.layout.CooldownPixels(frame)
	return math.max(1, math.floor(ns.layout.cooldownHeight / ns.Pixels(frame, 1) + 0.5)) + 2
end

-- The damage meter's window is as tall as the minimap and the chat: a whole
-- number of bars, each with a 1px line under it, inside a 1px border (the
-- last bar's line is the bottom border). The minimap is square at this
-- size, about action bar 1's width; the meter's width takes the difference.
ns.layout.meterBarHeight = 16 -- UI units; the power and XP bars' height
ns.layout.meterRows = 11

function ns.layout.MeterBarPixels(frame)
	return math.max(1, math.floor(ns.layout.meterBarHeight / ns.Pixels(frame, 1) + 0.5))
end

-- The window's (and minimap's and chat's) height in pixels, border included.
function ns.layout.MeterPixels(frame)
	return ns.layout.meterRows * (ns.layout.MeterBarPixels(frame) + 1) + 1
end

-- Wide buttons' height in pixels (action bars 2 and 3, the stance, bag and
-- quest item bars): a meter bar's height plus a 1px border on each side, as
-- wide as ButtonPixels.
function ns.layout.WideButtonPixels(frame)
	return ns.layout.MeterBarPixels(frame) + 2
end

-- Player and target frame width in pixels: action bar 1's width, or wider if
-- either frame's aura columns need it: icons within a block share their 1px
-- edge, and the buff and debuff blocks are at least 1px apart. Both frames
-- share it so they stay symmetrical.
function ns.layout.UnitFramePixels(frame)
	local aura = math.max(1, math.floor(ns.auras.WIDTH / ns.Pixels(frame, 1) + 0.5))
	local width = ns.layout.MainPixels(frame)
	for _, c in pairs(ns.layout.auraColumns) do
		local blocks = (c.buffs * aura - (c.buffs - 1)) + (c.debuffs * aura - (c.debuffs - 1))
		width = math.max(width, blocks + 1)
	end
	return width
end

-- UI units are not screen pixels unless the UI scale is exactly 768/screenHeight,
-- so a 1-unit offset can render as 1px on one edge and 2px on another. These
-- helpers work in real pixels for the frame's current effective scale.
function ns.Pixels(frame, n)
	return n * PixelUtil.GetPixelToUIUnitFactor() / frame:GetEffectiveScale()
end

-- Snap a UI-unit size to a whole number of pixels (at least one).
function ns.Snap(frame, size)
	local perPixel = ns.Pixels(frame, 1)
	return math.max(1, math.floor(size / perPixel + 0.5)) * perPixel
end

-- Snap a UI-unit size to a whole, even number of pixels so a frame anchored by
-- its CENTER still has its edges on the pixel grid.
function ns.SnapEven(frame, size)
	local perPixel = ns.Pixels(frame, 1)
	local pixels = math.max(2, 2 * math.floor(size / perPixel / 2 + 0.5))
	return pixels * perPixel
end

-- Text sits on dark surfaces, so it gets no shadow or outline by default.
-- Text drawn over icons passes 'OUTLINE' as flags.
function ns.CreateText(parent, size, weight, flags)
	local fs = parent:CreateFontString(nil, 'OVERLAY')
	fs:SetFont(ns.media.font[weight or 'regular'], size, flags or '')
	fs:SetTextColor(1, 1, 1)
	return fs
end

-- Shortens a name to at most `max` characters. Creature names reduce words to
-- initials left to right, keeping the last word whole:
--   'Sparkleshell Snapper', 12 => 'S. Snapper'
--   'Salt Flats Scavenger', 16 => 'S. F. Scavenger'
-- Player names (`person`, "Firstname Lastname") keep the first name whole and
-- shorten from the end instead, then drop to the first name alone:
--   'Annabelle Thornquist', 14 => 'Annabelle T.'
--   'Annabelle Thornquist', 8  => 'Annabelle'
-- Stops as soon as it fits; if even the shortest form is too long it's
-- returned as is and the font string truncates it. Secret names pass through.
local function FirstChar(word)
	return word:match('^[%z\1-\127\194-\244][\128-\191]*') or word:sub(1, 1)
end

function ns.AbbreviateName(name, max, person)
	if not name or (issecretvalue and issecretvalue(name)) then
		return name
	end
	if not max or strlenutf8(name) <= max then
		return name
	end
	local words = { strsplit(' ', name) }
	local first, last, step
	if person then
		first, last, step = #words, 2, -1
	else
		first, last, step = 1, #words - 1, 1
	end
	for i = first, last, step do
		words[i] = FirstChar(words[i]) .. '.'
		local short = table.concat(words, ' ')
		if strlenutf8(short) <= max then
			return short
		end
	end
	if person then
		return words[1]
	end
	return table.concat(words, ' ')
end

-- /rl: shorthand for /reload
SLASH_MINIUIRELOAD1 = '/rl'
SlashCmdList.MINIUIRELOAD = ReloadUI
