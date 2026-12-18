-- Best owned gear by a Pawn scale, saved as an equipment set.
--
-- Hooks into the character frame's equipment sets: the New Set dialog gets a
-- dropdown of the scales picked for this character in Pawn, and sets named
-- after a scale get a refresh button; right-clicking a set equips it. Equipped items and bag items are
-- scored with Pawn's value for the scale; the best per slot is equipped and
-- saved into the set named exactly after the scale.
--
-- Left alone: trinkets (Pawn can't value on-use and proc effects), shirt and
-- tabard, slots where nothing owned has a value, and unbound bind-on-equip
-- items (equipping would bind them).
--
-- Locked slots are left alone too: their item isn't moved or replaced, so a
-- refreshed set keeps what it had there. Locks belong to a set; like
-- Blizzard's "Ignore This Slot", they're set from a slot's gear popout while
-- the set is selected in the equipment manager.
--
-- Each set also says which kinds of weapon setup it may use (two-handers,
-- dual wield, shield, off-hand item), from checkboxes in the set's edit
-- (gear) menu.

local function Print(...)
	print('|cff9a9a9aPawnSets:|r', ...)
end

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

-- Locked slots of an equipment set (slot -> true), by set ID. Saved per
-- character.
local NO_LOCKS = {}
local function Locks(setID, create)
	PawnSetsSetLocks = PawnSetsSetLocks or {}
	if not setID then return NO_LOCKS end
	local locks = PawnSetsSetLocks[setID]
	if not locks and create then
		locks = {}
		PawnSetsSetLocks[setID] = locks
	end
	return locks or NO_LOCKS
end

-- Weapon setups a set may use, by set ID: key -> true/false, saved per
-- character. A key left unset takes the default for the set's scale.
local OPTIONS = {
	{ key = 'twoHand', label = 'Two-handers' },
	{ key = 'dualWield', label = 'Dual wield', usable = function() return CanDualWield and CanDualWield() end },
	{ key = 'shield', label = 'Shield' },
	{ key = 'holdable', label = 'Off-hand item' },
}

-- Pawn's protection scales value a shield only for its armor and block,
-- while MeleeDps makes any off-hand weapon or held item outscore it; a tank
-- wants a shield, so these start with the other off hands off.
local SHIELD_SCALES = { WARRIOR3 = true, PALADIN2 = true }

local function DefaultOption(scaleName, key)
	if key == 'twoHand' then
		local scale = PawnCommon and PawnCommon.Scales and PawnCommon.Scales[scaleName]
		return not (scale and scale.DoNotShow2HUpgrades)
	end
	if key == 'dualWield' or key == 'holdable' then
		for internal in pairs(SHIELD_SCALES) do
			if scaleName == PawnGetProviderScaleName('Classic', internal) then return false end
		end
	end
	return true
end

-- key -> whether the set may use it.
local function Options(setID, scaleName)
	local stored = setID and PawnSetsSetOptions and PawnSetsSetOptions[setID] or {}
	local options = {}
	for _, option in ipairs(OPTIONS) do
		local value = stored[option.key]
		if value == nil then value = DefaultOption(scaleName, option.key) end
		options[option.key] = value
	end
	return options
end

local function SetOption(setID, scaleName, key, value)
	PawnSetsSetOptions = PawnSetsSetOptions or {}
	local stored = PawnSetsSetOptions[setID] or {}
	-- Back to the default leaves nothing stored.
	if value == DefaultOption(scaleName, key) then value = nil end
	stored[key] = value
	PawnSetsSetOptions[setID] = next(stored) and stored or nil
end

-- Blizzard's localized slot names.
local SLOT_LABELS = {
	[1] = HEADSLOT, [2] = NECKSLOT, [3] = SHOULDERSLOT, [5] = CHESTSLOT, [6] = WAISTSLOT,
	[7] = LEGSSLOT, [8] = FEETSLOT, [9] = WRISTSLOT, [10] = HANDSSLOT, [11] = FINGER0SLOT,
	[12] = FINGER1SLOT, [15] = BACKSLOT, [16] = MAINHANDSLOT, [17] = SECONDARYHANDSLOT,
	[18] = RANGEDSLOT,
}

local LOCKABLE = {}
for _, slot in ipairs(ORDER) do LOCKABLE[slot] = true end

local function PawnReady()
	-- Pawn is a dependency, but it builds its scales after loading.
	return PawnIsReady()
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

-- Scores every equippable item worn or in the bags. Returns the candidates,
-- how many items weren't cached yet, and the items in locked slots
-- (slot -> item; nothing for an empty one).
local function Collect(scaleName, locks)
	local list, missing, held = {}, 0, {}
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
		local link = loc and GetInventoryItemLink('player', slot)
		if not loc then
			-- empty
		elseif locks[slot] then
			local invType = link and select(9, GetItemInfo(link))
			if link and not invType then
				missing = missing + 1
				C_Item.RequestLoadItemDataByID(link)
			end
			held[slot] = { guid = C_Item.GetItemGUID(loc), itemID = C_Item.GetItemID(loc), invType = invType }
		else
			Consider(loc, link, slot)
		end
	end
	for bag = 0, NUM_BAGS do
		for index = 1, GetContainerNumSlots(bag) or 0 do
			local loc = ItemLocation:CreateFromBagAndSlot(bag, index)
			if C_Item.DoesItemExist(loc) then
				Consider(loc, GetContainerItemLink(bag, index), nil)
			end
		end
	end
	return list, missing, held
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

-- Slot -> chosen item, for unlocked slots that have a scored candidate.
-- Picks must fit with the items held in locked slots, and the off hand and
-- two-handers with the set's options.
local function Plan(scaleName, list, held, locks, options)
	local plan = {}
	local bySlot, rings, mains, offs, twos = {}, {}, {}, {}, {}
	local dualWield = CanDualWield and CanDualWield()

	for _, item in ipairs(list) do
		local t = item.invType
		local slot = PawnGetSlotsForItemType(t)
		if t == 'INVTYPE_2HWEAPON' then
			if options.twoHand then twos[#twos + 1] = item end
		elseif slot == MAINHAND or slot == OFFHAND then
			if MAIN_TYPES[t] and slot == MAINHAND then mains[#mains + 1] = item end
			local off
			if t == 'INVTYPE_SHIELD' then
				off = options.shield
			elseif t == 'INVTYPE_HOLDABLE' then
				off = options.holdable
			elseif t == 'INVTYPE_WEAPONOFFHAND' or (t == 'INVTYPE_WEAPON' and dualWield) then
				off = options.dualWield
			end
			if off then offs[#offs + 1] = item end
		elseif t == 'INVTYPE_FINGER' then
			rings[#rings + 1] = item
		else
			bySlot[slot] = bySlot[slot] or {}
			table.insert(bySlot[slot], item)
		end
	end

	for slot, items in pairs(bySlot) do
		if not locks[slot] then plan[slot] = BestFor(items, slot) end
	end

	-- Rings: the best pair, kept on the fingers they're already on. With one
	-- finger locked, the best ring that goes with the one held there.
	if locks[RING1] or locks[RING2] then
		if not (locks[RING1] and locks[RING2]) then
			local free = locks[RING1] and RING2 or RING1
			local other = held[locks[RING1] and RING1 or RING2]
			local best
			for _, ring in ipairs(rings) do
				if Compatible(ring, other) and (not best or Score(ring, free) > Score(best, free)) then best = ring end
			end
			plan[free] = best
		end
		rings = {}
	end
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
	-- A locked main hand keeps its weapon (and a two-hander there blocks the
	-- off hand); a locked off hand keeps its item, and two-handers only fit
	-- if it's empty.
	local lockMain, lockOff = locks[MAINHAND], locks[OFFHAND]
	local heldMain, heldOff = held[MAINHAND], held[OFFHAND]
	if lockMain and lockOff then return plan end
	if lockMain then
		if heldMain and heldMain.invType == 'INVTYPE_2HWEAPON' then return plan end
		local best
		for _, off in ipairs(offs) do
			if Compatible(heldMain, off) and (not best or Score(off, OFFHAND) > Score(best, OFFHAND)) then best = off end
		end
		plan[OFFHAND] = best
		return plan
	end
	if lockOff then
		if heldOff then twos = {} end
		offs = {}
	end

	local scale = PawnCommon and PawnCommon.Scales and PawnCommon.Scales[scaleName] or {}
	local bestTwo, twoScore
	for _, item in ipairs(twos) do
		local score = Score(item, MAINHAND)
		if not twoScore or score > twoScore then bestTwo, twoScore = item, score end
	end
	local bestMain, bestOff, oneScore
	for _, main in ipairs(mains) do
		if Compatible(main, heldOff) then
			local score = Score(main, MAINHAND)
			if not oneScore or score > oneScore then bestMain, bestOff, oneScore = main, nil, score end
			for _, off in ipairs(offs) do
				if Compatible(main, off) then
					local pair = score + Score(off, OFFHAND)
					if pair > oneScore then bestMain, bestOff, oneScore = main, off, pair end
				end
			end
		end
	end
	-- Scales that hide one-hand upgrades prefer two-handers (whether
	-- two-handers are used at all is the set's option).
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
	if message then Print(message) end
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
		Print(what .. ", saved as set '" .. name .. "'.")
	else
		Print(what .. "; couldn't save an equipment set.")
	end
end

local function Run(scaleName)
	if not PawnReady() then return Print('Pawn isn\'t ready yet.') end
	if job then return Print('Already swapping gear.') end
	if InCombatLockdown() then return Print("Can't swap gear in combat.") end
	if not PawnCommon.Scales[scaleName] then return Print('No Pawn scale ' .. tostring(scaleName) .. '.') end

	local setID = C_EquipmentSet.GetEquipmentSetID(SetName(scaleName))
	local locks, options = Locks(setID), Options(setID, scaleName)
	local list, missing, held = Collect(scaleName, locks)
	if missing > 0 then
		return Print(missing .. ' items are still loading; try again in a moment.')
	end
	local plan = Plan(scaleName, list, held, locks, options)

	local changed = 0
	for _, slot in ipairs(ORDER) do
		local want = plan[slot]
		if want and GUIDAt(slot) ~= want.guid then
			changed = changed + 1
			local old = GetInventoryItemLink('player', slot)
			Print((old and (old .. ' -> ') or '') .. want.link)
		end
	end

	-- What the locks held back: the plan without them, for locked slots,
	-- leaving out items the locked plan uses elsewhere anyway.
	if next(locks) then
		local free = Plan(scaleName, Collect(scaleName, {}), {}, {}, options)
		local used = {}
		for _, item in pairs(plan) do used[item.guid] = true end
		for _, slot in ipairs(ORDER) do
			local want = free[slot]
			if locks[slot] and want and GUIDAt(slot) ~= want.guid and not used[want.guid] then
				local old = GetInventoryItemLink('player', slot)
				Print('Locked ' .. (SLOT_LABELS[slot] or slot) .. ': kept ' .. (old or 'empty slot')
					.. ' over ' .. want.link)
			end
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
	if popup.pawnSetsScales then return true end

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
	popup.pawnSetsScales = dropdown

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
	if InCombatLockdown() then return Print("Can't swap gear in combat.") end
	if job or waiting then return Print('Already swapping gear.') end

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
			Print("Couldn't put on the set; some of its items may be missing.")
		end
	end)
end

-- Set rows: a refresh button left of the edit and delete buttons on sets
-- named after a scale. It's parented to the delete button, so it shows and
-- hides with it.
local function DecorateRow(row)
	local delete, editButton = row.DeleteButton, row.EditButton
	if not delete or not editButton then return end
	local button = row.pawnSetsRefresh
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
		row.pawnSetsRefresh = button

		-- Right-click equips the set. OnMouseUp leaves Blizzard's click
		-- handling (left button only) as it is.
		row:HookScript('OnMouseUp', function(self, mouseButton)
			if mouseButton ~= 'RightButton' or not self.setID or not self:IsMouseOver() then return end
			if InCombatLockdown() then return Print("Can't swap gear in combat.") end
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
	if pane.pawnSetsRows then return true end
	pane.pawnSetsRows = true

	scrollBox:RegisterCallback('OnInitializedFrame', function(_, row) DecorateRow(row) end, pane)
	-- Scale visibility can change while the pane is closed.
	pane:HookScript('OnShow', function()
		scrollBox:ForEachFrame(DecorateRow)
	end)
	scrollBox:ForEachFrame(DecorateRow)
	return true
end

-- Set options ------------------------------------------------------------------

-- The edit (gear) button's menu: checkboxes for the set's options, on sets
-- named after a scale. The menu belongs to the pane, not the row, so the
-- row is the one whose edit button was clicked (still under the mouse).
local function AttachMenu()
	if not Menu or not Menu.ModifyMenu then return true end
	local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
	local scrollBox = pane and pane.ScrollBox
	if not scrollBox then return false end
	if pane.pawnSetsMenu then return true end
	pane.pawnSetsMenu = true

	Menu.ModifyMenu('MENU_PAPERDOLL_FRAME', function(_, root)
		local setID
		scrollBox:ForEachFrame(function(row)
			if row.EditButton and row.EditButton:IsMouseOver() then setID = row.setID end
		end)
		local name = setID and C_EquipmentSet.GetEquipmentSetInfo(setID)
		local scaleName = name and ScaleNamed(name)
		if not scaleName then return end

		root:CreateDivider()
		root:CreateTitle('Best gear may use')
		for _, option in ipairs(OPTIONS) do
			if not option.usable or option.usable() then
				root:CreateCheckbox(option.label,
					function() return Options(setID, scaleName)[option.key] end,
					function()
						SetOption(setID, scaleName, option.key, not Options(setID, scaleName)[option.key])
					end)
			end
		end
	end)
	return true
end

-- Slot locks ----------------------------------------------------------------------

-- Like Blizzard's ignore slot: a big mark over locked slots, and the same
-- undo icon for taking it off.
local LOCK_TEXTURE = [[Interface\PetBattles\PetBattle-LockIcon]]
local UNLOCK_TEXTURE = [[Interface\PaperDollInfoFrame\UI-GearManager-Undo]]

local SLOT_BUTTONS = {
	'Head', 'Neck', 'Shoulder', 'Back', 'Chest', 'Wrist', 'Hands', 'Waist', 'Legs', 'Feet',
	'Finger0', 'Finger1', 'MainHand', 'SecondaryHand', 'Ranged',
}
local slotButtons -- slot -> character frame button

-- The scale set selected in the equipment manager, whose locks are shown.
local function SelectedSet()
	local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
	local setID = pane and pane:IsVisible() and pane.selectedSetID
	local name = setID and C_EquipmentSet.GetEquipmentSetInfo(setID)
	if name and ScaleNamed(name) then return setID end
end

local function UpdateSlotLocks()
	local locks = Locks(SelectedSet())
	for slot, button in pairs(slotButtons) do
		if not button.pawnSetsLock then
			local lock = button:CreateTexture(nil, 'OVERLAY', nil, 7)
			lock:SetPoint('TOPLEFT', 4, -4)
			lock:SetPoint('BOTTOMRIGHT', -4, 4)
			lock:SetTexture(LOCK_TEXTURE)
			lock:SetAlpha(0.8)
			button.pawnSetsLock = lock
		end
		button.pawnSetsLock:SetShown(locks[slot] == true)
	end
end

-- The popout's entry: Blizzard's flyout lists items by location number, with
-- special numbers (at or above EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION) for
-- "Place in Bags" and "Ignore This Slot". The lock takes its own number above
-- those, goes in after them, and is drawn and clicked by our hooks; clicks on
-- anything else go to Blizzard's handler as before.
local LOCK_LOCATION = 0x100000000

local function ShowLockTooltip(button)
	local slot = EquipmentFlyoutFrame.button and EquipmentFlyoutFrame.button:GetID()
	local setID = SelectedSet()
	GameTooltip:SetOwner(button, 'ANCHOR_RIGHT', 6, -6)
	GameTooltip:SetText(slot and Locks(setID)[slot] and 'Unlock Slot' or 'Lock Slot', 1, 1, 1)
	local name = setID and C_EquipmentSet.GetEquipmentSetInfo(setID)
	GameTooltip:AddLine("Updating '" .. (name or '?') .. "' with best gear leaves locked slots alone.", nil, nil, nil, true)
	GameTooltip:Show()
end

local function DisplayLock(button)
	local slot = EquipmentFlyoutFrame.button and EquipmentFlyoutFrame.button:GetID()
	SetItemButtonTexture(button, slot and Locks(SelectedSet())[slot] and UNLOCK_TEXTURE or LOCK_TEXTURE)
	SetItemButtonCount(button, nil)
	if SetItemButtonQuality then SetItemButtonQuality(button, 0) end
	-- Blizzard calls UpdateTooltip without the button.
	button.pawnSetsTooltip = button.pawnSetsTooltip or function() ShowLockTooltip(button) end
	button.UpdateTooltip = button.pawnSetsTooltip
	if button:IsMouseOver() then ShowLockTooltip(button) end
end

-- Wraps a slot parent's flyout settings: the lock entry goes after the
-- special entries, and clicking it toggles the lock.
local function WrapFlyoutSettings(settings)
	if not settings or settings.pawnSetsWrapped then return end
	settings.pawnSetsWrapped = true

	local postGetItems = settings.postGetItemsFunc
	settings.postGetItemsFunc = function(itemSlotButton, items, numItems)
		if postGetItems then numItems = postGetItems(itemSlotButton, items, numItems) end
		local slot = itemSlotButton:GetID()
		if slotButtons[slot] ~= itemSlotButton or not SelectedSet() then return numItems end
		local at = 1
		while items[at] and items[at] >= EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION do at = at + 1 end
		table.insert(items, at, LOCK_LOCATION)
		return numItems + 1
	end

	local onClick = settings.onClickFunc
	settings.onClickFunc = function(button, ...)
		if button.location ~= LOCK_LOCATION then
			if onClick then return onClick(button, ...) end
			return
		end
		local slot = EquipmentFlyoutFrame.button and EquipmentFlyoutFrame.button:GetID()
		local setID = SelectedSet()
		if not slot or not LOCKABLE[slot] or not setID then return end
		local locks = Locks(setID, true)
		locks[slot] = not locks[slot] or nil
		if not next(locks) then PawnSetsSetLocks[setID] = nil end
		UpdateSlotLocks()
		DisplayLock(button)
	end
end

local function AttachLocks()
	if not EquipmentFlyoutFrame or not EquipmentFlyout_DisplayButton
		or not EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION or not _G.CharacterHeadSlot then
		return false
	end
	if slotButtons then return true end

	slotButtons = {}
	for _, name in ipairs(SLOT_BUTTONS) do
		local button = _G['Character' .. name .. 'Slot']
		local slot = button and button:GetID()
		if slot and LOCKABLE[slot] then
			slotButtons[slot] = button
			WrapFlyoutSettings(button:GetParent().flyoutSettings)
		end
	end

	UpdateSlotLocks()

	-- Padlocks show while a scale set is selected: follow the selection
	-- while the equipment manager is open.
	local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
	if pane then
		local watcher = CreateFrame('Frame', nil, pane)
		local shown = false
		watcher:SetScript('OnUpdate', function()
			local setID = pane.selectedSetID or false
			if setID ~= shown then
				shown = setID
				UpdateSlotLocks()
			end
		end)
		watcher:SetScript('OnHide', function()
			shown = false
			UpdateSlotLocks()
		end)
	end

	-- A deleted set's ID can be reused by a new one; drop its locks.
	if C_EquipmentSet.DeleteEquipmentSet then
		hooksecurefunc(C_EquipmentSet, 'DeleteEquipmentSet', function(setID)
			if PawnSetsSetLocks then PawnSetsSetLocks[setID] = nil end
			if PawnSetsSetOptions then PawnSetsSetOptions[setID] = nil end
		end)
	end

	-- Blizzard draws nothing for a special number it doesn't know.
	hooksecurefunc('EquipmentFlyout_DisplayButton', function(button)
		if button.location == LOCK_LOCATION then DisplayLock(button) end
	end)
	return true
end

-- The character frame may load on demand; try at login and as addons load.
local loader = CreateFrame('Frame')
loader:RegisterEvent('PLAYER_LOGIN')
loader:RegisterEvent('ADDON_LOADED')
loader:SetScript('OnEvent', function(self)
	local rows, popup, locks, menu = AttachRows(), AttachPopup(), AttachLocks(), AttachMenu()
	if rows and popup and locks and menu then self:UnregisterAllEvents() end
end)
