-- MIRACLELINK
-- Click the button (minimap or floating) to arm it, then left-click anything (bag item, gear, NPC, quest,
-- chat link, world object). A box pops up with its Wowhead Forever link ready to copy.
-- Shift-click an item instead to get its Booty Bay Broker price page.

local ADDON_NAME = ...

-- If Wowhead ever changes its Forever URLs, this is the only line to edit.
local BASE_URL = "https://www.wowhead.com/forever/"

-- Booty Bay Broker item price page. {id} = item ID, {slug} = item name in lower case
-- with dashes (e.g. 2770/copper-ore). realm=camwow-au1-realm-2-pvp is US PvP;
-- to use another auction house, copy its realm= value from a Booty Bay Broker link.
local PRICE_URL = "https://bootybaybroker.com/forever/item/{id}/{slug}?faction=alliance&realm=camwow-au1-realm-2-pvp&region=us"

local LOCALE_PATH = {
	deDE = "de/", frFR = "fr/", esES = "es/", esMX = "es/", ptBR = "pt/",
	ruRU = "ru/", itIT = "it/", koKR = "ko/", zhCN = "cn/", zhTW = "tw/",
}

BINDING_HEADER_MIRACLELINK = "MIRACLELINK"
BINDING_NAME_MIRACLELINK_ARM = "Arm (then click something)"
BINDING_NAME_MIRACLELINK_NOW = "Look up whatever is under the mouse"
BINDING_NAME_MIRACLELINK_PRICE = "Price check whatever item is under the mouse"

local db
local armed = false
local lastLabel, lastUrl
local minimapButton, floatButton, menu, popup
local waitUntil = 0          -- quest log / chat clicks finish on mouse-up; wait for them
local clearCursorOnUp = false
local priceMode = false      -- true while resolving a shift-click / price keybind
local resultIsItem = false   -- set when the last resolve found an item
local hideSplitOnUp = false

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff4fc3f7MIRACLELINK:|r " .. msg)
end

---------------------------------------------------------------------------
-- URL building
---------------------------------------------------------------------------
local function Base()
	return BASE_URL .. (LOCALE_PATH[GetLocale()] or "")
end

local function PageUrl(kind, id)
	return Base() .. kind .. "=" .. id
end

local function StripCodes(s)
	s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return s
end

local function SearchUrl(name)
	local q = StripCodes(name)
	q = q:gsub("([^%w%-_%.~ ])", function(c) return string.format("%%%02X", c:byte()) end)
	q = q:gsub(" ", "+")
	return Base() .. "search?q=" .. q
end

local function Slug(name)
	local s = StripCodes(name or ""):lower()
	s = s:gsub("'", "")            -- "Martyr's Legplates" -> "martyrs-legplates"
	s = s:gsub("[^%w]+", "-")      -- spaces and punctuation -> dashes
	s = s:gsub("^%-+", ""):gsub("%-+$", "")
	return s
end

local function PriceUrl(id, name)
	local url = PRICE_URL:gsub("{id}", tostring(id))
	url = url:gsub("{slug}", function() return Slug(name) end)
	return url
end

-- Every item result goes through here, so shift-clicks can swap in the price page.
local function ItemResult(id, name, labelText)
	resultIsItem = true
	if priceMode then
		return "Price: " .. (labelText or name or id), PriceUrl(id, name)
	end
	return "Item: " .. (labelText or name or id), PageUrl("item", id)
end

local function NameFromLink(link)
	return link and link:match("%[(.-)%]")
end

local function FirstNumber(...)
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if type(v) == "number" then return v end
	end
end

