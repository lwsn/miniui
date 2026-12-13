local _, ns = ...

-- Tracking bars in a column at the bottom centre of the screen, between
-- action bars 2 and 3 (which anchor to it) and as wide as bar 1: experience
-- at the bottom, then the watched reputation, each sharing the border below
-- it. A bar that has nothing to show is hidden and the ones above drop down.
--
-- As tall as an action bar row (RectButtonPixels), so each lines up with a
-- row of bars 2 and 3; same text as the unit frames' power bar, flat fill, centred
-- percentage without a % sign. Replaces Blizzard's tracking bars. The XP bar
-- also shows rested XP and the XP waiting in completed quests as segments
-- past the fill.

local XP_COLOR = { 0.45, 0.28, 0.62 } -- muted purple
local RESTED_SHADE = 0.6 -- rested segment brightness relative to the fill
local QUEST_ALPHA = 0.35 -- quest XP segment: the fill colour, faded
local REP_FALLBACK = { 0.30, 0.45, 0.20 } -- when the standing has no colour
-- Standing colours replacing Blizzard's, by reaction; the rest stay Blizzard's.
local REP_COLORS = {
   [5] = { 0.24, 0.40, 0.16 }, -- friendly and up: Blizzard's bright green, toned down
   [6] = { 0.24, 0.40, 0.16 },
   [7] = { 0.24, 0.40, 0.16 },
   [8] = { 0.24, 0.40, 0.16 },
}

local BLIZZARD = {
   'StatusTrackingBarManager',
   'MainStatusTrackingBarContainer',
   'SecondaryStatusTrackingBarContainer',
   'MainMenuExpBar',
   'ReputationWatchBar',
}

local bars = {} -- bottom to top

-- The column: room for both bars (sharing a border). Bars 2 and 3
-- bottom-align with it and the pet bar sits on top (actionbars/petbar.lua);
-- they're protected and anchored here, so it only moves out of combat.
local column = CreateFrame('Frame', 'miniuiStatusBars', UIParent)
ns.statusbars = column

local function PlaceColumn()
   if InCombatLockdown() then
      return
   end
   local px = ns.Pixels(column, 1)
   local width = ns.layout.MainPixels(column)
   local _, tall = ns.layout.RectButtonPixels(column)
   column:SetSize(width * px, (2 * tall - 1) * px)
   column:ClearAllPoints()
   -- BOTTOMLEFT rather than BOTTOM: an odd pixel width centred would land
   -- on half pixels.
   column:SetPoint(
      'BOTTOMLEFT',
      UIParent,
      'BOTTOM',
      -math.floor(width / 2) * px,
      ns.layout.EdgePixels(column) * px
   )
end

-- Bar construction -------------------------------------------------------------

local function OnEnter(frame)
   GameTooltip:SetOwner(frame, 'ANCHOR_CURSOR')
   frame:Tooltip()
   GameTooltip:Show()
end

