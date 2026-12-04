local _, ns = ...

-- Companion addons (../ADDONS.md, "In use"): on login, one chat line naming any
-- that aren't installed, and one naming any that are disabled. Silent when
-- all are there, and on reloads.

local ADDONS = { -- folder names
	'Questie',
	'QuestieDB',
	'OpenMap',
	'NeedRoll',
	'LFGForever',
	'LayerSwap',
	'!BugGrabber',
	'BugSack',
	'Pawn',
	'PawnSets',
	'Auctionator',
	'DoesItDie',
}

local function Check()
	local missing, disabled = {}, {}
	local character = UnitName('player')
	for _, name in ipairs(ADDONS) do
		local _, _, _, _, reason = C_AddOns.GetAddOnInfo(name)
		if reason == 'MISSING' then
			tinsert(missing, name)
		elseif C_AddOns.GetAddOnEnableState(name, character) == 0 then
			tinsert(disabled, name)
		end
	end
	if #missing > 0 then
		ns.Print('companion addons not installed: ' .. table.concat(missing, ', ') .. ' (see ADDONS.md)')
	end
	if #disabled > 0 then
		ns.Print('companion addons disabled: ' .. table.concat(disabled, ', '))
	end
end

local frame = CreateFrame('Frame')
frame:RegisterEvent('PLAYER_ENTERING_WORLD')
frame:SetScript('OnEvent', function(self, _, isInitialLogin)
	self:UnregisterAllEvents()
	if isInitialLogin then
		Check()
	end
end)
