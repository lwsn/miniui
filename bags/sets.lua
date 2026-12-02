local _, ns = ...

-- Equipment set items in the bags and the bank get their set's icon in the
-- top right corner of the item button. At a merchant, right-clicking one of
-- them in the bags doesn't sell it; Shift+right-click does.
--
-- The block is a small button over the item button, shown only while a
-- merchant is open. It takes right clicks and lets left clicks through, so
-- dragging and moving items still work, and passes mouse motion on so the
-- item's tooltip still shows. Blizzard's item buttons are left alone: they
-- use items from secure code, and replacing their click handler would taint
-- it. Dragging a set item onto the merchant still sells it.

local C = C_Container
local GetSetInfo = C and C.GetContainerItemEquipmentSetInfo
local UseContainerItem = C and C.UseContainerItem or UseContainerItem
local GetContainerItemLink = C and C.GetContainerItemLink or GetContainerItemLink

if not GetSetInfo then return end

local MARK = 14 -- UI units; the icon's side, border included

local marks = setmetatable({}, { __mode = 'k' }) -- item button -> mark frame
local blocks = setmetatable({}, { __mode = 'k' }) -- item button -> block button
local merchantOpen = false

-- Set lookup ------------------------------------------------------------------

-- The first set the item is in: its name and icon, or nil.
local function SetOf(bag, slot)
	if not bag or not slot then return end
	local inSet, list = GetSetInfo(bag, slot)
	if issecretvalue and (issecretvalue(inSet) or issecretvalue(list)) then return end
	if not inSet or type(list) ~= 'string' or list == '' then return end
	local name = strtrim((strsplit(',', list)))
	local id = C_EquipmentSet.GetEquipmentSetID(name)
	local icon = id and select(2, C_EquipmentSet.GetEquipmentSetInfo(id))
	return name, icon or 132627 -- INV_Chest_Chain_04
end

-- Mark ------------------------------------------------------------------------

local function Mark(button)
	local mark = marks[button]
	if mark then return mark end
	local px = ns.Pixels(button, 1)
	local side = ns.Snap(button, MARK)
	mark = CreateFrame('Frame', nil, button)
	mark:SetFrameLevel(button:GetFrameLevel() + 3)
	mark:SetSize(side, side)
	mark:SetPoint('TOPRIGHT', button, 'TOPRIGHT', 0, 0)
	local border = mark:CreateTexture(nil, 'BACKGROUND')
	border:SetAllPoints()
	border:SetColorTexture(0, 0, 0, 1)
	mark.icon = mark:CreateTexture(nil, 'ARTWORK')
	mark.icon:SetPoint('TOPLEFT', px, -px)
	mark.icon:SetPoint('BOTTOMRIGHT', -px, px)
	mark.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	marks[button] = mark
	return mark
end

-- Sell block ------------------------------------------------------------------

local function BlockOnClick(block)
	local button = block:GetParent()
	local bag, slot = button:GetBagID(), button:GetID()
	if IsShiftKeyDown() then
		UseContainerItem(bag, slot)
		return
	end
	local name = SetOf(bag, slot)
	local link = GetContainerItemLink(bag, slot)
	UIErrorsFrame:AddMessage(string.format('%s is in the %s set. Shift+right-click to sell.',
		link or 'This item', name or '?'), 1, 0.3, 0.3)
end

-- Built out of combat only: the mouse pass-through setters are blocked in it.
local function Block(button)
	local block = blocks[button]
	if block or InCombatLockdown() then return block end
	block = CreateFrame('Button', nil, button)
	block:SetFrameLevel(button:GetFrameLevel() + 2)
	block:SetAllPoints()
	block:RegisterForClicks('RightButtonUp')
	block:SetPassThroughButtons('LeftButton')
	block:SetPropagateMouseMotion(true)
	block:SetScript('OnClick', BlockOnClick)
	block:Hide()
	blocks[button] = block
	return block
end

-- Update ----------------------------------------------------------------------

