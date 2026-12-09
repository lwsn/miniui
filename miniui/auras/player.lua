local _, ns = ...

-- Hides Blizzard's buff frame. Player buffs and debuffs are shown beside the
-- stack under the screen centre instead (unitframes/auras.lua).

-- Weapon enchants (poisons, oils) live in TemporaryEnchantFrame on clients
-- that have it; it's left alone because aura containers don't show them.
local BLIZZARD = { 'BuffFrame', 'DebuffFrame' }

local loader = CreateFrame('Frame')
loader:RegisterEvent('PLAYER_LOGIN')
loader:SetScript('OnEvent', function()
	ns.HideBlizzard(BLIZZARD, true)
end)
