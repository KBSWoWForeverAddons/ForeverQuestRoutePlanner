-- Quest Route Planner: Draggable minimap button.
local _, QRP = ...

local Mini = {}
QRP.MinimapButton = Mini

local btn

local function PlaceButton()
	if not (btn and Minimap and Minimap.GetWidth) then return end
	local angle = math.rad((QRP.db and QRP.db.minimap and QRP.db.minimap.angle) or 235)
	local rx = (Minimap:GetWidth() or 140) / 2 + 8
	local ry = (Minimap:GetHeight() or 140) / 2 + 8
	btn:ClearAllPoints()
	btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * rx, math.sin(angle) * ry)
end

function Mini.Init()
	if btn or not Minimap then return end
	local b = CreateFrame("Button", "QRP_MinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")

	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetPoint("CENTER", 2, 0)
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetVertexColor(0.10, 0.13, 0.20, 0.95)

	local mapTex = b:CreateTexture(nil, "ARTWORK")
	mapTex:SetSize(8, 9)
	mapTex:SetPoint("CENTER", -2, 0)
	mapTex:SetTexture(QRP.ICON)
	mapTex:SetTexCoord(0.10, 0.90, 0.10, 0.90)

	local questTex = b:CreateTexture(nil, "ARTWORK", nil, 1)
	questTex:SetSize(6, 9)
	questTex:SetPoint("CENTER", 6, 0)
	questTex:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
	questTex:SetTexCoord(0.15, 0.85, 0.08, 0.92)

	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT", 0, 0)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local sc = Minimap:GetEffectiveScale()
			if QRP.db and QRP.db.minimap then
				QRP.db.minimap.angle = math.deg(math.atan2(cy / sc - my, cx / sc - mx))
			end
			PlaceButton()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

	b:SetScript("OnClick", function(_, mouse)
		if mouse == "RightButton" then
			if QRP.PlannerWindow then QRP.PlannerWindow.Toggle() end
		else
			local hasRoute = QRP.charDB and QRP.charDB.routeStarted and QRP.charDB.route and #QRP.charDB.route > 0
			if hasRoute and QRP.RouteGuide then
				QRP.RouteGuide.Toggle()
			elseif QRP.PlannerWindow then
				QRP.PlannerWindow.Toggle()
			end
		end
	end)

	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("|cff33ccffQuest Route Planner|r")
		local hasRoute = QRP.charDB and QRP.charDB.routeStarted and QRP.charDB.route and #QRP.charDB.route > 0
		if hasRoute then
			GameTooltip:AddLine("Left-click: Toggle Route Guide", 1, 1, 1)
			GameTooltip:AddLine("Right-click: Open Planner", 1, 1, 1)
		else
			GameTooltip:AddLine("Left-click: Open Planner", 1, 1, 1)
			GameTooltip:AddLine("Right-click: Open Planner", 1, 1, 1)
		end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)

	btn = b
	PlaceButton()
end
