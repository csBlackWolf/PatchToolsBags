local _,Bags=...
local function shop()
    return MerchantFrame and MerchantFrame:IsShown() and MerchantFrame.selectedTab==1
end
local function idle()
    return shop() and not InCombatLockdown() and not GetCursorInfo() and not Bags.sorting and not Bags.bankOpen
end
local function item(key)
    return ((C_Item and C_Item.GetItemInfo) or GetItemInfo)(key)
end
local function merchantID(index)
    return (GetMerchantItemID and GetMerchantItemID(index))
        or tonumber(((GetMerchantItemLink and GetMerchantItemLink(index)) or ""):match("item:(%d+)"))
end
local function classicOffer(...)
    local name,_,price,count,stock,buy,usable,extended,currency=...
    -- Older clients omit the separate purchasable flag.
    if select("#",...)==7 then extended,usable=usable,buy end
    if name and buy and usable and not extended and (not currency or currency==0) then return price,count,stock end
end
local function offer(index)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local v=C_MerchantFrame.GetItemInfo(index)
        if v and v.isPurchasable and v.isUsable and not v.hasExtendedCost and (not v.currencyID or v.currencyID==0) then
            return v.price,v.stackCount,v.numAvailable
        end
    elseif GetMerchantItemInfo then
        return classicOffer(GetMerchantItemInfo(index))
    end
end
function Bags:AmmoType(bag)
    if not bag or bag<1 or bag>4 or self.isBank then return end
    local inventory=C_Container.ContainerIDToInventoryID or ContainerIDToInventoryID
    local link=inventory and GetInventoryItemLink("player",inventory(bag))
    if not link then return end
    local class,sub=select(12,item(link))
    if class==11 and (sub==2 or sub==3) then return sub end
end

local function capacity(bag,id,limit)
    local room=0
    for slot=1,C_Container.GetContainerNumSlots(bag) do
        local v=C_Container.GetContainerItemInfo(bag,slot)
        if not v then room=room+limit
        elseif v.itemID==id then
            if v.isLocked then return end
            room=room+math.max(0,limit-v.stackCount)
        end
    end
    return room
end
local function units(room,pack,price,money,stock)
    if stock>=0 then room=math.min(room,stock) end
    return math.min(math.floor(room/pack),math.floor(money/price))*pack
