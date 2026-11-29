local _, ns = ...
local oUF = ns.oUF

-- Player and target hang off either side of action bar 1, top-aligned, 1px
-- away. The bar owns the screen position (actionbars/actionbars.lua).
oUF:Factory(function(self)
	self:SetActiveStyle('miniui')
	local bar = ns.actionbar

	local player = self:Spawn('player')
	player:SetPoint('TOPRIGHT', bar, 'TOPLEFT', -ns.Pixels(player, 1), 0)
	ns.playerFrame = player -- utility/fader.lua

	local target = self:Spawn('target')
	target:SetPoint('TOPLEFT', bar, 'TOPRIGHT', ns.Pixels(target, 1), 0)

	-- Target of target: right of the target frame, top edges level, 1px apart.
	local targettarget = self:Spawn('targettarget')
	targettarget:SetPoint('TOPLEFT', target, 'TOPRIGHT', ns.Pixels(targettarget, 1), 0)

	-- Pet: its mirror image, left of the player frame.
	local pet = self:Spawn('pet')
	pet:SetPoint('TOPRIGHT', player, 'TOPLEFT', -ns.Pixels(pet, 1), 0)

	-- Party: a column under the player frame, left edges aligned, the first
	-- member's top level with the pet bar / leave-vehicle button (1px below
	-- bar 1). 1px apart. Sized in the secure config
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
	-- The player frame's left edge: bar 1's left, minus the 1px gap and the
	-- player frame's width.
	party:SetPoint('TOPLEFT', bar, 'BOTTOMLEFT', -(1 + ns.layout.UnitFramePixels(UIParent)) * px, -px)

	-- Party pets: left of their owner's frame, top edges level, 1px apart,
	-- like the pet beside the player. The header lists members in party
	-- order, so pet i sits level with member i. Parented to the header to
	-- hide with it (in raids).
	for i = 1, 4 do
		local partyPet = self:Spawn('partypet' .. i)
		partyPet:SetParent(party)
		partyPet:SetPoint('TOPRIGHT', party, 'TOPLEFT', -px, -(i - 1) * (height + px))
	end
end)
