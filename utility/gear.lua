local _, ns = ...

-- Best owned gear by a Pawn scale, saved as an equipment set.
--
-- Hooks into the character frame's equipment sets: the New Set dialog gets a
-- dropdown of the scales picked for this character in Pawn, and sets named
-- after a scale get a refresh button. Equipped items and bag items are
-- scored with Pawn's value for the scale; the best per slot is equipped and
-- saved into the set named exactly after the scale.
--
-- Left alone: trinkets (Pawn can't value on-use and proc effects), shirt and
-- tabard, slots where nothing owned has a value, and unbound bind-on-equip
-- items (equipping would bind them). Pawn is an optional dependency.

local C = C_Container or {}
local GetContainerNumSlots = C.GetContainerNumSlots or GetContainerNumSlots
local PickupContainerItem = C.PickupContainerItem or PickupContainerItem
local GetContainerItemLink = C.GetContainerItemLink or GetContainerItemLink
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local NUM_BAGS = NUM_BAG_SLOTS or 4

local EPSILON = 1e-4 -- score bonus for keeping an item where it is, so ties don't shuffle gear
local TIMEOUT = 10 -- seconds to wait for swaps to settle

local MAINHAND, OFFHAND = 16, 17
local RING1, RING2 = 11, 12

-- Weapons first: the main hand must settle before the off hand (a two-hander
-- in the main hand blocks it).
local ORDER = { MAINHAND, OFFHAND, 1, 2, 3, 5, 6, 7, 8, 9, 10, RING1, RING2, 15, 18 }

local SKIP_TYPES = {
	INVTYPE_TRINKET = true, INVTYPE_BODY = true, INVTYPE_TABARD = true,
	INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true,
}

local MAIN_TYPES = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }
local OFF_TYPES = { INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }

local function PawnReady()
	return PawnIsReady and PawnIsReady() and PawnGetAllScalesEx and PawnGetItemData and PawnGetSingleValueFromItem
end

local function SetName(scaleName)
	return PawnGetScaleLocalizedName(scaleName) or scaleName
end

local function IsUnique(itemID)
	local Uniqueness = C_Item and C_Item.GetItemUniquenessByID
	if not Uniqueness then return true end
	local isUnique, _, _, limitCategoryID = Uniqueness(itemID)
	return isUnique or (limitCategoryID and limitCategoryID ~= 0) or false
end

-- Two picks can be worn together: different items, and not two copies of a
-- unique one.
local function Compatible(a, b)
	if not a or not b then return true end
	if a.guid == b.guid then return false end
	return a.itemID ~= b.itemID or not IsUnique(a.itemID)
end

-- Locations --------------------------------------------------------------------

local function EquipLocation(slot)
	local loc = ItemLocation:CreateFromEquipmentSlot(slot)
	if C_Item.DoesItemExist(loc) then return loc end
end

local function GUIDAt(slot)
	local loc = EquipLocation(slot)
	return loc and C_Item.GetItemGUID(loc), loc
end

-- Where an item is now: equipment slot, or bag and slot.
local function Find(guid)
	for slot = 1, 19 do
		local loc = EquipLocation(slot)
		if loc and C_Item.GetItemGUID(loc) == guid then return loc, slot end
	end
	for bag = 0, NUM_BAGS do
		for index = 1, GetContainerNumSlots(bag) or 0 do
			local loc = ItemLocation:CreateFromBagAndSlot(bag, index)
			if C_Item.DoesItemExist(loc) and C_Item.GetItemGUID(loc) == guid then
				return loc, nil, bag, index
			end
		end
	end
end

-- Candidates -------------------------------------------------------------------

