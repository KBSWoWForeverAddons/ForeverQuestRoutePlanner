-- Forever Quest Route Planner: Core namespace, saved variables, event hub,
-- formatting helpers, and slash commands.
local ADDON_NAME, FQRP = ...
ForeverQuestRoutePlanner = FQRP

local format = string.format
local floor = math.floor

FQRP.name = ADDON_NAME
FQRP.title = "Forever Quest Route Planner"
FQRP.version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "1.0.0"
FQRP.ICON = "Interface\\Icons\\INV_Misc_Map_01"

FQRP.stateVersion = 0

local CHAT_PREFIX = "|cff33ccffForever Quest Route Planner:|r "

function FQRP.Print(msg, ...)
	if select("#", ...) > 0 then
		msg = format(tostring(msg), ...)
	end
	local frame = DEFAULT_CHAT_FRAME or ChatFrame1
	if frame and frame.AddMessage then
		frame:AddMessage(CHAT_PREFIX .. tostring(msg))
	end
end

function FQRP.SafeCall(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, val = pcall(fn, ...)
	if not ok then return nil end
	if issecretvalue and issecretvalue(val) then return nil end
	return val
end

function FQRP.After(seconds, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(seconds, fn)
	else
		fn()
	end
end

function FQRP.PlayerSide()
	local faction = FQRP.SafeCall(UnitFactionGroup, "player")
	if faction == "Horde" then return "Horde" end
	return "Alliance"
end

function FQRP.MapName(mapID, x, y)
	if not mapID then return "Unknown" end
	if mapID == 1416 and type(x) == "number" and type(y) == "number" and x >= 8 and x <= 26 and y >= 55 and y <= 84 then
		return "Alterac Mountains - Dalaran"
	end
	if C_Map and C_Map.GetMapInfo then
		local info = FQRP.SafeCall(C_Map.GetMapInfo, mapID)
		if type(info) == "table" and info.name then
			return info.name
		end
	end
	return "Zone " .. tostring(mapID)
end

function FQRP.FormatTime(secs)
	if not secs or secs == math.huge or secs < 0 then return "--" end
	secs = floor(secs + 0.5)
	if secs < 60 then
		return format("%ds", secs)
	elseif secs < 3600 then
		local m = floor(secs / 60)
		local s = secs % 60
		return format("%dm %02ds", m, s)
	else
		local h = floor(secs / 3600)
		local m = floor((secs % 3600) / 60)
		return format("%dh %02dm", h, m)
	end
end

function FQRP.BagCount(itemID)
	if not itemID then return 0 end
	if C_Item and C_Item.GetItemCount then
		return FQRP.SafeCall(C_Item.GetItemCount, itemID, false) or 0
	elseif GetItemCount then
		return FQRP.SafeCall(GetItemCount, itemID, false) or 0
	end
	return 0
end

function FQRP.TotalItemCount(itemID)
	if not itemID then return 0 end
	if C_Item and C_Item.GetItemCount then
		return FQRP.SafeCall(C_Item.GetItemCount, itemID, true) or 0
	elseif GetItemCount then
		return FQRP.SafeCall(GetItemCount, itemID, true) or 0
	end
	return 0
end

function FQRP.ItemName(itemID)
	if not itemID then return "Item" end
	if C_Item and C_Item.GetItemNameByID then
		local name = FQRP.SafeCall(C_Item.GetItemNameByID, itemID)
		if name then return name end
	end
	if GetItemInfo then
		local name = FQRP.SafeCall(GetItemInfo, itemID)
		if name then return name end
	end
	return "Item #" .. tostring(itemID)
end

--------------------------------------------------------------------------------
-- Event Hub
--------------------------------------------------------------------------------
local listeners = {}
local eventFrame = CreateFrame("Frame")

function FQRP.On(event, fn)
	if type(event) ~= "string" or type(fn) ~= "function" then return end
	if not listeners[event] then
		listeners[event] = {}
		pcall(eventFrame.RegisterEvent, eventFrame, event)
	end
	listeners[event][#listeners[event] + 1] = fn
end

function FQRP.Emit(event, ...)
	local list = listeners[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], ...)
		if not ok then
			-- Keep other listeners running
		end
	end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	FQRP.Emit(event, ...)
end)

--------------------------------------------------------------------------------
-- Saved Variables & Initialization
--------------------------------------------------------------------------------
local DB_DEFAULTS = {
	minimap = { angle = 235, hide = false },
	includeChains = true,
	includeOptionalChains = false,
	includeLibraryBooks = true,
	excludeInstances = true,
	includeTownPrep = true,
	useTeleports = true,
	assumeAllFlights = false,
	includeNearbyFlights = true,
	showArrow = true,
	plannerPos = nil,
	plannerSize = nil,
	guidePos = nil,
}

local CHAR_DEFAULTS = {
	selectedQuests = {},
	deselectedQuests = {},
	deferredQuests = {},
	skippedOptionals = {},
	expectedChainQuests = {},
	knownFlightNodes = {},
	knownRecipes = {},
	targetZone = nil,
	targetDungeon = nil,
	manualQuests = {},
	manualSteps = {},
	route = {},
	routeStarted = false,
	guideOpen = false,
}

local function ApplyDefaults(dst, defaults)
	for k, v in pairs(defaults) do
		if dst[k] == nil then
			if type(v) == "table" then
				local copy = {}
				ApplyDefaults(copy, v)
				dst[k] = copy
			else
				dst[k] = v
			end
		elseif type(v) == "table" and type(dst[k]) == "table" then
			ApplyDefaults(dst[k], v)
		end
	end
end

local refreshPending = false
function FQRP.RefreshUI()
	FQRP.stateVersion = FQRP.stateVersion + 1
	if refreshPending then return end
	refreshPending = true
	FQRP.After(0.05, function()
		refreshPending = false
		if FQRP.PlannerWindow and FQRP.PlannerWindow.Refresh then
			FQRP.PlannerWindow.Refresh()
		end
		if FQRP.RouteGuide and FQRP.RouteGuide.Refresh then
			FQRP.RouteGuide.Refresh()
		end
	end)
end

local recomputePending = false
function FQRP.ScheduleRecompute(delay)
	if recomputePending then return end
	recomputePending = true
	FQRP.After(delay or 0.15, function()
		recomputePending = false
		if FQRP.RoutePlanner and FQRP.RoutePlanner.Recompute then
			FQRP.RoutePlanner.Recompute()
		end
		FQRP.RefreshUI()
	end)
end

FQRP.On("ADDON_LOADED", function(addonName)
	if addonName ~= ADDON_NAME then return end
	ForeverQuestRoutePlannerDB = ForeverQuestRoutePlannerDB or {}
	ForeverQuestRoutePlannerCharDB = ForeverQuestRoutePlannerCharDB or {}
	ApplyDefaults(ForeverQuestRoutePlannerDB, DB_DEFAULTS)
	ApplyDefaults(ForeverQuestRoutePlannerCharDB, CHAR_DEFAULTS)
	FQRP.db = ForeverQuestRoutePlannerDB
	FQRP.charDB = ForeverQuestRoutePlannerCharDB

	if not FQRP.charDB.flightSyncV2 then
		FQRP.charDB.knownFlightNodes = {}
	end

	if FQRP.MinimapButton and FQRP.MinimapButton.Init then
		FQRP.MinimapButton.Init()
	end
end)

local function WaitForQuestieAndRecompute(attempt)
	attempt = attempt or 1
	local questieReady = (not Questie) or (Questie.started == true)
	if questieReady or attempt >= 10 then
		if FQRP.QuestAnalyzer and FQRP.QuestAnalyzer.ClearCache then
			FQRP.QuestAnalyzer.ClearCache()
		end
		if FQRP.RoutePlanner and FQRP.RoutePlanner.InvalidateCache then
			FQRP.RoutePlanner.InvalidateCache()
		end
		if FQRP.RoutePlanner and FQRP.RoutePlanner.Recompute then
			FQRP.RoutePlanner.Recompute(true)
		end
		FQRP.RefreshUI()
	else
		FQRP.After(1.0, function()
			WaitForQuestieAndRecompute(attempt + 1)
		end)
	end
end

FQRP.On("PLAYER_ENTERING_WORLD", function()
	FQRP.After(1.0, function()
		if FQRP.charDB and FQRP.charDB.guideOpen and FQRP.charDB.routeStarted and FQRP.RouteGuide and FQRP.RouteGuide.Show then
			FQRP.RouteGuide.Show()
		end
		WaitForQuestieAndRecompute(1)
	end)
end)

-- Dynamic route updates when quest log or bags change
local function OnQuestStateChanged()
	if Questie and not Questie.started then return end
	if FQRP.QuestAnalyzer and FQRP.QuestAnalyzer.ClearCache then
		FQRP.QuestAnalyzer.ClearCache()
	end
	if FQRP.RoutePlanner and FQRP.RoutePlanner.InvalidateCache then
		FQRP.RoutePlanner.InvalidateCache()
	end
	FQRP.ScheduleRecompute(0.15)
end

FQRP.On("QUEST_LOG_UPDATE", OnQuestStateChanged)
FQRP.On("QUEST_ACCEPTED", OnQuestStateChanged)
FQRP.On("QUEST_REMOVED", OnQuestStateChanged)
FQRP.On("QUEST_TURNED_IN", OnQuestStateChanged)
FQRP.On("QUEST_WATCH_UPDATE", OnQuestStateChanged)
FQRP.On("BAG_UPDATE_DELAYED", OnQuestStateChanged)

--------------------------------------------------------------------------------
-- Slash Commands
--------------------------------------------------------------------------------
SLASH_FOREVERQUESTROUTE1 = "/fqrp"
SLASH_FOREVERQUESTROUTE2 = "/qroute"
SLASH_FOREVERQUESTROUTE3 = "/questroute"

SlashCmdList["FOREVERQUESTROUTE"] = function(msg)
	local cmd = (msg or ""):lower():match("^%s*(%S*)") or ""
	if cmd == "guide" then
		if FQRP.RouteGuide then FQRP.RouteGuide.Toggle() end
	elseif cmd == "speed" then
		if FQRP.Travel then
			local spd, lbl = FQRP.Travel.PlayerGroundSpeed(true)
			FQRP.Print("Detected travel speed: %.1f yd/s (%s)", spd, lbl)
		end
	elseif cmd == "reset" then
		if FQRP.charDB then
			FQRP.charDB.selectedQuests = {}
			FQRP.charDB.deselectedQuests = {}
			FQRP.charDB.manualQuests = {}
			FQRP.charDB.manualSteps = {}
			FQRP.charDB.route = {}
			FQRP.charDB.routeStarted = false
		end
		if FQRP.db then
			FQRP.db.plannerPos = nil
			FQRP.db.plannerSize = nil
			FQRP.db.guidePos = nil
		end
		FQRP.ScheduleRecompute(0.05)
		FQRP.Print("Selection and window positions reset.")
	elseif cmd == "flights" then
		local count = 0
		if FQRP.charDB and FQRP.charDB.knownFlightNodes then
			for _ in pairs(FQRP.charDB.knownFlightNodes) do count = count + 1 end
		end
		FQRP.Print("Known flight paths recorded: %d (visit any Flight Master to sync).", count)
	elseif cmd == "allflights" then
		if FQRP.db then
			FQRP.db.assumeAllFlights = not FQRP.db.assumeAllFlights
			FQRP.Print("Assume all flight paths: %s", FQRP.db.assumeAllFlights and "ON" or "OFF (known only)")
			if FQRP.Travel then FQRP.Travel.Reset() end
			if FQRP.RoutePlanner then FQRP.RoutePlanner.InvalidateCache() end
			FQRP.ScheduleRecompute(0.05)
		end
	elseif cmd == "nearbyflights" then
		if FQRP.db then
			FQRP.db.includeNearbyFlights = not FQRP.db.includeNearbyFlights
			FQRP.Print("Optional nearby flight point pickups: %s", FQRP.db.includeNearbyFlights and "ON" or "OFF")
			if FQRP.RoutePlanner then FQRP.RoutePlanner.InvalidateCache() end
			FQRP.ScheduleRecompute(0.05)
		end
	elseif cmd == "select" or cmd == "quests" then
		if FQRP.PlannerWindow then FQRP.PlannerWindow.Toggle() end
	elseif cmd == "add" then
		local arg = (msg or ""):match("^%s*%S+%s+(.-)%s*$") or ""
		if arg == "" then
			FQRP.Print("Usage: /fqrp add <quest name>")
			return
		end
		if not (FQRP.QuestAnalyzer and FQRP.QuestAnalyzer.SearchQuests) then
			FQRP.Print("Quest search is not available.")
			return
		end
		local results, status = FQRP.QuestAnalyzer.SearchQuests(arg, 10)
		if status == "no_questie" then
			FQRP.Print("Questie is required to search quests outside your quest log.")
		elseif status == "loading" then
			FQRP.Print("Questie database is still loading. Try again in a moment.")
		elseif status == "short" then
			FQRP.Print("Please type at least 2 characters or a quest ID.")
		elseif not results or #results == 0 then
			FQRP.Print("No quests found matching \"%s\".", arg)
		elseif #results == 1 or (results[1].title and results[1].title:lower() == arg:lower()) then
			local hit = results[1]
			local ok, info = FQRP.RoutePlanner.AddManualQuest(hit.questID)
			if ok then
				FQRP.ScheduleRecompute(0.01)
				FQRP.Print("Added \"%s\" to route.", hit.title or ("Quest #" .. tostring(hit.questID)))
			else
				FQRP.Print("Could not add \"%s\": %s", hit.title or ("Quest #" .. tostring(hit.questID)), tostring(info or "unknown error"))
			end
		else
			FQRP.Print("Multiple quests match \"%s\":", arg)
			for i = 1, math.min(3, #results) do
				local r = results[i]
				local lvlStr = (r.level and r.level > 0) and ("[" .. r.level .. "] ") or ""
				FQRP.Print("  %d. %s%s (%s)", i, lvlStr, r.title or ("Quest #" .. tostring(r.questID)), r.header or "Quest Database")
			end
			if FQRP.PlannerWindow and FQRP.PlannerWindow.SearchForQuest then
				FQRP.PlannerWindow.SearchForQuest(arg)
			end
		end
	elseif cmd == "diag" then
		local td = FQRP.charDB and FQRP.charDB.targetDungeon or "16842"
		local dObj = FQRP.Data and FQRP.Data.GetDungeonByAreaId and FQRP.Data.GetDungeonByAreaId(td)
		if FQRP.QuestAnalyzer and FQRP.QuestAnalyzer.DiagnoseDungeon then
			FQRP.QuestAnalyzer.DiagnoseDungeon(dObj)
		end
	else
		local hasRoute = FQRP.charDB and FQRP.charDB.routeStarted and FQRP.charDB.route and #FQRP.charDB.route > 0
		if hasRoute and FQRP.RouteGuide then
			FQRP.RouteGuide.Toggle()
		elseif FQRP.PlannerWindow then
			FQRP.PlannerWindow.Toggle()
		end
	end
end
