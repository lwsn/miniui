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

-- Shared colours (RGB or RGBA tables, 0-1). Unit frame colours (health,
-- power, class, difficulty...) are added by unitframes/colors.lua.
ns.colors = {
	-- Bars: the background is the fill times BG_SHADE, and the text is the
	-- fill mixed toward white by TEXT_TINT.
	BG_SHADE = 0.35,
	TEXT_TINT = 0.6,
	-- Icon tints, multiplied in. Unusable icons are also desaturated.
	icon = {
		OUT_OF_RANGE = { 1, 0.3, 0.3 },
		NO_RESOURCE = { 0.35, 0.5, 1 },
		UNUSABLE = { 0.45, 0.45, 0.45 },
	},
	ACCENT = { 1, 0.82, 0 }, -- Blizzard's gold: selected tabs, titles, headers
	DIM_TEXT = { 0.7, 0.7, 0.7 }, -- secondary text and text buttons; white on hover
	PANEL_BG = { 0, 0, 0, 0.5 }, -- windows over the world (meter, cooldown timeline)
	BACKDROP = { 0, 0, 0, 0.8 }, -- frame plates behind bars and buttons
	GLOW = { 0.62, 0.78, 0.95 }, -- pale blue: proc borders, new chat lines
	ELAPSED = { 0, 0, 0, 0.6 }, -- darkens the passed part of an icon's timer
	HOVER = { 1, 1, 1, 0.15 }, -- highlight over hovered icons and buttons
}

-- 'rrggbb' for |cff colour codes.
function ns.Hex(color)
	return ('%02x%02x%02x'):format(
		math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5), math.floor(color[3] * 255 + 0.5))
end

-- Text styles shared between modules: { size, weight, flags }, for
-- ns.CreateText(parent, unpack(style)).
ns.text = {
	-- The row above the chat, minimap and damage meter (tabs, zone, title).
	tab = { 12, 'semibold', 'OUTLINE' },
	-- Text on status, power, cast and health bars.
	bar = { 12, 'semibold' },
}

-- Chat output: a grey "miniui:" prefix.
function ns.Print(...)
	print('|cff9a9a9aminiui:|r', ...)
end

-- Sizes shared between modules, in UI units.
ns.layout = {
	-- Physical pixels between action buttons, aura icons and other tiles in
	-- one group: -1 makes neighbours share their 1px border.
	buttonSpacing = -1,
	-- Thin bars: XP and reputation, nameplate health. Wide buttons (bars 2
	-- and 3...) match them, border included; bar 1's are a little smaller.
	barHeight = 16,
	-- The row above the chat, minimap and damage meter: chat tabs, zone
	-- name, meter title.
	rowHeight = 20,
	-- Text from the edges of the boxes it sits in (minimap info, meter rows).
	textInset = 4,
	-- Physical pixels between separate groups: stacked bars, the chat and
	-- minimap beside bars 2 and 3, the stance and bag bars on top of them.
	gap = 1,
	-- UI units kept free at the screen's edges (EdgePixels): the bottom row,
	-- the chat and minimap clusters on narrow screens, the tracker's corner.
	edge = 10,
	-- Action bar 1's columns. Its width (MainPixels) is the stack's (player,
	-- bar 1, cooldown timeline, target, party), the XP column's and the pet
	-- bar's.
	mainColumns = 6,
	-- Player and target buffs (left of the stack) and debuffs (right): each
	-- fills down `rows` icons, then the next column out, up to `columns`
	-- (unitframes/auras.lua).
	playerAuras = { columns = 4, rows = 4 },
	targetAuras = { columns = 4, rows = 1 },
}

-- Action button size in pixels, border included: wide buttons' width
-- (bars 2 and 3, stance, bag and quest item bars) and square buttons' side
-- (minimap buttons, leave vehicle). Icons are 2:1: twice as wide as a thin
-- bar (BarPixels), plus a 1px border on each side.
function ns.layout.ButtonPixels(frame)
	return 2 * ns.layout.BarPixels(frame) + 2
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

-- Length in pixels of a run of `count` action buttons, each `size` pixels
-- (default ButtonPixels).
function ns.layout.GridPixels(frame, count, size)
	size = size or ns.layout.ButtonPixels(frame)
	return count * size + (count - 1) * ns.layout.buttonSpacing
end

-- Action bar 1's buttons, width and height in pixels, border included:
-- icons mainButtonShrink pixels shorter than the other wide buttons', and
-- still 2:1.
ns.layout.mainButtonShrink = 2

