local addon,Bags=...
_G.PatchToolsBags=Bags
local de=GetLocale()=="deDE"
function Bags:T(en,ger) return de and ger or en end
function Bags:Print(en,ger) print("|cff80d6ffPatchToolsBags:|r "..self:T(en,ger)) end
function Bags:BagIDs()
    local ids={0,1,2,3,4}
    if self.owner.hasProfessionBag then ids[#ids+1]=Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or 5 end
    return ids
end
function Bags:Scan()
    local slots={}
    self.itemCache=self.itemCache or {}
    local getInfo=C_Item and C_Item.GetItemInfo or GetItemInfo
    for _,bag in ipairs(self:BagIDs()) do
        local _,family=C_Container.GetContainerNumFreeSlots(bag)
        for slot=1,C_Container.GetContainerNumSlots(bag) do
            local info=C_Container.GetContainerItemInfo(bag,slot)
            local reagentBag=self.owner.hasProfessionBag and not self.isBank
                and bag==(Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or 5)
            local s={bag=bag,slot=slot,family=family or 0,reagentBag=reagentBag,info=info}
            if info then
                local key=info.hyperlink or info.itemID
                local cached=self.itemCache[key]
                if not cached then
                    local name,_,_,_,_,kind,subkind,maxStack,_,_,price,class,subclass,_,_,_,reagent=getInfo(key)
                    cached={name=name,kind=kind,subkind=subkind,maxStack=maxStack,price=price,class=class,subclass=subclass,reagent=reagent}
                    if name then self.itemCache[key]=cached end
                end
                local name,kind,subkind,maxStack,price,class,subclass=cached.name,cached.kind,cached.subkind,cached.maxStack,cached.price,cached.class,cached.subclass
                s.name=name or "..."; s.maxStack=maxStack or 1
                s.class=class or 99; s.subclass=subclass or 99
                s.ready=name~=nil and info.hyperlink~=nil
                local getFamily=C_Item and C_Item.GetItemFamily or GetItemFamily
                s.itemFamily=getFamily and getFamily(key)
                s.isCraftingReagent=cached.reagent
                s.search=string.lower(table.concat({s.name,tostring(info.itemID),kind or "",subkind or ""}," "))
                local quest=C_Container.GetContainerItemQuestInfo(bag,slot)
                s.mark=self:Classify(info,quest and (quest.isQuestItem or quest.questID),price,self.owner.db or {})
            end
            slots[#slots+1]=s
        end
    end
    return slots
end
function Bags:QueueRefresh()
    if self.refreshPending then return end
    self.refreshPending=true
    C_Timer.After(0.04,function()
        self.refreshPending=nil
        if self.window and self.window:IsShown() then self:RefreshWindow() end
        local bank=rawget(self,"bankView")
        if bank and self.bankOpen and self.nativeBankAppearance then self:SetNativeBankVisible(false) end
        if bank and bank.window and bank.window:IsShown() then bank:RefreshWindow() end
    end)
end
function Bags:StopSort(message,complete)
    if self.sorting and self.owner and self.owner.ReportActivity then
        self.owner:ReportActivity(complete and "SortComplete" or "SortInterrupted")
    end
    if self.sorting then self:Sections(self:Scan(),true) end
    self.sorting=nil
    if message then self:Print(message[1],message[2]) end
    self:QueueRefresh()
end
function Bags:Sort()
    if self.IsAvailable and not self:IsAvailable() then return end
    if self.sorting then return end
    if GetCursorInfo() then
        self:Print("Sort with an empty cursor.","Bitte mit leerem Mauszeiger sortieren."); return
    end
    self:Sections(self:Scan(),true)
    self:RefreshWindow()
    if InCombatLockdown() then
        self:Print("Display sorted. Stacks and specialty-bag moves are skipped during combat.","Anzeige sortiert. Stapel und Spezialtaschen werden im Kampf nicht umgeräumt.")
        return
    end
    if self.owner and self.owner.ReportActivity then self.owner:ReportActivity("SortStart") end
    self.sorting=true
    local steps=0
    local function Step()
        if not self.sorting then return end
        if self.IsAvailable and not self:IsAvailable() then self:StopSort(); return end
        if InCombatLockdown() then
            self:StopSort({"Item moves stopped because combat started.","Gegenstandsverschiebungen wegen Kampfbeginn angehalten."}); return
        end
        if GetCursorInfo() or not self.window:IsShown() then self:StopSort(); return end
        local move,reason=self:NextMove(self:Scan())
        if reason then self:StopSort({"Items are still locked or loading. Please try again.","Gegenstände sind noch gesperrt oder werden geladen. Bitte erneut versuchen."}); return end
        if not move then self:StopSort(nil,true); return end
        steps=steps+1
        if steps>1000 then self:StopSort({"Sorting stopped; please try again.","Sortierung angehalten; bitte erneut versuchen."}); return end
        local a,b=move.from,move.to
        local ai,bi=a.info,b.info
        local amount=bi and math.min(ai.stackCount,b.maxStack-bi.stackCount) or ai.stackCount
        local expectedA=ai.stackCount-amount>0 and {hyperlink=ai.hyperlink,stackCount=ai.stackCount-amount} or nil
        local expectedB={hyperlink=ai.hyperlink,stackCount=(bi and bi.stackCount or 0)+amount}
        -- Only slots in this view are touched; never clear or delete a cursor.
        C_Container.PickupContainerItem(a.bag,a.slot)
        local cursor,id=GetCursorInfo()
        if cursor~="item" or id~=ai.itemID then self:StopSort(); return end
        C_Container.PickupContainerItem(b.bag,b.slot)
        if GetCursorInfo() then C_Container.PickupContainerItem(a.bag,a.slot) end
        if GetCursorInfo() then self:StopSort({"Sorting stopped. Please place the item on your cursor.","Sortierung angehalten. Bitte den Gegenstand am Mauszeiger ablegen."}); return end
        local attempts=0
        local function Confirm()
            if not self.sorting then return end
            if self.IsAvailable and not self:IsAvailable() then self:StopSort(); return end
            attempts=attempts+1
            local x=C_Container.GetContainerItemInfo(a.bag,a.slot)
            local y=C_Container.GetContainerItemInfo(b.bag,b.slot)
            if self:Signature(x)==self:Signature(expectedA) and self:Signature(y)==self:Signature(expectedB)
                and not (x and x.isLocked or y and y.isLocked) then
                self:QueueRefresh(); C_Timer.After(0.02,Step)
            elseif attempts<30 then C_Timer.After(0.07,Confirm)
            else
                -- A refused drop returns the original stack to its slot. Do not
                -- pick it up again on every automatic opening while unchanged.
                if self:Signature(x)==self:Signature(ai) and self:Signature(y)==self:Signature(bi)
                    and not (x and x.isLocked or y and y.isLocked) then
                    self:RememberRefusedMove(a,b)
                end
                self:StopSort({"Inventory changed or the server did not confirm the move; sorting stopped.","Inventar geändert oder Verschiebung nicht bestätigt; Sortierung angehalten."})
            end
        end
        C_Timer.After(0.02,Confirm)
    end
    Step()
end
function Bags:CanReplace()
    if self.nativeAfterBlockedUse or not self.db.replaceBags then return false end
    local loaded=C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    for _,name in ipairs({"Baganator","Bagnon","AdiBags","ArkInventory","BetterBags"}) do
        if loaded(name) then return false end
    end
    return true
end
function Bags:Toggle() self:CreateWindow(); self.window:SetShown(not self.window:IsShown()) end
function Bags:MaskNativeCarriedBags(enabled)
    self.nativeCarriedAlpha=self.nativeCarriedAlpha or {}
    local saved=self.nativeCarriedAlpha
    if not enabled then
        for frame,alpha in pairs(saved) do frame:SetAlpha(alpha); saved[frame]=nil end
        return
    end
    if not ContainerFrameUtil_EnumerateContainerFrames then return end
    local carried={}
    for _,bag in ipairs(self:BagIDs()) do carried[bag]=true end
    for _,frame in ContainerFrameUtil_EnumerateContainerFrames() do
        if carried[frame:GetID()] then
            if frame:IsShown() then
                if saved[frame]==nil then saved[frame]=frame:GetAlpha() end
                frame:SetAlpha(0)
            elseif saved[frame]~=nil then
                frame:SetAlpha(saved[frame]); saved[frame]=nil
            end
        end
    end
end
function Bags:InstallForeverBagAccess()
    if self.foreverBagAccessInstalled then return end
    self.foreverBagAccessInstalled=true
    local operations={ToggleBackpack="toggle",ToggleAllBags="toggle",ToggleBag="bag",
        OpenBackpack="open",OpenAllBags="open",CloseBackpack="close",CloseAllBags="close"}
    for name,operation in pairs(operations) do
        if type(_G[name])=="function" then
            hooksecurefunc(name,function(id)
                if not self:CanReplace() then self:MaskNativeCarriedBags(false); return end
                -- Hide pixels immediately, but leave native logical visibility
                -- intact until its secure bank/opening sequence has completed.
                self:MaskNativeCarriedBags(true)
                local op=operation
                if op=="bag" then
                    local carried=false
                    for _,bag in ipairs(self:BagIDs()) do if id==bag then carried=true; break end end
                    if not carried then return end
                    op="toggle"
                end
                -- Native OpenAllBags nests OpenBackpack/ToggleBackpack. Apply
                -- only the outermost result after the whole secure call ends.
                self.pendingBagOperation=op
                if self.bagAccessPending then return end
                self.bagAccessPending=true
                C_Timer.After(0,function()
                    self.bagAccessPending=nil
                    local action=self.pendingBagOperation; self.pendingBagOperation=nil
                    if not self:CanReplace() then self:MaskNativeCarriedBags(false); return end
                    self:CreateWindow()
                    if action=="open" then self.window:Show()
                    elseif action=="close" then self.window:Hide()
                    else self:Toggle() end
                    -- Close presentation only, after Blizzard has finished its
                    -- bank setup. Do not replace any native global bag function.
                    if ContainerFrameUtil_EnumerateContainerFrames then
                        local carried={}
                        for _,bag in ipairs(self:BagIDs()) do carried[bag]=true end
                        for _,frame in ContainerFrameUtil_EnumerateContainerFrames() do
                            if carried[frame:GetID()] and not (InCombatLockdown()
                                and frame.IsProtected and frame:IsProtected()) then frame:Hide() end
                        end
                    end
                    self:MaskNativeCarriedBags(true)
                end)
            end)
        end
    end
end
function Bags:InstallBagAccess()
    if self.owner.isForever then self:InstallForeverBagAccess(); return end
    local operations={ToggleBackpack="toggle",ToggleAllBags="toggle",ToggleBag="bag",OpenBackpack="open",OpenAllBags="open",CloseBackpack="close",CloseAllBags="close"}
    for name,op in pairs(operations) do
        local original=_G[name]
        if type(original)=="function" then
            _G[name]=function(...)
                local id=...
                local carried=false
                for _,bag in ipairs(Bags:BagIDs()) do if bag==id then carried=true; break end end
                if op=="bag" and Bags.bankOpen and not Bags.bankManagement and Bags:CanReplaceBank() then
                    for _,bag in ipairs(Bags:BankBagIDs() or {}) do
                        if bag==id then Bags:ShowBank(); return end
                    end
                end
                if not Bags:CanReplace() or (op=="bag" and not carried) then return original(...) end
                Bags:CreateWindow()
                if op=="close" then Bags.window:Hide()
                elseif op=="open" then Bags.window:Show()
                else Bags:Toggle() end
            end
        end
    end
end
local events=CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
-- Only inspect our own visible slots. The event reports a function, not an
-- item, so describe the slot under the mouse as an observation.
local function HoveredInventorySlot()
    for _,view in ipairs({Bags,Bags.bankView}) do
        if view.window and view.window:IsShown() then
            for _,button in pairs(view.buttons or {}) do
                if button:IsShown() and button:IsMouseOver() then
                    local bag,index=button:GetParent():GetID(),button:GetID()
                    local info=C_Container.GetContainerItemInfo(bag,index)
                    return ("%d/%d (Item-ID %s)"):format(bag,index,tostring(info and info.itemID or "?"))
                end
            end
        end
    end
end

local function BlockedUseReport(event)
    local ok,slot=pcall(HoveredInventorySlot)
    if not ok or not slot then slot=Bags:T("unknown","unbekannt") end
    local _,build=GetBuildInfo()
    local metadata=(C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local version=metadata and metadata(addon,"Version")
    return ("%s | %s | %s | %s | %s %s | %s %s"):format(
        date("%H:%M:%S"),version or "?",build or "?",event,
        Bags:T("combat","Kampf"),InCombatLockdown() and Bags:T("yes","ja") or Bags:T("no","nein"),
        Bags:T("hovered slot","Platz unter Maus"),slot)
end

-- A forbidden use must never be retried from addon Lua. Let the next
-- hardware click go to Blizzard and keep the user's saved preference intact.
local function RestoreNativeInventory()
    if not Bags.pendingNativeInventory or InCombatLockdown() then return end
    Bags.pendingNativeInventory=nil
    Bags:MaskNativeCarriedBags(false)
    if Bags.window then Bags.window:Hide() end
    if Bags.bankOpen then Bags:UpdateBankReplacement() end
    OpenAllBags()
end
events:SetScript("OnEvent",function(_,event,source,action)
    if event=="PLAYER_LOGIN" then
        Bags.owner=_G.PatchTools
        if not Bags.owner or not Bags.owner.RegisterOptionsPage or not C_Container then return end
        if not (Bags.owner.isClassicEra or Bags.owner.isForever) then
            Bags:Print("This prototype supports Classic Era and Forever.","Dieser Prototyp unterstützt Classic Era und Forever."); return
        end
        PatchToolsBagsDB=PatchToolsBagsDB or {}
        Bags.db=PatchToolsBagsDB
        if type(PatchToolsBagsCharacterDB)~="table" then
            PatchToolsBagsCharacterDB={scale=Bags.db.scale,columns=Bags.db.columns,x=Bags.db.x,y=Bags.db.y}
        end
        Bags.windowDB=PatchToolsBagsCharacterDB
        for k,v in pairs({replaceBags=true,replaceBank=true,markers=true,pawnUpgrades=true,sortSpecialtyBags=true,storeSupplies=true,autoSortOnOpen=false,backgroundTransparency=0}) do if Bags.db[k]==nil then Bags.db[k]=v end end
        Bags.windowDB.columns=math.max(6,math.min(16,tonumber(Bags.windowDB.columns) or 10))
        Bags.windowDB.scale=math.max(0.65,math.min(1.3,tonumber(Bags.windowDB.scale) or 1))
        Bags.db.backgroundTransparency=math.max(0,math.min(0.8,tonumber(Bags.db.backgroundTransparency) or 0))
        Bags.owner:RegisterOptionsPage("bags",Bags:T("Bags","Taschen"),function(parent) Bags:BuildOptions(parent) end)
        Bags:InstallBagAccess()
        if Bags.owner.isForever then
            events:RegisterEvent("ADDON_ACTION_BLOCKED")
            events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
            events:RegisterEvent("PLAYER_REGEN_ENABLED")
        end
        if Bags.InstallBankAccess then Bags:InstallBankAccess(events) end
        SLASH_PATCHTOOLSBAGS1="/ptbags"; SLASH_PATCHTOOLSBAGS2="/patchtoolsbags"
        SlashCmdList.PATCHTOOLSBAGS=function(msg)
            if msg:lower():match("^%s*debug%s*$") or msg:lower():match("^%s*report%s*$") then
                if Bags.owner.OpenSuiteReport then Bags.owner:OpenSuiteReport()
                elseif Bags.owner.OpenDebugReport then Bags.owner:OpenDebugReport()
                else Bags:Print("Update PatchTools to use the diagnostic report.","Für den Diagnosebericht bitte PatchTools aktualisieren.") end
            elseif msg:lower():match("^%s*bank%s*$") then
                Bags:ShowBank()
            elseif msg:lower():match("^%s*reset%s*$") then
                Bags.windowDB.x=nil; Bags.windowDB.y=nil; Bags.windowDB.scale=1; Bags.windowDB.columns=10
                if Bags.ResetBankWindow then Bags:ResetBankWindow() end
                Bags:CreateWindow(); Bags:PlaceWindow(); Bags.window:Show(); Bags:QueueRefresh()
            else Bags:Toggle() end
        end
        for _,e in ipairs({"BAG_UPDATE_DELAYED","ITEM_LOCK_CHANGED","GET_ITEM_INFO_RECEIVED","PLAYER_MONEY","BAG_UPDATE_COOLDOWN","QUEST_LOG_UPDATE","PLAYER_EQUIPMENT_CHANGED","PLAYER_LEVEL_UP","ADDON_LOADED"}) do events:RegisterEvent(e) end
        for _,method in ipairs({"SetItemRule","SetOption"}) do
            if type(Bags.owner[method])=="function" then hooksecurefunc(Bags.owner,method,function() Bags:QueueRefresh() end) end
        end
    elseif Bags.db then
        if event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN" then
            if issecretvalue and (issecretvalue(source) or issecretvalue(action)) then return end
            local fn=type(action)=="string" and action:gsub("%(%s*%)$","")
            if source==addon and (fn=="UseContainerItem" or fn=="C_Container.UseContainerItem")
                and not Bags.nativeAfterBlockedUse then
                Bags.nativeAfterBlockedUse=true
                Bags.pendingNativeInventory=true
                Bags:Print("Item use was blocked. Switching to Blizzard bags for this session as soon as combat allows.",
                    "Itembenutzung blockiert. Sobald der Kampf es erlaubt, öffnen sich für diese Sitzung die Blizzard-Taschen.")
                C_Timer.After(0,RestoreNativeInventory)
                local ok,report=pcall(BlockedUseReport,event)
                if ok then
                    Bags.db.lastBlockedUse=report
                    Bags:Print(report,report)
                    if Bags.blockReportText then Bags.blockReportText:SetText(report) end
                end
            end
            return
        elseif event=="PLAYER_REGEN_ENABLED" then
            RestoreNativeInventory()
            return
        end
        if Bags.HandleBankEvent and Bags:HandleBankEvent(event) then return end
        if event=="PLAYER_EQUIPMENT_CHANGED" or event=="PLAYER_LEVEL_UP" or event=="GET_ITEM_INFO_RECEIVED" or event=="ADDON_LOADED" then
            Bags:InvalidatePawnUpgrades()
        else Bags:QueueRefresh() end
    end
end)