-- A bordered status bar; .extra is a dimmer segment behind the fill (rested).
local function CreateBar(name)
   local frame = CreateFrame('Frame', name, UIParent)
   frame:SetFrameStrata 'LOW'
   frame:EnableMouse(true)
   frame:SetScript('OnEnter', OnEnter)
   frame:SetScript('OnLeave', GameTooltip_Hide)

   local backdrop = frame:CreateTexture(nil, 'BACKGROUND')
   backdrop:SetAllPoints()
   backdrop:SetColorTexture(0, 0, 0, 1) -- opaque, like the minimap border

   local extra = CreateFrame('StatusBar', nil, frame)
   extra:SetStatusBarTexture(ns.media.texture)
   extra:SetMinMaxValues(0, 1)
   extra:SetValue(0)
   frame.extra = extra

   local bar = CreateFrame('StatusBar', nil, frame)
   bar:SetStatusBarTexture(ns.media.texture)
   bar:SetAllPoints(extra)
   bar:SetFrameLevel(extra:GetFrameLevel() + 1)
   frame.bar = bar

   local bg = extra:CreateTexture(nil, 'BACKGROUND')
   bg:SetAllPoints()
   bg:SetTexture(ns.media.texture)
   frame.bg = bg

   local text = ns.CreateText(bar, unpack(ns.text.bar))
   text:SetPoint 'CENTER'
   text:SetJustifyH 'CENTER'
   frame.text = text

   bars[#bars + 1] = frame
   return frame
end

-- Fill colour; background and text derived like the power bar's.
local function SetColor(frame, r, g, b)
   local shade, tint = ns.colors.BG_SHADE, ns.colors.TEXT_TINT
   frame.bar:SetStatusBarColor(r, g, b)
   frame.extra:SetStatusBarColor(r * RESTED_SHADE, g * RESTED_SHADE, b * RESTED_SHADE)
   if frame.quest then
      frame.quest:SetStatusBarColor(r, g, b, QUEST_ALPHA)
   end
   frame.bg:SetVertexColor(r * shade, g * shade, b * shade)
   local tr, tg, tb = r + (1 - r) * tint, g + (1 - g) * tint, b + (1 - b) * tint
   frame.text:SetTextColor(tr, tg, tb)
   if frame.left then
      frame.left:SetTextColor(tr, tg, tb)
   end
   if frame.right then
      frame.right:SetTextColor(tr, tg, tb)
   end
end

-- Progress through the current span: value of max.
local function SetProgress(frame, value, max)
   max = math.max(1, max)
   value = math.max(0, math.min(max, value))
   frame.bar:SetMinMaxValues(0, max)
   frame.bar:SetValue(value)
   frame.text:SetText(math.floor(value / max * 100))
end

-- One decimal, dropped when it's 0: (1.5, 'k') => 1.5k, (21, 'm') => 21m
local function Trim(value, suffix)
   return (('%.1f'):format(value):gsub('%.0$', '')) .. suffix
end

-- 950 => 950, 1500 => 1.5k, 50000 => 50k, 1250000 => 1.3m
local function Short(n)
   if n >= 1e6 then
      return Trim(n / 1e6, 'm')
   elseif n >= 1e4 then
      return math.floor(n / 1e3 + 0.5) .. 'k'
   elseif n >= 1e3 then
      return Trim(n / 1e3, 'k')
   end
   return tostring(n)
end

-- Experience -------------------------------------------------------------------

local experience = CreateBar 'miniuiExperience'
-- Numbers are on the bar instead of a tooltip. A click switches between
-- 'xp' mode (current and max experience at the ends) and 'time' mode (XP per
-- hour and time to level); the percentage stays in the middle in both.
experience:SetScript('OnEnter', nil)
experience:SetScript('OnLeave', nil)
experience.mode = 'xp'

experience.left = ns.CreateText(experience.bar, unpack(ns.text.bar))
experience.left:SetPoint('LEFT', 4, 0)
experience.right = ns.CreateText(experience.bar, unpack(ns.text.bar))
experience.right:SetPoint('RIGHT', -4, 0)

-- XP from tracked quests ready to turn in, as a segment from the fill to where the
-- bar would be after handing them all in. Between the rested segment and the
-- fill, so whichever of rested and quest XP reaches further shows past it.
local quest = CreateFrame('StatusBar', nil, experience)
quest:SetStatusBarTexture(ns.media.texture)
quest:SetAllPoints(experience.extra)
quest:SetFrameLevel(experience.extra:GetFrameLevel() + 1)
experience.bar:SetFrameLevel(quest:GetFrameLevel() + 1)
experience.quest = quest

local function IsMaxLevel()
   if IsPlayerAtEffectiveMaxLevel then
      return IsPlayerAtEffectiveMaxLevel()
   end
   return UnitLevel 'player'
      >= (GetMaxPlayerLevel and GetMaxPlayerLevel() or MAX_PLAYER_LEVEL or 60)
end

-- Total reward XP of the completed, tracked quests in the log.
local function QuestXP()
   local total = 0
   for i = 1, C_QuestLog.GetNumQuestLogEntries() do
      local info = C_QuestLog.GetInfo(i)
      if
         info
         and not info.isHeader
         and info.questID
         and C_QuestLog.IsComplete(info.questID)
         and C_QuestLog.GetQuestWatchType(info.questID) ~= nil
      then
         total = total + (GetQuestLogRewardXP(info.questID) or 0)
      end
   end
   return total
end

-- XP per hour since the last /mreset. Played time and XP gained are saved per
-- character on logout/reload, so /rl doesn't reset the rate and offline time
-- doesn't count against it.
local rate = { gained = 0, elapsed = 0, start = GetTime() }

local function Elapsed()
   return rate.elapsed + (GetTime() - rate.start)
end

-- Adds XP gained since the last call, carrying over level-ups.
local function Track(cur, max, level)
   if rate.level then
      local delta
      if level > rate.level then
         delta = (rate.max - rate.cur) + cur
      else
         delta = cur - rate.cur
      end
      if delta > 0 then
         rate.gained = rate.gained + delta
      end
   end
   rate.cur, rate.max, rate.level = cur, max, level
end

local function XPPerHour()
   local elapsed = Elapsed()
   if rate.gained <= 0 or elapsed <= 0 then
      return
   end
   return rate.gained / elapsed * 3600
end

-- 21200 => 21.2k/h, 1250000 => 1.3m/h, 950 => 950/h
local function PerHour(n)
   if n >= 1e6 then
      return Trim(n / 1e6, 'm/h')
   elseif n >= 1e3 then
      return Trim(n / 1e3, 'k/h')
   end
   return math.floor(n + 0.5) .. '/h'
end

-- 4500 => 1h 15m, 720 => 12m, 30 => <1m
local function Duration(seconds)
   local minutes = math.floor(seconds / 60)
   if minutes >= 60 then
      return ('%dh %dm'):format(math.floor(minutes / 60), minutes % 60)
   elseif minutes >= 1 then
      return minutes .. 'm'
   end
   return '<1m'
end

function experience:Refresh()
   if IsMaxLevel() or (IsXPUserDisabled and IsXPUserDisabled()) then
      return false
   end
   local cur, max = UnitXP 'player', math.max(1, UnitXPMax 'player')
   local exhaustion = GetXPExhaustion() or 0
   Track(cur, max, UnitLevel 'player')
   SetProgress(self, cur, max)
   self.extra:SetMinMaxValues(0, max)
   self.extra:SetValue(math.min(max, cur + exhaustion))
   self.quest:SetMinMaxValues(0, max)
   self.quest:SetValue(math.min(max, cur + QuestXP()))
   -- Rested as a share of the whole level, in brackets after the progress.
   local text = tostring(math.floor(cur / max * 100))
   if exhaustion > 0 then
      text = ('%s (%d)'):format(text, math.floor(exhaustion / max * 100))
   end
   self.text:SetText(text)
   if self.mode == 'time' then
      local perHour = XPPerHour()
      self.left:SetText(PerHour(perHour or 0))
      self.right:SetText(perHour and Duration((max - cur) / perHour * 3600) or '-')
   else
      self.left:SetText(Short(cur))
      self.right:SetText(Short(max))
   end
   return true
end

experience:SetScript('OnMouseUp', function(self, button)
   if button ~= 'LeftButton' or not self:IsMouseOver() then
      return
   end
   self.mode = self.mode == 'time' and 'xp' or 'time'
   self:Refresh()
end)

-- Reputation -------------------------------------------------------------------

local reputation = CreateBar 'miniuiReputation'

-- Faction name on the left, reputation still needed on the right.
reputation.right = ns.CreateText(reputation.bar, unpack(ns.text.bar))
reputation.right:SetPoint('RIGHT', -4, 0)
reputation.left = ns.CreateText(reputation.bar, unpack(ns.text.bar))
reputation.left:SetPoint('LEFT', 4, 0)
reputation.left:SetPoint('RIGHT', reputation.right, 'LEFT', -4, 0)
reputation.left:SetJustifyH 'LEFT'
reputation.left:SetWordWrap(false)

-- The watched faction as { name, standing, value, max, reaction }, value and
-- max being progress through the current standing. Handles renown, friendship
-- and paragon factions where the client has them.
local function WatchedFaction()
   local name, reaction, low, high, value, factionID
   if C_Reputation and C_Reputation.GetWatchedFactionData then
      local data = C_Reputation.GetWatchedFactionData()
      if not data or not data.name or data.name == '' then
         return
      end
      name, reaction, factionID = data.name, data.reaction, data.factionID
      low, high, value =
         data.currentReactionThreshold, data.nextReactionThreshold, data.currentStanding
   elseif GetWatchedFactionInfo then
      name, reaction, low, high, value, factionID = GetWatchedFactionInfo()
      if not name then
         return
      end
   else
      return
   end

   local standing = _G['FACTION_STANDING_LABEL' .. tostring(reaction)] or ''

   if
      factionID
      and C_Reputation
      and C_Reputation.IsMajorFaction
      and C_Reputation.IsMajorFaction(factionID)
   then
      local info = C_MajorFactions.GetMajorFactionRenownInfo(factionID)
      if info then
         return name,
            (RENOWN_LEVEL_LABEL and RENOWN_LEVEL_LABEL:format(info.renownLevel))
               or ('Renown ' .. info.renownLevel),
            info.renownReputationEarned,
            info.renownLevelThreshold,
            reaction
      end
   end

   if
      factionID
      and C_Reputation
      and C_Reputation.IsFactionParagon
      and C_Reputation.IsFactionParagon(factionID)
   then
      local current, threshold = C_Reputation.GetFactionParagonInfo(factionID)
      if current and threshold and threshold > 0 then
         return name, 'Paragon', current % threshold, threshold, reaction
      end
   end

   if factionID and C_GossipInfo and C_GossipInfo.GetFriendshipReputation then
      local friend = C_GossipInfo.GetFriendshipReputation(factionID)
      if friend and friend.friendshipFactionID and friend.friendshipFactionID > 0 then
         local nextThreshold = friend.nextThreshold or friend.standing
         return name,
            friend.reaction or standing,
            friend.standing - friend.reactionThreshold,
            nextThreshold - friend.reactionThreshold,
            reaction
      end
   end

   return name, standing, value - low, high - low, reaction
end

function reputation:Refresh()
   local name, _, value, max, reaction = WatchedFaction()
   if not name then
      return false
   end
   local color = FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction]
   if REP_COLORS[reaction] then
      SetColor(self, unpack(REP_COLORS[reaction]))
   elseif color then
      SetColor(self, color.r, color.g, color.b)
   else
      SetColor(self, unpack(REP_FALLBACK))
   end
   SetProgress(self, value, max)
   self.text:SetText ''
   self.left:SetText(name)
   self.right:SetText(Short(math.max(0, max - value)))
   return true