-- Scores every equippable item worn or in the bags. Returns the candidates
-- and how many items weren't cached yet.
local function Collect(scaleName)
	local list, missing = {}, 0
	local level = UnitLevel('player')

	local function Consider(loc, link, equippedSlot)
		if not link or not C_Item.IsEquippableItem(link) then return end
		local _, _, _, _, minLevel, _, _, _, invType, _, _, _, _, bindType = GetItemInfo(link)
		if not invType then
			missing = missing + 1
			C_Item.RequestLoadItemDataByID(link)
			return
		end
		if SKIP_TYPES[invType] or not PawnGetSlotsForItemType(invType) then return end
		if minLevel and minLevel > level then return end
		-- Unbound bind-on-equip/use: equipping would bind it.
		if not equippedSlot and bindType and bindType ~= 0 and not C_Item.IsBound(loc) then return end

		local item = PawnGetItemData(link)
		if not item then return end
		if PawnIsArmorBestTypeForPlayer and not PawnIsArmorBestTypeForPlayer(item) then return end
		local value = PawnGetSingleValueFromItem(item, scaleName) or 0
		if value <= 0 then return end

		list[#list + 1] = {
			guid = C_Item.GetItemGUID(loc),
			link = link,
			itemID = C_Item.GetItemID(loc),
			invType = invType,
			value = value,
			equippedSlot = equippedSlot,
		}
	end

	for slot = 1, 19 do
		local loc = EquipLocation(slot)
		if loc then Consider(loc, GetInventoryItemLink('player', slot), slot) end
	end
	for bag = 0, NUM_BAGS do
		for index = 1, GetContainerNumSlots(bag) or 0 do
			local loc = ItemLocation:CreateFromBagAndSlot(bag, index)
			if C_Item.DoesItemExist(loc) then
				Consider(loc, GetContainerItemLink(bag, index), nil)
			end
		end
	end
	return list, missing
end

-- An item's score in a given slot, nudged up if it's already there.
local function Score(item, slot)
	if not item then return 0 end
	return item.value + (item.equippedSlot == slot and EPSILON or 0)
end

local function BestFor(items, slot)
	local best
	for _, item in ipairs(items) do
		if not best or Score(item, slot) > Score(best, slot) then best = item end
	end
	return best
end