---------------------------------------------------------------------------
-- Popup with the link
---------------------------------------------------------------------------
local function BuildPopup()
	local f = CreateFrame("Frame", "MIRACLELINKPopup", UIParent,
		BackdropTemplateMixin and "BackdropTemplate" or nil)
	f:SetSize(480, 100)
	f:SetPoint("CENTER", 0, 180)
	f:SetFrameStrata("DIALOG")
	f:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 },
	})
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)

	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.title:SetPoint("TOP", 0, -20)
	f.title:SetWidth(420)
	f.title:SetWordWrap(false)

	local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	eb:SetSize(420, 20)
	eb:SetPoint("TOP", 0, -42)
	eb:SetAutoFocus(false)
	eb:SetScript("OnEscapePressed", function() f:Hide() end)
	eb:SetScript("OnEnterPressed", function() f:Hide() end)
	-- Read-only: if you type in it, put the link back.
	eb:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			self:SetText(f.url or "")
			self:HighlightText()
		end
	end)
	eb:SetScript("OnKeyDown", function(_, key)
		if key == "C" and (IsControlKeyDown() or (IsMetaKeyDown and IsMetaKeyDown())) then
			C_Timer.After(0.05, function() f:Hide() end)
		end
	end)
	f.eb = eb

	f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.hint:SetPoint("TOP", eb, "BOTTOM", 0, -6)
	f.hint:SetText("Ctrl+C to copy (closes automatically). Esc to close.")

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	f:SetScript("OnHide", function() eb:ClearFocus() end)
	tinsert(UISpecialFrames, "MIRACLELINKPopup")
	f:Hide()
	return f
end

local function ShowLink(label, url)
	popup = popup or BuildPopup()
	popup.url = url
	popup.title:SetText(label)
	popup.eb:SetText(url)
	popup:Show()
	popup.eb:SetFocus()
	popup.eb:SetCursorPosition(0)
	popup.eb:HighlightText()
end

---------------------------------------------------------------------------
-- Arming
---------------------------------------------------------------------------
-- While armed, a small book badge follows the mouse. The game's own cursor is left
-- alone: forcing a cursor every frame fought the game's hover cursors and flickered.
local badge = CreateFrame("Frame", "MIRACLELINKCursorBadge", UIParent)
badge:SetSize(20, 20)
badge:SetFrameStrata("TOOLTIP")
badge:EnableMouse(false)        -- never catches clicks or becomes the mouse focus
badge:Hide()
local badgeIcon = badge:CreateTexture(nil, "OVERLAY")
badgeIcon:SetAllPoints()
badgeIcon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
badgeIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
badge:SetScript("OnUpdate", function(self)
	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale()
	self:ClearAllPoints()
	self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 18, y / scale - 18)
end)

local function SetArmed(state)
	armed = state
	for _, b in ipairs({ minimapButton, floatButton }) do
		if state then b.glow:Show(); b.pulse:Play()
		else b.pulse:Stop(); b.glow:Hide() end
	end
	badge:SetShown(state)
end

local function Deliver(label, url)
	if not url then return end
	lastLabel, lastUrl = label, url
	SetArmed(false)
	ShowLink(label, url)
end

function MIRACLELINK_ToggleArm()
	SetArmed(not armed)
	if armed then Print("Armed. Click something for its Wowhead link, or shift-click an item for its price.") end
end

---------------------------------------------------------------------------
-- Working out what was clicked
-- Each resolver returns (label, url), or (nil, nil, reasonToShowUser).
---------------------------------------------------------------------------
local function FromUnit(unit)
	if not unit or not UnitExists(unit) then return end
	local name = UnitName(unit) or "?"
	local guid = UnitGUID(unit)
	local kind, id
	if guid then
		local k, _, _, _, _, npcId = strsplit("-", guid)
		kind, id = k, tonumber(npcId)
	end
	if kind == "Player" then
		return nil, nil, "Players don't have Wowhead pages."
	elseif kind == "Pet" then
		return nil, nil, "That's a player's pet, so it has no Wowhead page."
	elseif id and (kind == "Creature" or kind == "Vehicle") then
		return "NPC: " .. name, PageUrl("npc", id)
	end
	return "Search: " .. name, SearchUrl(name)
end