local function UpdateButton(button, bag, slot, sellable)
	local _, icon
	if button:IsShown() then
		_, icon = SetOf(bag, slot)
	end
	if icon then
		local mark = Mark(button)
		mark.icon:SetTexture(icon)
		mark:Show()
	elseif marks[button] then
		marks[button]:Hide()
	end
	local block = (icon and sellable and merchantOpen) and Block(button) or blocks[button]
	if block then
		block:SetShown(icon ~= nil and sellable and merchantOpen)
	end
end

local function BagButtons(frame)
	if frame.EnumerateValidItems then
		local list = {}
		for _, b in frame:EnumerateValidItems() do list[#list + 1] = b end
		return list
	end
	return frame.Items or {}
end

local function UpdateBag(frame)
	if not frame or not frame:IsShown() then return end
	for _, b in ipairs(BagButtons(frame)) do
		local bag = b.GetBagID and b:GetBagID() or frame:GetID()
		UpdateButton(b, bag, b:GetID(), true)
	end
end

local function BagFrames()
	local list = {}
	for i = 1, NUM_CONTAINER_FRAMES or 13 do
		local f = _G['ContainerFrame' .. i]
		if f then list[#list + 1] = f end
	end
	if ContainerFrameCombinedBags then list[#list + 1] = ContainerFrameCombinedBags end
	return list
end

-- Bank buttons: the tabbed BankPanel (bag = tab ID), else the old BankFrame.
local function BankLocation(b)
	local bag = b.GetBankTabID and b:GetBankTabID() or b.bankTabID
	local slot = b.GetContainerSlotID and b:GetContainerSlotID() or b.containerSlotID
	return bag, slot
end

local function UpdateBank()
	if BankPanel and BankPanel:IsVisible() and BankPanel.EnumerateValidItems then
		for _, b in BankPanel:EnumerateValidItems() do
			UpdateButton(b, BankLocation(b))
		end
	end
	if BankFrame and BankFrame:IsShown() and BANK_CONTAINER then
		for i = 1, NUM_BANKGENERIC_SLOTS or 28 do
			local b = _G['BankFrameItem' .. i]
			if b then UpdateButton(b, BANK_CONTAINER, b:GetID()) end
		end
	end
end

local function UpdateAll()
	for _, f in ipairs(BagFrames()) do UpdateBag(f) end
	UpdateBank()
end

-- Item buttons are reused across bags and set membership changes without a
-- bag update, so updates batch to the next frame.
local pending = false
local function Queue()
	if pending then return end
	pending = true
	C_Timer.After(0, function()
		pending = false
		UpdateAll()
	end)
end

-- Hooks and events --------------------------------------------------------------

local events = CreateFrame('Frame')
events:RegisterEvent('PLAYER_LOGIN')
events:SetScript('OnEvent', function(self, event)
	if event == 'PLAYER_LOGIN' then
		for _, f in ipairs(BagFrames()) do
			if f.UpdateItems then hooksecurefunc(f, 'UpdateItems', UpdateBag) end
			f:HookScript('OnShow', UpdateBag)
		end
		if BankPanel then
			for _, method in ipairs({ 'RefreshAllItemsForSelectedTab', 'GenerateItemSlotsForSelectedTab' }) do
				if BankPanel[method] then hooksecurefunc(BankPanel, method, Queue) end
			end
			BankPanel:HookScript('OnShow', Queue)
		end
		if BankFrame then BankFrame:HookScript('OnShow', Queue) end
		for _, name in ipairs({
			'MERCHANT_SHOW', 'MERCHANT_CLOSED', 'EQUIPMENT_SETS_CHANGED', 'BAG_UPDATE_DELAYED',
			'PLAYER_EQUIPMENT_CHANGED', 'PLAYERBANKSLOTS_CHANGED', 'PLAYER_REGEN_ENABLED',
		}) do
			if not C_EventUtils or C_EventUtils.IsEventValid(name) then
				self:RegisterEvent(name)
			end
		end
		return
	elseif event == 'MERCHANT_SHOW' then
		merchantOpen = true
	elseif event == 'MERCHANT_CLOSED' then
		merchantOpen = false
	end
	Queue()
end)
