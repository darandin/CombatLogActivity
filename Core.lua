-- CombatLogActivity
-- Minimap icon showing whether combat logging is on, a chat warning whenever
-- it changes (naming what changed it), and a small window to turn it on/off.
--
-- LoggingCombat() is rate limited: about 5 calls per 10 seconds, shared by
-- every addon and the /combatlog command, and plain queries count too. So
-- this addon never polls. It hooks the global LoggingCombat to see changes
-- as they happen, and asks the game for the real state only at load, a few
-- seconds after each loading screen, and when its window is opened.

local ADDON = ...

if type(LoggingCombat) ~= "function" then
	print("|cffff9900[CombatLogActivity]|r LoggingCombat() is missing in this client; addon disabled.")
	return
end

-- The unhooked function. Our own calls go through this so the hook below
-- only ever sees other callers.
local RealLoggingCombat = LoggingCombat

local ICON         = "Interface\\Icons\\INV_Misc_Note_01"
local BADGE_ON     = "Interface\\RaidFrame\\ReadyCheck-Ready"
local BADGE_OFF    = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local BADGE_UNSURE = "Interface\\RaidFrame\\ReadyCheck-Waiting"

local UNSEEN = "an unknown source"  -- change found by a re-check, not by the hook
local BY_YOU = "you (CombatLogActivity window)"

local db                 -- saved variables
local isLogging          -- true / false, or nil while unknown
local lastChange         -- { by = "...", at = "HH:MM:SS" }
local lastQuery = 0      -- GetTime() of our last call to the game
local button, window

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

local function StateText(state)
	if state == true then return "|cff20ff20ON|r" end
	if state == false then return "|cffff3030OFF|r" end
	return "|cffaaaaaaunknown|r"
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cffff9900[CombatLogActivity]|r " .. msg)
end

local Refresh -- defined with the UI below

-- Records a new state. If `by` is given and the old state was known,
-- the change is announced in chat.
local function Update(state, by)
	if state == nil or state == isLogging then return end
	local old = isLogging
	isLogging = state
	if old ~= nil and by then
		lastChange = { by = by, at = date("%H:%M:%S") }
		Print("Combat logging turned " .. StateText(state) .. " by " .. by .. ".")
	end
	Refresh()
end

-- One (rate-limited) question to the game. Returns true/false, or nil if
-- the game gave no usable answer.
local function Query()
	lastQuery = GetTime()
	local ok, result = pcall(RealLoggingCombat)
	if not ok or result == nil then return nil end
	if type(result) == "boolean" then return result end
	return result ~= 0
end

local function Recheck(by)
	Update(Query(), by)
end

---------------------------------------------------------------------------
-- Working out who called LoggingCombat
---------------------------------------------------------------------------

-- Reads the call stack and names the first caller that is not this addon:
-- another addon's folder, a /run script or macro, or Blizzard's /combatlog.
local function DescribeCaller()
	local ok, stack = pcall(debugstack, 2, 40, 0)
	if not ok or type(stack) ~= "string" then return "unknown" end
	local mine = "/addons/" .. ADDON:lower() .. "/"

	for line in stack:gmatch("[^\r\n]+") do
		line = line:gsub("\\", "/"):gsub("^%s+", "")
		-- Only Lua frames carry a line number; C frames and tail calls do not.
		if line:find(":%d+:") and not line:lower():find(mine, 1, true) then
			local script = line:match('^%[string "([^@].-)"%]')
			if script then
				return 'a script ("' .. script:sub(1, 40) .. '")'
			end
			local addon = line:match("/[Aa][Dd][Dd][Oo][Nn][Ss]/([^/]+)/")
			if addon then
				if addon:find("^Blizzard_") then
					if line:find("Chat") or line:find("Slash") then
						return "the /combatlog command"
					end
					return "Blizzard UI (" .. addon .. ")"
				end
				return "addon " .. addon
			end
			-- Path without an AddOns folder (truncated or unusual): show it raw.
			local file = line:match('^%[string "@(.-)"%]') or line:match("^(.-):%d+:")
			return "code in " .. (file or line)
		end
	end
	return "unknown"
end

-- Called after anyone else calls LoggingCombat. With no argument it was a
-- query and nothing changed.
hooksecurefunc("LoggingCombat", function(...)
	if select("#", ...) == 0 then return end
	local arg = ...
	local by = DescribeCaller()
	if type(arg) == "boolean" then
		Update(arg, by)
	else
		-- nil, 1, "1", ...: unclear what the game made of it, so ask.
		Recheck(by)
	end
end)

-- Starting state, before other addons get a chance to change it.
isLogging = Query()

---------------------------------------------------------------------------
-- Our own on/off
---------------------------------------------------------------------------