local function FromTooltip(tt)
	if not tt or not tt:IsShown() then return end

	local _, link = tt:GetItem()
	if link then
		local id = link:match("item:(%d+)")
		if id then return ItemResult(id, NameFromLink(link), link) end
	end

	if tt.GetSpell then
		local sname = (tt:GetSpell())
		local sid = FirstNumber(select(2, tt:GetSpell()))
		if sid and sid > 0 then
			return "Spell: " .. (sname or sid), PageUrl("spell", sid)
		end
	end

	local _, unit = tt:GetUnit()
	if unit then return FromUnit(unit) end

	-- Anything else with a name (world objects, buffs, talents): search Wowhead for it.
	local line = _G[tt:GetName() .. "TextLeft1"]
	local text = line and line:GetText()
	if text and text ~= "" then
		return "Search: " .. StripCodes(text), SearchUrl(text)
	end
end

local function FromLinkString(link, text)
	local kind, id = link:match("^(%a+):(%d+)")
	if not kind then return end
	if kind == "item" then return ItemResult(id, NameFromLink(text), text) end
	if kind == "spell" or kind == "enchant" then return "Spell: " .. id, PageUrl("spell", id) end
	if kind == "quest" then return "Quest: " .. id, PageUrl("quest", id) end
end

local function IsRelated(a, b)
	if not a or not b then return false end
	local f = a
	while f do if f == b then return true end f = f:GetParent() end
	f = b
	while f do if f == a then return true end f = f:GetParent() end
	return false
end

local function IsOurs(f)
	for _, frame in ipairs({ minimapButton, floatButton, menu, popup }) do
		if frame and IsRelated(f, frame) then return true end
	end
	return false
end

local function MouseFocus()
	if GetMouseFoci then
		local foci = GetMouseFoci()
		return foci and foci[1]
	elseif GetMouseFocus then
		return GetMouseFocus()
	end
end

local function IsChatFrame(f)
	if not f then return false end
	local name = f.GetName and f:GetName() or ""
	return f:GetObjectType() == "ScrollingMessageFrame" or name:find("^ChatFrame%d") ~= nil
end

-- Returns label, url  |  nil, nil, reason  |  "wait" (answer arrives via a hook)
local function ResolveAny(focus, allowWait)
	-- Quest offered by an NPC
	if QuestFrame and QuestFrame:IsShown() and IsRelated(focus, QuestFrame) and GetQuestID then
		local qid = GetQuestID()
		if qid and qid > 0 then
			return "Quest: " .. (GetTitleText and GetTitleText() or qid), PageUrl("quest", qid)
		end
	end

	-- Quest log entries and chat links are handled by hooks once the click finishes
	if allowWait then
		if QuestLogFrame and QuestLogFrame:IsShown() and IsRelated(focus, QuestLogFrame) then
			return "wait"
		end
		if IsChatFrame(focus) then return "wait" end
	end

	-- Clicking out in the world
	if not focus or focus == WorldFrame then
		if UnitExists("mouseover") then return FromUnit("mouseover") end
		if GameTooltip:IsShown() and GameTooltip:GetAlpha() > 0.99 and not GameTooltip:GetUnit() then
			return FromTooltip(GameTooltip) -- herb, chest, mailbox, etc.
		end
		return
	end

	-- UI element (bags, gear, action bars, unit frames, vendors, loot, trade skills...)
	local owner = GameTooltip:IsShown() and GameTooltip:GetOwner()
	if owner and IsRelated(focus, owner) then
		return FromTooltip(GameTooltip)
	end
end

local PRICE_ONLY_ITEMS = "Price checks only work on items. Shift-click an item, or click normally for Wowhead."

local function Resolve(focus, allowWait, price)
	priceMode, resultIsItem = price and true or false, false
	local label, url, reason = ResolveAny(focus, allowWait)
	if priceMode and url and not resultIsItem then
		return nil, nil, PRICE_ONLY_ITEMS
	end
	return label, url, reason
end

