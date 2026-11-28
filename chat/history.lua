local _, ns = ...

-- Arrow up / down in the chat edit box goes back through the messages you've
-- sent this session, with the channel or whisper target they went to. The
-- client's own edit box history doesn't respond in this client.
--
-- Slash commands aren't kept: a recalled command would run as addon code and
-- protected ones (/focus, /target) would be blocked.
--
-- The text is caught as it's typed: by the time an OnEnterPressed hook runs,
-- Blizzard has sent the message and cleared the box.

local MAX_LINES = 20

local lines = {} -- newest first: { text, chatType, tellTarget, channelTarget }
local position = 0 -- 0 = not browsing

local function Remember(editBox)
	local text = editBox.miniuiTyped
	editBox.miniuiTyped = nil
	if not text or not text:find('%S') or text:find('^%s*/') then return end
	for i = #lines, 1, -1 do
		if lines[i].text == text then
			table.remove(lines, i)
		end
	end
	table.insert(lines, 1, {
		text = text,
		chatType = editBox.miniuiType,
		tellTarget = editBox.miniuiTell,
		channelTarget = editBox.miniuiChannel,
	})
	lines[MAX_LINES + 1] = nil
end

local function Recall(editBox, key)
	if (key ~= 'UP' and key ~= 'DOWN') or #lines == 0 then return end
	if key == 'UP' then
		position = math.min(position + 1, #lines)
	else
		position = math.max(position - 1, 0)
	end
	local line = lines[position]
	if line and line.chatType then
		editBox:SetAttribute('chatType', line.chatType)
		editBox:SetAttribute('tellTarget', line.tellTarget)
		editBox:SetAttribute('channelTarget', line.channelTarget)
		-- A method on the box in 12.0, a global before.
		if editBox.UpdateHeader then
			editBox:UpdateHeader()
		elseif ChatEdit_UpdateHeader then
			ChatEdit_UpdateHeader(editBox)
		end
	end
	local text = line and line.text or ''
	editBox:SetText(text)
	editBox:SetCursorPosition(#text)
end

local function Hook(editBox)
	if not editBox or editBox.miniuiHistory then return end
	editBox.miniuiHistory = true
	editBox:HookScript('OnTextChanged', function(self, userInput)
		local text = self:GetText()
		if text and not (issecretvalue and issecretvalue(text)) and text:find('%S') then
			self.miniuiTyped = text
			self.miniuiType = self:GetAttribute('chatType')
			self.miniuiTell = self:GetAttribute('tellTarget')
			self.miniuiChannel = self:GetAttribute('channelTarget')
		elseif userInput then
			self.miniuiTyped = nil -- emptied by hand
		end
	end)
	editBox:HookScript('OnEnterPressed', function(self)
		Remember(self)
		position = 0
	end)
	editBox:HookScript('OnEscapePressed', function(self)
		self.miniuiTyped = nil
		position = 0
	end)
	editBox:HookScript('OnEditFocusGained', function(self)
		self.miniuiTyped = nil
		position = 0
		self:SetAltArrowKeyMode(false) -- plain arrows reach OnArrowPressed
	end)
	editBox:HookScript('OnArrowPressed', Recall)
end

local frame = CreateFrame('Frame')
frame:RegisterEvent('PLAYER_LOGIN')
frame:SetScript('OnEvent', function()
	for i = 1, NUM_CHAT_WINDOWS do
		Hook(_G['ChatFrame' .. i .. 'EditBox'])
	end
	-- Whisper windows popped out later get their own box.
	if ChatFrameUtil and ChatFrameUtil.ActivateChat then
		hooksecurefunc(ChatFrameUtil, 'ActivateChat', Hook)
	elseif ChatEdit_ActivateChat then
		hooksecurefunc('ChatEdit_ActivateChat', Hook)
	end
end)