local function SetLogging(want)
	lastQuery = GetTime()
	local ok, result = pcall(RealLoggingCombat, want)
	if not ok then
		Print("Could not change combat logging: " .. tostring(result))
		return
	end
	if type(result) == "boolean" and result ~= want then
		Print("The game did not change combat logging (maybe its limit of ~5 calls per 10 s, shared by all addons). Try again in a few seconds.")
		Update(result, UNSEEN)
		return
	end
	Update(want, BY_YOU)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function CreateWindow()
	local f = CreateFrame("Frame", "CombatLogActivityFrame", UIParent, "BasicFrameTemplateWithInset")
	f:SetSize(270, 150)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:Hide()
	tinsert(UISpecialFrames, f:GetName()) -- Esc closes it

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	title:SetPoint("TOP", 0, -5)
	title:SetText("Combat Logging")

	f.status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	f.status:SetPoint("TOP", 0, -40)

	f.detail = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.detail:SetPoint("TOP", f.status, "BOTTOM", 0, -10)
	f.detail:SetWidth(240)

	f.toggle = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	f.toggle:SetSize(170, 26)
	f.toggle:SetPoint("BOTTOM", 0, 16)
	f.toggle:SetScript("OnClick", function(self)
		SetLogging(not isLogging)
		-- Keep rapid clicks from eating the shared rate limit.
		self:Disable()
		C_Timer.After(3, function() self:Enable() end)
	end)

	-- Opening the window is a good moment to check the real state, unless
	-- we asked the game very recently.
	f:SetScript("OnShow", function()
		if GetTime() - lastQuery > 5 then Recheck(UNSEEN) end
		Refresh()
	end)

	return f
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

local function UpdatePosition()
	local angle = math.rad(db.minimapAngle or 225)
	local x, y = math.cos(angle), math.sin(angle)
	if GetMinimapShape and GetMinimapShape() == "SQUARE" then
		local m = math.max(math.abs(x), math.abs(y))
		x, y = x / m, y / m
	end
	local r = Minimap:GetWidth() / 2 + 5
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x * r, y * r)
end

local function ShowTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine("CombatLogActivity")
	GameTooltip:AddLine("Combat logging: " .. StateText(isLogging), 1, 1, 1)
	if lastChange then
		GameTooltip:AddLine("Last change " .. lastChange.at .. " by " .. lastChange.by, 0.8, 0.8, 0.8, true)
	end
	GameTooltip:AddLine("Click: open window   Drag: move", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function CreateMinimapButton()
	local b = CreateFrame("Button", "CombatLogActivityMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("AnyUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(24, 24)
	bg:SetPoint("CENTER")
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(18, 18)
	b.icon:SetPoint("CENTER")
	b.icon:SetTexture(ICON)
	b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetSize(50, 50)
	border:SetPoint("TOPLEFT")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	b.badge = b:CreateTexture(nil, "OVERLAY", nil, 7)
	b.badge:SetSize(13, 13)
	b.badge:SetPoint("CENTER", b.icon, "BOTTOMRIGHT", -1, 1)

	b:SetScript("OnClick", function()
		window:SetShown(not window:IsShown())
	end)
	b:SetScript("OnEnter", ShowTooltip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnDragStart", function(self)
		self:LockHighlight()
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale()
			db.minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
			UpdatePosition()
		end)
	end)
	b:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		self:UnlockHighlight()
	end)

	return b
end

---------------------------------------------------------------------------
-- Refresh everything that shows the state
---------------------------------------------------------------------------

function Refresh()
	if not button then return end

	button.icon:SetDesaturated(isLogging ~= true)
	button.badge:SetTexture(isLogging == true and BADGE_ON or isLogging == false and BADGE_OFF or BADGE_UNSURE)
	if GameTooltip:IsOwned(button) then ShowTooltip(button) end

	window.status:SetText("Logging is " .. StateText(isLogging))
	if lastChange then
		window.detail:SetText("Last change " .. lastChange.at .. " by " .. lastChange.by)
	else
		window.detail:SetText("No change seen this session.")
	end
	window.toggle:SetText(isLogging and "Turn Logging Off" or "Turn Logging On")
end

---------------------------------------------------------------------------
-- Events and slash command
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		CombatLogActivityDB = CombatLogActivityDB or {}
		db = CombatLogActivityDB
		window = CreateWindow()
		button = CreateMinimapButton()
		UpdatePosition()
		Refresh()
		self:UnregisterEvent("ADDON_LOADED")
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- Catch changes the hook could not see (an addon that kept its own
		-- reference to LoggingCombat, or the game itself). Wait a moment so
		-- auto-logging addons reacting to the zone change go first.
		C_Timer.After(3, function() Recheck(UNSEEN) end)
	end
end)

SLASH_COMBATLOGACTIVITY1 = "/cla"
SLASH_COMBATLOGACTIVITY2 = "/combatlogactivity"
SlashCmdList.COMBATLOGACTIVITY = function()
	if window then window:SetShown(not window:IsShown()) end
end