---------------------------------------------------------------------------
-- Click capture
---------------------------------------------------------------------------
local events = CreateFrame("Frame")

local function OnMouseDown()
	if not armed then return end
	local focus = MouseFocus()
	if IsOurs(focus) then return end

	local cursorWasEmpty = not GetCursorInfo()
	local shift = IsShiftKeyDown()
	local label, url, reason = Resolve(focus, true, shift)

	if label == "wait" then
		waitUntil = GetTime() + 1.5
		return
	end
	if url then
		-- A left-click on a bag/gear slot picks the item up; put it back afterwards.
		clearCursorOnUp = cursorWasEmpty
		-- Shift-clicking a stack opens the split-stack box; close it afterwards.
		hideSplitOnUp = shift
		Deliver(label, url)
	elseif reason then
		Print(reason) -- e.g. "Players don't have Wowhead pages."
	elseif focus and focus ~= WorldFrame then
		Print("Nothing to look up there. Still armed; click the button again to cancel.")
	end
	-- Missing in the world (camera drags etc.) stays armed quietly.
end

local function OnMouseUp()
	if hideSplitOnUp then
		hideSplitOnUp = false
		C_Timer.After(0, function()
			if StackSplitFrame and StackSplitFrame:IsShown() then StackSplitFrame:Hide() end
		end)
	end
	if clearCursorOnUp then
		clearCursorOnUp = false
		C_Timer.After(0, function()
			if GetCursorInfo() then ClearCursor() end
		end)
	end
end

-- Chat links: clicking one calls SetItemRef
hooksecurefunc("SetItemRef", function(link, text)
	if not armed or GetTime() > waitUntil or type(link) ~= "string" then return end
	priceMode, resultIsItem = IsShiftKeyDown(), false
	local label, url = FromLinkString(link, text)
	if url and priceMode and not resultIsItem then
		Print(PRICE_ONLY_ITEMS)
		return
	end
	if url then
		waitUntil = 0
		Deliver(label, url)
		if ItemRefTooltip then ItemRefTooltip:Hide() end
	end
end)

-- Quest log: clicking a quest selects it
if SelectQuestLogEntry then
	hooksecurefunc("SelectQuestLogEntry", function(index)
		if not armed or GetTime() > waitUntil or not index then return end
		local title, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(index)
		if not title or isHeader then return end
		if IsShiftKeyDown() then Print(PRICE_ONLY_ITEMS) return end
		waitUntil = 0
		if questID and questID > 0 then
			Deliver("Quest: " .. title, PageUrl("quest", questID))
		else
			Deliver("Search: " .. title, SearchUrl(title))
		end
	end)
end

---------------------------------------------------------------------------
-- Hover lookup (keybind): no click needed, so nothing gets cast or looted
---------------------------------------------------------------------------
local function LookupUnderMouse(price)
	local label, url, reason = Resolve(MouseFocus(), false, price)
	if url then
		Deliver(label, url)
	elseif reason then
		Print(reason)
	else
		Print("Nothing under the mouse to look up.")
	end
end

function MIRACLELINK_LookupNow() LookupUnderMouse(false) end
function MIRACLELINK_PriceNow() LookupUnderMouse(true) end

---------------------------------------------------------------------------
-- Buttons: one minimap button and one floating button; only one is shown
---------------------------------------------------------------------------
local DEFAULT_ANGLE = 225 -- bottom-left of the minimap
local ToggleMenu -- defined below

local function ShowLast()
	if lastUrl then ShowLink(lastLabel, lastUrl) else Print("No link yet.") end
end

