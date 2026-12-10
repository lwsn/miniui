local _, ns = ...

-- Player and target auras: buffs left of the stack (player strip, bar 1,
-- cooldown timeline, target), debuffs right of it, 1px away. Icons are one
-- bar 1 row tall and share their borders. Each block fills down a column of
-- `rows`, then the next column outward, shortest remaining first, so the
-- shortest sit at the top, next to the stack (ns.layout.playerAuras,
-- targetAuras).
--
-- Player: four rows from the player strip's bottom edge (the first icon's
-- bottom) to the timeline's (the last one's). Target: one row, level with
-- its health bar, which is one bar 1 row tall with its border.
--
-- Target: only what you cast. No hostility switching needed: you can't buff
-- enemies, and your debuffs on friends are rare and worth seeing (Weakened
-- Soul, Forbearance). The only buffs that show on a hostile target are ones
-- cast before it turned hostile, like on a duel partner.

local function GroupOptions(self, options)
	local spacing = ns.Pixels(self, ns.layout.buttonSpacing)
	options.width = ns.Snap(self, ns.auras.WIDTH) -- whole pixels
	options.layout = { elementSpacing = spacing, lineSpacing = spacing }
	options.overlap = true -- trims the shared edge from hit areas (auras/button.lua)
	options.sortMethod = AuraContainerSortMethod.ExpirationOnly
	options.sortDirection = AuraContainerSortDirection.Normal -- shortest first: top, next to the stack
	options.CreateButton = ns.auras.InitButton
	return options
end

-- Width in pixels of a block of `columns` aura columns sharing their borders.
function ns.auras.BlockPixels(frame, columns)
	local width = ns.PixelCount(frame, ns.Snap(frame, ns.auras.WIDTH))
	return columns * width + (columns - 1) * ns.layout.buttonSpacing
end

-- A column-first block on the frame's `side`, growing away from it, its top
-- `top` pixels above the frame's bottom edge. `shape` is { columns, rows }.
local function SideBlock(self, side, top, shape, filter, options)
	local px = ns.Pixels(self, 1)
	local spacing = ns.layout.buttonSpacing
	local columns, rows = shape.columns, shape.rows
	local _, height = ns.layout.MainButtonPixels(self) -- one bar 1 row
	local blockWidth = ns.auras.BlockPixels(self, columns)
	local blockHeight = rows * height + (rows - 1) * spacing

	local left = side == 'LEFT'
	local auras = self:CreateAuras({
		layout = AnchorUtil.FlowLayoutAxis.Vertical,
		initialAnchor = left and 'TOPRIGHT' or 'TOPLEFT',
		growthX = side,
		growthY = 'DOWN',
		-- A pixel of slack: an exact fit can drop the last row to float
		-- error. It's far less than a row, so it never adds one.
		layoutLimit = (blockHeight + 1) * px,
	})
	auras:SetSize(blockWidth * px, blockHeight * px)
	local x = ns.layout.gap * px
	if left then
		auras:SetPoint('TOPRIGHT', self, 'BOTTOMLEFT', -x, top * px)
	else
		auras:SetPoint('TOPLEFT', self, 'BOTTOMRIGHT', x, top * px)
	end

	GroupOptions(self, options)
	options.height = height * px
	options.maxFrameCount = columns * rows
	options.edgeColor = filter:find('HARMFUL') and ns.auras.DEBUFF_EDGE or ns.auras.BUFF_EDGE
	auras:AddGroup(filter, options)
end

-- The first icon's bottom on the strip's bottom edge.
function ns.auras.AttachPlayer(self)
	local _, top = ns.layout.MainButtonPixels(self)
	local shape = ns.layout.playerAuras
	SideBlock(self, 'LEFT', top, shape, 'HELPFUL', {
		cancelButton = 'RightButtonUp',
		candidateFilters = { maxDuration = ns.auras.SHORT }, -- the rest: auras/player.lua
	})
	SideBlock(self, 'RIGHT', top, shape, 'HARMFUL', { dispelBorder = true })
end

-- Level with the frame's top, so with its health bar.
function ns.auras.AttachTarget(self)
	local top = ns.layout.TargetPixels(self)
	local shape = ns.layout.targetAuras
	SideBlock(self, 'LEFT', top, shape, 'HELPFUL|PLAYER', {})
	SideBlock(self, 'RIGHT', top, shape, 'HARMFUL|PLAYER', { dispelBorder = true })
end

-- Party (and small raid) frames: tiny icons with the elapsed bar (no timer
-- or stacks) inside the health bar, over the texts. Your buffs on the member
-- in the top-left corner, debuffs you can dispel in the top-right, ringed in
-- their dispel type's colour; both inset from the bar's edges. No mouse, so
-- clicks and the frame's tooltip still reach the frame (click casting).
local TINY_WIDTH, TINY_HEIGHT = 16, 8 -- UI units, snapped
local INSET = 2 -- pixels from the health bar's edges

local function Tiny(self, bar, side, filter, max, options)
	local px = ns.Pixels(self, 1)
	local width, height = ns.Snap(self, TINY_WIDTH), ns.Snap(self, TINY_HEIGHT)
	local spacing = ns.Pixels(self, ns.layout.buttonSpacing)
	local limit = max * width + (max - 1) * spacing
	local inward = side == 'LEFT' and 'RIGHT' or 'LEFT'

	local auras = self:CreateAuras({
		initialAnchor = 'TOP' .. side,
		growthX = inward,
		growthY = 'DOWN',
		layoutLimit = limit + px,
	})
	auras:SetSize(limit, height)
	local inset = ns.Pixels(self, INSET)
	auras:SetPoint('TOP' .. side, bar, 'TOP' .. side, side == 'LEFT' and inset or -inset, -inset)
	auras:SetFrameLevel(bar:GetFrameLevel() + 5) -- over the texts
	auras:EnableMouse(false)
	options.width = width
	options.height = height
	options.maxFrameCount = max
	options.disableMouse = true
	options.noText = true
	options.layout = { elementSpacing = spacing, lineSpacing = spacing }
	options.sortMethod = AuraContainerSortMethod.ExpirationOnly
	options.CreateButton = ns.auras.InitButton
	auras:AddGroup(filter, options)
end

function ns.auras.AttachParty(self, bar)
	Tiny(self, bar, 'LEFT', 'HELPFUL|PLAYER', 4, {
		sortDirection = AuraContainerSortDirection.Reverse, -- longest first
	})
	-- RAID on harmful auras: the ones you can dispel.
	Tiny(self, bar, 'RIGHT', 'HARMFUL|RAID', 3, {
		sortDirection = AuraContainerSortDirection.Normal, -- shortest first
		dispelBorder = true,
	})
end
