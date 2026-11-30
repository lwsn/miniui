local _, ns = ...

-- Square minimap with a 1px black border, as tall as the damage meter's
-- rows (ns.layout.MeterPixels; about action bar 1's width), right of
-- action bar 3 and bottom-aligned with it: the chat's mirror image
-- (chat/chat.lua). If that would run into the bag buttons (small screens),
-- it stands on them instead, right edges aligned. Damage meters will go
-- beside it, the two as wide as the chat.
--
-- Worked out in screen coordinates from bar 3's edges rather than anchored
-- to it, like the chat: bar 3 is protected, and anchoring to it would
-- restrict the map. Sizes snap to whole pixels, like the bars.
--
-- Blizzard's minimap cluster (zone text, clock, tracking, mail and so on) is
-- hidden; the Minimap frame itself is moved out of it.

local GAP = 1 -- physical pixels from bar 3 and the bag buttons

-- Holder: the map plus its 1px border. Other modules anchor to this.
local holder = CreateFrame('Frame', 'miniuiMinimap', UIParent)
holder:SetFrameStrata('LOW')
ns.minimap = holder

local border = holder:CreateTexture(nil, 'BACKGROUND')
border:SetAllPoints()
border:SetColorTexture(0, 0, 0, 1)

local hidden = CreateFrame('Frame')
hidden:Hide()

-- Addons that place buttons around the minimap (LibDBIcon) ask for its shape.
function GetMinimapShape()
	return 'SQUARE'
end

local placing = false

local function Place()
	placing = true
	local px = ns.Pixels(holder, 1)
	local outer = ns.layout.MeterPixels(holder) -- border included
	local size = outer - 2

	local bar3 = ns.actionbar and ns.actionbar.bar3
	if bar3 and bar3:GetRight() then
		local gap = GAP * px
		local width = outer * px
		local left = bar3:GetRight() + gap
		local bottom = bar3:GetBottom()
		local bags = ns.bags
		if bags and bags:GetLeft() and left + width > bags:GetLeft() - gap and bottom < bags:GetTop() then
			left = bags:GetRight() - width
			bottom = bags:GetTop() + gap
		end
		holder:SetSize(width, width)
		holder:ClearAllPoints()
		holder:SetPoint('BOTTOMLEFT', UIParent, 'BOTTOMLEFT', left, bottom)
	end

	Minimap:SetParent(holder)
	Minimap:SetFrameLevel(holder:GetFrameLevel() + 1)
	Minimap:ClearAllPoints()
	Minimap:SetPoint('TOPLEFT', holder, 'TOPLEFT', px, -px)
	Minimap:SetSize(size * px, size * px)
	placing = false
end

local function SquareMask()
	Minimap:SetMaskTexture(ns.media.texture)
	-- The map used in some instances has its own round mask.
	if HybridMinimap and HybridMinimap.CircleMask then
		HybridMinimap.CircleMask:SetTexture(ns.media.texture)
	end
end

local function HideBlizzard()
	if MinimapCluster then
		MinimapCluster:SetParent(hidden)
	end
	for _, region in ipairs({
		_G.MinimapCompassTexture,
		_G.MinimapBackdrop,
		Minimap.ZoomIn,
		Minimap.ZoomOut,
		Minimap.ZoomHitArea,
	}) do
		if region then
			region:SetParent(hidden)
		end
	end
end

-- Scroll to zoom, since the zoom buttons are gone.
-- Right-click: Blizzard's tracking menu, at the cursor. Its button lives in
-- the hidden cluster, so its menu is reopened here: the menu-system
-- generator where the client has one, the old dropdown otherwise.
local function OpenTrackingMenu()
	local tracking = MinimapCluster and MinimapCluster.Tracking
	local button = tracking and tracking.Button
	if button and button.menuGenerator and MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(Minimap, button.menuGenerator)
		return
	end
	local dropdown = (tracking and tracking.DropDown) or _G.MiniMapTrackingDropDown
	if dropdown and ToggleDropDownMenu then
		ToggleDropDownMenu(1, nil, dropdown, 'cursor', 0, 0)
		return
	end
	if button and button.OpenMenu then
		button:OpenMenu()
	end
end

-- Replaces Blizzard's handler, which pings on any button: only the left
-- button reaches it now.
local blizzardOnMouseUp

local function OnMouseUp(self, mouseButton, ...)
	if mouseButton == 'RightButton' then
		OpenTrackingMenu()
	elseif mouseButton == 'MiddleButton' then
		if ns.ToggleMinimapButtons then
			ns.ToggleMinimapButtons() -- minimap/buttons.lua
		end
	elseif blizzardOnMouseUp then
		blizzardOnMouseUp(self, mouseButton, ...)
	end
end

local function OnMouseWheel(_, delta)
	local zoom = Minimap:GetZoom() + (delta > 0 and 1 or -1)
	Minimap:SetZoom(math.max(0, math.min(Minimap:GetZoomLevels() - 1, zoom)))
end

holder:RegisterEvent('PLAYER_LOGIN')
holder:RegisterEvent('ADDON_LOADED')
holder:RegisterEvent('UI_SCALE_CHANGED')
holder:RegisterEvent('DISPLAY_SIZE_CHANGED')
holder:SetScript('OnEvent', function(_, event, name)
	if event == 'PLAYER_LOGIN' then
		table.insert(ns.actionbar.onLayout, Place)
		Place()
		HideBlizzard()
		SquareMask()
		Minimap:EnableMouseWheel(true)
		Minimap:SetScript('OnMouseWheel', OnMouseWheel)
		blizzardOnMouseUp = Minimap:GetScript('OnMouseUp')
		Minimap:SetScript('OnMouseUp', OnMouseUp)
		-- Blizzard re-anchors the minimap inside its cluster on some layout
		-- changes; put it back.
		hooksecurefunc(Minimap, 'SetPoint', function()
			if not placing then
				Place()
			end
		end)
	elseif event == 'ADDON_LOADED' then
		if name == 'Blizzard_HybridMinimap' then
			SquareMask()
		end
	else
		Place()
	end
end)
holder.Place = Place -- bags/bags.lua, once the bag buttons are placed