end
function Bags:AmmoPlan(bag)
    if not shop() then return end
    local sub=self:AmmoType(bag)
    if not sub then return end
    local best,loading
    for i=1,GetMerchantNumItems() do
        local id=merchantID(i)
        local price,pack,stock=offer(i)
        if id and price and price>0 and pack and pack>0 and stock and stock~=0 then
            local name,link,quality,level,required,_,_,limit,_,_,_,class,kind=item(id)
            if not name then
                local instant=(C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
                local instantClass=instant and select(6,instant(id))
                if not instantClass or instantClass==6 then loading=true end
            elseif class==6 and kind==sub and required and required<=UnitLevel("player") and limit and limit>=pack then
                local room=capacity(bag,id,limit)
                local count=room and units(room,pack,price,GetMoney(),stock) or 0
                local max=GetMerchantItemMaxStack and GetMerchantItemMaxStack(i) or limit
                local batch=math.floor(math.min(max,limit)/pack)*pack
                if batch>0 and (stock<0 or stock>=pack) then
                    local stats=(C_Item and C_Item.GetItemStats) or GetItemStats
                    local values=stats and stats(link or id)
                    local dps=values and tonumber(values.ITEM_MOD_DAMAGE_PER_SECOND_SHORT)
                    local v={index=i,id=id,name=name,pack=pack,price=price,limit=limit,count=count,batch=batch,
                        level=level or 0,quality=quality or 0,dps=dps,room=room,sub=sub,bag=bag}
                    local higher=not best
                    if best then
                        if dps and best.dps and dps~=best.dps then higher=dps>best.dps
                        elseif v.level~=best.level then higher=v.level>best.level
                        elseif v.quality~=best.quality then higher=v.quality>best.quality
                        else higher=price/pack<best.price/best.pack end
                    end
                    if higher then best=v end
                end
            end
        end
    end
    if loading then return nil,self:T("Loading items, try again.","Gegenstände laden noch. Bitte erneut versuchen.") end
    if not best or best.count==0 then return nil,self:T("No suitable ammunition bundle fits or is affordable.","Kein passendes Munitionspaket verfügbar, bezahlbar oder unterzubringen.") end
    return best
end
function Bags:AmmoHint(bag)
    if not shop() or not self:AmmoType(bag) then return end
    local plan,reason=self:AmmoPlan(bag)
    if not plan then return reason end
    local cost=math.floor(plan.count/plan.pack*plan.price)
    local formatted=self.owner.FormatMoney and self.owner:FormatMoney(cost) or GetCoinTextureString(cost)
    return self:T("Shift + left-click: buy ","Umschalt + Linksklick: kaufe ")..plan.count.." × "..plan.name.." · "
        ..formatted
end

-- Wait for each delivery in the selected container. Never retry a purchase
-- on timeout or spend beyond the quantity and unit price of the first quote.
function Bags:FillAmmo(bag)
    if self.isBank or self.refill or not idle() or not BuyMerchantItem then return end
    local p,reason=self:AmmoPlan(bag)
    if not p then if reason then self:Print(reason,reason) end; return end
    self.refill=p
    local function step()
        if self.refill~=p then return end
        if not idle() or not self.window:IsShown() or self:AmmoType(bag)~=p.sub or merchantID(p.index)~=p.id then
            self.refill=nil; return
        end
        local room=capacity(bag,p.id,p.limit)
        if p.wait then
            if not room or room>p.room then
                p.wait=p.wait+1
                if p.wait<=30 then C_Timer.After(.1,step); return end
                self.refill=nil
                self:Print("Ammunition delivery not confirmed. Refill stopped.","Munitionslieferung nicht bestätigt. Auffüllen gestoppt.")
                return
            end
            p.wait=nil
        end
        if room~=p.room or p.count==0 then self.refill=nil; return end
        local price,pack,stock=offer(p.index)
        if price~=p.price or pack~=p.pack or not stock then self.refill=nil; return end
        local n=units(math.min(room,p.count,p.batch),pack,price,GetMoney(),stock)
        if n<pack then self.refill=nil; return end
        p.count,p.room,p.wait=p.count-n,room-n,0
        BuyMerchantItem(p.index,n)
        C_Timer.After(.1,step)
    end
    step()
end
-- Some Classic tools and vial types lack the crafting reagent flag.
local supplies={
    [2901]=true,[5956]=true,[7005]=true,[6219]=true,
    [3371]=true,[3372]=true,[8925]=true,[18256]=true,
    [2320]=true,[2321]=true,[4291]=true,[8343]=true,[14341]=true,
}
local function reagentBag()
    return Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or 5
end
local function snapshot(id)
    local counts,total={},0
    for _,bag in ipairs(Bags:BagIDs()) do
        counts[bag]={}
        for slot=1,C_Container.GetContainerNumSlots(bag) do
            local v=C_Container.GetContainerItemInfo(bag,slot)
            if v and v.itemID==id then
                counts[bag][slot]=v.stackCount
                total=total+v.stackCount
            end
        end
    end
    return counts,total
end

local function destination(bag,id,limit)
    local empty
    for slot=1,C_Container.GetContainerNumSlots(bag) do
        local v=C_Container.GetContainerItemInfo(bag,slot)
        if not v then empty=empty or slot
        elseif v.itemID==id and not v.isLocked and v.stackCount<limit then
            return slot,limit-v.stackCount
        end
    end
    return empty,limit
end

local function store(p)
    local bag=reagentBag()
    local _,family=C_Container.GetContainerNumFreeSlots(bag)
    local name,_,_,_,_,_,_,limit,_,_,_,_,_,_,_,_,reagent=item(p.id)
    if not name then return true end
    if not reagent and not supplies[p.id] then return end
    local getFamily=(C_Item and C_Item.GetItemFamily) or GetItemFamily
    if not Bags:AcceptsSpecialtyItem({family=family,reagentBag=true},
        {itemFamily=getFamily and getFamily(p.id),isCraftingReagent=true}) then return end
    local target,room=destination(bag,p.id,limit or 1)
    if not target then return end
    local current,total=snapshot(p.id)
    if total<=p.total then return true end
    local added=0
    for s,n in pairs(current[bag]) do added=added+n-(p.before[bag][s] or 0) end
    local left=math.min(p.amount,total-p.total)-math.max(0,added)
    if left<=0 then return total-p.total<p.amount end
    for src=0,4 do
        for slot,n in pairs(current[src]) do
            local amount=math.min(n-(p.before[src][slot] or 0),room,left)
            if amount>0 then
                local info=C_Container.GetContainerItemInfo(src,slot)
                if info.isLocked then return true end
                if amount==n then C_Container.PickupContainerItem(src,slot)
                elseif C_Container.SplitContainerItem then C_Container.SplitContainerItem(src,slot,amount)
                else return end
                local kind,id=GetCursorInfo()
                if kind~="item" or id~=p.id then return end
                C_Container.PickupContainerItem(bag,target)
                if GetCursorInfo() then C_Container.PickupContainerItem(src,slot); return end
                return left>amount or total-p.total<p.amount
            end
        end
    end
end

-- Post-hook only. Wait for a positive inventory delta, never act on the
-- merchant's display alone or move the pre-existing part of a stack.
local pending={}
local function purchased(index,count)
    if not Bags.db or not Bags.db.storeSupplies or not Bags.owner.hasProfessionBag or not idle() then return end
    local id=merchantID(index)
    if not id or (Bags.refill and Bags.refill.id==id) or C_Container.GetContainerNumSlots(reagentBag())==0 then return end
    local name,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_,reagent=item(id)
    if name and not reagent and not supplies[id] then return end
    local _,pack=offer(index)
    local amount=count or pack or 1
    if amount<1 then return end
    local p=pending[id]
    if p then p.amount=p.amount+amount; p.tries=0; return end
    local before,total=snapshot(id)
    p={id=id,amount=amount,before=before,total=total,tries=0}
    pending[id]=p
    local function check()
        if pending[id]~=p then return end
        p.tries=p.tries+1
        if Bags.db.storeSupplies and idle() and p.tries<=20 and store(p) then
            C_Timer.After(.15,check)
        else pending[id]=nil end
    end
    C_Timer.After(.15,check)
end
local events=CreateFrame("Frame")
events:RegisterEvent("MERCHANT_CLOSED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent",function()
    Bags.refill=nil
    pending={}
end)
if hooksecurefunc and BuyMerchantItem then hooksecurefunc("BuyMerchantItem",purchased) end
