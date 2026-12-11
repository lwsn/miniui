local _, ns = ...

-- Missing buffs: a row of icons above the player and pet frames for your own
-- buffs that are down, such as Battle Shout on a warrior. Each entry in
-- BUFFS shows when you know one of its spells and none of its auras is up.
--
-- Auras are matched by name, so every rank counts, and so does the same buff
-- cast by someone else. `auras` lists extra spells whose buffs also count
-- (Gift of the Wild for Mark of the Wild). Entries with `weapon` check for a
-- temporary weapon enchant (poisons, shaman imbues) instead of an aura.
--
-- Aura data is secret in combat, so the row is worked out out of combat,
-- noting when each buff runs out. In combat it keeps that state: an icon
-- shows when its buff's noted time comes, and goes when you cast the spell
-- on yourself (the buff then counts as lasting as long as it last did). A
-- buff removed early in combat (dispelled, cancelled) isn't noticed until
-- combat ends. The row is hidden while dead.
--
-- The icons are squares as wide as a bar 1 button, at half opacity, with a black
-- edge and a dark red ring like aura icons (auras/button.lua).
-- The row sits 1px above the player cast bar's room (which is drawn over the
-- pet and combo point row), centred over the stack. It's positioned from
-- bar 1's edges rather than anchored to the player frame, which is protected.

-- Spell IDs only name the spells (any rank will do; these are rank 1). The
-- first one in your spellbook gives the icon and tooltip.
local BUFFS = {
   WARRIOR = {
      { spells = { 6673 } }, -- Battle Shout
   },
   MAGE = {
      { spells = { 1459 }, auras = { 23028 } }, -- Arcane Intellect, Arcane Brilliance
      { spells = { 6117, 7302, 168 } }, -- Mage Armor, Ice Armor, Frost Armor
   },
   PRIEST = {
      { spells = { 1243 }, auras = { 21562 } }, -- Power Word: Fortitude, Prayer of Fortitude
      { spells = { 588 } }, -- Inner Fire
      { spells = { 14752 }, auras = { 27681 } }, -- Divine Spirit, Prayer of Spirit
   },
   DRUID = {
      { spells = { 1126 }, auras = { 21849 } }, -- Mark of the Wild, Gift of the Wild
      { spells = { 16864 } }, -- Omen of Clarity
   },
   PALADIN = {
      -- Any blessing on yourself, greater ones included.
      {
         spells = { 19740, 19742, 20217, 1038, 19977, 20911 },
         auras = { 25782, 25894, 25898, 25895, 25890, 25899 },
      },
      -- Any aura: Devotion, Retribution, Concentration, Shadow, Frost and
      -- Fire Resistance, Sanctity.
      { spells = { 465, 7294, 19746, 19876, 19888, 19891, 20218 } },
   },
   WARLOCK = {
      { spells = { 706, 687 } }, -- Demon Armor, Demon Skin
   },
   SHAMAN = {
      { spells = { 324 } }, -- Lightning Shield
      -- Windfury, Flametongue, Frostbrand, Rockbiter Weapon.
      { spells = { 8232, 8024, 8033, 8017 }, weapon = 'main' },
   },
   HUNTER = {
      -- Any aspect: Hawk, Monkey, Cheetah, Pack, Wild, Beast.
      { spells = { 13165, 13163, 5118, 13159, 20043, 13161 } },
      { spells = { 19506 } }, -- Trueshot Aura
   },
   ROGUE = {
      -- Poisons on both weapons, once you can make them (Instant Poison).
      { spells = { 8681 }, weapon = 'both' },
   },
}

local RING = ns.auras.DEBUFF_EDGE -- dark red: something's missing
local ALPHA = 0.3 -- the whole row, edges included

local _, class = UnitClass 'player'
local entries = BUFFS[class]
if not entries then
   return
end

local GetSpellName = C_Spell.GetSpellName
local GetSpellTexture = C_Spell.GetSpellTexture

-- Your spellbook by spell name: the highest rank's ID (ranks are listed
-- lowest first). Rebuilt when spells change. Matching by name means the IDs
-- in BUFFS can be any rank, and the icon and tooltip are the rank you'd cast.
local spellbook

local function ScanSpellbook()
   spellbook = {}
   local book = C_SpellBook
   local bank = Enum.SpellBookSpellBank.Player
   local spellType = Enum.SpellBookItemType.Spell
   for line = 1, book.GetNumSpellBookSkillLines() do
      local info = book.GetSpellBookSkillLineInfo(line)
      if info and not info.shouldHide then
         for index = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
            local item = book.GetSpellBookItemInfo(index, bank)
            if item and item.itemType == spellType and item.spellID and item.name then
               spellbook[item.name] = item.spellID
            end
         end
      end
   end
end

-- The spellbook ID of the first spell of the entry you know, or nil.
local function KnownSpell(entry)
   if not spellbook then
      ScanSpellbook()
   end
   for _, spell in ipairs(entry.spells) do
      local name = GetSpellName(spell)
      local known = name and spellbook[name]
      if known then
         return known
      end
   end
