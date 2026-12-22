-- Quest Route Planner: Core namespace, saved variables, event hub,
-- formatting helpers, and slash commands.
local ADDON_NAME, QRP = ...
QuestRoutePlanner = QRP

local format = string.format
local floor = math.floor

QRP.name = ADDON_NAME
QRP.title = "Quest Route Planner"
QRP.version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "1.0.0"
QRP.ICON = "Interface\\Icons\\INV_Misc_Map_01"

QRP.stateVersion = 0
QRP.freshPreview = false

function QRP.IsFreshPreview()
	return QRP.freshPreview == true
end

function QRP.SetFreshPreview(enabled)
	QRP.freshPreview = (enabled == true)
	if QRP.Travel and QRP.Travel.Reset then
		QRP.Travel.Reset()
	end
	if QRP.QuestAnalyzer and QRP.QuestAnalyzer.ClearCache then
		QRP.QuestAnalyzer.ClearCache()
	end
	if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
		QRP.RoutePlanner.InvalidateCache()
	end
	if QRP.charDB and QRP.charDB.targetZone and QRP.RoutePlanner and QRP.RoutePlanner.PlanForZone then
		QRP.RoutePlanner.PlanForZone(QRP.charDB.targetZone)
	elseif QRP.charDB and QRP.charDB.targetDungeon and QRP.Data and QRP.Data.GetDungeonByAreaId and QRP.RoutePlanner and QRP.RoutePlanner.PlanForDungeon then
		local dObj = QRP.Data.GetDungeonByAreaId(QRP.charDB.targetDungeon)
		if dObj then
			QRP.RoutePlanner.PlanForDungeon(dObj)
		else
			QRP.ScheduleRecompute(0.01)
		end
	else
		QRP.ScheduleRecompute(0.01)
	end
	QRP.RefreshUI()
end

local CHAT_PREFIX = "|cff33ccffQuest Route Planner:|r "

function QRP.Print(msg, ...)
	if select("#", ...) > 0 then
		msg = format(tostring(msg), ...)
	end
	local frame = DEFAULT_CHAT_FRAME or ChatFrame1
	if frame and frame.AddMessage then
		frame:AddMessage(CHAT_PREFIX .. tostring(msg))
	end
end