local function SetupShared(b, dragHint)
	b:RegisterForDrag("LeftButton")
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	b:SetScript("OnClick", function(self, mouse)
		if mouse == "RightButton" then
			ToggleMenu(self)
		else
			if menu then menu:Hide() end
			MIRACLELINK_ToggleArm()
		end
	end)

	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("MIRACLELINK")
		GameTooltip:AddLine("Left-click: arm, then", 1, 1, 1)
		GameTooltip:AddLine("  click anything for its Wowhead page", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("  shift-click an item for its Booty Bay Broker price", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("Right-click: settings", 1, 1, 1)
		GameTooltip:AddLine("Drag: " .. dragHint, 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function AddGlow(b, texture, size, vertexColor)
	local glow = b:CreateTexture(nil, "OVERLAY", nil, 7)
	glow:SetTexture(texture)
	glow:SetBlendMode("ADD")
	if vertexColor then glow:SetVertexColor(unpack(vertexColor)) end
	glow:SetSize(size, size)
	glow:SetPoint("CENTER", b, "CENTER", 0, 0)
	glow:Hide()
	b.glow = glow

	local pulse = glow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0.2)
	fade:SetDuration(0.5)
	b.pulse = pulse
end

-- Minimap button ---------------------------------------------------------
local function PlaceOnMinimap(b)
	local angle = math.rad(db.minimapAngle or DEFAULT_ANGLE)
	local radius = (Minimap:GetWidth() / 2) + 5
	b:ClearAllPoints()
	b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function DragAroundMinimap(self)
	local mx, my = Minimap:GetCenter()
	local cx, cy = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	cx, cy = cx / scale, cy / scale
	db.minimapAngle = math.deg(math.atan2(cy - my, cx - mx))
	PlaceOnMinimap(self)
end

local function BuildMinimapButton()
	local b = CreateFrame("Button", "MIRACLELINKMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetSize(20, 20)
	bg:SetPoint("TOPLEFT", 7, -5)

	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
	icon:SetSize(17, 17)
	icon:SetPoint("TOPLEFT", 7, -6)
	icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)

	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")

	AddGlow(b, "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", 36, { 1, 0.85, 0.2 })
	SetupShared(b, "move around the minimap")
	b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", DragAroundMinimap) end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

	PlaceOnMinimap(b)
	return b
end

-- Floating button --------------------------------------------------------
local function PlaceFloating(b)
	b:ClearAllPoints()
	local p = db.floatPos
	if p then
		b:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		b:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
	end
end

local function BuildFloatingButton()
	local b = CreateFrame("Button", "MIRACLELINKFloatingButton", UIParent)
	b:SetSize(32, 32)
	b:SetFrameStrata("MEDIUM")
	b:SetMovable(true)
	b:SetClampedToScreen(true)

	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -2, 2)
	bg:SetPoint("BOTTOMRIGHT", 2, -2)
	bg:SetColorTexture(0, 0, 0, 0.8)

	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

	AddGlow(b, "Interface\\Buttons\\CheckButtonHilight", 48)
	SetupShared(b, "move")
	b:SetScript("OnDragStart", function(self) self:StartMoving() end)
	b:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint()
		db.floatPos = { point, relPoint, x, y }
	end)

	PlaceFloating(b)
	return b
end

-- Which one is visible ---------------------------------------------------
local function ApplyStyle()
	local floating = db.style == "floating"
	minimapButton:SetShown(not db.hidden and not floating)
	floatButton:SetShown(not db.hidden and floating)
end

local function SetStyle(style)
	db.style = style
	db.hidden = false
	ApplyStyle()
end

local function ResetPosition()
	if db.style == "floating" then
		db.floatPos = nil
		PlaceFloating(floatButton)
	else
		db.minimapAngle = nil
		PlaceOnMinimap(minimapButton)
	end
end

local function HideButton()
	db.hidden = true
	ApplyStyle()
	Print("Button hidden. Type /ml show to bring it back.")
end

---------------------------------------------------------------------------
-- Right-click menu
---------------------------------------------------------------------------
local ROW_HEIGHT, MENU_WIDTH = 18, 170