end

-- Whether auras are secret now. Reading them then is an error, not secret
-- values ("Auras cannot be accessed when secret"), so ask first.
local function AurasSecret()
   if C_Secrets and C_Secrets.ShouldAurasBeSecret then
      return C_Secrets.ShouldAurasBeSecret()
   end
   return InCombatLockdown()
end

-- Your buffs by name, or nil while they're secret.
local function Buffs()
   if AurasSecret() then
      return nil
   end
   local buffs = {}
   local i = 1
   while true do
      -- In case auras turn secret without the check above knowing.
      local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, 'player', i, 'HELPFUL')
      if not ok then
         return nil
      end
      if not aura then
         break
      end
      local name = aura.name
      if ns.IsSecret(name, aura.expirationTime, aura.duration) then
         return nil
      end
      buffs[name] = aura
      i = i + 1
   end
   return buffs
end

-- Each buff's full duration by name, as last seen, for recasts in combat.
local durations = {}

-- Whether the entry's buff is missing, and if not, when it runs out (nil:
-- never).
local function AuraState(entry, buffs)
   for _, list in ipairs { entry.spells, entry.auras or {} } do
      for _, spell in ipairs(list) do
         local name = GetSpellName(spell)
         local aura = name and buffs[name]
         if aura then
            if aura.duration > 0 then
               durations[name] = aura.duration
            end
            return false, aura.expirationTime > 0 and aura.expirationTime or nil
         end
      end
   end
   return true
end

-- Whether the off hand holds a weapon (not a shield or held item).
local function OffHandWeapon()
   local item = GetInventoryItemID('player', INVSLOT_OFFHAND)
   if not item then
      return false
   end
   local _, _, _, equipLoc, _, classID = C_Item.GetItemInfoInstant(item)
   return classID == Enum.ItemClass.Weapon and equipLoc ~= 'INVTYPE_HOLDABLE'
end