-- Slot -> chosen item, for slots that have a scored candidate.
local function Plan(scaleName, list)
	local plan = {}
	local bySlot, rings, mains, offs, twos = {}, {}, {}, {}, {}
	local dualWield = CanDualWield and CanDualWield()

	for _, item in ipairs(list) do
		local t = item.invType
		local slot = PawnGetSlotsForItemType(t)
		if t == 'INVTYPE_2HWEAPON' then
			twos[#twos + 1] = item
		elseif slot == MAINHAND or slot == OFFHAND then
			if MAIN_TYPES[t] and slot == MAINHAND then mains[#mains + 1] = item end
			if OFF_TYPES[t] or (t == 'INVTYPE_WEAPON' and dualWield) then offs[#offs + 1] = item end
		elseif t == 'INVTYPE_FINGER' then
			rings[#rings + 1] = item
		else
			bySlot[slot] = bySlot[slot] or {}
			table.insert(bySlot[slot], item)
		end
	end

	for slot, items in pairs(bySlot) do
		plan[slot] = BestFor(items, slot)
	end

	-- Rings: the best pair, kept on the fingers they're already on.
	local bestA, bestB, bestScore
	for i, a in ipairs(rings) do
		local alone = math.max(Score(a, RING1), Score(a, RING2))
		if not bestScore or alone > bestScore then bestA, bestB, bestScore = a, nil, alone end
		for j = i + 1, #rings do
			local b = rings[j]
			if Compatible(a, b) then
				local score = math.max(Score(a, RING1) + Score(b, RING2), Score(b, RING1) + Score(a, RING2))
				if score > bestScore then bestA, bestB, bestScore = a, b, score end
			end
		end
	end
	if bestA then
		if bestB then
			if Score(bestB, RING1) + Score(bestA, RING2) > Score(bestA, RING1) + Score(bestB, RING2) then
				bestA, bestB = bestB, bestA
			end
			plan[RING1], plan[RING2] = bestA, bestB
		elseif bestA.equippedSlot ~= RING1 and bestA.equippedSlot ~= RING2 then
			plan[RING1] = bestA
		end
	end

	-- Weapons: the best two-hander against the best main hand + off hand.
	local scale = PawnCommon and PawnCommon.Scales and PawnCommon.Scales[scaleName] or {}
	local bestTwo, twoScore
	for _, item in ipairs(twos) do
		local score = Score(item, MAINHAND)
		if not twoScore or score > twoScore then bestTwo, twoScore = item, score end
	end
	local bestMain, bestOff, oneScore
	for _, main in ipairs(mains) do
		local score = Score(main, MAINHAND)
		if not oneScore or score > oneScore then bestMain, bestOff, oneScore = main, nil, score end
		for _, off in ipairs(offs) do
			if Compatible(main, off) then
				local pair = score + Score(off, OFFHAND)
				if pair > oneScore then bestMain, bestOff, oneScore = main, off, pair end
			end
		end
	end
	-- Scales that hide one-hand or two-hand upgrades prefer the other.
	if scale.DoNotShow2HUpgrades and bestMain then bestTwo = nil end
	if scale.DoNotShow1HUpgrades and bestTwo then bestMain = nil end
	if bestTwo and (not bestMain or twoScore > oneScore) then
		plan[MAINHAND] = bestTwo
	elseif bestMain then
		plan[MAINHAND], plan[OFFHAND] = bestMain, bestOff
	end

	return plan
end

-- Equipment set -----------------------------------------------------------------

local function SaveSet(name)
	local ES = C_EquipmentSet
	if not ES or not ES.CreateEquipmentSet then return false end
	if ES.CanUseEquipmentSets and not ES.CanUseEquipmentSets() then return false end

	local id = ES.GetEquipmentSetID(name)
	-- An existing set keeps the icon picked for it.
	local icon = id and select(2, ES.GetEquipmentSetInfo(id))
		or GetInventoryItemTexture('player', MAINHAND)
		or GetInventoryItemTexture('player', 5)
		or 134400 -- question mark
	if ES.IgnoreSlotForSave then
		ES.ClearIgnoredSlotsForSave()
		ES.IgnoreSlotForSave(4) -- shirt
		ES.IgnoreSlotForSave(19) -- tabard
	end
	if id then
		ES.SaveEquipmentSet(id, icon)
	else
		ES.CreateEquipmentSet(name, icon)
	end
	if ES.ClearIgnoredSlotsForSave then ES.ClearIgnoredSlotsForSave() end
	return ES.GetEquipmentSetID(name) ~= nil
end

-- Swapping ----------------------------------------------------------------------

local job

local function Finish(message)
	if job and job.ticker then job.ticker:Cancel() end
	job = nil
	if message then ns.Print(message) end
end

-- One pass: start every swap whose items aren't locked by an earlier swap.
-- Runs on a ticker until everything is in place.
local function Step()
	if not job then return end
	if InCombatLockdown() then return Finish('Gear swap stopped: entered combat.') end
	if GetTime() > job.deadline then return Finish('Gear swap timed out; bags may be full.') end
	if CursorHasItem() then return end

	local pending = false
	for _, slot in ipairs(ORDER) do
		local want = job.plan[slot]
		local have, target = GUIDAt(slot)
		if want and have ~= want.guid then
			pending = true
			local mainReady = slot ~= OFFHAND or not job.plan[MAINHAND] or GUIDAt(MAINHAND) == job.plan[MAINHAND].guid
			local loc, fromSlot, bag, index = Find(want.guid)
			if not loc then return Finish('Gear swap stopped: ' .. want.link .. ' is gone.') end
			if mainReady and not C_Item.IsLocked(loc) and not (target and C_Item.IsLocked(target)) then
				if fromSlot then
					PickupInventoryItem(fromSlot)
				else
					PickupContainerItem(bag, index)
				end
				PickupInventoryItem(slot)
				if CursorHasItem() then
					ClearCursor()
					return Finish("Gear swap stopped: couldn't equip " .. want.link .. '.')
				end
			end
		elseif target and C_Item.IsLocked(target) then
			pending = true
		end
	end
	if pending then return end

	local name, changed = job.setName, job.changed
	Finish()
	local saved = SaveSet(name)
	local what = changed > 0 and ('Equipped ' .. changed .. (changed == 1 and ' item' or ' items')) or 'Already wearing the best gear'
	if saved then
		ns.Print(what .. ", saved as set '" .. name .. "'.")
	else
		ns.Print(what .. "; couldn't save an equipment set.")
	end
end

local function Run(scaleName)
	if not PawnReady() then return ns.Print('Pawn isn\'t loaded.') end
	if job then return ns.Print('Already swapping gear.') end
	if InCombatLockdown() then return ns.Print("Can't swap gear in combat.") end
	if not PawnCommon.Scales[scaleName] then return ns.Print('No Pawn scale ' .. tostring(scaleName) .. '.') end

	local list, missing = Collect(scaleName)
	if missing > 0 then
		return ns.Print(missing .. ' items are still loading; try again in a moment.')
	end
	local plan = Plan(scaleName, list)

	local changed = 0
	for _, slot in ipairs(ORDER) do
		local want = plan[slot]
		if want and GUIDAt(slot) ~= want.guid then
			changed = changed + 1
			local old = GetInventoryItemLink('player', slot)
			ns.Print((old and (old .. ' -> ') or '') .. want.link)
		end
	end

	job = {
		plan = plan,
		changed = changed,
		setName = SetName(scaleName),
		deadline = GetTime() + TIMEOUT,
	}
	job.ticker = C_Timer.NewTicker(0.1, Step)
	Step()
end

-- Equipment manager -------------------------------------------------------------

-- The scales picked for this character in Pawn (its visible scales).
local function Scales()
	local list = {}
	if not PawnReady() then return list end
	for _, scale in ipairs(PawnGetAllScalesEx() or {}) do
		if scale.IsVisible then list[#list + 1] = scale end
	end
	return list
end

local function ScaleNamed(setName)
	for _, scale in ipairs(Scales()) do
		if scale.LocalizedName == setName then return scale.Name end
	end
end

-- New Set dialog: a dropdown of scales next to the name box. Picking one
-- fills in the scale's name; after Okay creates the set, the best gear is
-- equipped and saved into it. Scales that already have a set are left out
-- (their rows have a refresh button instead).
local NEW_MODE = IconSelectorPopupFrameModes and IconSelectorPopupFrameModes.New or 1
local pending -- scale picked in the open dialog

local function AttachPopup()
	local popup = GearManagerPopupFrame
	local box = popup and popup.BorderBox
	local edit = box and box.IconSelectorEditBox
	if not edit then return false end
	if popup.miniuiScales then return true end

	local maxLetters = edit:GetMaxLetters()
	local dropdown = CreateFrame('DropdownButton', nil, box, 'WowStyle1DropdownTemplate')
	dropdown:SetWidth(110)
	dropdown:SetPoint('LEFT', edit, 'RIGHT', 18, 0)
	dropdown:SetDefaultText('Pawn scale')
	dropdown:SetupMenu(function(_, root)
		for _, scale in ipairs(Scales()) do
			if not C_EquipmentSet.GetEquipmentSetID(scale.LocalizedName) then
				root:CreateRadio(scale.LocalizedName,
					function() return pending == scale.Name end,
					function()
						pending = scale.Name
						-- Scale names can be longer than the box's 16 letters;
						-- the set API takes them.
						edit:SetMaxLetters(0)
						edit:SetText(scale.LocalizedName)
					end)
			end
		end
	end)
	popup.miniuiScales = dropdown

	local function Reset()
		pending = nil
		edit:SetMaxLetters(maxLetters)
		dropdown:SetShown(popup.mode == NEW_MODE and #Scales() > 0)
		dropdown:GenerateMenu()
	end
	-- The mode may be set after the dialog shows, so check again next frame.
	popup:HookScript('OnShow', function()
		Reset()
		RunNextFrame(Reset)
	end)
	-- Typing a different name drops the pick.
	edit:HookScript('OnTextChanged', function()
		if pending and edit:GetText() ~= SetName(pending) then
			pending = nil
			dropdown:GenerateMenu()
		end
	end)
	-- Okay (or Enter) has created the set by now; fill it.
	hooksecurefunc(popup, 'OkayButton_OnClick', function()
		local scale = pending
		pending = nil
		if scale and C_EquipmentSet.GetEquipmentSetID(SetName(scale)) then
			Run(scale)
		end
	end)
	return true
end

-- Refreshing a set puts it on first, so the upgrades build on it and slots
-- the scale leaves alone (trinkets, shirt) keep the set's items. The
-- refreshed set stays on.
local waiting -- ticker while the set goes on

local function Refresh(setID, scaleName)
	if InCombatLockdown() then return ns.Print("Can't swap gear in combat.") end
	if job or waiting then return ns.Print('Already swapping gear.') end

	local _, _, _, isEquipped = C_EquipmentSet.GetEquipmentSetInfo(setID)
	if isEquipped then return Run(scaleName) end

	-- Wait until the set is fully on (not just the swap started), so the
	-- upgrade pass only sees real changes.
	C_EquipmentSet.UseEquipmentSet(setID)
	local deadline = GetTime() + TIMEOUT
	waiting = C_Timer.NewTicker(0.1, function()
		local _, _, _, equipped = C_EquipmentSet.GetEquipmentSetInfo(setID)
		if equipped and not CursorHasItem() then
			waiting:Cancel()
			waiting = nil
			Run(scaleName)
		elseif GetTime() > deadline or InCombatLockdown() then
			waiting:Cancel()
			waiting = nil
			ns.Print("Couldn't put on the set; some of its items may be missing.")
		end
	end)
end

-- Set rows: a refresh button left of the edit and delete buttons on sets
-- named after a scale. It's parented to the delete button, so it shows and
-- hides with it.
local function DecorateRow(row)
	local delete, editButton = row.DeleteButton, row.EditButton
	if not delete or not editButton then return end
	local button = row.miniuiRefresh
	if not button then
		button = CreateFrame('Button', nil, delete)
		button:SetSize(14, 14)
		button:SetPoint('RIGHT', editButton, 'LEFT', -1, 0)
		button:SetNormalTexture([[Interface\Buttons\UI-RefreshButton]])
		button:SetHighlightTexture([[Interface\Buttons\UI-RefreshButton]], 'ADD')
		button:SetScript('OnClick', function(self)
			if self.scale and row.setID then Refresh(row.setID, self.scale) end
		end)
		button:SetScript('OnEnter', function(self)
			-- Keep the row hovered so its buttons stay up.
			local onEnter = row:GetScript('OnEnter')
			if onEnter then onEnter(row) end
			GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
			GameTooltip:SetText('Update with best gear')
			GameTooltip:Show()
		end)
		button:SetScript('OnLeave', function()
			local onLeave = row:GetScript('OnLeave')
			if onLeave then onLeave(row) end
			GameTooltip:Hide()
		end)
		row.miniuiRefresh = button

		-- Right-click equips the set. OnMouseUp leaves Blizzard's click
		-- handling (left button only) as it is.
		row:HookScript('OnMouseUp', function(self, mouseButton)
			if mouseButton ~= 'RightButton' or not self.setID or not self:IsMouseOver() then return end
			if InCombatLockdown() then return ns.Print("Can't swap gear in combat.") end
			C_EquipmentSet.UseEquipmentSet(self.setID)
		end)
	end
	local name = row.setID and C_EquipmentSet.GetEquipmentSetInfo(row.setID)
	button.scale = name and ScaleNamed(name)
	button:SetShown(button.scale ~= nil)
end

local function AttachRows()
	local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
	local scrollBox = pane and pane.ScrollBox
	if not scrollBox or not scrollBox.RegisterCallback then return false end
	if pane.miniuiRows then return true end
	pane.miniuiRows = true

	scrollBox:RegisterCallback('OnInitializedFrame', function(_, row) DecorateRow(row) end, pane)
	-- Scale visibility can change while the pane is closed.
	pane:HookScript('OnShow', function()
		scrollBox:ForEachFrame(DecorateRow)
	end)
	scrollBox:ForEachFrame(DecorateRow)
	return true
end

-- The character frame may load on demand; try at login and as addons load.
-- The standalone PawnSets addon does the same, so stand down when it's loaded
-- (checked at login, when every addon has loaded).
local loader = CreateFrame('Frame')
loader:RegisterEvent('PLAYER_LOGIN')
loader:SetScript('OnEvent', function(self, event)
	if event == 'PLAYER_LOGIN' then
		if C_AddOns.IsAddOnLoaded('PawnSets') then
			self:UnregisterAllEvents()
			return
		end
		self:RegisterEvent('ADDON_LOADED')
	end
	local rows, popup = AttachRows(), AttachPopup()
	if rows and popup then self:UnregisterAllEvents() end
end)