end

function reputation:Tooltip()
   local name, standing, value, max = WatchedFaction()
   if not name then
      return
   end
   GameTooltip:AddDoubleLine(name, standing, 1, 1, 1, 1, 1, 1)
   GameTooltip:AddLine(BreakUpLargeNumbers(value) .. ' / ' .. BreakUpLargeNumbers(max), 1, 1, 1)
end

-- Layout -----------------------------------------------------------------------

-- Stacks the visible bars upward from the column's bottom, each bottom
-- border overlapping the top border below it.
local function Stack()
   PlaceColumn()
   local px = ns.Pixels(UIParent, 1)
   local _, tall = ns.layout.RectButtonPixels(UIParent)
   local height = tall * px
   local below
   for _, frame in ipairs(bars) do
      if frame:IsShown() then
         frame:ClearAllPoints()
         if below then
            frame:SetPoint('BOTTOMLEFT', below, 'TOPLEFT', 0, -px)
            frame:SetPoint('BOTTOMRIGHT', below, 'TOPRIGHT', 0, -px)
         else
            frame:SetPoint('BOTTOMLEFT', column, 'BOTTOMLEFT')
            frame:SetPoint('BOTTOMRIGHT', column, 'BOTTOMRIGHT')
         end
         frame:SetHeight(height)
         frame.extra:ClearAllPoints()
         frame.extra:SetPoint('TOPLEFT', px, -px)
         frame.extra:SetPoint('BOTTOMRIGHT', -px, px)
         below = frame
      end
   end