function ns.layout.MainButtonPixels(frame)
	local icon = math.max(1, ns.layout.BarPixels(frame) - ns.layout.mainButtonShrink)
	return 2 * icon + 2, icon + 2
end

-- The other rectangular buttons (bars 2 and 3, stance, bag and quest item
-- bars), width and height in pixels, border included: bar 1's size. For a
-- thin bar's height instead: ButtonPixels, WideButtonPixels.
function ns.layout.RectButtonPixels(frame)
	return ns.layout.MainButtonPixels(frame)
end

-- Action bar 1's width in pixels.
function ns.layout.MainPixels(frame)
	local columns = ns.layout.mainColumns
	return columns * ns.layout.MainButtonPixels(frame) + (columns - 1) * ns.layout.buttonSpacing
end

-- Cooldown timeline below bar 1 (actionbars/cooldowns.lua): its height in
-- pixels, border included, and its square icons' side: one bar 1 row.
function ns.layout.CooldownPixels(frame)
	local _, tall = ns.layout.MainButtonPixels(frame)
	return tall
end

-- The damage meter's window is as tall as the minimap and the chat: a whole
-- number of bars, each with a 1px line under it, inside a 1px border (the
-- last bar's line is the bottom border). The minimap is square at this
-- size, about action bar 1's width; the meter's width takes the difference.
-- Each bar is as tall as a bar 1 button's icon, so meter rows and bar 1 rows
-- share a pitch.
ns.layout.meterRows = 12

function ns.layout.MeterBarPixels(frame)
	local _, tall = ns.layout.MainButtonPixels(frame)
	return tall - 2
end

-- The window's (and minimap's and chat's) height in pixels, border included.
function ns.layout.MeterPixels(frame)
	return ns.layout.meterRows * (ns.layout.MeterBarPixels(frame) + 1) + 1
end

-- A thin bar's height in pixels (barHeight), without its border.
function ns.layout.BarPixels(frame)
	return math.max(1, ns.PixelCount(frame, ns.layout.barHeight))
end

-- Wide buttons' height in pixels (action bars 2 and 3, the stance, bag and
-- quest item bars): a thin bar plus a 1px border on each side, as wide as
-- ButtonPixels.
function ns.layout.WideButtonPixels(frame)
	return ns.layout.BarPixels(frame) + 2
end

-- The player strip (unitframes/style.lua), in pixels: total height, border
-- included; the health bar's height; the power bar's, as tall as a bar 1
-- button's icon (so a bar 1 row, border included). Health is as tall as
-- power.
function ns.layout.PlayerPixels(frame)
	local _, button = ns.layout.MainButtonPixels(frame)
	local power = button - 2
	return 1 + power + 1 + power + 1, power, power
end

-- A thin bar in the stack, in pixels, without its border: the bottom half
-- of the player's power bar below a 1px divider (the smaller half when odd),
-- where the additional power goes. The target's power bar, the pet strip
-- and the combo points are as tall.
function ns.layout.ThinPixels(frame)
	local _, _, power = ns.layout.PlayerPixels(frame)
	return math.max(1, math.floor((power - 1) / 2))
end

-- Party column under the stack (unitframes/spawn.lua), in pixels: from bar
-- 1's bottom edge down to the first member's top. The timeline shares bar
-- 1's border; then 1px gaps around the target and its cast bar's room.
function ns.layout.PartyTopPixels(frame)
	local gap = ns.layout.gap
	return ns.layout.buttonSpacing + ns.layout.CooldownPixels(frame) + gap
		+ ns.layout.TargetPixels(frame) + gap + ns.layout.CastPixels(frame) + gap
end

-- Pet strip (unitframes/style.lua), in pixels: width and height. The row
-- above the player strip (where the combo points go) is split in thirds
-- that share their borders, room for up to three pets; this is the first
-- third, which gets a leftover pixel first. As tall as the combo points.
function ns.layout.PetPixels(frame)
	local size, extra = ns.SplitPixels(ns.layout.MainPixels(frame), 3, ns.layout.buttonSpacing)
	return size + (extra > 0 and 1 or 0), ns.layout.ThinPixels(frame) + 2
end

-- Player and target cast bars (unitframes/style.lua): height in pixels,
-- border included, one bar 1 row.
function ns.layout.CastPixels(frame)
	local _, tall = ns.layout.MainButtonPixels(frame)
	return tall
end

