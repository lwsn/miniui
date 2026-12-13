local _, ns = ...

-- Channel toggles: chat tab 1's right-click menu gets a checkbox per joined
-- channel (General, Trade, custom ones...), ticked when the main window shows
-- it. Unticking stops showing it there; the channel itself stays joined.
-- The same change as the window's Settings > Channels list, without the
-- dialog.

-- Chat window 1's channel functions: 12.0 moved them onto the frame; older
-- clients have the ChatFrame_ globals.
local function Call(method, global, channel)
   local frame = ChatFrame1
   if frame[method] then
      return frame[method](frame, channel)
   end
   local func = _G[global]
   if func then
      return func(frame, channel)
   end
end

local function Shown(channel)
   return Call('ContainsChannel', 'ChatFrame_ContainsChannel', channel)
end

local function Toggle(channel)
   if Shown(channel) then
      Call('RemoveChannel', 'ChatFrame_RemoveChannel', channel)
   else
      Call('AddChannel', 'ChatFrame_AddChannel', channel)
   end
end

-- Joined channels, in order, as { number, name } pairs. GetChannelList
-- returns id, name, disabled triples.
local function Channels()
   local list, values = {}, { GetChannelList() }
   for i = 1, #values, 3 do
      local id, name = values[i], values[i + 1]
      if type(id) == 'number' and type(name) == 'string' then
         list[#list + 1] = { id = id, name = name }
      end
   end
   return list
end

if Menu and Menu.ModifyMenu then
   Menu.ModifyMenu('MENU_FCF_TAB', function(owner, root)
      if not (owner and owner.GetID and owner:GetID() == 1) then
         return
      end
      local channels = Channels()
      if #channels == 0 then
         return
      end
      root:CreateDivider()
      root:CreateTitle 'Channels'
      for _, channel in ipairs(channels) do
         root:CreateCheckbox(channel.id .. '. ' .. channel.name, function()
            return Shown(channel.name)
         end, function()
            Toggle(channel.name)
         end)
      end
   end)
end