-- Like AuraState, for a temporary weapon enchant; nil while secret.
local function WeaponState(entry)
   local main, mainLeft, _, _, off, offLeft = GetWeaponEnchantInfo()
   if ns.IsSecret(main, mainLeft, off, offLeft) then
      return nil
   end
   local hands = {}
   if GetInventoryItemID('player', INVSLOT_MAINHAND) then
      hands[#hands + 1] = { main, mainLeft }
   end
   if entry.weapon == 'both' and OffHandWeapon() then
      hands[#hands + 1] = { off, offLeft }
   end
   local expires
   for _, hand in ipairs(hands) do
      if not hand[1] then
         return true
      end
      local at = GetTime() + hand[2] / 1000 -- milliseconds left
      expires = math.min(expires or at, at)
   end
   return false, expires
end

-- Row ---------------------------------------------------------------------------

local row = CreateFrame('Frame', nil, UIParent)
row:SetFrameStrata 'MEDIUM'
row:SetAlpha(ALPHA)
row:Hide()
local buttons = {}

local function OnEnter(button)
   GameTooltip:SetOwner(button, 'ANCHOR_CURSOR')
   GameTooltip:SetSpellByID(button.spell)
   GameTooltip:Show()
end

local function CreateButton()
   local button = CreateFrame('Frame', nil, row)
   local plate = button:CreateTexture(nil, 'BACKGROUND')
   plate:SetAllPoints()
   plate:SetColorTexture(0, 0, 0, 1)
   button.ring = button:CreateTexture(nil, 'BACKGROUND', nil, 1)
   button.ring:SetColorTexture(RING[1], RING[2], RING[3], 1)
   button.icon = button:CreateTexture(nil, 'BORDER')
   button:SetScript('OnEnter', OnEnter)
   button:SetScript('OnLeave', GameTooltip_Hide)
   return button
end

-- Sizes and places the row for `count` icons.
local function Layout(count)
   local bar = ns.actionbar
   if not (bar and bar:GetLeft()) then
      return
   end
   local px = ns.Pixels(row, 1)
   local spacing = ns.layout.buttonSpacing
   local width = ns.layout.MainButtonPixels(row) -- a bar 1 button's width
   local height = width -- square
   local rowWidth = math.max(1, count * width + (count - 1) * spacing)

   -- Bar 1's top, up through the player strip, the gap and the cast bar's
   -- room, then 1px more.
   local x, y = ns.CenterOffsetPixels(row, bar:GetLeft(), bar:GetTop())
   local above = spacing
      + ns.layout.PlayerPixels(row)
      + ns.layout.gap
      + ns.layout.CastPixels(row)
      + ns.layout.gap
   x = x + math.floor((ns.layout.MainPixels(row) - rowWidth) / 2)
   y = y + above + height
   row:SetSize(rowWidth * px, height * px)
   row:ClearAllPoints()
   row:SetPoint('TOPLEFT', UIParent, 'CENTER', x * px, y * px)

   -- Icons sit inside the black edge and a 1px ring, with the baked-in
   -- icon border cropped.
   for i = 1, count do
      local button = buttons[i]
      button:SetSize(width * px, height * px)
      button:ClearAllPoints()
      button:SetPoint('TOPLEFT', row, 'TOPLEFT', (i - 1) * (width + spacing) * px, 0)
      button.ring:SetPoint('TOPLEFT', px, -px)
      button.ring:SetPoint('BOTTOMRIGHT', -px, px)
      button.icon:SetPoint('TOPLEFT', 2 * px, -2 * px)
      button.icon:SetPoint('BOTTOMRIGHT', -2 * px, 2 * px)
      button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
   end
end

local QueueUpdate -- below
local shown = 0
local timer -- runs Update when the next noted buff runs out

local function Update()
   if UnitIsDeadOrGhost 'player' then
      row:Hide()
      return
   end
   local buffs = Buffs()
   if not buffs and not InCombatLockdown() then
      -- Out of combat but still secret (just after combat ends): resync
      -- once they're readable.
      C_Timer.After(1, QueueUpdate)
   end
   local now = GetTime()
   local count, nextExpiry = 0, nil
   for _, entry in ipairs(entries) do
      local spell = KnownSpell(entry)
      entry.spell = spell
      if not spell then
         entry.missing, entry.expires = false, nil
      else
         local missing, expires
         if entry.weapon then
            missing, expires = WeaponState(entry)
         elseif buffs then
            missing, expires = AuraState(entry, buffs)
         end
         if missing ~= nil then
            entry.missing, entry.expires = missing, expires
         elseif entry.expires and entry.expires <= now then
            -- Secret: the noted time has come.
            entry.missing, entry.expires = true, nil
         end
      end
      if entry.missing then
         count = count + 1
         local button = buttons[count] or CreateButton()
         buttons[count] = button
         button.spell = spell
         button.icon:SetTexture(GetSpellTexture(spell))
         button:Show()
      elseif entry.expires then
         nextExpiry = math.min(nextExpiry or entry.expires, entry.expires)
      end
   end
   for i = count + 1, #buttons do
      buttons[i]:Hide()
   end

   shown = count
   if count > 0 then
      Layout(count)
   end
   row:SetShown(count > 0)

   if timer then
      timer:Cancel()
   end
   timer = nextExpiry and C_Timer.NewTimer(math.max(0, nextExpiry - now) + 0.1, Update)
end

QueueUpdate = ns.Coalesce(Update)

-- Casts in combat. The target comes with UNIT_SPELLCAST_SENT: a buff cast on
-- someone else doesn't count. An unreadable target counts as yourself.
local targets = {}

local function OnCast(castGUID, spellID)
   local target
   if castGUID then
      target = targets[castGUID]
      targets[castGUID] = nil
   end
   if ns.IsSecret(spellID) then
      return
   end
   if target and target ~= '' and target ~= UnitName 'player' then
      return
   end
   local name = GetSpellName(spellID)
   if not name then
      return
   end
   for _, entry in ipairs(entries) do
      if not entry.weapon then
         for _, spell in ipairs(entry.spells) do
            if GetSpellName(spell) == name then
               local duration = durations[name]
               entry.missing = false
               entry.expires = duration and GetTime() + duration or nil
               QueueUpdate()
               return
            end
         end
      end
   end
end

local events = CreateFrame 'Frame'
ns.RegisterEvents(events, {
   'PLAYER_ENTERING_WORLD',
   'PLAYER_REGEN_ENABLED',
   'PLAYER_DEAD',
   'PLAYER_ALIVE',
   'PLAYER_UNGHOST',
   'SPELLS_CHANGED',
   'PLAYER_EQUIPMENT_CHANGED',
})
events:RegisterUnitEvent('UNIT_AURA', 'player')
events:RegisterUnitEvent('UNIT_INVENTORY_CHANGED', 'player') -- weapon enchants
events:RegisterUnitEvent('UNIT_SPELLCAST_SENT', 'player')
events:RegisterUnitEvent('UNIT_SPELLCAST_SUCCEEDED', 'player')
events:SetScript('OnEvent', function(_, event, ...)
   if event == 'UNIT_SPELLCAST_SENT' then
      local _, target, castGUID = ...
      if not ns.IsSecret(target, castGUID) and castGUID then
         targets[castGUID] = target
      end
      return
   elseif event == 'UNIT_SPELLCAST_SUCCEEDED' then
      local _, castGUID, spellID = ...
      OnCast(not ns.IsSecret(castGUID) and castGUID or nil, spellID)
      return
   elseif event == 'SPELLS_CHANGED' then
      spellbook = nil -- rescanned on the next update
   elseif event == 'PLAYER_REGEN_ENABLED' then
      wipe(targets) -- casts that failed never got their SUCCEEDED
   end
   QueueUpdate()
end)

-- Follows bar 1 when it moves (resolution or UI scale changes).
table.insert(ns.actionbar.onLayout, function()
   if shown > 0 then
      Layout(shown)
   end
end)