function QRP.SafeCall(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, val = pcall(fn, ...)
	if not ok then return nil end
	if issecretvalue and issecretvalue(val) then return nil end
	return val
end

function QRP.After(seconds, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(seconds, fn)
	else
		fn()
	end
end

function QRP.PlayerSide()
	local faction = QRP.SafeCall(UnitFactionGroup, "player")
	if faction == "Horde" then return "Horde" end
	return "Alliance"
end

function QRP.MapName(mapID, x, y)
	if not mapID then return "Unknown" end
	if mapID == 1416 and type(x) == "number" and type(y) == "number" and x >= 8 and x <= 26 and y >= 55 and y <= 84 then
		return "Alterac Mountains - Dalaran"
	end
	if C_Map and C_Map.GetMapInfo then
		local info = QRP.SafeCall(C_Map.GetMapInfo, mapID)
		if type(info) == "table" and info.name then
			return info.name
		end
	end
	return "Zone " .. tostring(mapID)
end

function QRP.FormatTime(secs)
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

function QRP.BagCount(itemID)
	if QRP.freshPreview then return 0 end
	if not itemID then return 0 end
	if C_Item and C_Item.GetItemCount then
		return QRP.SafeCall(C_Item.GetItemCount, itemID, false) or 0
	elseif GetItemCount then
		return QRP.SafeCall(GetItemCount, itemID, false) or 0
	end
	return 0
end

function QRP.TotalItemCount(itemID)
	if QRP.freshPreview then return 0 end
	if not itemID then return 0 end
	if C_Item and C_Item.GetItemCount then
		return QRP.SafeCall(C_Item.GetItemCount, itemID, true) or 0
	elseif GetItemCount then
		return QRP.SafeCall(GetItemCount, itemID, true) or 0
	end
	return 0
end

function QRP.ItemName(itemID)
	if not itemID then return "Item" end
	if C_Item and C_Item.GetItemNameByID then
		local name = QRP.SafeCall(C_Item.GetItemNameByID, itemID)
		if name then return name end
	end
	if GetItemInfo then
		local name = QRP.SafeCall(GetItemInfo, itemID)
		if name then return name end
	end
	return "Item #" .. tostring(itemID)
end

--------------------------------------------------------------------------------
-- Event Hub
--------------------------------------------------------------------------------
local listeners = {}
local eventFrame = CreateFrame("Frame")

function QRP.On(event, fn)
	if type(event) ~= "string" or type(fn) ~= "function" then return end
	if not listeners[event] then
		listeners[event] = {}
		pcall(eventFrame.RegisterEvent, eventFrame, event)
	end
	listeners[event][#listeners[event] + 1] = fn
end

function QRP.Emit(event, ...)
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
	QRP.Emit(event, ...)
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
	manualBooks = {},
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
function QRP.RefreshUI()
	QRP.stateVersion = QRP.stateVersion + 1
	if refreshPending then return end
	refreshPending = true
	QRP.After(0.05, function()
		refreshPending = false
		if QRP.PlannerWindow and QRP.PlannerWindow.Refresh then
			QRP.PlannerWindow.Refresh()
		end
		if QRP.RouteGuide and QRP.RouteGuide.Refresh then
			QRP.RouteGuide.Refresh()
		end
	end)
end

local recomputePending = false
function QRP.ScheduleRecompute(delay)
	if recomputePending then return end
	recomputePending = true
	QRP.After(delay or 0.15, function()
		recomputePending = false
		if QRP.RoutePlanner and QRP.RoutePlanner.Recompute then
			QRP.RoutePlanner.Recompute()
		end
		QRP.RefreshUI()
	end)
end

QRP.On("ADDON_LOADED", function(addonName)
	if addonName ~= ADDON_NAME then return end
	QuestRoutePlannerDB = QuestRoutePlannerDB or {}
	QuestRoutePlannerCharDB = QuestRoutePlannerCharDB or {}
	ApplyDefaults(QuestRoutePlannerDB, DB_DEFAULTS)
	ApplyDefaults(QuestRoutePlannerCharDB, CHAR_DEFAULTS)
	QRP.db = QuestRoutePlannerDB
	QRP.charDB = QuestRoutePlannerCharDB

	if not QRP.charDB.flightSyncV2 then
		QRP.charDB.knownFlightNodes = {}
	end

	if QRP.MinimapButton and QRP.MinimapButton.Init then
		QRP.MinimapButton.Init()
	end
end)

local function WaitForQuestieAndRecompute(attempt)
	attempt = attempt or 1
	local questieReady = (not Questie) or (Questie.started == true)
	if questieReady or attempt >= 10 then
		if QRP.QuestAnalyzer and QRP.QuestAnalyzer.ClearCache then
			QRP.QuestAnalyzer.ClearCache()
		end
		if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
			QRP.RoutePlanner.InvalidateCache()
		end
		if QRP.RoutePlanner and QRP.RoutePlanner.Recompute then
			QRP.RoutePlanner.Recompute(true)
		end
		QRP.RefreshUI()
	else
		QRP.After(1.0, function()
			WaitForQuestieAndRecompute(attempt + 1)
		end)
	end
end

QRP.On("PLAYER_ENTERING_WORLD", function()
	QRP.After(1.0, function()
		if QRP.charDB and QRP.charDB.guideOpen and QRP.charDB.routeStarted and QRP.RouteGuide and QRP.RouteGuide.Show then
			QRP.RouteGuide.Show()
		end
		WaitForQuestieAndRecompute(1)
	end)
end)

-- Dynamic route updates when quest log or bags change
local function OnQuestStateChanged()
	if Questie and not Questie.started then return end
	if QRP.QuestAnalyzer and QRP.QuestAnalyzer.ClearCache then
		QRP.QuestAnalyzer.ClearCache()
	end
	if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
		QRP.RoutePlanner.InvalidateCache()
	end
	QRP.ScheduleRecompute(0.15)
end

QRP.On("QUEST_LOG_UPDATE", OnQuestStateChanged)
QRP.On("QUEST_ACCEPTED", OnQuestStateChanged)
QRP.On("QUEST_REMOVED", OnQuestStateChanged)
QRP.On("QUEST_TURNED_IN", OnQuestStateChanged)
QRP.On("QUEST_WATCH_UPDATE", OnQuestStateChanged)
QRP.On("BAG_UPDATE_DELAYED", OnQuestStateChanged)

--------------------------------------------------------------------------------
-- Slash Commands
--------------------------------------------------------------------------------
SLASH_QUESTROUTE1 = "/qrp"
SLASH_QUESTROUTE2 = "/qroute"
SLASH_QUESTROUTE3 = "/questroute"

SlashCmdList["QUESTROUTE"] = function(msg)
	local cmd = (msg or ""):lower():match("^%s*(%S*)") or ""
	if cmd == "guide" then
		if QRP.RouteGuide then QRP.RouteGuide.Toggle() end
	elseif cmd == "speed" then
		if QRP.Travel then
			local spd, lbl = QRP.Travel.PlayerGroundSpeed(true)
			QRP.Print("Detected travel speed: %.1f yd/s (%s)", spd, lbl)
		end
	elseif cmd == "reset" then
		if QRP.charDB then
			QRP.charDB.selectedQuests = {}
			QRP.charDB.deselectedQuests = {}
			QRP.charDB.manualQuests = {}
			QRP.charDB.manualBooks = {}
			QRP.charDB.manualSteps = {}
			QRP.charDB.route = {}
			QRP.charDB.routeStarted = false
		end
		if QRP.db then
			QRP.db.plannerPos = nil
			QRP.db.plannerSize = nil
			QRP.db.guidePos = nil
		end
		QRP.ScheduleRecompute(0.05)
		QRP.Print("Selection and window positions reset.")
	elseif cmd == "flights" then
		local count = 0
		if QRP.charDB and QRP.charDB.knownFlightNodes then
			for _ in pairs(QRP.charDB.knownFlightNodes) do count = count + 1 end
		end
		QRP.Print("Known flight paths recorded: %d (visit any Flight Master to sync).", count)
	elseif cmd == "allflights" then
		if QRP.db then
			QRP.db.assumeAllFlights = not QRP.db.assumeAllFlights
			QRP.Print("Assume all flight paths: %s", QRP.db.assumeAllFlights and "ON" or "OFF (known only)")
			if QRP.Travel then QRP.Travel.Reset() end
			if QRP.RoutePlanner then QRP.RoutePlanner.InvalidateCache() end
			QRP.ScheduleRecompute(0.05)
		end
	elseif cmd == "nearbyflights" then
		if QRP.db then
			QRP.db.includeNearbyFlights = not QRP.db.includeNearbyFlights
			QRP.Print("Optional nearby flight point pickups: %s", QRP.db.includeNearbyFlights and "ON" or "OFF")
			if QRP.RoutePlanner then QRP.RoutePlanner.InvalidateCache() end
			QRP.ScheduleRecompute(0.05)
		end
	elseif cmd == "select" or cmd == "quests" then
		if QRP.PlannerWindow then QRP.PlannerWindow.Toggle() end
	elseif cmd == "add" then
		local arg = (msg or ""):match("^%s*%S+%s+(.-)%s*$") or ""
		if arg == "" then
			QRP.Print("Usage: /qrp add <quest name>")
			return
		end
		if not (QRP.QuestAnalyzer and QRP.QuestAnalyzer.SearchQuests) then
			QRP.Print("Quest search is not available.")
			return
		end
		local results, status = QRP.QuestAnalyzer.SearchQuests(arg, 10)
		if status == "no_questie" then
			QRP.Print("Questie is required to search quests outside your quest log.")
		elseif status == "loading" then
			QRP.Print("Questie database is still loading. Try again in a moment.")
		elseif status == "short" then
			QRP.Print("Please type at least 2 characters or a quest ID.")
		elseif not results or #results == 0 then
			QRP.Print("No quests found matching \"%s\".", arg)
		elseif #results == 1 or (results[1].title and results[1].title:lower() == arg:lower()) then
			local hit = results[1]
			local ok, info = QRP.RoutePlanner.AddManualQuest(hit.questID)
			if ok then
				QRP.ScheduleRecompute(0.01)
				QRP.Print("Added \"%s\" to route.", hit.title or ("Quest #" .. tostring(hit.questID)))
			else
				QRP.Print("Could not add \"%s\": %s", hit.title or ("Quest #" .. tostring(hit.questID)), tostring(info or "unknown error"))
			end
		else
			QRP.Print("Multiple quests match \"%s\":", arg)
			for i = 1, math.min(3, #results) do
				local r = results[i]
				local lvlStr = (r.level and r.level > 0) and ("[" .. r.level .. "] ") or ""
				QRP.Print("  %d. %s%s (%s)", i, lvlStr, r.title or ("Quest #" .. tostring(r.questID)), r.header or "Quest Database")
			end
			if QRP.PlannerWindow and QRP.PlannerWindow.SearchForQuest then
				QRP.PlannerWindow.SearchForQuest(arg)
			end
		end
	elseif cmd == "fresh" then
		QRP.SetFreshPreview(not QRP.freshPreview)
		if QRP.freshPreview then
			QRP.Print("Fresh Preview mode: ON (ignoring completed quests, quest log, bags/bank, recipes, and level)")
		else
			QRP.Print("Fresh Preview mode: OFF")
		end
	elseif cmd == "diag" then
		local td = QRP.charDB and QRP.charDB.targetDungeon or "16842"
		local dObj = QRP.Data and QRP.Data.GetDungeonByAreaId and QRP.Data.GetDungeonByAreaId(td)
		if QRP.QuestAnalyzer and QRP.QuestAnalyzer.DiagnoseDungeon then
			QRP.QuestAnalyzer.DiagnoseDungeon(dObj)
		end
	else
		local hasRoute = QRP.charDB and QRP.charDB.routeStarted and QRP.charDB.route and #QRP.charDB.route > 0
		if hasRoute and QRP.RouteGuide then
			QRP.RouteGuide.Toggle()
		elseif QRP.PlannerWindow then
			QRP.PlannerWindow.Toggle()
		end
	end
end