end

local function Update()
   for _, frame in ipairs(bars) do
      frame:SetShown(frame:Refresh())
   end
   Stack()
end

-- Events -----------------------------------------------------------------------

local EVENTS = {
   'PLAYER_XP_UPDATE',
   'UPDATE_EXHAUSTION',
   'PLAYER_LEVEL_UP',
   'ENABLE_XP_GAIN',
   'DISABLE_XP_GAIN',
   'UPDATE_FACTION',
   'MAJOR_FACTION_RENOWN_LEVEL_CHANGED',
   'MAJOR_FACTION_UNLOCKED',
   'QUEST_LOG_UPDATE',
   'QUEST_TURNED_IN',
   'QUEST_WATCH_LIST_CHANGED',
   'PLAYER_ENTERING_WORLD',
   'UI_SCALE_CHANGED',
   'DISPLAY_SIZE_CHANGED',
}

local events = CreateFrame 'Frame'
events:RegisterEvent 'PLAYER_LOGIN'
events:RegisterEvent 'PLAYER_LOGOUT'
events:SetScript('OnEvent', function(_, event)
   if event == 'PLAYER_LOGOUT' then
      miniuiXPDB = { gained = rate.gained, elapsed = Elapsed(), mode = experience.mode }
      return
   end
   if event == 'PLAYER_LOGIN' then
      if type(miniuiXPDB) == 'table' then
         rate.gained = tonumber(miniuiXPDB.gained) or 0
         rate.elapsed = tonumber(miniuiXPDB.elapsed) or 0
         experience.mode = miniuiXPDB.mode == 'time' and 'time' or 'xp'
      end
      rate.start = GetTime()
      -- The estimate drifts as time passes without kills; keep it current.
      C_Timer.NewTicker(10, function()
         if experience:IsShown() then
            experience:Refresh()
         end
      end)
      ns.HideBlizzard(BLIZZARD)
      SetColor(experience, unpack(XP_COLOR))
      ns.RegisterEvents(events, EVENTS)
   end
   Update()
end)

-- /mreset: restart the XP/h measurement.
SLASH_MINIUIXPRESET1 = '/mreset'
SlashCmdList.MINIUIXPRESET = function()
   local perHour = XPPerHour()
   if perHour then
      ns.Print(
         ('%s XP/h over %s, reset.'):format(Short(math.floor(perHour + 0.5)), Duration(Elapsed()))
      )
   else
      ns.Print 'XP/h reset.'
   end
   rate.gained, rate.elapsed, rate.start = 0, 0, GetTime()
   if experience:IsShown() then
      experience:Refresh()
   end
end
