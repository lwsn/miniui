local _, ns = ...

-- Hides Blizzard's buff frame. Player buffs and debuffs are shown beside the
-- stack under the screen centre instead (unitframes/auras.lua), except
-- buffs of a minute or more and those without a duration (ns.auras.SHORT):
-- those sit right of the chat, 1px from it and level with its top, filling
-- down a column of LONG_ROWS, then the next column rightward, like the stack's player auras otherwise
-- (shortest first, right-click cancels).

-- Weapon enchants (poisons, oils) live in TemporaryEnchantFrame on clients
-- that have it; it's left alone because aura containers don't show them.
local BLIZZARD = { 'BuffFrame', 'DebuffFrame' }

local loader = CreateFrame('Frame')
loader:RegisterEvent('PLAYER_LOGIN')

local LONG_ROWS = 8

local function CreateLong()
	local chat = ns.chat
	if not chat then return end
	local container = CreateFrame('AuraContainer', nil, UIParent, 'CustomAuraContainerTemplate')
	if not (container and container.AddAuraGroup) then return end
	if container.SetEditModePreviewEnabled then
		container:SetEditModePreviewEnabled(false)
	end

	local px = ns.Pixels(container, 1)
	local spacing = ns.Pixels(container, ns.layout.buttonSpacing)
	local width = ns.Snap(container, ns.auras.WIDTH)
	local _, height = ns.layout.MainButtonPixels(container) -- one bar 1 row
	height = height * px
	-- Columns of LONG_ROWS, sharing their borders, plus a pixel of slack: an
	-- exact fit can drop the last row to float error.
	local lineSize = LONG_ROWS * height + (LONG_ROWS - 1) * spacing + px

	container:SetSize(1, 1)
	container:SetPoint('TOPLEFT', chat, 'TOPRIGHT', ns.layout.gap * px, 0)
	container:SetFlowLayoutAnchorPoint('TOPLEFT')
	container:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Vertical)
	container:SetFlowLayoutGrowthDirection(1, -1)
	container:SetFlowLayoutMaximumLineSize(lineSize)
	container:SetFlowLayoutPadding(0, 0, 0, 0)
	container:SetUnit('player')
	container:SetEnabled(true)

	local options = {
		width = width,
		height = height,
		overlap = true, -- trims the shared edge from hit areas (auras/button.lua)
		edgeColor = ns.auras.BUFF_EDGE,
		cancelButton = 'RightButtonUp',
	}
	container:AddAuraGroup('Long', 'HELPFUL', {
		maxFrameCount = 40,
		candidateFilters = { minDuration = ns.auras.SHORT },
		sortMethod = AuraContainerSortMethod.ExpirationOnly,
		sortDirection = AuraContainerSortDirection.Normal, -- shortest first: top left
		initializeFrame = GenerateClosure(ns.auras.InitButton, container, options),
		layout = {
			elementSpacing = spacing,
			lineSpacing = spacing,
			elementWidth = width,
			elementHeight = height,
		},
	})
	container:Show()
end

loader:SetScript('OnEvent', function()
	ns.HideBlizzard(BLIZZARD, true)
	CreateLong() -- containers must be built out of combat
end)
