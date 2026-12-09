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

	-- Pet: left of the player strip, top edges level, 1px apart.
	local pet = self:Spawn('pet')
	pet:SetPoint('TOPRIGHT', player, 'TOPLEFT', -ns.Pixels(pet, 1), 0)

	-- Party: a column left of the stack, the first member's top level with
	-- the cooldown timeline (1px below bar 1).
	-- 1px apart. Sized in the secure config
	-- so members joining in combat still get the right size.
	local px = ns.Pixels(UIParent, 1)
	local width, height = ns.unitframes.PartySize(UIParent)
	local party = self:SpawnHeader('miniuiParty', nil,
		'showParty', true,
		'showPlayer', false,
		'point', 'TOP',
		'yOffset', -px, -- 1px gap between members
		'oUF-initialConfigFunction', ('self:SetWidth(%.6f) self:SetHeight(%.6f)'):format(width, height)
	)
	party:SetVisibility('custom [group:party,nogroup:raid] show; hide')
	-- Bar 1's left, minus the 1px gap and the side frame width
	-- (UnitFramePixels), which the raid columns fill.
	local columnX = -(1 + ns.layout.UnitFramePixels(UIParent)) * px
	party:SetPoint('TOPLEFT', bar, 'BOTTOMLEFT', columnX, -px)

	-- Party pets: left of their owner's frame, top edges level, 1px apart,
	-- like the pet beside the player. The header lists members in party
	-- order, so pet i sits level with member i. Parented to the header to
	-- hide with it (in raids).
	for i = 1, 4 do
		local partyPet = self:Spawn('partypet' .. i)
		partyPet:SetParent(party)
		partyPet:SetPoint('TOPRIGHT', party, 'TOPLEFT', -px, -(i - 1) * (height + px))
	end

	-- Raid: headers per raid size, the game showing the ones that fit (also
	-- in combat); see RaidSize in style.lua. All start where the party
	-- column does, 1px apart. Anchored to the bar, not the party header: a
	-- header that has never shown (logging in while in a raid) has no size,
	-- so frames anchored to it have no position. Up to 10, one column sorted by group. Above
	-- that, a header per group in two columns: odd groups left, even right,
	-- each group in its own five slots.
	local function Raid(name, kind, visibility, x, y, group)
		local w, h = ns.unitframes.RaidSize(UIParent, kind)
		local raid = self:SpawnHeader(name, nil,
			'showRaid', true,
			'groupBy', 'GROUP',
			'groupingOrder', '1,2,3,4,5,6,7,8',
			'groupFilter', group or '1,2,3,4,5,6,7,8',
			'point', 'TOP',
			'yOffset', -px,
			'oUF-initialConfigFunction', ('self:SetWidth(%.6f) self:SetHeight(%.6f)'):format(w, h)
		)
		raid:SetVisibility('custom ' .. visibility)
		raid:SetPoint('TOPLEFT', bar, 'BOTTOMLEFT', columnX + x * (w + px), -px - y * (h + px))
	end
	Raid('miniuiRaidSmall', 'small', '[@raid11,exists] hide; [group:raid] show; hide', 0, 0)
	local sizes = {
		{ 'Medium', 4, '[@raid21,exists] hide; [@raid11,exists] show; hide' },
		{ 'Large', 8, '[@raid21,exists] show; hide' },
	}
	for _, size in ipairs(sizes) do
		local kind, groups, visibility = unpack(size)
		for g = 1, groups do
			local column, block = (g - 1) % 2, math.floor((g - 1) / 2)
			Raid('miniuiRaid' .. kind .. g, kind:lower(), visibility, column, block * 5, tostring(g))
		end
	end

	-- Blizzard's raid frames.
	ns.HideBlizzard({ 'CompactRaidFrameManager', 'CompactRaidFrameContainer' })

	-- Boss frames: party's mirror image, a column right of the stack,
	-- 1px apart. Each shows while its boss exists.
	local right = (1 + ns.layout.UnitFramePixels(UIParent)) * px
	for i = 1, MAX_BOSS_FRAMES or 5 do
		local boss = self:Spawn('boss' .. i)
		boss:SetPoint('TOPRIGHT', bar, 'BOTTOMRIGHT', right, -px - (i - 1) * (height + px))
	end
end)
