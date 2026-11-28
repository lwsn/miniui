local _, ns = ...

-- A gold coin on the quest reward choice that sells for the most at a vendor
-- (price times count), at the quest giver and in the quest log. Only when
-- there's a choice of two or more.

local COIN = [[Interface\MoneyFrame\UI-GoldIcon]]
local COIN_SIZE = 14
local RETRY_DELAY = 0.5 -- seconds, for item data that isn't cached yet

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo

local function Buttons()
	local list = {}
	for _, frame in ipairs({ QuestInfoRewardsFrame, MapQuestInfoRewardsFrame }) do
		if frame and frame.RewardButtons then
			for _, button in ipairs(frame.RewardButtons) do
				tinsert(list, button)
			end
		end
	end
	return list
end

-- Link and count of a choice, from the quest log or the quest giver.
local function Choice(index, fromLog)
	if fromLog then
		return GetQuestLogItemLink('choice', index), select(3, GetQuestLogChoiceInfo(index))
	end
	return GetQuestItemLink('choice', index), select(3, GetQuestItemInfo('choice', index))
end

local function Coin(button)
	if not button.miniuiCoin then
		local icon = button.Icon or (button:GetName() and _G[button:GetName() .. 'IconTexture']) or button
		local coin = button:CreateTexture(nil, 'OVERLAY', nil, 7)
		coin:SetTexture(COIN)
		coin:SetSize(COIN_SIZE, COIN_SIZE)
		coin:SetPoint('TOPRIGHT', icon, 'TOPRIGHT', -1, -1)
		button.miniuiCoin = coin
	end
	return button.miniuiCoin
end

local retried = false

local function Mark()
	local fromLog = QuestInfoFrame and QuestInfoFrame.questLog
	local values, best, missing = {}, 0, false
	for _, button in ipairs(Buttons()) do
		if button.miniuiCoin then
			button.miniuiCoin:Hide()
		end
		if button:IsShown() and button.type == 'choice' then
			local link, count = Choice(button:GetID(), fromLog)
			local price = link and select(11, GetItemInfo(link))
			if link and price == nil then
				missing = true
			elseif price then
				local value = price * math.max(1, count or 1)
				values[button] = value
				best = math.max(best, value)
			end
		end
	end

	local choices = 0
	for _ in pairs(values) do
		choices = choices + 1
	end
	if choices >= 2 and best > 0 then
		for button, value in pairs(values) do
			if value == best then
				Coin(button):Show()
			end
		end
	end

	if missing and not retried then
		retried = true
		C_Timer.After(RETRY_DELAY, Mark)
	else
		retried = false
	end
end

if QuestInfo_Display then
	hooksecurefunc('QuestInfo_Display', Mark)
end
