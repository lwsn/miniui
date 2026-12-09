local _, ns = ...
local oUF = ns.oUF

-- Player, action bar 1, cooldown timeline and target stack in one column,
-- all as wide as the bar: the player strip above the bar and the timeline
-- below it, each sharing its 1px border with the bar (buttonSpacing), and
-- the target 1px below the timeline. The bar owns the screen position
-- (actionbars/actionbars.lua); the timeline follows it without anchoring
-- (actionbars/cooldowns.lua), so the target is offset past its height.
oUF:Factory(function(self)
	self:SetActiveStyle('miniui')
	local bar = ns.actionbar

	local gap, join = ns.layout.gap, ns.layout.buttonSpacing
	local player = self:Spawn('player')
	player:SetPoint('BOTTOMLEFT', bar, 'TOPLEFT', 0, join * ns.Pixels(player, 1))
	ns.playerFrame = player -- utility/fader.lua

	local target = self:Spawn('target')
	local below = join + ns.layout.CooldownPixels(target) + gap
	target:SetPoint('TOPLEFT', bar, 'BOTTOMLEFT', 0, -below * ns.Pixels(target, 1))

	-- Pet: the first third of the row 1px above the player strip, where the
	-- combo points go, under the player's cast bar. The other two thirds are
	-- room for more pets, which have no unit of their own yet.
	local pet = self:Spawn('pet')
	pet:SetPoint('BOTTOMLEFT', player, 'TOPLEFT', 0, gap * ns.Pixels(pet, 1))
	ns.petFrame = pet -- utility/fader.lua

	-- Party: members shaped like the target frame, as wide as the stack, in
	-- a column under it, 1px below the target cast bar's room and 1px
	-- apart (ns.layout.PartyTopPixels). Sized in the secure config so
	-- members joining in combat still get the right size.
	local px = ns.Pixels(UIParent, 1)
	local width = ns.layout.MainPixels(UIParent) * px
	local height = ns.layout.TargetPixels(UIParent) * px
	local party = self:SpawnHeader('miniuiParty', nil,
		'showParty', true,
		'showPlayer', false,
		'point', 'TOP',
		'yOffset', -px, -- 1px gap between members
		'oUF-initialConfigFunction', ('self:SetWidth(%.6f) self:SetHeight(%.6f)'):format(width, height)
	)
	party:SetVisibility('custom [group:party,nogroup:raid] show; hide')
	party:SetPoint('TOPLEFT', bar, 'BOTTOMLEFT', 0, -ns.layout.PartyTopPixels(UIParent) * px)


	-- Raid: headers per raid size, the game showing the ones that fit (also
	-- in combat); frames sized by RaidSize in style.lua: half the stack's
	-- width, like party members. Anchored to the bar, not the party header:
	-- a header that has never shown (logging in while in a raid) has no
	-- size, so frames anchored to it have no position.
	local w, h = ns.unitframes.RaidSize(UIParent)
	local columnWidth = ns.PixelCount(UIParent, w)
	local spacing = ns.layout.MainPixels(UIParent) - 2 * columnWidth -- between columns
	local top = ns.layout.PartyTopPixels(UIParent)
	local config = ('self:SetWidth(%.6f) self:SetHeight(%.6f)'):format(w, h)

	-- Up to 10: the party column split in half, one header in two columns
	-- of five, sorted by group, in the party column's place.
	local small = self:SpawnHeader('miniuiRaidSmall', nil,
		'showRaid', true,
		'groupBy', 'GROUP',
		'groupingOrder', '1,2,3,4,5,6,7,8',
		'point', 'TOP',
		'yOffset', -px,
		'unitsPerColumn', 5,
		'maxColumns', 2,
		'columnSpacing', spacing * px,
		'columnAnchorPoint', 'LEFT',
		'oUF-initialConfigFunction', config
	)
	small:SetVisibility('custom [@raid11,exists] hide; [group:raid] show; hide')
	small:SetPoint('TOPLEFT', bar, 'BOTTOMLEFT', 0, -top * px)

	-- 11-40: a header per group, so each keeps its own column. Groups 1-4
	-- in a row, 1-10's two columns shifted one step left (2 and 3 under the
	-- stack), 1 left of it, 4 right; from 21, groups 5-8 in a row below,
	-- each under group 1-4's five slots, 1px apart.
	local step = columnWidth + spacing
	local rowHeight = 5 * ns.layout.TargetPixels(UIParent) + 5 * ns.layout.gap
	for g = 1, 8 do
		local column, row = (g - 1) % 4, math.floor((g - 1) / 4)
		local group = self:SpawnHeader('miniuiRaidGroup' .. g, nil,
			'showRaid', true,
			'groupFilter', tostring(g),
			'point', 'TOP',
			'yOffset', -px,
			'oUF-initialConfigFunction', config
		)
		group:SetVisibility(row == 0 and 'custom [@raid11,exists] show; hide' or 'custom [@raid21,exists] show; hide')
		group:SetPoint('TOPLEFT', bar, 'BOTTOMLEFT', (column - 1) * step * px, -(top + row * rowHeight) * px)
	end

	-- Blizzard's raid frames.
	ns.HideBlizzard({ 'CompactRaidFrameManager', 'CompactRaidFrameContainer' })

	-- Boss and arena frames: raid frames in a column right of the target's
	-- debuffs (room for the whole block, 1px either side), the first level
	-- with the target, the rest growing upwards, 1px apart. Each shows while
	-- its unit exists; bosses and arena enemies don't meet, so they share
	-- the column.
	local auraBlock = ns.auras.BlockPixels(UIParent, ns.layout.targetAuras.columns)
	local sideX = (gap + auraBlock + gap) * px
	for i = 1, MAX_BOSS_FRAMES or 5 do
		local boss = self:Spawn('boss' .. i)
		boss:SetPoint('BOTTOMLEFT', target, 'BOTTOMRIGHT', sideX, (i - 1) * (h + px))
	end
	for i = 1, 5 do
		local arena = self:Spawn('arena' .. i)
		arena:SetPoint('BOTTOMLEFT', target, 'BOTTOMRIGHT', sideX, (i - 1) * (h + px))
	end

	-- Focus: boss 1's mirror image, left of the target's buffs, level with
	-- the target.
	local focus = self:Spawn('focus')
	focus:SetPoint('BOTTOMRIGHT', target, 'BOTTOMLEFT', -sideX, 0)
end)