-- The target frame's height in pixels: a health bar as tall as the player's
-- power bar (a bar 1 button's icon), a thin power bar (ThinPixels), inside
-- a 1px border and divider (unitframes/style.lua).
function ns.layout.TargetPixels(frame)
	local _, _, power = ns.layout.PlayerPixels(frame)
	return power + ns.layout.ThinPixels(frame) + 3
end

-- UI units are not screen pixels unless the UI scale is exactly 768/screenHeight,
-- so a 1-unit offset can render as 1px on one edge and 2px on another. These
-- helpers work in real pixels for the frame's current effective scale.
function ns.Pixels(frame, n)
	return n * PixelUtil.GetPixelToUIUnitFactor() / frame:GetEffectiveScale()
end

-- A UI-unit length as a whole number of pixels (may be 0 or negative).
function ns.PixelCount(frame, size)
	return math.floor(size / ns.Pixels(frame, 1) + 0.5)
end

-- A UI-unit length rounded to whole pixels, back in UI units (may be 0).
function ns.Round(frame, size)
	return ns.PixelCount(frame, size) * ns.Pixels(frame, 1)
end

-- A screen point's offset from UIParent's centre in whole pixels, for
-- frames anchored to UIParent's CENTER (float error in GetLeft/GetTop can't
-- then snap them a pixel off).
function ns.CenterOffsetPixels(frame, x, y)
	local cx, cy = UIParent:GetCenter()
	return ns.PixelCount(frame, x - cx), ns.PixelCount(frame, y - cy)
end

-- Splits `total` pixels into `count` cells with `spacing` pixels between
-- them, spanning it exactly: cells are `size` wide, and the first `extra`
-- cells one pixel wider.
function ns.SplitPixels(total, count, spacing)
	local inner = total - (count - 1) * spacing
	local size = math.floor(inner / count)
	return size, inner - size * count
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

-- Secret values ------------------------------------------------------------------

-- True if any argument is a secret value (tainted code can't branch on it).
function ns.IsSecret(...)
	if not issecretvalue then
		return false
	end
	for i = 1, select('#', ...) do
		if issecretvalue((select(i, ...))) then
			return true
		end
	end
	return false
end

-- True if every argument can be read.
function ns.IsKnown(...)
	return not ns.IsSecret(...)
end

-- Events ------------------------------------------------------------------------

-- Whether this client has the event (registering an unknown one errors).
function ns.IsEventValid(event)
	if C_EventUtils and C_EventUtils.IsEventValid then
		return C_EventUtils.IsEventValid(event)
	end
	return true
end

-- Registers the events this client has: a list of names, or a table keyed
-- by name (an EVENTS handler map).
function ns.RegisterEvents(frame, events)
	local list = events
	if #events == 0 then
		list = {}
		for event in next, events do
			list[#list + 1] = event
		end
	end
	for _, event in ipairs(list) do
		if ns.IsEventValid(event) then
			frame:RegisterEvent(event)
		end
	end
end

-- Runs `fn` now, or once when combat ends if it's locked down (protected
-- frames can only be moved, shown or rebound out of combat). Each fn runs at
-- most once per combat, however often it's asked for.
local deferred = {}
local combat = CreateFrame('Frame')
combat:RegisterEvent('PLAYER_REGEN_ENABLED')
combat:SetScript('OnEvent', function()
	for fn in next, deferred do
		deferred[fn] = nil
		fn()
	end
end)

function ns.RunOutOfCombat(fn)
	if InCombatLockdown() then
		deferred[fn] = true
	else
		fn()
	end
end

-- Returns a function that schedules `fn` to run once, `delay` seconds later
-- (0: next frame), however often it's called meanwhile.
function ns.Coalesce(fn, delay)
	local scheduled = false
	local function run()
		scheduled = false
		fn()
	end
	return function()
		if not scheduled then
			scheduled = true
			C_Timer.After(delay or 0, run)
		end
	end
end

-- Blizzard frames ------------------------------------------------------------------

-- Hidden parent for Blizzard frames we replace: reparented here, they stay
-- alive (nothing that pokes them errors) but never show.
ns.hiddenParent = CreateFrame('Frame')
ns.hiddenParent:Hide()

-- Reparents frames (or global names of frames) to ns.hiddenParent; missing
-- ones are skipped, even nil entries in the middle of the list (pairs, not
-- ipairs). `unregister` also stops their events.
function ns.HideBlizzard(frames, unregister)
	for _, frame in pairs(frames) do
		if type(frame) == 'string' then
			frame = _G[frame]
		end
		if frame then
			frame:SetParent(ns.hiddenParent)
			if unregister and frame.UnregisterAllEvents then
				frame:UnregisterAllEvents()
			end
		end
	end
end

-- /rl: shorthand for /reload
SLASH_MINIUIRELOAD1 = '/rl'
SlashCmdList.MINIUIRELOAD = ReloadUI
