-- Forever Quest Route Planner: Draggable minimap button.
local _, FQRP = ...

local Mini = {}
FQRP.MinimapButton = Mini

local btn

local function PlaceButton()
	if not (btn and Minimap and Minimap.GetWidth) then return end
	local angle = math.rad((FQRP.db and FQRP.db.minimap and FQRP.db.minimap.angle) or 235)
	local rx = (Minimap:GetWidth() or 140) / 2 + 8
	local ry = (Minimap:GetHeight() or 140) / 2 + 8
	btn:ClearAllPoints()
	btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * rx, math.sin(angle) * ry)
end

function Mini.Init()
	if btn or not Minimap then return end
	local b = CreateFrame("Button", "FQRP_MinimapButton", Minimap)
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
	mapTex:SetTexture(FQRP.ICON)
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
			if FQRP.db and FQRP.db.minimap then
				FQRP.db.minimap.angle = math.deg(math.atan2(cy / sc - my, cx / sc - mx))
			end
			PlaceButton()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

	b:SetScript("OnClick", function(_, mouse)
		if mouse == "RightButton" then
			if FQRP.PlannerWindow then FQRP.PlannerWindow.Toggle() end
		else
			local hasRoute = FQRP.charDB and FQRP.charDB.routeStarted and FQRP.charDB.route and #FQRP.charDB.route > 0
			if hasRoute and FQRP.RouteGuide then
				FQRP.RouteGuide.Toggle()
			elseif FQRP.PlannerWindow then
				FQRP.PlannerWindow.Toggle()
			end
		end
	end)

	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("|cff33ccffForever Quest Route Planner|r")
		local hasRoute = FQRP.charDB and FQRP.charDB.routeStarted and FQRP.charDB.route and #FQRP.charDB.route > 0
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
