local _, ns = ...

-- /framedump [path] [depth]: writes a frame tree to miniuiDevDB.framedump
-- (saved on /rl). Path is a global with dotted keys, such as
-- PaperDollFrame.EquipmentManagerPane. Without a path, or with a number of
-- seconds to wait first (/framedump 5), it dumps the window under the mouse:
-- the hovered frame's outermost ancestor below UIParent. Each frame lists its type, global name, parent key, size,
-- visibility, anchors, scripts, scalar fields, own methods (mixins) and
-- regions, then its children.

local MAX_LINES = 5000

local function Safe(value)
	if issecretvalue and issecretvalue(value) then return '<secret>' end
	if type(value) == 'number' then return (math.floor(value * 100 + 0.5) / 100) .. '' end
	return tostring(value)
end

local function Try(fn, ...)
	local ok, a, b, c, d, e = pcall(fn, ...)
	if ok then return a, b, c, d, e end
end

local function ParentKey(frame)
	local key = frame.GetParentKey and Try(frame.GetParentKey, frame)
	if key then return key end
	local parent = Try(frame.GetParent, frame)
	if type(parent) ~= 'table' then return end
	for k, v in pairs(parent) do
		if v == frame and type(k) == 'string' then return k end
	end
end

local function Label(object)
	if type(object) ~= 'table' then return Safe(object) end
	local name = object.GetName and Try(object.GetName, object)
	if name then return name end
	local key = ParentKey(object)
	return key and ('.' .. key) or '<anon>'
end

local SCRIPTS = { 'OnClick', 'OnEnter', 'OnLeave', 'OnShow', 'OnHide', 'OnMouseDown', 'OnMouseUp', 'OnEvent', 'OnUpdate' }

local function Dump(root, maxDepth)
	local lines = {}
	local function Add(depth, text)
		if #lines < MAX_LINES then lines[#lines + 1] = string.rep('  ', depth) .. text end
	end

	local function Describe(object, depth, isRegion)
		local kind = Try(object.GetObjectType, object) or '?'
		local parts = { '[' .. kind .. ']', Label(object) }
		local name = Try(object.GetName, object)
		local key = ParentKey(object)
		if name and key then parts[#parts + 1] = 'key=' .. key end
		local w, h = Try(object.GetSize, object)
		if w then parts[#parts + 1] = Safe(w) .. 'x' .. Safe(h) end
		local shown = Try(object.IsShown, object)
		if shown ~= nil then parts[#parts + 1] = shown and 'shown' or 'hidden' end
		if kind == 'Texture' then
			local atlas = Try(object.GetAtlas, object)
			parts[#parts + 1] = atlas and ('atlas=' .. Safe(atlas)) or ('tex=' .. Safe(Try(object.GetTexture, object)))
		elseif kind == 'FontString' or object.GetText then
			local text = Try(object.GetText, object)
			if text then parts[#parts + 1] = 'text="' .. Safe(text) .. '"' end
		end
		Add(depth, table.concat(parts, ' '))

		for i = 1, (Try(object.GetNumPoints, object) or 0) do
			local point, relativeTo, relativePoint, x, y = Try(object.GetPoint, object, i)
			if point then
				Add(depth + 2, 'point ' .. point .. ' -> ' .. Label(relativeTo) .. ' ' .. tostring(relativePoint) .. ' ' .. Safe(x) .. ',' .. Safe(y))
			end
		end
		if isRegion then return end

		local scripts = {}
		for _, script in ipairs(SCRIPTS) do
			if Try(object.HasScript, object, script) and Try(object.GetScript, object, script) then
				scripts[#scripts + 1] = script
			end
		end
		if #scripts > 0 then Add(depth + 2, 'scripts ' .. table.concat(scripts, ' ')) end

		local fields, methods = {}, {}
		for k, v in pairs(object) do
			if type(k) == 'string' and k ~= '0' then
				local t = type(v)
				if t == 'function' then
					methods[#methods + 1] = k
				elseif t ~= 'table' and t ~= 'userdata' then
					fields[#fields + 1] = k .. '=' .. Safe(v)
				elseif t == 'table' and not (v.GetObjectType and Try(v.GetObjectType, v)) then
					fields[#fields + 1] = k .. '={}'
				end
			end
		end
		table.sort(fields)
		table.sort(methods)
		if #fields > 0 then Add(depth + 2, 'fields ' .. table.concat(fields, ' ')) end
		if #methods > 0 then Add(depth + 2, 'methods ' .. table.concat(methods, ' ')) end

		if depth >= maxDepth then return end
		local regions = { pcall(object.GetRegions or function() end, object) }
		table.remove(regions, 1)
		for _, region in ipairs(regions) do
			Describe(region, depth + 1, true)
		end
		local children = { pcall(object.GetChildren or function() end, object) }
		table.remove(children, 1)
		for _, child in ipairs(children) do
			Describe(child, depth + 1, false)
		end
	end

	Describe(root, 0, false)
	return lines
end

local function Resolve(path)
	local object = _G
	for part in path:gmatch('[^%.]+') do
		if type(object) ~= 'table' then return end
		object = object[tonumber(part) or part]
	end
	return object
end

local function Save(path, root, depth)
	if type(root) ~= 'table' or not root.GetObjectType then
		return print('|cff9a9a9aminiui:|r no frame at ' .. tostring(path))
	end
	local lines = Dump(root, depth or 10)
	miniuiDevDB = miniuiDevDB or {}
	miniuiDevDB.framedump = miniuiDevDB.framedump or {}
	miniuiDevDB.framedump[path] = { time = date('%Y-%m-%d %H:%M:%S'), lines = lines }
	print('|cff9a9a9aminiui:|r dumped ' .. path .. ' (' .. #lines .. ' lines); /rl to save')
end

-- The window under the mouse, and the chain down to the hovered frame.
local function DumpMouse()
	local foci = GetMouseFoci and GetMouseFoci()
	local frame = foci and foci[1] or (GetMouseFocus and GetMouseFocus())
	if not frame or frame == WorldFrame then return print('|cff9a9a9aminiui:|r nothing under the mouse') end
	local chain = { Label(frame) }
	local root = frame
	while true do
		local parent = Try(root.GetParent, root)
		if not parent or parent == UIParent then break end
		root = parent
		table.insert(chain, 1, Label(root))
	end
	Save('mouse: ' .. table.concat(chain, ' > '), root)
end

SLASH_MINIUIFRAMEDUMP1 = '/framedump'
SlashCmdList.MINIUIFRAMEDUMP = function(msg)
	local path, depth = strsplit(' ', strtrim(msg or ''))
	if not path or path == '' then return DumpMouse() end
	local delay = tonumber(path)
	if delay then
		print('|cff9a9a9aminiui:|r dumping the window under the mouse in ' .. delay .. 's')
		return C_Timer.After(delay, DumpMouse)
	end
	Save(path, Resolve(path), tonumber(depth))
end
