local B={db={storeSupplies=true},owner={hasProfessionBag=true}}
function B:T(en) return en end
function B:Print(en) self.message=en end
local open,combat,money=true,false,500
local cursor,afterBuy,stop
local queue,orders={},{}
local function drain()
    local i=0
    while #queue>0 do i=i+1; assert(i<100); table.remove(queue,1)() end
end
C_Timer={After=function(_,f) queue[#queue+1]=f end}
function CreateFrame() return {RegisterEvent=function()end,SetScript=function(_,_,f) stop=f end} end
function hooksecurefunc(name,fn) assert(name=="BuyMerchantItem"); afterBuy=fn end
function GetMoney() return money end
function UnitLevel() return 30 end
function InCombatLockdown() return combat end
function GetCoinTextureString(n) return tostring(n) end
function GetCursorInfo() if cursor then return "item",cursor.itemID end end
MerchantFrame={selectedTab=1,IsShown=function()return open end}
B.window={IsShown=function()return true end}
function B:BagIDs() return {0,1,2,3,4,5} end
local function obj(id,n) return {itemID=id,stackCount=n} end
local bags={[0]={},[1]={[1]=obj(2,113),[2]=obj(1,100)},[2]={},[3]={},[4]={},[5]={}}
local family,refuse=0,false
C_Container={
    GetContainerNumSlots=function(b)return b==5 and 2 or 4 end,
    GetContainerItemInfo=function(b,s)return bags[b][s] end,
    ContainerIDToInventoryID=function(b)return b+19 end,
    GetContainerNumFreeSlots=function()return 2,family end,
    PickupContainerItem=function(b,s)
        if refuse and b==5 then return end
        local v=bags[b][s]
        if v and cursor then
            assert(v.itemID==cursor.itemID)
            v.stackCount=v.stackCount+cursor.stackCount; cursor=nil
        else cursor,bags[b][s]=v,cursor end
    end,
    SplitContainerItem=function(b,s,n)
        local v=bags[b][s]; assert(not cursor and v.stackCount>n)
        v.stackCount=v.stackCount-n; cursor=obj(v.itemID,n)
    end
}
function GetInventoryItemLink(_,s) return "bag"..s end
local stock,price=-1,20
local ids={1,2,3,4,5,7005,3371,9000}
function GetMerchantItemID(i) return ids[i] end
function GetMerchantNumItems() return #ids end
function GetMerchantItemMaxStack() return 200 end
C_Item={GetItemInfo=function(id)
    if type(id)=="string" then return id,id,1,1,1,"","",1,"",1,1,11,id=="bag20" and 2 or 3 end
    return "商品"..id,id,1,id==1 and 5 or id*10,id==4 and 40 or 1,"","",200,"",1,1,id<6 and 6 or 15,id==3 and 3 or 2
end}
C_MerchantFrame={GetItemInfo=function(i)
    return {price=price,stackCount=i<=5 and 100 or 1,numAvailable=stock,isUsable=true,isPurchasable=true,hasExtendedCost=i==5}
end}
local function buy(i,n)
    orders[#orders+1]=n; afterBuy(i,n)
    assert(i==2 and n<=200)
    money=money-price*n/100
    local s=bags[1][3] and 4 or 3
    if not bags[1][s] then bags[1][s]=obj(2,n) end
end
BuyMerchantItem=buy
assert(loadfile("Model.lua"))("PatchToolsBags",B)
assert(loadfile("Merchant.lua"))("PatchToolsBags",B)
assert(B:AmmoPlan(1).id==2 and B:AmmoPlan(1).count==400)
assert(B:AmmoPlan(2).id==3 and B:AmmoPlan(2).count==800)
assert(B:AmmoHint(1):find("400 × 商品2",1,true))
money=25; assert(B:AmmoPlan(1).count==100)
money=19; assert(not B:AmmoPlan(1))
money=500; stock=160; assert(B:AmmoPlan(1).count==100)
stock=99; assert(not B:AmmoPlan(1))
stock=-1; combat=true; B:FillAmmo(1); assert(#orders==0); combat=false
local modern=C_MerchantFrame; C_MerchantFrame=nil
GetMerchantItemInfo=function(i) return "X",1,price,100,stock,true,true,i==5 end
assert(B:AmmoPlan(1).id==2)
GetMerchantItemInfo=function(i) return "X",1,price,100,stock,true,i==5 end
assert(B:AmmoPlan(1).id==2)
C_MerchantFrame=modern
C_Item.GetItemStats=function(id) return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=id==1 and 20 or 10} end
assert(B:AmmoPlan(1).id==1)
C_Item.GetItemStats=nil
B:FillAmmo(1); B:FillAmmo(1); drain()
assert(#orders==2 and money==420 and not B.refill and not B:AmmoPlan(1))
assert(bags[1][1].stackCount==113 and bags[1][2].stackCount==100)
bags[1]={}
B:FillAmmo(1); price=21; drain(); assert(#orders==3)
B:FillAmmo(1); stop(); drain(); assert(#orders==4)
BuyMerchantItem=function() orders[#orders+1]=0 end
B:FillAmmo(1); drain(); assert(#orders==5 and not B.refill)
print("PASS: ammo type, eligibility, bundle size, stock, price change, timeout and cancellation")
local function purchase(i,n)
    afterBuy(i,n)
    bags[0][1]=obj(ids[i],n)
    drain()
end
purchase(6,1); assert(not bags[0][1] and bags[5][1].itemID==7005)
bags[0][1]=obj(3371,4)
afterBuy(7,5); bags[0][1].stackCount=9; drain()
assert(bags[0][1].stackCount==4 and bags[5][2].stackCount==5)
bags[5]={}; refuse=true; purchase(6,1); assert(not cursor and bags[0][1] and not bags[5][1])
refuse=false; family=8; bags[0]={}; purchase(6,1); assert(bags[0][1] and not bags[5][1])
family=0; B.db.storeSupplies=false; bags[0]={}; purchase(6,1); assert(bags[0][1])
B.db.storeSupplies=true; bags[0]={}; purchase(8,1); assert(bags[0][1] and not bags[5][1])
bags[0]={}; afterBuy(6,1); bags[0][1]=obj(7005,1); stop(); drain(); assert(bags[0][1])
print("PASS: new supplies only, split stacks, disabled, restricted and refused bags, cancelled purchases")