local function BuildMenu()
	local m = CreateFrame("Frame", "MIRACLELINKMenu", UIParent,
		BackdropTemplateMixin and "BackdropTemplate" or nil)
	m:SetFrameStrata("FULLSCREEN_DIALOG")
	m:SetClampedToScreen(true)
	m:EnableMouse(true)
	m:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	m:SetBackdropColor(0.05, 0.05, 0.08, 0.95)

	local title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("MIRACLELINK")

	m.rows = {}
	local items = {
		{ text = "Show last link", func = ShowLast },
		{ text = "Minimap button", group = "style", radio = "minimap", func = function() SetStyle("minimap") end },
		{ text = "Floating button", group = "style", radio = "floating", func = function() SetStyle("floating") end },
		{ text = "Reset position", func = ResetPosition },
		{ text = "Hide button", func = HideButton },
		{ text = "Close", func = function() end },
	}

	for i, item in ipairs(items) do
		local row = CreateFrame("Button", nil, m)
		row:SetSize(MENU_WIDTH - 16, ROW_HEIGHT)
		row:SetPoint("TOPLEFT", 8, -28 - (i - 1) * ROW_HEIGHT)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

		local check = row:CreateTexture(nil, "ARTWORK")
		check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
		check:SetSize(16, 16)
		check:SetPoint("LEFT", 2, 0)
		check:Hide()
		row.check = check

		local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		label:SetPoint("LEFT", 22, 0)
		label:SetText(item.text)

		row.item = item
		row:SetScript("OnClick", function()
			m:Hide()
			item.func()
		end)
		m.rows[i] = row
	end

	m:SetSize(MENU_WIDTH, 28 + #items * ROW_HEIGHT + 10)
	tinsert(UISpecialFrames, "MIRACLELINKMenu")
	m:Hide()
	return m
end

ToggleMenu = function(owner)
	menu = menu or BuildMenu()
	if menu:IsShown() then menu:Hide() return end
	local current = {
		style = db.style == "floating" and "floating" or "minimap",
	}
	for _, row in ipairs(menu.rows) do
		local g = row.item.group
		row.check:SetShown(g ~= nil and row.item.radio == current[g])
	end
	GameTooltip:Hide()
	menu:ClearAllPoints()
	menu:SetPoint("TOPRIGHT", owner, "BOTTOMLEFT", 4, 4)
	menu:Show()
end

local function CloseMenuIfClickedOutside()
	if not (menu and menu:IsShown()) then return end
	local focus = MouseFocus()
	if IsRelated(focus, menu) or IsRelated(focus, minimapButton) or IsRelated(focus, floatButton) then
		return
	end
	menu:Hide()
end

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------
SLASH_MIRACLELINK1 = "/miraclelink"
SLASH_MIRACLELINK2 = "/ml"
SlashCmdList.MIRACLELINK = function(msg)
	msg = (msg or ""):lower():match("^%s*(.-)%s*$")
	if msg == "hide" then
		HideButton()
	elseif msg == "show" then
		db.hidden = false; ApplyStyle()
	elseif msg == "minimap" or msg == "floating" then
		SetStyle(msg)
	elseif msg == "reset" then
		ResetPosition()
	elseif msg == "last" then
		ShowLast()
	elseif msg == "help" then
		Print("/ml (arm), /ml last, /ml minimap, /ml floating, /ml show, /ml hide, /ml reset")
	else
		MIRACLELINK_ToggleArm()
	end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
		MIRACLELINKDB = MIRACLELINKDB or {}
		db = MIRACLELINKDB
		minimapButton = BuildMinimapButton()
		floatButton = BuildFloatingButton()
		ApplyStyle()

		local okDown = pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN")
		pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_UP")
		if not okDown then
			Print("This client doesn't report clicks to addons, so click mode won't work. " ..
				"Bind 'Look up whatever is under the mouse' in Key Bindings > AddOns instead.")
		end
		self:UnregisterEvent("ADDON_LOADED")
	elseif event == "GLOBAL_MOUSE_DOWN" then
		CloseMenuIfClickedOutside()
		OnMouseDown()
	elseif event == "GLOBAL_MOUSE_UP" then
		OnMouseUp()
	end
end)
