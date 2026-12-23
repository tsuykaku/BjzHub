-- ThoseWhoRemain / place 8287862132 / Delta Executor
-- Based on the supplied place snapshot. Live Delta/server behavior is untested.
-- UI: gethui only. No Drawing API, namecall hooks, or remote spam.
local URL = 'https://raw.githubusercontent.com/tsuykaku/BjzHub/refs/heads/main/Library/BjzUiLibrary_2.0.luau'
local Env = getgenv()
assert(type(gethui) == 'function', 'Delta 必須提供 gethui()')
local Parent = gethui()
assert(typeof(Parent) == 'Instance', 'gethui() 未回傳 Instance')
local ok, source = pcall(function() return game:HttpGet(URL) end)
assert(ok and type(source) == 'string', 'UI Library 下載失敗：' .. tostring(source))
local chunk, compileError = loadstring(source)
assert(chunk, 'UI Library 編譯失敗：' .. tostring(compileError))
local Library = chunk()
local Players = game:GetService('Players')
local RS = game:GetService('ReplicatedStorage')
local Run = game:GetService('RunService')
local LP = Players.LocalPlayer
local PS = LP:WaitForChild('PlayerScripts')
local function findClient()
    for _, obj in ipairs(PS:GetDescendants()) do
        if obj:IsA('ModuleScript') and obj.Name == 'Client'
            and obj:FindFirstChild('Bullets') and obj:FindFirstChild('Animate') then
            return obj
        end
    end
end
local clientScript = findClient()
assert(clientScript, '找不到 TWR Client 模組；請進入遊戲並完成載入後再執行')
local function loadModule(obj, label)
    assert(obj, '找不到 ' .. label)
    local success, result = pcall(require, obj)
    assert(success and type(result) == 'table', label .. ' 載入失敗：' .. tostring(result))
    return result
end
local Client = loadModule(clientScript, 'Client')
local Bullets = loadModule(clientScript:FindFirstChild('Bullets'), 'Bullets')
local Animate = loadModule(clientScript:FindFirstChild('Animate'), 'Animate')
assert(type(Client.GetPlayerFile) == 'function' and type(Bullets.Fire2) == 'function', '遊戲版本與 place 不一致')
local weaponFolder = RS:WaitForChild('Modules'):WaitForChild('Weapon Modules')
local weapons = {}
for _, obj in ipairs(weaponFolder:GetChildren()) do
    if obj:IsA('ModuleScript') then
        local success, data = pcall(require, obj)
        if success and type(data) == 'table' and type(data.Stats) == 'table'
            and data.Stats.WeaponType == 'Gun' then weapons[obj.Name] = data.Stats end
    end
end
if Env.__TWR_BJZ then Env.__TWR_BJZ.Stop() end
local S = {Ammo=false, Recoil=false, Auto=false, Silent=false, ESP=false,
    FOV=180, Distance=1500, Visible=true, Head=true, ShowFOV=true,
    Extender=false, Limb='Head', LimbSize=5, LimbTransparency=.8, ResetDead=false,
    Items=false, Energy=false, FireRate=false, FireRateMultiplier=1, Wallbang=false, AutoAttack=false, Aim360=false, SkipBossIntro=false, FastBurst=false, ExtraShots=2, Disable3D=false, AdminGuard=true, bAutoPresents=false, bAutoRegions=false}
S.bFpsBoost = false
S.bElfKingTeleport = false
S.ElfKingDirection = '前'
S.ElfKingRightDistance = 100
S.bFinalAreaTeleport = false
S.FinalAreaStep1Direction = '前'
S.FinalAreaStep2Direction = '上'
S.FinalAreaStep3Direction = '後'
S.FinalAreaStep4Direction = '左'
S.FinalAreaForwardDistance = 50
S.FinalAreaUpDistance = 75
S.FinalAreaBackDistance = 50
S.FinalAreaStep4Distance = 50
S.bAutoSanta = false
local alive, connections, originals, saved, ammoRows = true, {}, {}, {}, {}
local Window
local adminContext,adminParagraph,cancelAdminGuard
local burstRunning=false
local optimization={Scans=0,CacheHits=0,SuppressedFX=0,SuppressedHUD=0,RemovedInstances=0}
local ownedResources=setmetatable({},{__mode='k'})
local function newOwned(className,parent)
    local instance=Instance.new(className)
    ownedResources[instance]=true
    if parent then instance.Parent=parent end
    return instance
end
local function destroyOwned(instance)
    if not instance or not ownedResources[instance] then return end
    local descendants=instance:GetDescendants()
    local success=pcall(function() instance:Destroy() end)
    if not success then return end
    ownedResources[instance]=nil
    optimization.RemovedInstances=optimization.RemovedInstances+1
    for _,child in ipairs(descendants) do
        if ownedResources[child] then
            ownedResources[child]=nil
            optimization.RemovedInstances=optimization.RemovedInstances+1
        end
    end
end
local function destroyAllOwned()
    for instance in pairs(ownedResources) do destroyOwned(instance) end
end
local overlay,circle
local function destroyFOV()
    if overlay then destroyOwned(overlay) end
    overlay,circle=nil,nil
end
local function updateFOV(cam)
    if S.Disable3D or not S.Silent or not S.ShowFOV or S.Aim360 or S.AutoAttack then
        destroyFOV(); return
    end
    if not overlay then
        overlay=newOwned('ScreenGui',Parent)
        overlay.Name='TWR_Overlay'; overlay.IgnoreGuiInset=true
        overlay.ResetOnSpawn=false; overlay.DisplayOrder=20
        circle=newOwned('Frame',overlay)
        circle.AnchorPoint=Vector2.new(.5,.5); circle.BackgroundTransparency=1
        local corner=newOwned('UICorner',circle); corner.CornerRadius=UDim.new(1,0)
        local stroke=newOwned('UIStroke',circle)
        stroke.Color=Color3.fromRGB(255,170,70); stroke.Transparency=.25; stroke.Thickness=1
    end
    circle.Position=UDim2.fromOffset(cam.ViewportSize.X*.5,cam.ViewportSize.Y*.5)
    circle.Size=UDim2.fromOffset(S.FOV*2,S.FOV*2)
end
local markers = {}
local function infectedFolder()
    local entities = workspace:FindFirstChild('Entities')
    return entities and entities:FindFirstChild('Infected')
end
local function valid(model)
    if not model:IsA('Model') or model.Name == 'Escort' then return false end
    if Players:GetPlayerFromCharacter(model) then return false end
    local h = model:FindFirstChildOfClass('Humanoid')
    return not (h and h.Health <= 0) and model:FindFirstChild('AI') ~= nil
        and model:FindFirstChild('HumanoidRootPart') ~= nil
end
local function clearMarker(model)
    local m = markers[model]
    if m then destroyOwned(m.h); destroyOwned(m.gui); markers[model]=nil end
end
local function updateMarkers(cam)
    local folder = infectedFolder()
    local seen = {}
    if S.ESP and not S.Disable3D and folder then
        for _, model in ipairs(folder:GetChildren()) do
            if valid(model) then
                local root = model.HumanoidRootPart
                local distance = (root.Position-cam.CFrame.Position).Magnitude
                if distance <= S.Distance then
                    seen[model] = true
                    local m = markers[model]
                    if not m then
                        local h = newOwned('Highlight')
                        h.Adornee=model; h.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
                        h.FillColor=Color3.fromRGB(255,90,70); h.FillTransparency=.7
                        h.OutlineColor=Color3.fromRGB(255,190,100); h.Parent=Parent
                        local gui = newOwned('BillboardGui')
                        gui.Adornee=root; gui.AlwaysOnTop=true
                        gui.Size=UDim2.fromOffset(170,30); gui.StudsOffset=Vector3.new(0,3.5,0)
                        gui.Parent=Parent
                        local text = newOwned('TextLabel')
                        text.Size=UDim2.fromScale(1,1); text.BackgroundTransparency=1
                        text.TextColor3=Color3.new(1,1,1); text.TextStrokeTransparency=.2
                        text.Font=Enum.Font.GothamBold; text.TextSize=13; text.Parent=gui
                        m={h=h,gui=gui,text=text}; markers[model]=m
                    end
                    local label=string.format('%s  [%d studs]',model.Name,distance)
                    if m.lastText~=label then m.text.Text=label; m.lastText=label end
                end
            end
        end
    end
    for model in pairs(markers) do if not seen[model] then clearMarker(model) end end
end
-- Track only our changes. Never guess original sizes or delete game highlights.
local limbsChanged, itemHighlights, drinksChanged = {}, {}, {}
local function resetLimb(part)
    local original=limbsChanged[part]
    if not original then return end
    pcall(function()
        part.Size=original.Size; part.Transparency=original.Transparency
        part.CanCollide=original.CanCollide; part.Massless=original.Massless
        if original.Mesh and original.Mesh.Parent then original.Mesh.Scale=original.Scale end
    end)
    if original.Highlight then destroyOwned(original.Highlight) end
    limbsChanged[part]=nil
end
local function resetLimbs()
    for part in pairs(limbsChanged) do resetLimb(part) end
end
local function updateLimbs()
    local seen={}
    local folder=infectedFolder()
    if S.Extender and folder then
        for _, model in ipairs(folder:GetChildren()) do
            if model:IsA('Model') and model.Name~='Escort' and not Players:GetPlayerFromCharacter(model) then
                local human=model:FindFirstChildOfClass('Humanoid')
                local part=model:FindFirstChild(S.Limb)
                if part and part:IsA('BasePart') and model:FindFirstChild('AI')
                    and not (S.ResetDead and human and human.Health<=0) then
                    seen[part]=true
                    local original=limbsChanged[part]
                    if not original then
                        local mesh=part:FindFirstChildOfClass('SpecialMesh')
                        original={Size=part.Size,Transparency=part.Transparency,
                            CanCollide=part.CanCollide,Massless=part.Massless,
                            Mesh=mesh,Scale=mesh and mesh.Scale}
                        limbsChanged[part]=original
                    end
                    if S.Disable3D then
                        if original.Highlight then destroyOwned(original.Highlight); original.Highlight=nil end
                    elseif not original.Highlight then
                        local h=newOwned('Highlight',Parent)
                        h.Adornee=part; h.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
                        h.FillColor=Color3.fromRGB(0,140,140); h.FillTransparency=1
                        h.OutlineColor=Color3.new(1,1,1); original.Highlight=h
                    end
                    part.Size=Vector3.new(S.LimbSize,S.LimbSize,S.LimbSize)
                    part.Transparency=S.LimbTransparency
                    part.CanCollide=false; part.Massless=true
                    if original.Mesh and original.Mesh.Parent then
                        original.Mesh.Scale=Vector3.new(1.25,1.25,1.25)
                    end
                end
            end
        end
    end
    for part in pairs(limbsChanged) do if not seen[part] then resetLimb(part) end end
end
local function clearItems()
    for model,h in pairs(itemHighlights) do destroyOwned(h); itemHighlights[model]=nil end
end
local function updateItems()
    local ignore=workspace:FindFirstChild('Ignore')
    local folder=ignore and ignore:FindFirstChild('Items')
    local seen={}
    if S.Items and not S.Disable3D and folder then
        for _,model in ipairs(folder:GetChildren()) do
            if model:IsA('Model') and model:FindFirstChildWhichIsA('BasePart',true) then
                seen[model]=true
                if not itemHighlights[model] then
                    local h=newOwned('Highlight')
                    h.Adornee=model; h.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
                    h.FillColor=Color3.fromRGB(0,255,100); h.FillTransparency=.5
                    h.OutlineColor=h.FillColor; h.Parent=Parent
                    itemHighlights[model]=h
                end
            end
        end
    end
    for model,h in pairs(itemHighlights) do
        if not seen[model] then destroyOwned(h); itemHighlights[model]=nil end
    end
end
local function resetDrinks()
    for value,original in pairs(drinksChanged) do
        pcall(function() value.Value=original.Value end)
        drinksChanged[value]=nil
    end
end
local function updateEnergy()
    local character=LP.Character
    local value=character and character:FindFirstChild('Drinked')
    for old,original in pairs(drinksChanged) do
        if old~=value then
            pcall(function() old.Value=original.Value end)
            drinksChanged[old]=nil
        end
    end
    if S.Energy and value and value:IsA('BoolValue') then
        if not drinksChanged[value] then drinksChanged[value]={Value=value.Value} end
        value.Value=true
    elseif not S.Energy then resetDrinks() end
end
local function clearVisualResources()
    for model in pairs(markers) do clearMarker(model) end
    clearItems()
    for _,original in pairs(limbsChanged) do
        if original.Highlight then destroyOwned(original.Highlight); original.Highlight=nil end
    end
    destroyFOV()
end
local function cleanupResources()
    if S.Disable3D then clearVisualResources() end
    local ignore=workspace:FindFirstChild('Ignore')
    local items=ignore and ignore:FindFirstChild('Items')
    for model in pairs(markers) do
        if not model.Parent or not model:IsDescendantOf(workspace) then clearMarker(model) end
    end
    for model,h in pairs(itemHighlights) do
        if not model.Parent or model.Parent~=items then destroyOwned(h); itemHighlights[model]=nil end
    end
    for part in pairs(limbsChanged) do
        if not part.Parent or not part:IsDescendantOf(workspace) then resetLimb(part) end
    end
    -- Only unparented resources created by this script are eligible here.
    for instance in pairs(ownedResources) do
        if not instance.Parent then destroyOwned(instance) end
    end
end
local targetCache={}
local function target(origin,allDirections)
    local cam=workspace.CurrentCamera
    local folder=infectedFolder()
    if not cam or not folder then return end
    allDirections=allDirections or S.Aim360
    local now=os.clock()
    if targetCache.time and now-targetCache.time<.05
        and targetCache.all==allDirections and targetCache.head==S.Head
        and targetCache.visible==S.Visible and targetCache.wall==S.Wallbang
        and targetCache.distance==S.Distance and targetCache.fov==S.FOV
        and (origin-targetCache.origin).Magnitude<3
        and (allDirections or cam.CFrame.LookVector:Dot(targetCache.look)>.999) then
        local part=targetCache.part
        if not part or (part.Parent and valid(part.Parent) and (part.Position-origin).Magnitude<=S.Distance) then
            optimization.CacheHits=optimization.CacheHits+1
            return part
        end
    end
    optimization.Scans=optimization.Scans+1
    local best, score=nil,allDirections and math.huge or S.FOV
    local center=cam.ViewportSize*.5
    for _, model in ipairs(folder:GetChildren()) do
        if valid(model) then
            local part=(S.Head and model:FindFirstChild('Head')) or model:FindFirstChild('HumanoidRootPart')
            if part and part:IsA('BasePart') and (part.Position-origin).Magnitude<=S.Distance then
                local delta,eligible
                if allDirections then
                    delta=(part.Position-origin).Magnitude
                    eligible=true
                else
                    local point,onScreen=cam:WorldToViewportPoint(part.Position)
                    delta=(Vector2.new(point.X,point.Y)-center).Magnitude
                    eligible=onScreen
                end
                if eligible and delta<score then
                    local visible=true
                    if S.Visible and not S.Wallbang then
                        local params=RaycastParams.new()
                        params.FilterType=Enum.RaycastFilterType.Exclude
                        local exclude={folder}
                        if LP.Character then table.insert(exclude,LP.Character) end
                        local ignore=workspace:FindFirstChild('Ignore')
                        if ignore then table.insert(exclude,ignore) end
                        params.FilterDescendantsInstances=exclude
                        visible=workspace:Raycast(origin,part.Position-origin,params)==nil
                    end
                    if visible then best,score=part,delta end
                end
            end
        end
    end
    targetCache={time=now,origin=origin,look=cam.CFrame.LookVector,part=best,
        all=allDirections,head=S.Head,visible=S.Visible,wall=S.Wallbang,distance=S.Distance,fov=S.FOV}
    return best
end
-- Align both the shot frame and travel direction. The original Fire2 derives
-- a backward start offset from this frame; changing direction alone can skew
-- the initial segment when the view points straight up/down.
local function aimShot(cf,allDirections)
    local part=target(cf.Position,allDirections)
    if not part then return cf,nil end
    local delta=part.Position-cf.Position
    if delta.Magnitude<=.001 then return cf,nil end
    local direction=delta.Unit
    local up=Vector3.new(0,1,0)
    -- Avoid a degenerate lookAt basis for almost vertical target directions.
    if math.abs(direction:Dot(up))>.98 then up=Vector3.new(1,0,0) end
    return CFrame.lookAt(cf.Position,part.Position,up),direction
end
local autoAttackReady=type(Client.SetMouse1Down)=='function' and type(Client.SetMouse1Up)=='function'
local autoHolding=false
local autoRenderName="TWR_AutoFire_"..tostring(LP.UserId)
local function releaseAutoAttack()
    if autoHolding then
        autoHolding=false
        pcall(Client.SetMouse1Up)
    end
end
local function updateAutoAttack(dt)
    if not alive or not S.AutoAttack or not autoAttackReady then releaseAutoAttack(); return end
    local file=Client.GetPlayerFile()
    local character=LP.Character
    local human=character and character:FindFirstChildOfClass('Humanoid')
    local stats=file and file.WeaponModule and file.WeaponModule.Stats
    if not human or human.Health<=0 or not file.Equipped or not stats or stats.WeaponType~='Gun' then
        releaseAutoAttack(); return
    end
    local model=file.Objs and file.Objs.WeaponModel
    local muzzle=model and model:FindFirstChild('Pos')
    local cam=workspace.CurrentCamera
    local origin=muzzle and muzzle.Position or (cam and cam.CFrame.Position)
    if not origin or not target(origin,true) then releaseAutoAttack(); return end
    -- Preserve the held-fire state during cycling/reloads, as physical input does.
    -- Do not send another down event while busy: it can cancel the reload.
    local sequence=file.SequenceWhole
    if sequence and (sequence.Reload or sequence.Equip or sequence.BasicEquip or sequence.Sliding) then return end
    autoHolding=true
    -- Let the native handler and held-fire loop own RPM timing. No second timer.
    -- The game's input handler enforces its firing interval and weapon behavior.
    -- Repeated presses also support semi-auto and resume after weapon changes.
    local success=pcall(Client.SetMouse1Down)
    if not success then releaseAutoAttack() end
end
local function patch(tbl,key,value)
    if not saved[tbl] then saved[tbl]={} end
    if saved[tbl][key]==nil then saved[tbl][key]={value=rawget(tbl,key)} end
    tbl[key]=value
end
local function restore(tbl,key)
    local entry=saved[tbl] and saved[tbl][key]
    if entry then tbl[key]=entry.value; saved[tbl][key]=nil end
end
local rateCheckReady=false
local function applyStats()
    for _, stats in pairs(weapons) do
        for _, key in ipairs({'VerticleRecoil','HorizontalRecoil','RecoilShake'}) do
            if S.Recoil then patch(stats,key,0) else restore(stats,key) end
        end
        if S.Auto then
            local base=saved[stats] and saved[stats].Type
            local mode=base and base.value or stats.Type
            if mode=='Semi' or mode=='Shotgun' then
                patch(stats,'Type',mode=='Shotgun' and 'AutoShotgun' or 'Auto')
            end
        else restore(stats,'Type') end
        if S.FireRate and rateCheckReady and type(stats.RPM)=='number' and stats.RPM>0 then
            local original=saved[stats] and saved[stats].RPM
            local baseRPM=original and original.value or stats.RPM
            patch(stats,'RPM',baseRPM*S.FireRateMultiplier)
        else restore(stats,'RPM') end
    end
end
-- The supplied Client RF callback reports weapon RPM through GetCC.
-- Keep that report consistent with the original weapon definition.
-- This addresses this client callback only, not server-side shot timing checks.
local function reportBaseRPM(result)
    if type(result)~='table' or type(result.WC)~='table' then return result end
    local copy=table.clone(result)
    copy.WC=table.clone(result.WC)
    for name,row in pairs(result.WC) do
        local stats=weapons[name]
        local entry=stats and saved[stats] and saved[stats].RPM
        if type(row)=='table' and entry then
            local weaponReport=table.clone(row)
            weaponReport.RPM=entry.value
            copy.WC[name]=weaponReport
        end
    end
    return copy
end
local checkRemote=RS:FindFirstChild('RF')
local function getCallback(remote)
    if type(getcallbackvalue)=='function' then
        local success,callback=pcall(getcallbackvalue,remote,'OnClientInvoke')
        if success and type(callback)=='function' then return callback end
    end
    local success,callback=pcall(function() return remote.OnClientInvoke end)
    if success and type(callback)=='function' then return callback end
end
local rateCallback,rateWrapper
if checkRemote and checkRemote:IsA('RemoteFunction') then
    rateCallback=getCallback(checkRemote)
    if rateCallback then
        rateWrapper=function(command,...)
            local results=table.pack(rateCallback(command,...))
            if alive and command=='GetCC' then results[1]=reportBaseRPM(results[1]) end
            return table.unpack(results,1,results.n)
        end
        local success=pcall(function() checkRemote.OnClientInvoke=rateWrapper end)
        rateCheckReady=success
    end
end
-- Prefer the live inventory passed to UpdateHUD; getgc is an initial fallback.
local inventory, refillQueued, fallbackScanAt = nil, false, 0
local function refillRow(row)
    if type(row)~='table' or (table.isfrozen and table.isfrozen(row)) then return end
    local name=rawget(row,'Name')
    local stats=type(name)=='string' and weapons[name]
    if not stats then return end
    local mag,pool=rawget(row,'Mag'),rawget(row,'Pool')
    -- Use the current weapon stats, never an old row -> stats association.
    if type(mag)=='number' and type(stats.Mag)=='number' and mag<stats.Mag then row.Mag=stats.Mag end
    if type(pool)=='number' and type(stats.Pool)=='number' and pool<stats.Pool then row.Pool=stats.Pool end
end
local function refillAmmo()
    if not alive or not S.Ammo then return end
    if inventory then
        for _,row in pairs(inventory) do refillRow(row) end
    else
        for _,item in ipairs(ammoRows) do refillRow(item.row) end
    end
end
local function queueRefill()
    if not alive or not S.Ammo or refillQueued then return end
    refillQueued=true
    -- Resume after the shooting caller finishes its synchronous consumption checks.
    -- Never refill synchronously inside Fire2 or UpdateHUD.
    task.defer(function()
        refillQueued=false
        refillAmmo()
    end)
end
local function scanAmmo()
    if inventory then
        local count=0
        for _,row in pairs(inventory) do
            if type(row)=='table' and weapons[rawget(row,'Name')] then count=count+1 end
        end
        refillAmmo()
        return count>0,'即時彈藥資料：'..count..' 筆'
    end
    if type(getgc)~='function' then return false,'等待裝備槍枝，以取得即時彈藥資料' end
    local success,objects=pcall(getgc,true)
    if not success then return false,tostring(objects) end
    local found={}
    for _,obj in ipairs(objects) do
        if type(obj)=='table' then
            local name=rawget(obj,'Name')
            if type(name)=='string' and weapons[name] and type(rawget(obj,'Mag'))=='number'
                and type(rawget(obj,'Pool'))=='number' and rawget(obj,'WeaponType')==nil
                and not (table.isfrozen and table.isfrozen(obj)) then
                found[#found+1]={row=obj}
            end
        end
    end
    ammoRows=found
    refillAmmo()
    return #found>0,'備援彈藥資料：'..#found..' 筆；裝備槍枝後自動接管即時資料'
end
local guiScript=clientScript:FindFirstChild('Gui')
if guiScript then
    local success,guiModule=pcall(require,guiScript)
    if success and type(guiModule)=='table' and type(guiModule.UpdateHUD)=='function' then
        local original=guiModule.UpdateHUD
        local wrapper=function(file,data,gui,rows,...)
            if alive and file==Client.GetPlayerFile() and type(rows)=='table' then
                inventory=rows
                ammoRows={} -- Drop stale respawn/loadout snapshots.
                queueRefill()
                if burstRunning then optimization.SuppressedHUD=optimization.SuppressedHUD+1; return end
            end
            return original(file,data,gui,rows,...)
        end
        guiModule.UpdateHUD=wrapper
        originals[#originals+1]={guiModule,'UpdateHUD',original,wrapper}
    end
end
-- Experimental additional native shots. Resolve the original module environment;
-- never substitute a different function or manufacture damage messages.
local function resolveFireCore()
    if type(getfenv)~='function' then return nil,'Delta 不提供 getfenv' end
    local function owns(candidate)
        if type(candidate)~='function' then return false end
        local success,environment=pcall(getfenv,candidate)
        if not success or type(environment)~='table' then return false end
        -- script may be inherited through the environment metatable.
        local matched,owner=pcall(function() return environment.script end)
        return matched and owner==clientScript
    end
    for _,export in ipairs({Client.SetMouse1Down,Client.GetPlayerFile}) do
        if type(export)=='function' then
            local success,environment=pcall(getfenv,export)
            if success and type(environment)=='table' then
                local found,candidate=pcall(function() return environment.Fire2 end)
                if found and owns(candidate) then return candidate,'模組環境' end
            end
        end
    end
    -- Some builds keep Fire2 local instead of exporting it into the environment.
    if type(getgc)=='function' then
        local success,objects=pcall(getgc,true)
        if success then
            for _,candidate in ipairs(objects) do
                if owns(candidate) then
                    local named,name=pcall(function() return debug.info(candidate,'n') end)
                    if named and name=='Fire2' then
                        local known,arity=pcall(function() return debug.info(candidate,'a') end)
                        if not known or arity==10 then return candidate,'本機模組函式' end
                    end
                end
            end
        end
    end
    return nil,'找不到此 Client 的原始 Fire2'
end
local nativeFireCore,burstResolveStatus=resolveFireCore()
local burstDiag={Base=0,Calls=0,Projectiles=0,Skipped=0,Reason='等待射擊',Elapsed=0,Weapon='尚未射擊'}
local burstStatus
local burstQueued=false
local function skipBurst(reason)
    burstDiag.Skipped=burstDiag.Skipped+1
    burstDiag.Reason=reason
end
local function updateBurstStatus(dt)
    burstDiag.Elapsed=burstDiag.Elapsed+dt
    if not burstStatus or burstDiag.Elapsed<.5 then return end
    burstDiag.Elapsed=0
    burstStatus:Set('加速連射執行狀態',string.format(
        '原始函式：%s\n目前武器：%s\n正常子彈：%d｜追加呼叫：%d｜追加本機子彈：%d\n略過：%d｜%s\n本機子彈計數不代表伺服器已接受傷害。',
        nativeFireCore and ('可用（'..burstResolveStatus..'）') or burstResolveStatus,
        burstDiag.Weapon,burstDiag.Base,burstDiag.Calls,burstDiag.Projectiles,burstDiag.Skipped,burstDiag.Reason))
end
local burstToggle
local function queueBurst(data,file,cf,direction)
    if burstRunning or burstQueued or not alive or not S.FastBurst or not nativeFireCore
        or not file or file.player~=LP then return end
    local weapon=file.WeaponModule
    local stats=weapon and weapon.Stats
    local slot=file.Equipped
    local activeRow=inventory and inventory[slot]
    local weaponName=type(activeRow)=='table' and rawget(activeRow,'Name') or file.EquipName
    burstDiag.Weapon=string.format('%s | WeaponType=%s | Type=%s | BoltAction=%s',
        tostring(weaponName or '?'),tostring(stats and stats.WeaponType),
        tostring(stats and stats.Type),tostring(stats and stats.BoltAction))
    local supported=stats and (stats.Type=='Auto' or stats.Type=='Semi'
        or stats.Type=='Shotgun' or stats.Type=='AutoShotgun')
    if not stats or stats.WeaponType~='Gun' or not supported then
        skipBurst('不支援此射擊流程：'..tostring(stats and stats.Type)); return
    end
    if stats.BoltAction then skipBurst('栓動槍需要獨立的拉栓流程，暫不追加'); return end
    burstQueued=true
    task.defer(function()
        burstQueued=false
        if not alive or not S.FastBurst or file~=Client.GetPlayerFile()
            or file.WeaponModule~=weapon or file.Equipped~=slot then skipBurst('已關閉或切換武器'); return end
        local row=inventory and inventory[slot]
        if type(row)~='table' or weapons[rawget(row,'Name')]~=stats then skipBurst('尚未取得目前武器的即時彈藥表'); return end
        local character=LP.Character
        local human=character and character:FindFirstChildOfClass('Humanoid')
        if not human or human.Health<=0 then skipBurst('角色未存活'); return end
        local sequence=file.SequenceWhole
        -- OnFire starts Sliding on ordinary guns too; it is not a reload lock.
        -- BoltAction was checked separately above. Keep actual reload/equip guards.
        if sequence and sequence.Reload then skipBurst('正在換彈（Reload）'); return end
        if sequence and sequence.Equip then skipBurst('正在裝備（Equip）'); return end
        if sequence and sequence.BasicEquip then skipBurst('正在裝備（BasicEquip）'); return end
        local count=math.clamp(math.floor(S.ExtraShots),1,100)
        burstRunning=true
        local success,message=pcall(function()
            for _=1,count do
                if not alive or not S.FastBurst or file.WeaponModule~=weapon or file.Equipped~=slot then break end
                if S.Ammo then refillRow(row) end
                if type(row.Mag)~='number' or row.Mag<1 then skipBurst('彈匣不足；追加發射仍會消耗子彈'); break end
                row.Mag=row.Mag-1
                local currentCF=cf
                local model=file.Objs and file.Objs.WeaponModel
                local muzzle=model and model:FindFirstChild('Pos')
                if muzzle then currentCF=muzzle.CFrame end
                local currentDirection=direction
                if S.Silent or S.AutoAttack then
                    local aligned,desired=aimShot(currentCF,S.AutoAttack)
                    if desired then currentCF,currentDirection=aligned,desired end
                end
                local recoilScale=data.Perks and data.Perks.Marksman
                    and data.Perks.Marksman['Steady Hand'] and .5 or 1
                local pellets
                if stats.Type=='Shotgun' or stats.Type=='AutoShotgun' then
                    -- Native Fire2 expects eight {roll, spread} angle pairs, not nil.
                    -- Consume one shell per native shot, preserving its pellet pattern.
                    pellets={}
                    local states=file.States
                    local aimed=states and states[#states]=='Aim'
                    local spread=type(stats.Spread)=='number' and math.max(stats.Spread,0) or 0
                    local scale=aimed and .5 or 1
                    for pellet=1,8 do
                        pellets[pellet]={math.rad(math.random(0,360)),
                            math.rad((math.random()*2-1)*spread*scale)}
                    end
                end
                nativeFireCore(data,file,math.random(-1,1),row.Mag,currentCF,pellets,
                    currentDirection,true,recoilScale,data.Options and data.Options.TracerNum)
                burstDiag.Calls=burstDiag.Calls+1
                burstDiag.Reason='已執行追加射擊；請比較目標血量變化'
            end
        end)
        burstRunning=false
        queueRefill()
        if not success then
            S.FastBurst=false
            burstDiag.Reason='射擊函式錯誤：'..tostring(message)
            if burstToggle then burstToggle:Set(false,true) end
            Window:Notify({Title='加速連射已停止',Content='原始射擊函式執行失敗：'..tostring(message)})
        end
    end)
end
--[[ 本機槍枝的開槍外觀處理；保留原生序列計時、上膛、聲音及射擊流程。 ]]
local _ShotVisuals = {}
do
    local IDENTITY = CFrame.new()

    --[[
        辨識本機正在使用的槍枝或固定機槍。
        @param File 原生玩家檔案；nil 或非槍枝會略過。
        @return true 表示可處理本機開槍外觀。
    ]]
    function _ShotVisuals.IsLocalGun(File)
        if not File or File.player ~= LP then return false end
        local Stats = File.WeaponModule and File.WeaponModule.Stats
        return (File.GunnerInfo and File.GunnerInfo.Mounted == true)
            or (Stats and Stats.WeaponType == 'Gun') or false
    end

    --[[
        僅修改原生 PlayAnimation 已複製的單次序列，保留時間與遊戲狀態標記。
        @param File 本機槍枝的玩家檔案。
        @param Name Fire、AimFire 或 Sliding；其他動畫保持原樣。
    ]]
    function _ShotVisuals.ClearSequence(File, Name)
        if Name ~= 'Fire' and Name ~= 'AimFire' and Name ~= 'Sliding' then return end
        local Whole = File.SequenceWhole and File.SequenceWhole[Name]
        local Steps = Whole and Whole.Sequence and Whole.Sequence.Sequence
        if type(Steps) ~= 'table' then return end
        for _, Step in pairs(Steps) do
            -- Shell 僅建立視覺彈殼；Sliding 序列本身仍負責完成上膛。
            Step.Shell = nil
            Step.ModelMotor = nil
            if Name == 'Sliding' then
                Step.AV = nil
            else
                local Fire = Step.AV and Step.AV.Fire
                if Fire then Fire.Start, Fire.To = IDENTITY, IDENTITY end
            end
        end
    end

    if type(Animate.PlayAnimation) == 'function' then
        local Original = Animate.PlayAnimation
        --[[
            先啟動完整原生動畫，再移除本次開槍的外觀資料。
            @param File 原生玩家檔案。
            @param Name 原生動畫名稱。
            @param ... 完整傳遞其餘原生參數。
            @return 原生方法的全部回傳值。
        ]]
        local function _PlayAnimation(File, Name, ...)
            local Results = table.pack(Original(File, Name, ...))
            if alive and _ShotVisuals.IsLocalGun(File) then _ShotVisuals.ClearSequence(File, Name) end
            return table.unpack(Results, 1, Results.n)
        end
        Animate.PlayAnimation = _PlayAnimation
        originals[#originals+1] = {Animate, 'PlayAnimation', Original, _PlayAnimation}
    end

    if type(Animate.UpdateFlash) == 'function' then
        local Original = Animate.UpdateFlash
        --[[
            讓原生清理分支收起已存在的槍口亮光與圖片；不移除武器節點。
            @param File 原生玩家檔案。
            @param ... 原生時間增量等參數。
            @return 原生方法的全部回傳值。
        ]]
        local function _UpdateFlash(File, ...)
            if alive and _ShotVisuals.IsLocalGun(File) and File.FlashTable
                and (File.FlashTable.Time or 0) < 0.05 then
                File.FlashTable.Time, File.FlashTable.Playing = 0.05, true
            end
            return Original(File, ...)
        end
        Animate.UpdateFlash = _UpdateFlash
        originals[#originals+1] = {Animate, 'UpdateFlash', Original, _UpdateFlash}
    end
end


local shotDataCache=setmetatable({},{__mode='k'})
local function dataForShot(data, bHideShotFX)
    if type(data)~='table' or type(data.Options)~='table'
        or (not S.Disable3D and not burstRunning and not bHideShotFX) then return data end
    local now=os.clock()
    local cached=shotDataCache[data]
    if cached and cached.options==data.Options and cached.minimal==S.Disable3D and cached.bHideShotFX==bHideShotFX and now-cached.time<.25 then
        return cached.value
    end
    local copy=table.clone(data)
    copy.Options=table.clone(data.Options)
    copy.Options.BulletTracers=false
    if S.Disable3D or bHideShotFX then
        copy.Options.BloodEffects=false; copy.Options.BloodStains=false; copy.Options.BulletHoles=false
    end
    shotDataCache[data]={value=copy,options=data.Options,minimal=S.Disable3D,bHideShotFX=bHideShotFX,time=now}
    return copy
end
local fireOriginal=Bullets.Fire2
local fireWrapper=function(data,gui,file,cf,direction,...)
    if alive and file and file.player==LP then queueRefill() end
    if alive and (S.Silent or S.AutoAttack) and file and file.player==LP and typeof(cf)=='CFrame' then
        if burstRunning then
            direction=cf.LookVector -- Already aligned once before this shot's pellets.
        else
            local aligned,desired=aimShot(cf,S.AutoAttack)
            if desired then cf,direction=aligned,desired end
        end
    end
    local results=table.pack(fireOriginal(dataForShot(data, alive and _ShotVisuals.IsLocalGun(file)),gui,file,cf,direction,...))
    if file and file.player==LP then
        if burstRunning then burstDiag.Projectiles=burstDiag.Projectiles+1
        else burstDiag.Base=burstDiag.Base+1 end
    end
    queueBurst(data,file,cf,direction)
    return table.unpack(results,1,results.n)
end
Bullets.Fire2=fireWrapper
originals[#originals+1]={Bullets,'Fire2',fireOriginal,fireWrapper}
if type(Animate.RecoilCamera)=='function' then
    local original=Animate.RecoilCamera
    local wrapper=function(file,...)
        if alive and file==Client.GetPlayerFile() then queueRefill() end
        if alive and (S.Recoil or burstRunning) and file==Client.GetPlayerFile() then return end
        return original(file,...)
    end
    Animate.RecoilCamera=wrapper
    originals[#originals+1]={Animate,'RecoilCamera',original,wrapper}
end
if type(Animate.OnFire)=='function' then
    local original=Animate.OnFire
    local wrapper=function(camera,data,file,...)
        if alive and burstRunning and file and file.player==LP then
            optimization.SuppressedFX=optimization.SuppressedFX+1
            return
        end
        local results=table.pack(original(camera,data,file,...))
        if alive and _ShotVisuals.IsLocalGun(file) then
            -- 原生 OnFire 會再次寫入 Fire.To；在它完成聲音及上膛處理後清除外觀。
            _ShotVisuals.ClearSequence(file, 'Fire')
            _ShotVisuals.ClearSequence(file, 'AimFire')
        end
        return table.unpack(results,1,results.n)
    end
    Animate.OnFire=wrapper
    originals[#originals+1]={Animate,'OnFire',original,wrapper}
end
if type(Animate.Flash)=='function' then
    local original=Animate.Flash
    local wrapper=function(file,...)
        if alive and _ShotVisuals.IsLocalGun(file) then
            optimization.SuppressedFX+=1
            if file.FlashTable then file.FlashTable.Time, file.FlashTable.Playing=0.05,true end
            return
        end
        if alive and burstRunning and file and file.player==LP then
            optimization.SuppressedFX=optimization.SuppressedFX+1
            return
        end
        return original(file,...)
    end
    Animate.Flash=wrapper
    originals[#originals+1]={Animate,'Flash',original,wrapper}
end
-- Modify the local bullet collision filter, never the map parts themselves.
local wallFilters=setmetatable({},{__mode='k'})
local wallbangReady=false
local function restoreBulletWalls(bullet)
    local entry=wallFilters[bullet]
    if not entry then return end
    -- Remove only roots inserted by this feature; keep normal hit exclusions.
    for i=#entry.list,1,-1 do
        if entry.added[entry.list[i]] then table.remove(entry.list,i) end
    end
    wallFilters[bullet]=nil
end
local function clearBulletWalls()
    for bullet in pairs(wallFilters) do restoreBulletWalls(bullet) end
end
local function updateBulletWalls(bullet)
    if not alive or not S.Wallbang or bullet.player~=LP then
        restoreBulletWalls(bullet)
        return
    end
    if type(bullet.igList)~='table' then return end
    local entry=wallFilters[bullet]
    if entry and entry.list~=bullet.igList then restoreBulletWalls(bullet); entry=nil end
    if not entry then
        entry={list=bullet.igList,added={}}
        wallFilters[bullet]=entry
    end
    for _,name in ipairs({'Map','World','Terrain'}) do
        local root=workspace:FindFirstChild(name)
        if root and not table.find(entry.list,root) then
            entry.list[#entry.list+1]=root
            entry.added[root]=true
        end
    end
end
local localModules=clientScript.Parent:FindFirstChild('Modules')
local other=localModules and localModules:FindFirstChild('Other')
local bulletScript=other and other:FindFirstChild('Bullet')
if bulletScript then
    local success,bulletModule=pcall(require,bulletScript)
    if success and type(bulletModule)=='table' and type(bulletModule.Update)=='function' then
        local original=bulletModule.Update
        local wrapper=function(bullet,...)
            updateBulletWalls(bullet)
            return original(bullet,...)
        end
        bulletModule.Update=wrapper
        originals[#originals+1]={bulletModule,'Update',original,wrapper}
        if type(bulletModule.End)=='function' then
            local endOriginal=bulletModule.End
            local endWrapper=function(bullet,...)
                local results=table.pack(endOriginal(bullet,...))
                restoreBulletWalls(bullet)
                return table.unpack(results,1,results.n)
            end
            bulletModule.End=endWrapper
            originals[#originals+1]={bulletModule,'End',endOriginal,endWrapper}
        end
        wallbangReady=true
    end
end
-- Suppress only the local intro deadline. The server's boss state is untouched.
-- Leave BossOutroEnds alone so victory/outro behavior remains available.
local introCaptured,introDeadline,introWriting=false,nil,false
local function restoreBossIntro()
    if not introCaptured then return end
    local deadline=introDeadline
    introCaptured=false; introDeadline=nil
    introWriting=true
    workspace:SetAttribute('BossIntroEnds',deadline)
    introWriting=false
end
local function updateBossIntro()
    if not alive or not S.SkipBossIntro then restoreBossIntro(); return end
    if not introCaptured then
        introDeadline=workspace:GetAttribute('BossIntroEnds')
        introCaptured=true
    end
    if workspace:GetAttribute('BossIntroEnds')~=0 then
        introWriting=true
        workspace:SetAttribute('BossIntroEnds',0)
        introWriting=false
    end
end
connections[#connections+1]=workspace:GetAttributeChangedSignal('BossIntroEnds'):Connect(function()
    if introWriting or not alive or not S.SkipBossIntro then return end
    -- Retain each new server deadline, including a server reset to zero.
    introDeadline=workspace:GetAttribute('BossIntroEnds')
    introCaptured=true
    updateBossIntro()
end)
local renderControl
local function applyRendering()
    local success,message=pcall(function() Run:Set3dRenderingEnabled(not S.Disable3D) end)
    if not success then
        S.Disable3D=false
        if renderControl then renderControl:Set(false,true) end
        pcall(function() Run:Set3dRenderingEnabled(true) end)
        if Window and not Window.bDestroyed then
            Window:Notify({Title='3D 渲染切換失敗',Content=tostring(message)})
        end
    end
    if success and S.Disable3D then clearVisualResources() end
    return success
end
--[[
    可還原的客戶端場景清理與明亮早晨。只掃描 Map 與 Lighting，保留角色、互動與任務效果。
    分批工作只在有待處理物件時運作；幀率統計沿用既有渲染回呼。
]]
local _FpsBoost = {}
do
    local MAX_PROPERTIES = 4096
    local MAX_REMOVED = 2048
    local MAX_QUEUE = 512
    local BATCH_SIZE = 64
    local BATCH_SECONDS = 0.001
    local POST_CLASSES = {BloomEffect=true, BlurEffect=true, SunRaysEffect=true, DepthOfFieldEffect=true}
    local COSMETIC_CLASSES = {
        ParticleEmitter=true, Smoke=true, Sparkles=true, Fire=true, Texture=true,
        Decal=true, SurfaceAppearance=true, PointLight=true, SpotLight=true, SurfaceLight=true,
    }
    local LIGHTING_CLASSES = {Atmosphere=true, Sky=true, ColorCorrectionEffect=true}
    local MORNING = {
        ClockTime=9, Brightness=2, GlobalShadows=false, EnvironmentSpecularScale=0,
        Ambient=Color3.fromRGB(180,180,180), OutdoorAmbient=Color3.fromRGB(180,180,180),
        ColorShift_Top=Color3.new(), ColorShift_Bottom=Color3.new(), ExposureCompensation=0.3,
    }
    local PROTECTED_NAMES = {
        ['Checkpoint Doors']=true, RunwayLights=true, Interact=true,
        ['Client Walls']=true, ['Infected Walls']=true, Signs=true, Sign=true,
        Doors=true, Emblems=true, Objectives=true, Checkpoints=true,
    }
    local _bEnabled = false
    local _bStopped = false
    local _bChanging = false
    local _bApplyAgain = false
    local _Generation = 0
    local _Worker
    local _Map
    local _Lighting
    local _NativeMap
    local _LightingScene
    local _Connections = {}
    local _MapConnections = {}
    local _Records = setmetatable({}, {__mode='k'})
    -- 移出場景的外觀物件保留有界引用，供關閉時還原；不複製或銷毀遊戲物件。
    local _Removed = {}
    local _RemovedParents = {}
    local _RemovedCount = 0
    local _PropertyCount = 0
    local _Processed = 0
    local _Failures = 0
    local _bLimited = false
    local _Frames = {}
    local _Queue = {}
    local _Queued = setmetatable({}, {__mode='k'})
    local _Head, _Tail = 1, 0
    local _bRescan = false
    local _LastText
    local _SampleFrames, _SampleSeconds = 0, 0
    local _CurrentFPS
    local _OffWindows = {}
    local _OffMap
    local _BeforeMap
    local _BeforeFPS
    local _AfterFrames, _AfterSeconds = 0, 0
    local _WarmUntil = 0
    local _bRenderDisabled = false

    --[[ 讀取屬性，供 pcall 隔離已移除物件或不支援的屬性。 ]]
    local function _Read(Object, Key) return Object[Key] end

    --[[ 寫入單一外觀屬性或 Parent；不銷毀遊戲物件。 ]]
    local function _Write(Object, Key, Value) Object[Key] = Value end

    --[[ 解除自己持有的連線，並清空容器。 ]]
    local function _Disconnect(List)
        for _, Connection in ipairs(List) do Connection:Disconnect() end
        table.clear(List)
    end

    --[[ 只還原目前仍等於本功能最後寫入值的屬性，保留遊戲後續調整。 ]]
    local function _RestoreObject(Object)
        local Properties = _Records[Object]
        if not Properties then return end
        _Records[Object] = nil
        for Key, Entry in pairs(Properties) do
            _PropertyCount = _PropertyCount - 1
            local bRead, Current = pcall(_Read, Object, Key)
            if bRead and Current == Entry.Written then pcall(_Write, Object, Key, Entry.Before) end
        end
    end

    --[[
        釋放移出記錄；只在物件仍未掛回且原父節點仍在場景時還原。
        @param Object 要交還的外觀物件。
        @param bRestore true 表示還原，false 用於串流移出或原場景被替換。
    ]]
    local function _ReleaseRemoved(Object, bRestore)
        local Entry = _Removed[Object]
        if not Entry then return end
        _Removed[Object] = nil
        _RemovedCount = _RemovedCount - 1
        local Siblings = _RemovedParents[Entry.Parent]
        if Siblings then
            Siblings[Object] = nil
            if next(Siblings) == nil then _RemovedParents[Entry.Parent] = nil end
        end
        if bRestore and Object.Parent == nil and (Entry.Parent == _Lighting
            or Entry.Parent:IsDescendantOf(workspace)) then
            pcall(_Write, Object, 'Parent', Entry.Parent)
        end
    end

    --[[
        暫時移除純外觀節點，保留原父節點以支援 Toggle 還原。
        @param Object 已通過用途與保護範圍檢查的外觀物件。
    ]]
    local function _Remove(Object)
        if not _bEnabled or _Removed[Object] or not Object.Parent then return end
        local Parent = Object.Parent
        if Parent == _Lighting then
            -- 遊戲換場景會重新複製同名光效；交還時只保留最新一組。
            for Previous in pairs(_RemovedParents[Parent] or {}) do
                if Previous.Name == Object.Name and Previous.ClassName == Object.ClassName then
                    _ReleaseRemoved(Previous, false)
                end
            end
        end
        if _RemovedCount >= MAX_REMOVED then _bLimited = true; return end
        local Entry = {Parent=Parent, Map=if Parent == _Lighting then nil else _Map}
        _Removed[Object] = Entry
        _RemovedCount = _RemovedCount + 1
        if not _RemovedParents[Parent] then _RemovedParents[Parent] = {} end
        _RemovedParents[Parent][Object] = true
        local Generation = _Generation
        local bWritten = pcall(_Write, Object, 'Parent', nil)
        if Generation ~= _Generation or not _bEnabled then
            if Object.Parent == nil and not _Removed[Object] and (Parent == _Lighting
                or Parent:IsDescendantOf(workspace)) then pcall(_Write, Object, 'Parent', Parent) end
            return
        end
        if not bWritten then _Failures = _Failures + 1; _ReleaseRemoved(Object, true) end
    end

    --[[
        原生 Map.UpdateLighting 會替換整組光效；新場景不還原上一張地圖的天空或光照。
        @return true 表示原生場景已更新，需要重新擷取目前光照原值。
    ]]
    local function _SyncLightingScene()
        if not _NativeMap or _NativeMap.Scene == _LightingScene then return false end
        _LightingScene = _NativeMap.Scene
        for Object, Entry in pairs(_Removed) do
            if Entry.Parent == _Lighting then _ReleaseRemoved(Object, false) end
        end
        for _ in pairs(_Records[_Lighting] or {}) do _PropertyCount = _PropertyCount - 1 end
        _Records[_Lighting] = nil
        return true
    end

    --[[ 記錄原值後才寫入，確保屬性事件中關閉功能也能正確還原。 ]]
    local function _Set(Object, Key, Value)
        if not _bEnabled then return end
        if Object ~= _Lighting and Object.Parent ~= _Lighting
            and (not _Map or not Object:IsDescendantOf(_Map)) then return end
        local Properties = _Records[Object]
        local Existing = Properties and Properties[Key]
        if Existing then
            -- 地圖或遊戲更新光照後，保存最新原值並重新套用早晨；不需要每幀寫入。
            if Object ~= _Lighting then return end
            local bRead, Current = pcall(_Read, Object, Key)
            if not bRead or Current == Value then return end
            Existing.Before = Current
            if not pcall(_Write, Object, Key, Value) then _Failures = _Failures + 1 end
            return
        end
        local bRead, Before = pcall(_Read, Object, Key)
        if not bRead then _Failures = _Failures + 1; return end
        if Before == Value then return end
        if _PropertyCount >= MAX_PROPERTIES then _bLimited = true; return end
        if not Properties then Properties = {}; _Records[Object] = Properties end
        Properties[Key] = {Before=Before, Written=Value}
        _PropertyCount = _PropertyCount + 1
        local Generation = _Generation
        local bWritten = pcall(_Write, Object, Key, Value)
        if Generation ~= _Generation or not _bEnabled then return end
        if not bWritten then
            _Failures = _Failures + 1
            -- A setter may fail after changing the value; release it through the same restore path.
            local bCurrent, Current = pcall(_Read, Object, Key)
            if bCurrent and Current == Value then pcall(_Write, Object, Key, Before) end
            if Generation ~= _Generation or not _bEnabled then return end
            Properties[Key] = nil
            _PropertyCount = _PropertyCount - 1
            if next(Properties) == nil then _Records[Object] = nil end
        end
    end

    --[[ 辨識地圖靜態外觀與背景裝飾；任務、互動及有 Humanoid 的模型保持原樣。 ]]
    local function _Scope(Object)
        if not _Map or _Map.Parent ~= workspace or not Object:IsDescendantOf(_Map) then return false, false end
        local bDecorative = false
        local Ancestor = Object
        while Ancestor and Ancestor ~= _Map do
            if PROTECTED_NAMES[Ancestor.Name] or Ancestor:GetAttribute('FpsBoostPreserve') == true
                or Ancestor:IsA('ProximityPrompt') or Ancestor:IsA('ClickDetector')
                or Ancestor:FindFirstChildOfClass('ProximityPrompt')
                or Ancestor:FindFirstChildOfClass('ClickDetector') then return false, false end
            if Ancestor:IsA('Model') and Ancestor:FindFirstChildOfClass('Humanoid') then return false, false end
            if Ancestor.Name == 'Background' or Ancestor.Name == 'Vegetation'
                or Ancestor.Name == 'ExteriorWallLight' or Ancestor.Name == 'TileCeiling' then bDecorative = true end
            Ancestor = Ancestor.Parent
        end
        return true, bDecorative
    end

    --[[
        分批移出純外觀節點並套用明亮早晨，保留所有實體部件與任務提示。
        @param Object 掃描到的 Map 或 Lighting 節點；不相關節點會直接略過。
    ]]
    local function _Process(Object)
        _Processed = _Processed + 1
        if _SyncLightingScene() or Object == _Lighting then
            for Key, Value in pairs(MORNING) do _Set(_Lighting, Key, Value) end
            if Object == _Lighting then return end
        end
        local Class = Object.ClassName
        if _Lighting and Object.Parent == _Lighting and (POST_CLASSES[Class] or LIGHTING_CLASSES[Class]) then
            local Name = string.lower(Object.Name)
            if Name ~= 'blur' and Name ~= 'b/w' and not Name:find('damage',1,true)
                and not Name:find('fade',1,true) and not Name:find('intro',1,true)
                and not Name:find('mission',1,true)
                and Object:GetAttribute('FpsBoostPreserve') ~= true then _Remove(Object) end
            return
        end
        if not COSMETIC_CLASSES[Class] then return end
        local bScoped, bDecorative = _Scope(Object)
        if not bScoped then return end
        -- 重複鋪設的 Texture 不承載告示；單張 Decal、材質與粒子只移除背景裝飾內的節點。
        if Class == 'Texture' or bDecorative then _Remove(Object) end
    end

    --[[ 取消自己的工作；正在執行的工作透過版本檢查退出，不取消呼叫端。 ]]
    local function _CancelWork()
        _Generation = _Generation + 1
        local Worker = _Worker
        _Worker = nil
        if Worker and Worker ~= coroutine.running() and coroutine.status(Worker) ~= 'dead' then pcall(task.cancel, Worker) end
        table.clear(_Frames); table.clear(_Queue)
        _Queued = setmetatable({}, {__mode='k'})
        _Head, _Tail, _bRescan = 1, 0, false
    end

    --[[ 以深度優先堆疊逐步走訪，不建立整個 Workspace 的 GetDescendants 陣列。 ]]
    local function _NextObject()
        if _Head <= _Tail then
            local Object = _Queue[_Head]
            _Queue[_Head] = nil; _Head = _Head + 1
            _Queued[Object] = nil
            return Object
        end
        _Head, _Tail = 1, 0
        while #_Frames > 0 do
            local Frame = _Frames[#_Frames]
            if not Frame.Children then
                local bRead, Children = pcall(Frame.Object.GetChildren, Frame.Object)
                Frame.Children = if bRead then Children else {}
                if not bRead then _Failures = _Failures + 1 end
                Frame.Index = 0
                return Frame.Object
            end
            Frame.Index = Frame.Index + 1
            local Child = Frame.Children[Frame.Index]
            if Child then _Frames[#_Frames+1] = {Object=Child}
            else _Frames[#_Frames] = nil end
        end
    end

    --[[ 重新排入目前兩個範圍；Lighting 優先，且不重新擷取已持有屬性的原值。 ]]
    local function _Seed()
        if _Map and _Map.Parent == workspace then _Frames[#_Frames+1] = {Object=_Map} end
        if _Lighting then _Frames[#_Frames+1] = {Object=_Lighting} end
    end

    --[[ 每批最多 64 個物件或約 1 ms，之後讓出執行權；沒有待辦工作時結束。 ]]
    local function _Drain(Generation)
        while _bEnabled and Generation == _Generation do
            local Started = os.clock()
            for _=1,BATCH_SIZE do
                if not _bEnabled or Generation ~= _Generation then return end
                local Object = _NextObject()
                if not Object then
                    if _bRescan then _bRescan = false; _Seed()
                    else _Worker = nil; return end
                else
                    local bSuccess = pcall(_Process, Object)
                    if not bSuccess then _Failures = _Failures + 1 end
                end
                if os.clock() - Started >= BATCH_SECONDS then break end
            end
            task.wait()
        end
    end

    --[[ 待辦工作共用單一 coroutine，重複排程不建立第二個工作。 ]]
    local function _Schedule()
        if _bEnabled and not _Worker then _Worker = task.defer(_Drain, _Generation) end
    end

    --[[ 新增物件只排入候選外觀類型；有界佇列溢位時補做一次分批掃描。 ]]
    local function _OnAdded(Object)
        if not _bEnabled or _Queued[Object] then return end
        local Class = Object.ClassName
        if Object ~= _Lighting and not (COSMETIC_CLASSES[Class] or POST_CLASSES[Class] or LIGHTING_CLASSES[Class]) then return end
        if _Removed[Object] and Object.Parent ~= nil then _ReleaseRemoved(Object, false) end
        if _Tail - _Head + 1 >= MAX_QUEUE then _bRescan = true; _Schedule(); return end
        _Tail = _Tail + 1; _Queue[_Tail] = Object; _Queued[Object] = true
        _Schedule()
    end

    --[[ 串流移出、銷毀或移到其他容器時，及時交還原有外觀並釋放記錄。 ]]
    local function _OnRemoving(Object)
        if not _bEnabled or _Removed[Object] then return end
        -- 原父節點被串流移出後不再持有外觀物件，避免保留整個舊區域。
        for Removed in pairs(_RemovedParents[Object] or {}) do _ReleaseRemoved(Removed, false) end
        _RestoreObject(Object)
    end

    --[[
        光照被遊戲改寫時，只排入一次工作；本功能自己的寫入不會重複排程。
        @param Key Lighting 的原生變更屬性名稱。
    ]]
    local function _OnLightingChanged(Key)
        local Wanted = MORNING[Key]
        if _bEnabled and Wanted ~= nil and _Lighting[Key] ~= Wanted then _OnAdded(_Lighting) end
    end

    --[[ 地圖更換時釋放舊連線與外觀，僅重新掃描新地圖和 Lighting。 ]]
    local function _WatchMap(Map)
        if not _bEnabled or Map == _Map then return end
        _CancelWork()
        _Disconnect(_MapConnections)
        local OldMap = _Map
        _Map = Map
        if OldMap then
            for Object, Entry in pairs(_Removed) do
                if Entry.Map == OldMap then _ReleaseRemoved(Object, true) end
            end
            for Object in pairs(_Records) do
                if Object:IsDescendantOf(OldMap) then _RestoreObject(Object) end
            end
        end
        if Map then
            _MapConnections[1] = Map.DescendantAdded:Connect(_OnAdded)
            _MapConnections[2] = Map.DescendantRemoving:Connect(_OnRemoving)
        end
        _Seed(); _Schedule()
    end

    --[[ 只追蹤最上層 Map 的增刪，不監聽角色、子彈與整個 Workspace 的後代事件。 ]]
    local function _OnWorldAdded(Object)
        if _bEnabled and Object.Name == 'Map' then _WatchMap(Object) end
    end

    --[[ 移除目前地圖後停止舊掃描，等待新地圖。 ]]
    local function _OnWorldRemoved(Object)
        if _bEnabled and Object == _Map then _WatchMap(nil) end
    end

    --[[ 關閉時先斷開事件和工作，再還原仍由自己持有的屬性；可重複呼叫。 ]]
    local function _Disable()
        _bEnabled = false
        _CancelWork()
        _Disconnect(_Connections); _Disconnect(_MapConnections)
        for Object in pairs(_Removed) do _ReleaseRemoved(Object, true) end
        table.clear(_Removed); table.clear(_RemovedParents); _RemovedCount = 0
        for Object in pairs(_Records) do _RestoreObject(Object) end
        _Records = setmetatable({}, {__mode='k'})
        _PropertyCount = 0
        _Map, _Lighting, _NativeMap, _LightingScene = nil, nil, nil, nil
        _BeforeMap = nil
        table.clear(_OffWindows)
        _OffMap = if _bStopped then nil else workspace:FindFirstChild('Map')
        _SampleFrames, _SampleSeconds = 0, 0
    end

    --[[ 以近期同地圖的關閉狀態作為參考，避免跨地圖比較幀率。 ]]
    local function _Baseline(Map)
        if Map ~= _OffMap then return nil end
        local Frames, Seconds = 0, 0
        for _, Sample in ipairs(_OffWindows) do Frames = Frames + Sample.Frames; Seconds = Seconds + Sample.Seconds end
        return if Seconds >= 3 then Frames / Seconds else nil
    end

    --[[ 初始化範圍事件；使用官方客戶端 API，任何初始化失敗由 Apply 統一清理。 ]]
    local function _Enable()
        assert(Run:IsClient(), 'FPS Boost 僅支援客戶端')
        _bEnabled = true
        _BeforeMap = workspace:FindFirstChild('Map')
        _BeforeFPS = _Baseline(_BeforeMap)
        _AfterFrames, _AfterSeconds = 0, 0
        _SampleFrames, _SampleSeconds = 0, 0
        _WarmUntil = os.clock() + 3
        _Processed, _Failures, _bLimited = 0, 0, false
        _Lighting = game:GetService('Lighting')
        local MapScript = clientScript and clientScript:FindFirstChild('Map')
        if MapScript then
            local bRead, Module = pcall(require, MapScript)
            if bRead and type(Module) == 'table' then _NativeMap, _LightingScene = Module, Module.Scene end
        end
        _Connections[1] = _Lighting.DescendantAdded:Connect(_OnAdded)
        _Connections[2] = _Lighting.DescendantRemoving:Connect(_OnRemoving)
        _Connections[3] = workspace.ChildAdded:Connect(_OnWorldAdded)
        _Connections[4] = workspace.ChildRemoved:Connect(_OnWorldRemoved)
        _Connections[5] = _Lighting.Changed:Connect(_OnLightingChanged)
        _Map = nil
        _WatchMap(_BeforeMap)
        -- An empty lobby still needs its Lighting pass.
        if not _Map then _Seed(); _Schedule() end
    end

    --[[
        提供實際渲染回呼統計與有界工作狀態；不把離線測試當成 FPS 改善證據。
        @return 可供 UI 與 Debug 序列化的數值和狀態。
    ]]
    function _FpsBoost.GetStats()
        return {
            Enabled=_bEnabled, CurrentFPS=_CurrentFPS, BeforeFPS=_BeforeFPS,
            AfterFPS=if _AfterSeconds > 0 then _AfterFrames/_AfterSeconds else nil,
            AfterSampleSeconds=_AfterSeconds, OwnedProperties=_PropertyCount,
            RemovedInstances=_RemovedCount, RemovedLimit=MAX_REMOVED,
            ProcessedObjects=_Processed, SkippedErrors=_Failures, PropertyLimit=MAX_PROPERTIES,
            LimitReached=_bLimited, Pending=_Worker ~= nil, RenderingDisabled=_bRenderDisabled,
        }
    end

    --[[ 狀態最多每秒更新一次；UI 已卸載或回呼失敗不影響既有渲染工作。 ]]
    local function _Display()
        local Paragraph = _FpsBoost.Paragraph
        if not Paragraph then return end
        local Stats = _FpsBoost.GetStats()
        local Text = if _bEnabled then string.format('已啟用｜移出 %d 個外觀物件｜明亮早晨 09:00%s%s',
            _RemovedCount, if _Worker then '｜分批套用中' else '',
            if _bLimited then '｜已達記錄上限' else '') else '已關閉，外觀已交還遊戲'
        if _bRenderDisabled then Text = Text .. '\n3D 渲染已關閉，暫停 FPS 比較'
        else
            Text = Text .. string.format('\n目前 FPS：%s｜開啟前：%s｜優化後：%s',
                if _CurrentFPS then tostring(math.floor(_CurrentFPS+0.5)) else '等待取樣',
                if _BeforeFPS then tostring(math.floor(_BeforeFPS+0.5)) else '資料不足',
                if Stats.AfterFPS then tostring(math.floor(Stats.AfterFPS+0.5)) else '等待暖機與套用完成')
                .. '\n參考值，請在相同場景與視角比較'
        end
        if _Failures > 0 then Text = Text .. '\n已略過不支援或已移除的物件：' .. tostring(_Failures) end
        if Text == _LastText then return end
        _LastText = Text
        pcall(Paragraph.Set, Paragraph, 'FPS Boost 狀態', Text)
    end

    --[[
        沿用既有每幀回呼，只累計時間與幀數；不在此掃描場景或建立連線。
        @param DeltaTime 實際渲染幀間隔，單位為秒；無效值會略過。
    ]]
    function _FpsBoost.Sample(DeltaTime)
        if _bStopped or not alive or type(DeltaTime) ~= 'number' or DeltaTime ~= DeltaTime
            or DeltaTime <= 0 or DeltaTime >= math.huge then return end
        if S.Disable3D then
            if not _bRenderDisabled then
                _bRenderDisabled = true; _CurrentFPS, _BeforeFPS = nil, nil
                _AfterFrames, _AfterSeconds = 0, 0
                _SampleFrames, _SampleSeconds = 0, 0
                table.clear(_OffWindows); _Display()
            end
            return
        end
        if _bRenderDisabled then _bRenderDisabled = false; _WarmUntil = os.clock() + 3 end
        _SampleFrames = _SampleFrames + 1
        _SampleSeconds = _SampleSeconds + DeltaTime
        if _SampleSeconds < 1 then return end
        local Frames, Seconds = _SampleFrames, _SampleSeconds
        _SampleFrames, _SampleSeconds = 0, 0
        _CurrentFPS = Frames / Seconds
        if _bEnabled and _NativeMap and _NativeMap.Scene ~= _LightingScene then _OnAdded(_Lighting) end
        local Map = workspace:FindFirstChild('Map')
        if not _bEnabled then
            if Map ~= _OffMap then
                table.clear(_OffWindows); _OffMap = Map
                _BeforeFPS = nil; _AfterFrames, _AfterSeconds = 0, 0
            end
            _OffWindows[#_OffWindows+1] = {Frames=Frames, Seconds=Seconds}
            if #_OffWindows > 5 then table.remove(_OffWindows,1) end
        else
            if Map ~= _BeforeMap then
                _BeforeMap, _BeforeFPS = Map, nil
                _AfterFrames, _AfterSeconds = 0, 0; _WarmUntil = os.clock() + 3
            end
            if not _Worker and os.clock() >= _WarmUntil then
                _AfterFrames = _AfterFrames + Frames; _AfterSeconds = _AfterSeconds + Seconds
            end
        end
        _Display()
    end

    --[[ 套用 Toggle 或載入設定，序列化重入切換，失敗時只停用 FPS Boost。 ]]
    function _FpsBoost.Apply()
        if _bChanging then _bApplyAgain = true; return end
        _bChanging = true
        repeat
            _bApplyAgain = false
            local bWanted = not _bStopped and alive and S.bFpsBoost == true
            if bWanted ~= _bEnabled then
                if bWanted then
                    local bSuccess, Message = pcall(_Enable)
                    if not bSuccess then
                        S.bFpsBoost = false; _Disable()
                        local Control = Window and Window.Flags and Window.Flags.TWR_bFpsBoost
                        if Control then pcall(Control.Set, Control, false, true) end
                        if Window and not Window.bDestroyed then
                            pcall(Window.Notify, Window, {Title='FPS Boost 已停止', Content=tostring(Message)})
                        end
                    end
                else _Disable() end
            end
        until not _bApplyAgain
        _bChanging = false
        _Display()
    end

    --[[ 卸載或部分初始化失敗時停止工作、還原外觀並釋放 UI 引用。 ]]
    function _FpsBoost.Stop()
        _bStopped = true
        S.bFpsBoost = false
        _FpsBoost.Apply()
        _FpsBoost.Paragraph = nil
        _LastText = nil
        _BeforeMap, _OffMap, _BeforeFPS, _CurrentFPS = nil, nil, nil, nil
        _SampleFrames, _SampleSeconds, _AfterFrames, _AfterSeconds = 0, 0, 0, 0
        table.clear(_OffWindows)
    end
end


local function collectDebug()
    local success,file=pcall(Client.GetPlayerFile)
    if not success or type(file)~='table' then file={} end
    local stats=file.WeaponModule and file.WeaponModule.Stats or {}
    local row=inventory and inventory[file.Equipped]
    local sequences={}
    for key,value in pairs(file.SequenceWhole or {}) do
        if value then sequences[#sequences+1]=tostring(key) end
    end
    table.sort(sequences)
    local settings={}
    for key,value in pairs(S) do settings[key]=value end
    local clipboard=Env.setclipboard or setclipboard or Env.toclipboard or toclipboard
    local visualCount=0
    for _ in pairs(ownedResources) do visualCount=visualCount+1 end
    return {
        Build='TWR-admin-guard-1',PlaceId=game.PlaceId,
        AdminGuard={Enabled=S.AdminGuard,GroupId=2838077,
            Checked=adminContext and adminContext.Checked or 0,
            QueryFailures=adminContext and adminContext.Failures or 0,
            LastError=adminContext and adminContext.LastError,
            Status=adminContext and adminContext.Status,
            Detected=adminContext and adminContext.Detected},
        Optimization={TargetScans=optimization.Scans,TargetCacheHits=optimization.CacheHits,
            SuppressedExtraEffects=optimization.SuppressedFX,SuppressedExtraHUD=optimization.SuppressedHUD,
            RemovedInstances=optimization.RemovedInstances,LiveVisualInstances=visualCount,CacheSeconds=.05,
            ESPWhile3DDisabled=false},
        FpsBoost=_FpsBoost.GetStats(),
        Burst={Enabled=S.FastBurst,ExtraShots=S.ExtraShots,
            CoreAvailable=nativeFireCore~=nil,CoreSource=burstResolveStatus,
            NormalProjectiles=burstDiag.Base,AdditionalCalls=burstDiag.Calls,
            AdditionalLocalProjectiles=burstDiag.Projectiles,Skipped=burstDiag.Skipped,
            LastReason=burstDiag.Reason,WeaponSummary=burstDiag.Weapon,
            Queued=burstQueued,Running=burstRunning},
        Weapon={Name=type(row)=='table' and row.Name or file.EquipName,
            Slot=file.Equipped,WeaponType=stats.WeaponType,Type=stats.Type,
            BoltAction=stats.BoltAction,RPM=stats.RPM,Rechambered=file.Rechambered,
            Mag=type(row)=='table' and row.Mag,Pool=type(row)=='table' and row.Pool,
            ActiveAnimations=sequences,LiveInventory=inventory~=nil},
        Capabilities={Clipboard=type(clipboard)=='function',GetGC=type(getgc)=='function',
            GetFenv=type(getfenv)=='function',RateCheck=rateCheckReady,
            Wallbang=wallbangReady,AutoAttack=autoAttackReady},
        Settings=settings,
        Note='Local projectile counts do not confirm server-accepted damage.'
    }
end
local function copyDebug()
    local success,report=pcall(function()
        return game:GetService('HttpService'):JSONEncode(collectDebug())
    end)
    if not success then
        Window:Notify({Title='Debug 匯出失敗',Content=tostring(report)})
        return
    end
    local clipboard=Env.setclipboard or setclipboard or Env.toclipboard or toclipboard
    if type(clipboard)=='function' then
        local copied,message=pcall(clipboard,report)
        if copied then
            Window:Notify({Title='已複製 Debug 資訊',Content='可直接貼到對話中，包含連射計數、武器、動畫與設定。'})
            return
        end
    end
    warn('[TWR Debug] '..report)
    Window:Notify({Title='無法寫入剪貼簿',Content='Debug 已輸出至執行器主控台，可從主控台複製。'})
end
--[[
    取得正在回合內存活的角色根部，避免移動大廳角色或重生中的角色。
    @return 可移動的根部，未符合回合與存活條件時為 nil。
]]
local function _GetLiveRoot(): BasePart?
    local GameStuff = RS:FindFirstChild('Game Stuff')
    local Stage = GameStuff and GameStuff:FindFirstChild('StageName')
    local TempStats = LP:FindFirstChild('TempStats')
    local Spawned = TempStats and TempStats:FindFirstChild('Spawned')
    local Character = LP.Character
    local Humanoid = Character and Character:FindFirstChildOfClass('Humanoid')
    local Root = Character and Character:FindFirstChild('HumanoidRootPart')
    if Stage and Stage.Value == 'Game' and Spawned and Spawned.Value
        and Humanoid and Humanoid.Health > 0 and Root and Root:IsA('BasePart')
        and not Root.Anchored then
        return Root
    end
    return nil
end

--[[ 交接角色移動前解除活動固定位置；控制器建立後才會設定。 ]]
local _ReleaseActivityHold

--[[
    最後防守區上空定位的移動優先權判斷，由移動控制器初始化；nil 表示控制器尚未就緒。
    禮物與聖誕老人功能藉此讓出控制，不依賴未查證的重生點場景路徑。
]]
local _IsFinalAreaHoldRequested

--[[ 活動固定位置的共用優先權判斷，讓禮物拾取避開 Elf King 與最後防守的定位。 ]]
local _IsActivityHoldRequested

--[[
    聖誕任務禮物的拾取控制器。快照確認目標位於 Ignore.Presents，
    並由 RE 的 PresentTaken / {Present, By} 回報結果。
    目標無 ProximityPrompt 且 CanTouch=false，未找到直接領取的客戶端協定。
]]
local _PresentCollector = {}
do
    local _Attempt
    local _RetryAt = setmetatable({}, { __mode = 'k' })
    local _Elapsed = 0
    local _ReadyAt = 0
    local _Collected = 0
    local _Status = '已關閉'
    local _LastResult = '等待拾取'


    --[[
        結束本次嘗試，角色仍位於本功能的落點附近時恢復原位置與速度。
        重生、換地圖或其他功能已移走角色時，放棄舊位置。
    ]]
    local function _FinishAttempt()
        local Attempt = _Attempt
        _Attempt = nil
        if not Attempt or not Attempt.Origin then return end
        local Root = _GetLiveRoot()
        if Root ~= Attempt.Root or workspace:FindFirstChild('Map') ~= Attempt.Map
            or (Root.Position - Attempt.Destination).Magnitude > 6 then return end
        Root.CFrame = Attempt.Origin
        Root.AssemblyLinearVelocity = Attempt.LinearVelocity
        Root.AssemblyAngularVelocity = Attempt.AngularVelocity
    end

    --[[
        結束暫時的拾取移動，讓手動區域傳送優先控制角色。
        活動固定定位期間保留位置；實際區域位移仍由移動呼叫端解除懸浮。
        @param Seconds 暫停自動尋找下一份禮物的秒數。
    ]]
    function _PresentCollector.Pause(Seconds: number)
        if _ReleaseActivityHold and not (_IsActivityHoldRequested and _IsActivityHoldRequested()) then
            _ReleaseActivityHold(true)
        end
        _FinishAttempt()
        _ReadyAt = math.max(_ReadyAt, os.clock() + Seconds)
    end

    --[[
        讓其他移動功能避開目前尚未結束的拾取與位置還原。
        @return true 表示目前有尚未完成的禮物拾取。
    ]]
    function _PresentCollector.IsBusy()
        return _Attempt ~= nil
    end

    --[[ 同步開關並取消尚未完成的移動；可重複呼叫。 ]]
    function _PresentCollector.Apply()
        local bRestored, RestoreError = pcall(_FinishAttempt)
        if not bRestored then _LastResult = '還原位置失敗：' .. tostring(RestoreError) end
        _Status = if S.bAutoPresents then '等待活動禮物' else '已關閉'
        _ReadyAt = 0
    end

    --[[
        只接受快照中已確認的伺服器拾取回報，不將物件消失視為本機拾取成功。
        @param Action 伺服器訊息名稱。
        @param Payload PresentTaken 的禮物實例及拾取玩家。
    ]]
    local function _OnPresentTaken(Action, Payload)
        if not alive or Action ~= 'PresentTaken' or type(Payload) ~= 'table'
            or not _Attempt or _Attempt.bResolved or Payload.Present ~= _Attempt.Target then return end
        _Attempt.bResolved = true
        if Payload.By == LP then
            _Collected = _Collected + 1
            _LastResult = '伺服器已確認由你拾取'
        else
            _LastResult = '禮物已由其他玩家拾取'
        end
    end

    --[[
        訂閱原生拾取結果，由入口統一解除連線。
    ]]
    function _PresentCollector.Bind()
        local Remote = RS:FindFirstChild('RE')
        if Remote and Remote:IsA('RemoteEvent') then
            table.insert(connections, Remote.OnClientEvent:Connect(_OnPresentTaken))
        end
    end

    --[[
        推進一個拾取步驟；每次僅處理一份禮物，逾時目標暫緩重試。
        活動固定定位期間取消已持有的拾取，並暫停選取新禮物。
    ]]
    local function _Step()
        if _IsActivityHoldRequested and _IsActivityHoldRequested() then
            _FinishAttempt()
            _Status = '活動固定定位期間暫停拾取，保持設定位置'
            return
        end
        local Now = os.clock()
        local Root = _GetLiveRoot()
        local Ignore = workspace:FindFirstChild('Ignore')
        local Folder = Ignore and Ignore:FindFirstChild('Presents')
        if not Root or not Folder then
            _FinishAttempt()
            _Status = if Root then '等待活動禮物資料夾' else '等待進入回合並存活'
            return
        end
        if _Attempt then
            if Root ~= _Attempt.Root or Folder ~= _Attempt.Folder
                or workspace:FindFirstChild('Map') ~= _Attempt.Map then
                _FinishAttempt()
                return
            end
            local bGone = _Attempt.Target.Parent ~= Folder or not _Attempt.Target.PrimaryPart
            if bGone then _Attempt.GoneAt = _Attempt.GoneAt or Now end
            if _Attempt.bResolved or (bGone and Now - _Attempt.GoneAt >= 0.2) then
                if not _Attempt.bResolved then _LastResult = '目標已消失，未收到拾取者確認' end
                _FinishAttempt()
                _ReadyAt = Now + 0.15
                _Status = '等待下一份活動禮物'
            elseif Now >= _Attempt.Deadline then
                _RetryAt[_Attempt.Target] = Now + 10
                _LastResult = '拾取逾時，10 秒後重試此禮物'
                _FinishAttempt()
                _ReadyAt = Now + 0.15
                _Status = '等待下一份活動禮物'
            end
            return
        end
        if Now < _ReadyAt then return end
        local Target, Box
        local Nearest = math.huge
        for _, Present in ipairs(Folder:GetChildren()) do
            if Present:IsA('Model') and Present.Name == 'ChristmasGift'
                and (_RetryAt[Present] or 0) <= Now then
                local Part = Present.PrimaryPart
                if Part and Part:IsA('BasePart') then
                    local Distance = (Part.Position - Root.Position).Magnitude
                    if Distance < Nearest then Target, Box, Nearest = Present, Part, Distance end
                end
            end
        end
        if not Target then
            _Status = '等待可拾取的活動禮物'
            return
        end
        if _ReleaseActivityHold then
            _ReleaseActivityHold(true)
            Root = _GetLiveRoot()
            if not Root or Target.Parent ~= Folder or Target.PrimaryPart ~= Box then return end
            Nearest = (Box.Position-Root.Position).Magnitude
        end
        _Attempt = {
            Target = Target, Root = Root, Folder = Folder, Map = workspace:FindFirstChild('Map'),
            Deadline = Now + 2, bResolved = false,
        }
        if Nearest > 2.5 then
            local Destination = Box.Position + Vector3.new(0, 1.5, 1.5)
            _Attempt.Origin = Root.CFrame
            _Attempt.Destination = Destination
            _Attempt.LinearVelocity = Root.AssemblyLinearVelocity
            _Attempt.AngularVelocity = Root.AssemblyAngularVelocity
            Root.CFrame = CFrame.new(Destination) * Root.CFrame.Rotation
            Root.AssemblyLinearVelocity = Vector3.zero
            Root.AssemblyAngularVelocity = Vector3.zero
            _Status = '已 TP 到禮物旁，等待伺服器拾取'
        else
            _Status = '已在禮物旁，等待伺服器拾取'
        end
    end

    --[[
        以固定頻率處理拾取與狀態顯示；呼叫端使用既有 Heartbeat 排程。
        @param DeltaTime 距離上一幀的秒數。
    ]]
    function _PresentCollector.Update(DeltaTime: number)
        _Elapsed = _Elapsed + DeltaTime
        if _Elapsed < 0.1 then return end
        _Elapsed = 0
        if alive and S.bAutoPresents then
            local bSuccess, StepError = pcall(_Step)
            if not bSuccess then
                S.bAutoPresents = false
                _LastResult = tostring(StepError)
                _PresentCollector.Apply()
                local Control = Window and Window.Flags.TWR_bAutoPresents
                if Control then Control:Set(false, true) end
                if Window and not Window.bDestroyed then
                    Window:Notify({Title='自動拾取已停止', Content=_LastResult})
                end
            end
        end
        if _PresentCollector.Paragraph then
            _PresentCollector.Paragraph:Set('聖誕禮物拾取狀態',
                string.format('%s\n已確認拾取：%d\n%s', _Status, _Collected, _LastResult))
        end
    end

    --[[
        卸載或初始化失敗時釋放本次移動；連線由入口統一清理。
    ]]
    function _PresentCollector.Stop()
        S.bAutoPresents = false
        _PresentCollector.Apply()
        _RetryAt = setmetatable({}, { __mode = 'k' })
        _PresentCollector.Paragraph = nil
    end
end


--[[
    等號鍵的游標控制。首次按鍵前由遊戲決定模式，卸載時交還控制。
]]
local _MouseLock = {}
do
    local UserInputService = game:GetService('UserInputService')
    local GuiService = game:GetService('GuiService')
    local RENDER_NAME = 'TWR_MouseLock_' .. tostring(LP.UserId)
    local _Mode: Enum.MouseBehavior? = nil
    local _Previous: Enum.MouseBehavior? = nil
    local _Applied: Enum.MouseBehavior? = nil
    local _bWriting = false
    local _bFocused = true

    --[[
        只還原本功能最後寫入且仍然生效的滑鼠模式。
    ]]
    local function _Restore()
        _bWriting = true
        if _Previous and UserInputService.MouseBehavior == _Applied then
            UserInputService.MouseBehavior = _Previous
        end
        _Previous, _Applied = nil, nil
        _bWriting = false
    end

    --[[
        維持選取的模式；文字輸入、Esc 選單與視窗失焦期間交還游標。
    ]]
    local function _Update()
        if _bWriting or not alive or not _Mode then return end
        if not _bFocused or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then
            _Restore()
            return
        end
        local Current = UserInputService.MouseBehavior
        if Current ~= _Mode then
            _Previous = _Previous or Current
            _bWriting = true
            UserInputService.MouseBehavior = _Mode
            _Applied = _Mode
            _bWriting = false
        end
    end

    --[[
        切換自由移動與中央鎖定，略過介面已處理的輸入。
        @param Input 本次按下的按鍵。
        @param bProcessed 是否已由介面處理。
    ]]
    local function _OnInput(Input: InputObject, bProcessed: boolean)
        if not alive or bProcessed or Input.KeyCode ~= Enum.KeyCode.Equals
            or not _bFocused or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then return end
        local Current = _Mode or UserInputService.MouseBehavior
        _Mode = if Current == Enum.MouseBehavior.LockCenter
            then Enum.MouseBehavior.Default else Enum.MouseBehavior.LockCenter
        _Update()
    end

    --[[
        視窗失焦時暫停滑鼠接管。
    ]]
    local function _OnFocusReleased()
        _bFocused = false
        _Restore()
    end

    --[[
        視窗重新取得焦點時套用先前選擇。
    ]]
    local function _OnFocused()
        _bFocused = true
        _Update()
    end

    --[[
        安裝按鍵與屬性監聽，並在遊戲的相機更新之後套用模式。
    ]]
    function _MouseLock.Bind()
        table.insert(connections, UserInputService.InputBegan:Connect(_OnInput))
        table.insert(connections, UserInputService.WindowFocusReleased:Connect(_OnFocusReleased))
        table.insert(connections, UserInputService.WindowFocused:Connect(_OnFocused))
        table.insert(connections, UserInputService:GetPropertyChangedSignal('MouseBehavior'):Connect(_Update))
        Run:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Last.Value + 1, _Update)
    end

    --[[
        解除本實例的畫面綁定並還原滑鼠模式，可重複呼叫。
    ]]
    function _MouseLock.Stop()
        _Mode = nil
        Run:UnbindFromRenderStep(RENDER_NAME)
        _Restore()
    end
end


--[[
    依任務的 Line 或 Door 定位入口與出口，並以伺服器 Step 確認階段推進。
    快照沒有伺服器端過關程式，Bounds 僅作為候選抵達區域，實際條件由伺服器判定。
]]
local _RegionTravel = {}
do
    --[[
        來自提供的快照 ReplicatedStorage.Modules.Modes.SaveChristmas.Steps。
        區域輪詢直接讀取此版本的階段設定，避免 Executor 的 require 在轉場時阻塞。
        場景位置仍取自即時的 Line、Door.Bounds 與 MissionSleigh。
    ]]
    local MISSION_STEPS = {
        {Line={'Factory Front Entrance',15}, Objective='GO TO ENTRANCE'},
        {Time=60, Objective='REARM AT ARMORY'},
        {Door='Maze1', Time=60, Objective='ENTER THE MAZE'},
        {Door='BossFight', Objective='FIND THE WAY OUT'},
        {Boss='Elf King', Objective='KILL THE ELF KING'},
        {Door='Maze2', Time=60, Objective='ENTER THE MAZE'},
        {Door='PreDocking', Objective='FIND THE WAY OUT'},
        {Time=60, Objective='REARM AND HEAL'},
        {Door='Exfil', Time=60, Objective='GET TO THE RUNWAY'},
        {Objective='HOLD OUT FOR THE SLEIGH'},
        {ToSleigh=true, Objective='GET ON THE SLEIGH'},
    }

    --[[
        快照中的出口座標用於預載入，其他出口的傳送位置取自即時物件。
        來源為 Ignore.Walls.Factory Front Entrance 與 Map.Checkpoint Doors 的 Bounds。
    ]]
    local STREAM_POINTS = {
        Maze1=Vector3.new(325.357697,12.0483437,204.043289),
        BossFight=Vector3.new(6647,51.75,34.9998779),
        Maze2=Vector3.new(4343,35.3700409,189.098129),
        PreDocking=Vector3.new(6717,51.75,1895),
        Exfil=Vector3.new(4379.2002,35.369915,10.5999317),
    }
    --[[
        快照中 Factory Front Entrance 的實際邊界資料。
        第一階段入口標記尚未出現時，仍能依此邊界傳送並等待伺服器確認。
    ]]
    local SNAPSHOT_ENTRANCE = {
        Name='Factory Front Entrance',
        Frame=CFrame.new(226.477722,61,131.449829,
            -0.438346624,0,-0.898806036,
            0,1,0,
            0.898806036,0,-0.438346624),
        Size=Vector3.new(98.5841064,394,8),
    }

    --[[
        提供的快照 Map.Checkpoint Doors.Maze1.Bounds；只用於第一個迷宮入口未出現時的定位。
    ]]
    local FIRST_MAZE_ENTRANCE = {
        Name='Maze1',
        Frame=CFrame.new(325.357697,12.0483437,204.043289,
            0.439169705,0,0.898404121,0,1,0,-0.898404121,0,0.439169705),
        Size=Vector3.new(19.4012413,11.5000076,1.20003295),
    }

    --[[
        快照 Map.Checkpoint Doors.Exfil.Bounds；只在跑道入口物件缺失時提供定位資料。
    ]]
    local RUNWAY_ENTRANCE = {
        Name='Exfil',
        Frame=CFrame.new(4379.2002,35.369915,10.5999317,
            -1.1920929e-07,0,1.00000012,0,1,0,-1.00000012,0,-1.1920929e-07),
        Size=Vector3.new(19.3999977,11.5000076,1.20003295),
    }

    --[[ 補給區與下一個出口的階段對應；沿用快照中的 Steps，不改寫伺服器階段。 ]]
    local REST_EXITS = {[2]=3, [8]=9}
    local REST_PREPARE_SECONDS = 5
    -- 快照的 Door.Draw 以 Opens 起算 2.5 秒捲門動畫。
    local DOOR_OPEN_SECONDS = 2.5
    local _StreamRequest
    local _SleighCache
    local _NextBoardAt = 0
    local _HeartbeatConnection
    local _Pending
    local _Observed
    local _LastRoute
    local _NextAt = 0
    local _Elapsed = 0
    local _Generation = 0
    --[[ 只持有本控制器的更新工作；模組載入可 yield，不能用永久布林鎖。 ]]
    local _UpdateRequest
    -- 2026-12-23：沿用既有 task.defer/cancel；取消可能失敗，另以世代與情境拒絕舊結果。
    -- https://create.roblox.com/docs/reference/engine/libraries/task
    -- https://create.roblox.com/docs/reference/engine/classes/ModuleScript
    local UPDATE_TIMEOUT_SECONDS = 3
    local RETRY_SECONDS = 0.75
    local _LastStatus

    --[[
        只在狀態改變時更新介面，避免自動輪詢反覆彈出通知。
        @param Message 區域傳送的目前狀態。
    ]]
    local function _SetStatus(Message: string)
        if Message == _LastStatus then return end
        _LastStatus = Message
        if _RegionTravel.Paragraph then
            pcall(_RegionTravel.Paragraph.Set, _RegionTravel.Paragraph, '自動區域傳送狀態', Message)
        end
    end

    --[[
        取消本功能持有的預載入工作，讓關閉開關、轉場與卸載都能釋放等待。
    ]]
    local function _CancelStream()
        local Request = _StreamRequest
        _StreamRequest = nil
        if Request and Request.Thread and coroutine.status(Request.Thread) ~= 'dead' then
            pcall(task.cancel, Request.Thread)
        end
    end

    --[[
        在獨立工作中送出有時限的原生場景預載入請求。
        @param Request 本次請求的座標、時限與結果欄位。
    ]]
    local function _LoadArea(Request)
        local bSuccess, RequestError = pcall(LP.RequestStreamAroundAsync, LP, Request.Position, 2)
        if _StreamRequest ~= Request then return end
        Request.bDone = true
        Request.RetryAt = os.clock() + 3
        if not bSuccess then Request.Error = tostring(RequestError) end
    end

    --[[
        請求指定區域，並由獨立輪詢確認物件是否已出現；不阻塞區域更新。
        @param Position 即時目標座標，或物件缺失時從快照取得的載入提示座標。
        @param bMissing true 表示位置物件仍未出現，完成請求後仍會等待或重試。
        @param bReady true 表示即時位置物件已載入，不再等待不必要的預載入請求。
        @return true 表示可以繼續處理目標，false 表示正在等待必要的預載入。
    ]]
    local function _EnsureStream(Position: Vector3, bMissing: boolean, bReady: boolean?): boolean
        if bReady then _CancelStream(); return true end
        if not workspace.StreamingEnabled then return true end
        if type(LP.RequestStreamAroundAsync) ~= 'function' then
            _SetStatus('目前無法請求場景預載入，等待入口物件出現')
            return not bMissing
        end
        local Now = os.clock()
        if _StreamRequest and (_StreamRequest.Position - Position).Magnitude > 1 then _CancelStream() end
        local Request = _StreamRequest
        if Request and not Request.bDone and Now - Request.StartedAt >= 3 then
            _CancelStream()
            Request.Thread = nil
            Request.bDone = true
            Request.Error = '場景預載入請求逾時'
            Request.RetryAt = Now + 3
            _StreamRequest = Request
        end
        if Request and Request.bDone then
            if Request.Error and not Request.bReported then
                Request.bReported = true
                if Window and not Window.bDestroyed then
                    Window:Notify({Title='場景預載入請求失敗', Content=Request.Error})
                end
            end
            if not bMissing then return true end
            if Now < Request.RetryAt then
                _SetStatus(if Request.Error then Request.Error .. '，稍後重試'
                    else '已請求預載入，等待入口物件出現')
                return false
            end
            _CancelStream()
            Request = nil
        end
        if not Request then
            Request = {Position=Position, StartedAt=Now, bDone=false}
            _StreamRequest = Request
            Request.Thread = task.defer(_LoadArea, Request)
        end
        _SetStatus('正在請求入口附近的場景預載入')
        return false
    end


    --[[
        檢查伺服器安排的區域切換是否尚未結束。
        @return true 表示轉場進行中，false 表示目前沒有等待中的轉場。
    ]]
    local function _IsTransitioning(): boolean
        local SwapAt = workspace:GetAttribute('CheckpointSwap')
        return type(SwapAt) == 'number' and SwapAt > workspace:GetServerTimeNow()
    end

    --[[
        使用伺服器公布的 Mode 與 Step 取得已查證的任務階段設定。
        @param Step 目前任務階段。
        @return 階段設定，模式或階段不符時為 nil。
        @return 等待原因，成功時為 nil。
    ]]
    local function _ReadStep(Step)
        if workspace:GetAttribute('Mode') ~= 'SaveChristmas' then
            return nil, '等待 SAVE CHRISTMAS 任務'
        end
        if type(Step) ~= 'number' or Step % 1 ~= 0 then
            return nil, '等待有效的任務階段'
        end
        local Current = MISSION_STEPS[Step]
        if not Current then return nil, '尚未支援的任務階段：' .. tostring(Step) end
        return Current, nil
    end

    --[[
        從已確認的場景路徑取得本階段的位置目標。
        @param Current 原生任務階段設定。
        @param Map 目前載入的地圖。
        @return 入口標記或出口邊界，尚未載入時為 nil。
        @return true 表示 Line 入口，false 表示 Door 出口。
        @return 目前應等待的條件，取得位置時為 nil。
    ]]
    local function _FindTarget(Current, Map)
        if Current.Boss then return nil, false, '等待擊敗 ' .. tostring(Current.Boss) end
        if type(Current.Door) == 'string' and Current.Door ~= '' then
            local Doors = Map:FindFirstChild('Checkpoint Doors')
            local Door = Doors and Doors:FindFirstChild(Current.Door)
            local Bounds = Door and Door:FindFirstChild('Bounds')
            if Bounds and Bounds:IsA('BasePart') then return Bounds, false, nil end
            return nil, false, '等待出口載入：' .. Current.Door
        end
        if type(Current.Line) == 'table' and type(Current.Line[1]) == 'string' then
            local Ignore = workspace:FindFirstChild('Ignore')
            local Walls = Ignore and Ignore:FindFirstChild('Walls')
            local Line = Walls and Walls:FindFirstChild(Current.Line[1])
            if Line and Line:IsA('BasePart') then return Line, true, nil end
            return nil, true, '等待入口標記載入：' .. Current.Line[1]
        end
        if Current.Time then return nil, false, '等待倒數或補給階段完成：' .. tostring(Current.Objective) end
        return nil, false, '等待任務條件：' .. tostring(Current.Objective or '目前沒有可辨識的位置目標')
    end

    --[[
        將角色移至本次目標，並停止原有慣性。
        @param Root 正在回合內存活的角色根部。
        @param Destination 要抵達的位置與朝向。
    ]]
    local function _Move(Root: BasePart, Destination: CFrame)
        if _ReleaseActivityHold then _ReleaseActivityHold(false) end
        Root.CFrame = Destination
        Root.AssemblyLinearVelocity = Vector3.zero
        Root.AssemblyAngularVelocity = Vector3.zero
    end

    --[[
        讀取補給階段的伺服器倒數；缺少有效時間時不猜測補給已完成。
        來源為快照 UI 的 StepEnds 減 GetServerTimeNow 計時方式。
        @param Step 目前伺服器任務階段。
        @return 補給剩餘秒數；小於等於零表示倒數已結束，非補給區或資料缺失時為 nil。
    ]]
    local function _RestRemaining(Step)
        if not REST_EXITS[Step] then return nil end
        local Ends = workspace:GetAttribute('StepEnds')
        if type(Ends) ~= 'number' or Ends ~= Ends or math.abs(Ends) == math.huge then return nil end
        return Ends-workspace:GetServerTimeNow()
    end

    --[[
        依實際捲門屬性等待開門完成，避免把角色反覆送進仍關閉的門片。
        @param Target 已載入的出口 Bounds；nil 表示無法確認開門狀態。
        @return true 表示門已完成開啟；false 表示門仍關閉、開啟中或尚未載入。
    ]]
    local function _IsDoorReady(Target)
        local Door = Target and Target.Parent
        local Opens = Door and Door:GetAttribute('Opens')
        return type(Opens) == 'number' and Opens == Opens and math.abs(Opens) ~= math.huge
            and workspace:GetServerTimeNow() >= Opens+DOOR_OPEN_SECONDS
    end

    --[[
        開始一次位置觸發嘗試。先停留入口附近或出口邊界內，再跨到另一側。
        @param Root 目前存活的角色根部。
        @param Map 目前載入的地圖。
        @param Step 目前任務階段。
        @param Target 已辨識的位置標記；第一階段入口缺失時為 nil，改用快照邊界。
        @param bLine 是否為 Line 入口。
        @param Snapshot 已查證但尚未載入的入口資料；省略時只有 Line 可用入口快照。
        使用範例：
        ```lua
        -- 前提：Root、Map 為目前角色與地圖，Bounds 為已開啟的 Maze1 出口。
        _Begin(Root, Map, 3, Bounds, false)
        -- 出口尚未載入時，僅指定已查證的入口快照作為替代。
        _Begin(Root, Map, 3, nil, false, FIRST_MAZE_ENTRANCE)
        ```
    ]]
    local function _Begin(Root, Map, Step, Target: BasePart?, bLine: boolean, Snapshot)
        _PresentCollector.Pause(0.5)
        Root = _GetLiveRoot()
        if not Root or not alive or not S.bAutoRegions then return end
        if not Target and not bLine and not Snapshot then return end
        if Target and not Target:IsDescendantOf(workspace) then return end
        Snapshot = Snapshot or SNAPSHOT_ENTRANCE
        local Frame = if Target then Target.CFrame else Snapshot.Frame
        local Size = if Target then Target.Size else Snapshot.Size
        local Label = if Target then Target.Parent.Name .. '／' .. Target.Name else Snapshot.Name
        local RouteKey = Target or Snapshot.Name
        local LocalPosition = Frame:PointToObjectSpace(Root.Position)
        local Direction = if LocalPosition.Z <= 0 then 1 else -1
        if _LastRoute and _LastRoute.Root == Root and _LastRoute.Map == Map
            and _LastRoute.Step == Step and _LastRoute.Target == RouteKey then
            Direction = _LastRoute.Direction
        end
        _LastRoute = {Root=Root, Map=Map, Step=Step, Target=RouteKey, Direction=Direction}
        local Humanoid = Root.Parent:FindFirstChildOfClass('Humanoid')
        local StandingHeight = math.max(3, Humanoid.HipHeight + Root.Size.Y * 0.5)
        local Height = if bLine then LocalPosition.Y else -Size.Y * 0.5 + StandingHeight
        local Distance = Size.Z * 0.5 + (if bLine then 2 else 3)
        local NearZ = if bLine then -Direction * Distance else 0
        local Near = Frame * CFrame.new(0, Height, NearZ)
        local Across = Frame * CFrame.new(0, Height, Direction * Distance)
        local Now = os.clock()
        _Pending = {
            Root=Root, Map=Map, Step=Step, Target=Target, Parent=Target and Target.Parent,
            Container=if bLine then (Target and Target.Parent) else Map, bLine=bLine,
            Across=CFrame.new(Across.Position) * Root.CFrame.Rotation,
            CrossAt=Now + 1.2, NextCrossAt=Now + 1.2, Deadline=Now + 4, bCrossed=false,
        }
        _Move(Root, CFrame.new(Near.Position) * Root.CFrame.Rotation)
        _SetStatus('階段 ' .. tostring(Step) .. '：'
            .. (if Target then '已抵達 ' else '已依快照入口座標傳送至 ')
            .. Label .. '，等待伺服器確認')
    end

    --[[
        依原生 SleighPath 的甲板判斷登乘位置，使用移動中雪橇的即時座標。
        @param Root 目前回合內存活的角色根部。
        @param Generation 本次更新所屬的開關版本。
    ]]
    local function _BoardSleigh(Root: BasePart, Generation: number)
        _PresentCollector.Pause(0.5)
        Root = _GetLiveRoot()
        if not Root then return end
        local BoardingStep = workspace:GetAttribute('Step')
        local BoardingMap = workspace:FindFirstChild('Map')
        --[[
            每個可能 yield 的模組呼叫返回後重新驗證，舊工作不能寫入新回合。
            @return true 表示仍屬於本次登乘；false 表示已取消或換角色／地圖／階段。
        ]]
        local function _IsCurrent()
            return Generation == _Generation and alive and S.bAutoRegions and Root == _GetLiveRoot()
                and BoardingMap == workspace:FindFirstChild('Map') and BoardingStep == workspace:GetAttribute('Step')
                and workspace:GetAttribute('Mode') == 'SaveChristmas'
        end
        local DeckIndex = Root.Parent:GetAttribute('SleighDeck')
        if type(DeckIndex) == 'number' and DeckIndex > 0 then
            _SetStatus('伺服器已確認登上雪橇')
            return
        end
        local Ignore = workspace:FindFirstChild('Ignore')
        local Sleigh = Ignore and Ignore:FindFirstChild('MissionSleigh')
        if not Sleigh or not Sleigh:IsA('Model') then
            _SetStatus('等待雪橇抵達並載入')
            return
        end
        if not _SleighCache or _SleighCache.Model ~= Sleigh then
            local Modules = RS:FindFirstChild('Modules')
            local PathScript = Modules and Modules:FindFirstChild('SleighPath')
            if not PathScript then _SetStatus('等待雪橇甲板模組載入'); return end
            local bLoaded, Path = pcall(require, PathScript)
            if not _IsCurrent() then return end
            if Root ~= _GetLiveRoot() or Sleigh.Parent ~= Ignore
                or BoardingStep ~= workspace:GetAttribute('Step') then return end
            if not bLoaded or type(Path) ~= 'table' or type(Path.Sections) ~= 'function'
                or type(Path.Decks) ~= 'function' or type(Path.Over) ~= 'function' then
                _SetStatus('無法讀取此版本的雪橇甲板設定')
                return
            end
            local bSections, Sections, Parts, Of = pcall(Path.Sections, Sleigh)
            if not _IsCurrent() then return end
            if not bSections then _SetStatus('等待雪橇結構載入完成'); return end
            local bDecks, Decks = pcall(Path.Decks, Sections, Parts, Of)
            if not _IsCurrent() then return end
            if not bDecks or type(Decks) ~= 'table' then
                _SetStatus('等待雪橇甲板載入完成')
                return
            end
            _SleighCache = {Model=Sleigh, Path=Path, Decks=Decks}
        end
        local Cache = _SleighCache
        local Target
        local Largest = 0
        for _, Deck in pairs(Cache.Decks) do
            if Deck:IsA('BasePart') and Deck:IsDescendantOf(Sleigh) then
                local bOver = Cache.Path.Over(Deck, Root.Position)
                if not _IsCurrent() then return end
                if bOver then
                    _SetStatus('已在雪橇甲板上，等待伺服器確認登乘')
                    return
                end
                local Area = Deck.Size.X * Deck.Size.Z
                if Area > Largest then Target, Largest = Deck, Area end
            end
        end
        if not Target then
            _SleighCache = nil
            _SetStatus('等待可站立的雪橇甲板')
            return
        end
        if os.clock() < _NextBoardAt then
            _SetStatus('等待下一次雪橇登乘嘗試')
            return
        end
        if not _IsCurrent() then return end
        local Humanoid = Root.Parent:FindFirstChildOfClass('Humanoid')
        local StandingHeight = math.max(3, Humanoid.HipHeight + Root.Size.Y * 0.5)
        local Position = (Target.CFrame * CFrame.new(0, Target.Size.Y * 0.5 + StandingHeight + 0.2, 0)).Position
        _Move(Root, CFrame.new(Position) * Root.CFrame.Rotation)
        _NextBoardAt = os.clock() + 1.5
        _SetStatus('已傳送至雪橇甲板，等待伺服器登乘確認')
    end


    --[[
        推進自動傳送；死亡或轉場時等待，階段變更後重新讀取下一個目標。
        @param Generation 本次更新所屬的開關版本，阻止取消後的舊工作繼續移動。
        使用範例：
        ```lua
        -- 由本控制器排程更新工作，捕捉當前世代；_Step 本身不等待載入。
        _Step(_Generation) -- 補給最後五秒預載下一個出口；到期且開門後執行進區嘗試。
        ```
    ]]
    local function _Step(Generation: number)
        local Now = os.clock()
        local Root = _GetLiveRoot()
        local Map = workspace:FindFirstChild('Map')
        local Step = workspace:GetAttribute('Step')
        local Mode = workspace:GetAttribute('Mode')
        local bChanged = not _Observed or _Observed.Root ~= Root or _Observed.Map ~= Map or _Observed.Step ~= Step or _Observed.Mode ~= Mode
        if bChanged then
            _CancelStream()
            local Previous = _Observed
            _Observed = {Root=Root, Map=Map, Step=Step, Mode=Mode}
            _Pending, _LastRoute, _SleighCache = nil, nil, nil
            _NextBoardAt = 0
            _NextAt = Now
            if Previous and type(Step) == 'number' and type(Previous.Step) == 'number' and Step > Previous.Step then
                _NextAt = Now + 0.75
                _PresentCollector.Pause(0.75)
                _SetStatus('伺服器已推進至階段 ' .. tostring(Step) .. '，等待下一個位置目標')
            end
        end
        if not Root or not Map then
            _SetStatus('等待進入回合並存活')
            return
        end
        if _IsTransitioning() then
            _CancelStream()
            _Pending = nil
            _PresentCollector.Pause(0.5)
            _SetStatus('等待伺服器轉場完成')
            return
        end
        -- 補給倒數若被伺服器延長，停止上一個已到期倒數所啟動的嘗試。
        local RestRemaining = _RestRemaining(Step)
        if _Pending and REST_EXITS[Step] and (RestRemaining == nil or RestRemaining > 0) then
            _Pending, _NextAt = nil, Now
        end
        if _Pending then
            if _Pending.Target and (_Pending.Target.Parent ~= _Pending.Parent
                or not _Pending.Target:IsDescendantOf(_Pending.Container)
                or not _Pending.Container:IsDescendantOf(workspace)) then
                _Pending = nil
                _NextAt = Now + 0.5
                _SetStatus('位置目標已移除，等待重新載入')
            elseif not _Pending.bLine and _Pending.Target and not _IsDoorReady(_Pending.Target) then
                _Pending, _NextAt = nil, Now
                _PresentCollector.Pause(0.5)
                _SetStatus('出口狀態已變更，等待重新開門')
            elseif Now >= _Pending.Deadline then
                local Distance = (Root.Position - _Pending.Across.Position).Magnitude
                _Pending = nil
                _NextAt = Now + RETRY_SECONDS
                _SetStatus(string.format('已抵達目標，伺服器階段尚未推進；距離出口 %.1f studs，稍後自動重試', Distance))
            else
                _PresentCollector.Pause(0.5)
                if (not _Pending.bCrossed and Now >= _Pending.CrossAt)
                    or (_Pending.bCrossed and Now >= _Pending.NextCrossAt
                        and (Root.Position-_Pending.Across.Position).Magnitude > 2) then
                    _Move(Root, _Pending.Across)
                    _Pending.bCrossed = true
                    _Pending.NextCrossAt = Now+RETRY_SECONDS
                    _SetStatus('已跨越目標邊界，等待伺服器推進階段')
                end
            end
            return
        end
        local Current, Reason = _ReadStep(Step)
        if Now < _NextAt then
            if Current and (Current.Line or Current.Door or Current.ToSleigh) then _PresentCollector.Pause(0.5) end
            return
        end
        if Generation ~= _Generation or not alive or not S.bAutoRegions then return end
        if Root ~= _GetLiveRoot() or Map ~= workspace:FindFirstChild('Map') or Step ~= workspace:GetAttribute('Step') then return end
        if not Current then _SetStatus(Reason); return end
        if Current.ToSleigh then _BoardSleigh(Root, Generation); return end
        local RestExit = REST_EXITS[Step] and MISSION_STEPS[REST_EXITS[Step]]
        if RestExit then
            local NextTarget = _FindTarget(RestExit, Map)
            if RestRemaining and RestRemaining <= REST_PREPARE_SECONDS then
                _PresentCollector.Pause(0.5)
                _EnsureStream(STREAM_POINTS[RestExit.Door], true, NextTarget ~= nil)
            end
            if RestRemaining == nil or RestRemaining > 0 then
                _SetStatus(if RestRemaining then string.format('補給中：%s；剩餘 %d 秒，結束後自動進區',
                    Current.Objective, math.ceil(RestRemaining)) else '等待補給倒數資料：'..Current.Objective)
                return
            end
            -- 倒數先到期、Step 複寫較晚時，仍可銜接已開啟的下一扇門；不改寫 Step。
            Current = RestExit
            if not _IsDoorReady(NextTarget) then
                _SetStatus('補給已結束，等待下一個出口開門：'..Current.Door)
                return
            end
        end
        local Target, bLine, WaitReason = _FindTarget(Current, Map)
        if Target and Current.Door and not _IsDoorReady(Target) then
            _PresentCollector.Pause(0.5)
            _SetStatus('等待出口開門完成：'..Current.Door)
            return
        end
        -- Maze1／Exfil 沿用已查證的 Bounds 快照；預載入請求不再阻擋實際進區重試。
        local Snapshot = if Current.Door == 'Maze1' then FIRST_MAZE_ENTRANCE
            elseif Current.Door == 'Exfil' then RUNWAY_ENTRANCE else nil
        if not Target and Snapshot and not RestExit then
            _EnsureStream(Snapshot.Frame.Position, false)
            _Begin(Root, Map, Step, nil, false, Snapshot)
            return
        end
        local bSnapshotEntrance = not Target and bLine
            and type(Current.Line) == 'table' and Current.Line[1] == SNAPSHOT_ENTRANCE.Name
        if not Target and not bSnapshotEntrance then
            local Key = Current.Door or (type(Current.Line) == 'table' and Current.Line[1])
            local Hint = Key and STREAM_POINTS[Key]
            if Hint and workspace.StreamingEnabled then
                _PresentCollector.Pause(0.5)
                if not _EnsureStream(Hint, true) then return end
            end
            _SetStatus(WaitReason)
            return
        end
        local Position = if Target then Target.Position else SNAPSHOT_ENTRANCE.Frame.Position
        if not _EnsureStream(Position, false, Target ~= nil) then
            _PresentCollector.Pause(0.5)
            return
        end
        _Begin(Root, Map, Step, Target, bLine)
    end

    --[[
        只讀取區域移動優先權；補給最後五秒預留進區控制，防守階段讓出移動控制。
        @return true 表示入口、出口、轉場或雪橇登乘正在取得角色控制權。
    ]]
    function _RegionTravel.IsBusy()
        if not alive or not S.bAutoRegions then return false end
        local Step = workspace:GetAttribute('Step')
        local Current = _ReadStep(Step)
        local bPending = _Pending ~= nil and _Pending.Step == Step and _Pending.Root == _GetLiveRoot()
            and _Pending.Map == workspace:FindFirstChild('Map') and os.clock() < _Pending.Deadline
        local Remaining = _RestRemaining(Step)
        return Current ~= nil and (_IsTransitioning() or bPending
            or (Remaining ~= nil and Remaining <= REST_PREPARE_SECONDS)
            or Current.Line ~= nil or Current.Door ~= nil or Current.ToSleigh == true)
    end

    --[[ 提供既有伺服器轉場判定，供獨立移動功能讓出控制。 ]]
    _RegionTravel.IsTransitioning = _IsTransitioning

    --[[ 取消本控制器持有的更新工作；世代編號另行失效，取消失敗也不接受舊結果。 ]]
    local function _CancelUpdate()
        local Request = _UpdateRequest
        _UpdateRequest = nil
        if Request and Request.Thread and coroutine.status(Request.Thread) ~= 'dead' then
            pcall(task.cancel, Request.Thread)
        end
    end

    --[[
        驗證非同步更新仍屬於目前的角色、地圖與階段。
        @param Request 本次更新的世代與情境快照。
        @return true 表示工作仍有效；false 表示舊工作不得繼續。
    ]]
    local function _UpdateMatches(Request)
        return Request.Generation == _Generation and alive and S.bAutoRegions
            and Request.Root == _GetLiveRoot() and Request.Map == workspace:FindFirstChild('Map')
            and Request.Step == workspace:GetAttribute('Step') and Request.Mode == workspace:GetAttribute('Mode')
    end

    --[[
        清理失敗工作並保留開關，自動在短暫冷卻後重試；不改變伺服器階段。
        @param Message 本次失敗或逾時的具體原因。
    ]]
    local function _RecoverUpdate(Message)
        _Generation = _Generation+1
        _CancelUpdate()
        _CancelStream()
        _Pending, _SleighCache = nil, nil
        _NextAt, _Elapsed = os.clock()+RETRY_SECONDS, 0
        _SetStatus('正在恢復自動區域傳送：'..tostring(Message)..'；稍後自動重試')
    end

    --[[
        執行一個有期限的更新；即使模組載入 yield，也不佔住後續 Heartbeat。
        @param Request 本次更新的世代、角色、地圖、模式與階段。
        使用範例：
        ```lua
        -- 前提：Request 已登記為目前工作，並含 StartedAt 與情境快照。
        Request.Thread = task.defer(_RunUpdate, Request)
        -- 後續 Update 會檢查期限；舊工作返回時不覆蓋新工作。
        ```
    ]]
    local function _RunUpdate(Request)
        if _UpdateRequest ~= Request then return end
        if not _UpdateMatches(Request) then _UpdateRequest = nil; return end
        local bSuccess, Message = pcall(_Step, Request.Generation)
        if _UpdateRequest ~= Request then return end
        _UpdateRequest = nil
        if not _UpdateMatches(Request) then return end
        if not bSuccess then _RecoverUpdate(Message) end
    end

    --[[ 關閉、重新啟用或載入設定時，取消更新與預載入工作並清除舊等待。 ]]
    function _RegionTravel.Apply()
        _Generation = _Generation+1
        _CancelUpdate()
        _CancelStream()
        _Pending, _Observed, _LastRoute, _SleighCache = nil, nil, nil, nil
        _NextAt, _Elapsed, _NextBoardAt = 0, 0.25, 0
        _SetStatus(if S.bAutoRegions then '已開啟，等待可辨識的位置目標' else '已關閉')
    end

    --[[
        每四分之一秒安排更新；角色或階段改變時取消舊工作，逾時後自動恢復。
        @param DeltaTime 距離上一幀的秒數。
    ]]
    function _RegionTravel.Update(DeltaTime: number)
        if not alive or not S.bAutoRegions then return end
        local Request = _UpdateRequest
        if Request then
            if not _UpdateMatches(Request) then
                _Generation = _Generation+1
                _CancelUpdate()
                _CancelStream()
                _Pending, _Observed, _LastRoute, _SleighCache = nil, nil, nil, nil
                _NextAt, _Elapsed, _NextBoardAt = 0, 0.25, 0
            elseif os.clock()-Request.StartedAt >= UPDATE_TIMEOUT_SECONDS then
                _RecoverUpdate('更新工作逾時，已解除等待')
                return
            else
                return
            end
        end
        _Elapsed = _Elapsed+DeltaTime
        if _Elapsed < 0.25 then return end
        _Elapsed = 0
        Request = {Generation=_Generation, Root=_GetLiveRoot(), Map=workspace:FindFirstChild('Map'),
            Mode=workspace:GetAttribute('Mode'), Step=workspace:GetAttribute('Step'), StartedAt=os.clock()}
        _UpdateRequest = Request
        Request.Thread = task.defer(_RunUpdate, Request)
    end

    --[[
        維持獨立更新，避免共用迴圈中較早執行的功能出錯時阻斷自動區域傳送。
        @param DeltaTime 距離上一幀的秒數。
    ]]
    local function _OnHeartbeat(DeltaTime: number)
        if not alive then return end
        if Window and Window.bDestroyed then _RegionTravel.Stop(); return end
        _RegionTravel.Update(DeltaTime)
    end

    --[[
        安裝此功能自己的更新連線；重複呼叫時沿用既有連線。
    ]]
    function _RegionTravel.Bind()
        if _HeartbeatConnection then return end
        _HeartbeatConnection = Run.Heartbeat:Connect(_OnHeartbeat)
        table.insert(connections, _HeartbeatConnection)
    end

    --[[
        卸載時關閉自動傳送並清除所有等待狀態。
    ]]
    function _RegionTravel.Stop()
        if _HeartbeatConnection then
            _HeartbeatConnection:Disconnect()
            _HeartbeatConnection = nil
        end
        S.bAutoRegions = false
        _RegionTravel.Apply()
        _RegionTravel.Paragraph = nil
    end
end


--[[
    Elf King 重生傳送、最後區域重生傳送與聖誕老人跟隨皆為獨立開關；固定位置優先。
    Elf King 可選前後左右並固定位置；最後區域的四步方向各自可選，預設前、上、後、左。
    各段直接傳送，完成後保持固定位置；只在新角色、新地圖或重新套用設定時重啟。
    沿用既有 AlignPosition、PreSimulation 與可還原的 Humanoid／角色碰撞控制。
    2026-12-19：沿用本次已查證的 sUNC／Pesde 選型，不新增 Executor API 或通用控制器。
    https://docs.sunc.io/
    https://pesde.dev/packages/zense/rewind/0.1.0/any
    https://create.roblox.com/docs/workspace/cframes
    https://create.roblox.com/docs/reference/engine/classes/AlignPosition
]]
local _SantaFollow = {}
local _ElfKingTeleport = {}
local _FinalAreaTeleport = {}
local _MovementAutomation = {}
do
    local UPDATE_SECONDS = 0.2
    local SPAWN_SETTLE_SECONDS = 0.25
    local MAX_SPAWN_CAPTURE_SECONDS = 1.5
    local HOLD_RETRY_SECONDS = 0.75
    local MAX_DISTANCE = 1000
    local MAX_CHARACTER_PARTS = 128
    local _HeartbeatConnection
    local _FinalHeartbeatConnection
    local _bStopped = false
    local _SantaElapsed, _SantaNextAt = 0, 0
    local _ElfElapsed, _FinalElapsed = 0, 0
    --[[ Elf King 區域的實際重生位置；每個角色／地圖／階段重新記錄，不依角色朝向位移。 ]]
    local _ElfSpawn
    local _SantaObserved
    --[[ 記錄穩定的重生位置與傳送進度；沿用固定世界方向，不以視角或已傳送的位置累加。 ]]
    local _FinalSpawn
    --[[ 持有目前活動傳送與固定位置的資源；nil 表示沒有接管角色物理。 ]]
    local _Hold

    --[[
        判斷最後區域重生傳送是否應取得移動優先權。
        @return true 表示獨立開關已啟用且目前為最後防守階段；false 表示讓出控制。
    ]]
    _IsFinalAreaHoldRequested = function()
        return not _bStopped and alive and S.bFinalAreaTeleport == true
            and workspace:GetAttribute('Mode') == 'SaveChristmas' and workspace:GetAttribute('Step') == 10
    end

    --[[
        判斷目前活動是否要求固定位置，供拾取與共享物理控制器共用。
        @return true 表示目前活動階段的固定位置開關已啟用；false 表示讓出移動控制。
    ]]
    _IsActivityHoldRequested = function()
        return not _bStopped and alive
            and workspace:GetAttribute('Mode') == 'SaveChristmas'
            and ((S.bElfKingTeleport == true and workspace:GetAttribute('Step') == 5)
                or (S.bFinalAreaTeleport == true and workspace:GetAttribute('Step') == 10))
    end

    --[[
        只在狀態有變化時更新對應功能的段落；UI 關閉不影響另一個功能。
        @param Controller 狀態所屬控制器。
        @param Title 介面段落標題。
        @param Message 目前狀態文字。
    ]]
    local function _SetStatus(Controller, Title, Message)
        if Controller._LastStatus == Message then return end
        Controller._LastStatus = Message
        if Controller.Paragraph then pcall(Controller.Paragraph.Set, Controller.Paragraph, Title, Message) end
    end

    --[[
        保留座位、雪橇登乘及遊戲限制操作的狀態。
        @param Root 已通過回合與存活檢查的角色根部。
        @return true 表示允許本功能移動，false 表示應交還遊戲控制。
    ]]
    local function _CanMove(Root)
        local Human = Root.Parent:FindFirstChildOfClass('Humanoid')
        local Deck = Root.Parent:GetAttribute('SleighDeck')
        local IntroEnds = workspace:GetAttribute('BossIntroEnds')
        return Human ~= nil and not Human.Sit and not Human.SeatPart and not Human.PlatformStand
            and not (type(Deck) == 'number' and Deck > 0)
            and not (type(IntroEnds) == 'number' and IntroEnds > workspace:GetServerTimeNow())
    end

    --[[
        最後防守的聖誕老人跟隨；啟用固定上空定位時讓出移動優先權。
        @return true 表示聖誕老人功能取得移動優先權；false 表示不跟隨或應讓出控制。
    ]]
    function _SantaFollow.IsBusy()
        return not _bStopped and alive and S.bAutoSanta == true
            and workspace:GetAttribute('Mode') == 'SaveChristmas' and workspace:GetAttribute('Step') == 10
            and not _IsFinalAreaHoldRequested()
    end

    --[[ 清除跟隨的舊角色與冷卻，獨立同步聖誕老人開關。 ]]
    function _SantaFollow.Apply()
        if _bStopped then S.bAutoSanta = false end
        _SantaElapsed, _SantaNextAt, _SantaObserved = 0, 0, nil
        _SetStatus(_SantaFollow, '聖誕老人傳送狀態', if S.bAutoSanta then '等待最後防守雪橇階段' else '已關閉')
    end

    --[[
        依即時 Santa 標籤每秒定位至聖誕老人旁，登乘開放後停止。
        @param Now 目前單調時間，供跟隨節流使用。
    ]]
    local function _FollowSanta(Now)
        local Root = _GetLiveRoot()
        local Map, Step = workspace:FindFirstChild('Map'), workspace:GetAttribute('Step')
        if not _SantaObserved or _SantaObserved.Root ~= Root or _SantaObserved.Map ~= Map or _SantaObserved.Step ~= Step then
            _SantaObserved = {Root=Root, Map=Map, Step=Step}
            _SantaNextAt = 0
        end
        if not Root or not Map then
            _SetStatus(_SantaFollow, '聖誕老人傳送狀態', '等待進入回合並存活'); return
        end
        if not _SantaFollow.IsBusy() then
            _SetStatus(_SantaFollow, '聖誕老人傳送狀態', if _IsFinalAreaHoldRequested() then '最後區域重生傳送優先，保持設定位置'
                elseif Step == 11 then '雪橇已開放登乘，已停止跟隨'
                else '等待最後防守雪橇階段'); return
        end
        if not _CanMove(Root) then
            _SetStatus(_SantaFollow, '聖誕老人傳送狀態', '已登乘或角色暫時無法移動'); return
        end
        if _RegionTravel.IsTransitioning() or _RegionTravel.IsBusy() then
            _SetStatus(_SantaFollow, '聖誕老人傳送狀態', '等待區域傳送完成'); return
        end
        if Now < _SantaNextAt then return end
        _SantaNextAt = Now + 1
        _PresentCollector.Pause(1.25)
        Root = _GetLiveRoot()
        if not Root or Root ~= _SantaObserved.Root or Map ~= workspace:FindFirstChild('Map')
            or not _SantaFollow.IsBusy() or not _CanMove(Root) then return end
        local Ignore = workspace:FindFirstChild('Ignore')
        local Sleigh = Ignore and Ignore:FindFirstChild('MissionSleigh')
        local SantaRoot, Nearest = nil, math.huge
        for _, Santa in ipairs(game:GetService('CollectionService'):GetTagged('Santa')) do
            if Santa:IsA('Model') and Santa ~= Root.Parent and Santa:IsDescendantOf(workspace)
                and not (Sleigh and Santa:IsDescendantOf(Sleigh)) then
                local Part = Santa:FindFirstChild('HumanoidRootPart')
                if Part and Part:IsA('BasePart') then
                    local Distance = (Part.Position - Root.Position).Magnitude
                    if Distance < Nearest then SantaRoot, Nearest = Part, Distance end
                end
            end
        end
        if not SantaRoot then
            _SetStatus(_SantaFollow, '聖誕老人傳送狀態', '等待聖誕老人載入，之後自動傳送到旁邊'); return
        end
        local Position = (SantaRoot.CFrame * CFrame.new(4,0,0)).Position
        Root.CFrame = CFrame.new(Position) * Root.CFrame.Rotation
        Root.AssemblyLinearVelocity, Root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
        _SetStatus(_SantaFollow, '聖誕老人傳送狀態', '持續定位在聖誕老人旁，等待雪橇開放登乘')
    end

    --[[
        寫入單一原生屬性，讓清理時可隔離已失效的物件。
        @param Object 要寫入的物件。
        @param Key 原生屬性名稱。
        @param Value 原生屬性值。
    ]]
    local function _WriteHold(Object, Key, Value) Object[Key] = Value end

    --[[
        檢查角色是否仍在本功能最近下達的位置附近，避免覆蓋外部傳送。
        @param Hold 本次固定位置狀態。
        @param Root 目前角色根部。
        @return true 表示仍位於最近目標附近；false 表示位置已明顯偏離。
    ]]
    local function _OwnHoldPosition(Hold, Root)
        return (Root.Position-Hold.LastPosition).Magnitude <= 12
            or (Root.Position-Hold.PreviousPosition).Magnitude <= 12
    end

    --[[
        釋放活動傳送與固定位置；只還原本功能持有的物理與碰撞狀態。
        @param bRestore true 表示仍持有位置時返回重生基準；false 表示保留外部傳送或階段交接的位置。
        @param Controller 限制要釋放的控制器；省略時釋放目前持有者，供區域傳送交接。
    ]]
    local function _ReleaseHold(bRestore, Controller)
        local Hold = _Hold
        if not Hold or (Controller and Hold.Controller ~= Controller) then return end
        _Hold = nil
        if Hold.Controller == _FinalAreaTeleport and _FinalSpawn and _FinalSpawn.Root == Hold.Root
            and _FinalSpawn.Map == Hold.Map then
            _FinalSpawn.bStarted = false
            _FinalSpawn.RetryAt = os.clock()+HOLD_RETRY_SECONDS
        end
        if Hold.Physics then Hold.Physics:Disconnect(); Hold.Physics = nil end
        if Hold.Added then Hold.Added:Disconnect(); Hold.Added = nil end
        if Hold.Align then pcall(_WriteHold, Hold.Align, 'Enabled', false); pcall(destroyOwned, Hold.Align) end
        if Hold.Attachment then pcall(destroyOwned, Hold.Attachment) end
        local Root = _GetLiveRoot()
        if bRestore and Root == Hold.Root and Hold.Map == workspace:FindFirstChild('Map')
            and _CanMove(Root) and _OwnHoldPosition(Hold, Root) then
            pcall(_WriteHold, Root, 'CFrame', Hold.Origin)
            pcall(_WriteHold, Root, 'AssemblyLinearVelocity', Vector3.zero)
            pcall(_WriteHold, Root, 'AssemblyAngularVelocity', Vector3.zero)
        end
        for Part, Record in pairs(Hold.Parts) do
            if Part.CanCollide == false then pcall(_WriteHold, Part, 'CanCollide', Record.Before) end
        end
        if Hold.Humanoid.EvaluateStateMachine == false then
            pcall(_WriteHold, Hold.Humanoid, 'EvaluateStateMachine', Hold.bEvaluateStateMachine)
        end
        table.clear(Hold.Parts)
    end
    _ElfKingTeleport.Release = _ReleaseHold
    _FinalAreaTeleport.Release = _ReleaseHold
    _ReleaseActivityHold = _ReleaseHold

    --[[
        暫停角色部件碰撞並記錄原值；不變更地圖、怪物或 Anchored。
        @param Hold 本次固定位置狀態。
        @param Part 目前或稍後加入角色的後代。
    ]]
    local function _TrackCollision(Hold, Part)
        if _Hold ~= Hold or not Part:IsA('BasePart') or not Part:IsDescendantOf(Hold.Root.Parent) then return end
        if not Hold.Parts[Part] then
            assert(Hold.PartCount < MAX_CHARACTER_PARTS, '角色部件過多，無法安全還原碰撞')
            Hold.Parts[Part] = {Before=Part.CanCollide}
            Hold.PartCount = Hold.PartCount+1
        end
        Part.CanCollide = false
    end

    --[[
        將方向選項轉為固定的世界座標軸；不讀取角色或第一人稱鏡頭朝向。
        @param Direction 前、後、左、右、上、下其中一項。
        @return 對應的世界單位向量；無效方向會拋出錯誤。
    ]]
    local function _DirectionVector(Direction)
        if Direction == '前' then return Vector3.new(0, 0, -1) end
        if Direction == '後' then return Vector3.new(0, 0, 1) end
        if Direction == '左' then return Vector3.new(-1, 0, 0) end
        if Direction == '右' then return Vector3.new(1, 0, 0) end
        if Direction == '上' then return Vector3.new(0, 1, 0) end
        if Direction == '下' then return Vector3.new(0, -1, 0) end
        error('不支援的傳送方向：'..tostring(Direction))
    end

    --[[
        以重生位置與固定世界方向計算目標；最後區域每步由前一步落點接續，方向各自可選。
        @param Spawn 已記錄的重生落點；Frame 的旋轉不參與位移方向計算。
        @param Controller 目前取得固定位置的活動控制器。
        @return 第一步直接傳送的 CFrame。
        @return 第二步目標；Elf King 與第一步相同，不另外執行。
        @return 第三步目標。
        @return 第四步完成後的固定位置；不使用已移動的角色位置累加。
        使用範例：
        ```lua
        -- 前提：Spawn 為已記錄的重生點，四步方向與距離已套用。
        local First, Second, Third, Destination = _Destinations(Spawn, _FinalAreaTeleport)
        -- 依序傳送至 First、Second、Third、Destination，完成後保持固定位置。
        ```
    ]]
    local function _Destinations(Spawn, Controller)
        if Controller == _ElfKingTeleport then
            local Destination = Spawn.Frame+_DirectionVector(S.ElfKingDirection)*S.ElfKingRightDistance
            return Destination, Destination, Destination, Destination
        end
        local First = Spawn.Frame+_DirectionVector(S.FinalAreaStep1Direction)*S.FinalAreaForwardDistance
        local Second = First+_DirectionVector(S.FinalAreaStep2Direction)*S.FinalAreaUpDistance
        local Third = Second+_DirectionVector(S.FinalAreaStep3Direction)*S.FinalAreaBackDistance
        local Destination = Third+_DirectionVector(S.FinalAreaStep4Direction)*S.FinalAreaStep4Distance
        return First, Second, Third, Destination
    end

    --[[
        驗證目前仍可持有相同角色，避免重生、登乘或區域交接時寫入舊位置。
        @param Hold 本次固定位置狀態。
        @return true 表示狀態仍有效；false 表示必須釋放。
    ]]
    local function _CanHold(Hold)
        local Root = _GetLiveRoot()
        return _Hold == Hold and _IsActivityHoldRequested() and Hold.Step == workspace:GetAttribute('Step') and Root == Hold.Root
            and Hold.Map == workspace:FindFirstChild('Map') and _CanMove(Root)
            and Root.Parent:FindFirstChildOfClass('Humanoid') == Hold.Humanoid
            and not _RegionTravel.IsTransitioning() and not _RegionTravel.IsBusy()
    end

    --[[
        最後區域每次模擬前只執行下一步，完成後每幀維持同一終點，不從原點重跑。
        已完成的步驟記錄於同次重生狀態，約束重建後接續原進度。
        Elf King 保留原本的偏移校正；重生、登乘或區域交接時仍讓出控制。
        @param Hold 本次固定位置狀態。
        使用範例：
        ```lua
        -- 前提：最後區域 Hold 已完成第 1 步傳送。
        _HoldPhysics(Hold) -- 只執行第 2 步，Phase 變為 2。
        _HoldPhysics(Hold) -- 下一次模擬前才執行第 3 步，Phase 變為 3。
        _HoldPhysics(Hold) -- 再下一次模擬前才執行第 4 步，Phase 變為 4。
        ```
    ]]
    local function _HoldPhysics(Hold)
        if _Hold ~= Hold then return end
        if not _CanHold(Hold) then _ReleaseHold(false); return end
        local bOwnPosition = _OwnHoldPosition(Hold, Hold.Root)
        if Hold.Error then error(Hold.Error) end
        if Hold.Controller == _FinalAreaTeleport and Hold.Humanoid.EvaluateStateMachine then
            Hold.Humanoid.EvaluateStateMachine = false
        end
        assert(Hold.Humanoid.EvaluateStateMachine == false, '無法維持 Humanoid 固定位置控制')
        assert(Hold.Align.Parent and Hold.Attachment.Parent, '固定位置約束已移除')
        for Part, Record in pairs(Hold.Parts) do
            if not Part:IsDescendantOf(Hold.Root.Parent) then
                if Part.CanCollide == false then pcall(_WriteHold, Part, 'CanCollide', Record.Before) end
                Hold.Parts[Part] = nil
                Hold.PartCount = Hold.PartCount-1
            elseif Part.CanCollide then
                Record.Before = true
                Part.CanCollide = false
            end
            if _Hold ~= Hold then return end
        end
        local Frame, Phase = nil, Hold.Phase
        if Hold.Phase == 1 then
            Frame, Phase = Hold.Second, 2
        elseif Hold.Phase == 2 then
            Frame, Phase = Hold.Third, 3
        elseif Hold.Phase == 3 then
            Frame, Phase = Hold.Destination, 4
        elseif Hold.Controller == _FinalAreaTeleport or not bOwnPosition then
            Frame = Hold.Destination
        end
        if Frame then
            Hold.LastPosition, Hold.PreviousPosition = Frame.Position, Frame.Position
            Hold.Align.Position = Frame.Position
            Hold.Root.CFrame = CFrame.new(Frame.Position)*Hold.Root.CFrame.Rotation
            if _Hold ~= Hold then return end
            Hold.Root.AssemblyLinearVelocity, Hold.Root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
            Hold.Phase = Phase
            if Hold.Controller == _FinalAreaTeleport then Hold.Spawn.Phase = Phase end
        end
        Hold.Align.Enabled = true
    end

    --[[
        建立可清理的活動定位資源；最後區域首次依序執行四步，中斷後重建於已完成的步驟。
        @param Spawn 已確認穩定且屬於目前角色與地圖的重生落點。
        @param Controller 目前取得固定位置的 Elf King 或最後區域控制器。
        @return true 表示已完成首步或接續已完成的步驟；false 表示初始化期間角色或活動狀態已改變。
        使用範例：
        ```lua
        -- 前提：Spawn 為首次定位的穩定重生落點，尚未執行任何傳送步驟。
        if _StartHold(Spawn, _FinalAreaTeleport) then
            -- 此時只完成第 1 步；後續三次 PreSimulation 分別執行第 2、3、4 步。
        end
        ```
    ]]
    local function _StartHold(Spawn, Controller)
        assert(Run.PreSimulation and type(Run.PreSimulation.Connect) == 'function', '目前無法使用 PreSimulation 固定位置')
        local Root = Spawn.Root
        local Human = Root.Parent:FindFirstChildOfClass('Humanoid')
        assert(Human and type(Human.EvaluateStateMachine) == 'boolean', '目前無法接管 Humanoid 地面物理控制')
        local bElfKing = Controller == _ElfKingTeleport
        local Plan = if not bElfKing then Spawn.Plan else nil
        if not Plan then
            Plan = {_Destinations(Spawn, Controller)}
            if not bElfKing then Spawn.Plan = Plan end
        end
        local Phase = if bElfKing then 4 else math.max(1, Spawn.Phase or 0)
        local First, Second, Third, Destination = Plan[Phase], Plan[2], Plan[3], Plan[4]
        local Hold = {Controller=Controller, Spawn=Spawn, Step=workspace:GetAttribute('Step'), Root=Root, Map=Spawn.Map,
            Origin=Spawn.Frame, Second=Second, Third=Third, Destination=Destination, Phase=0,
            LastPosition=Root.Position, PreviousPosition=Root.Position, Parts={}, PartCount=0,
            Humanoid=Human, bEvaluateStateMachine=Human.EvaluateStateMachine}
        _Hold = Hold
        Human.EvaluateStateMachine = false
        assert(Human.EvaluateStateMachine == false, '無法暫停 Humanoid 地面物理控制')
        Hold.Attachment = newOwned('Attachment', Root)
        if _Hold ~= Hold then destroyOwned(Hold.Attachment); return false end
        Hold.Attachment.Name = if bElfKing then 'TwrElfKingAttachment' else 'TwrFinalAreaAttachment'
        Hold.Align = newOwned('AlignPosition', Root)
        if _Hold ~= Hold then destroyOwned(Hold.Align); return false end
        Hold.Align.Name = if bElfKing then 'TwrElfKingHold' else 'TwrFinalAreaHold'
        Hold.Align.Enabled = false
        Hold.Align.Mode = Enum.PositionAlignmentMode.OneAttachment
        Hold.Align.Attachment0 = Hold.Attachment
        Hold.Align.ApplyAtCenterOfMass = true
        Hold.Align.ReactionForceEnabled = false
        Hold.Align.RigidityEnabled = true
        Hold.Align.Position = First.Position
        for _, Part in ipairs(Root.Parent:GetDescendants()) do
            _TrackCollision(Hold, Part)
            if _Hold ~= Hold then return false end
        end
        --[[
            將稍後加入的裝備納入可還原的角色碰撞記錄。
            @param Part 新加入的角色後代。
        ]]
        Hold.Added = Root.Parent.DescendantAdded:Connect(function(Part)
            if _Hold ~= Hold then return end
            local bSuccess, Message = pcall(_TrackCollision, Hold, Part)
            if not bSuccess then Hold.Error = tostring(Message) end
        end)
        --[[ 模擬前接續傳送與固定終點；最後區域出錯只釋放資源，保留位置與進度。 ]]
        Hold.Physics = Run.PreSimulation:Connect(function()
            local bSuccess, Message = pcall(_HoldPhysics, Hold)
            if not bSuccess then Controller._HoldError = tostring(Message); _ReleaseHold(Controller ~= _FinalAreaTeleport) end
        end)
        if not _CanHold(Hold) or not _OwnHoldPosition(Hold, Root) or Spawn ~= (if bElfKing then _ElfSpawn else _FinalSpawn) then
            _ReleaseHold(false)
            return false
        end
        Hold.PreviousPosition, Hold.LastPosition = Root.Position, First.Position
        Root.CFrame = CFrame.new(First.Position)*Root.CFrame.Rotation
        if _Hold ~= Hold then return false end
        Root.AssemblyLinearVelocity, Root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
        Hold.Align.Enabled = true
        Hold.Phase, Spawn.bStarted = Phase, true
        if not bElfKing then Spawn.Phase = Phase end
        if bElfKing then Hold.PreviousPosition = Hold.LastPosition end
        return true
    end

    --[[
        正規化 UI 或設定檔中的距離；拒絕非有限數值，合法值限制在 0–1000 studs。
        @param Value UI 或設定檔提供的值。
        @param DefaultValue 欄位預設距離。
        @return 可安全使用的整數距離。
    ]]
    local function _Distance(Value, DefaultValue)
        local Distance = tonumber(Value)
        if not Distance or Distance ~= Distance or math.abs(Distance) == math.huge then return DefaultValue end
        return math.clamp(math.floor(Distance), 0, MAX_DISTANCE)
    end

    --[[
        只讀取快照已確認的 Elf King 戰鬥階段，不依賴猜測的重生點物件。
        @return true 表示目前為 KILL THE ELF KING 階段。
    ]]
    local function _IsElfKingPhase()
        return workspace:GetAttribute('Mode') == 'SaveChristmas' and workspace:GetAttribute('Step') == 5
    end

    --[[
        同步 Elf King 的獨立開關、方向與距離；同一角色重新調整時沿用原重生基準。
        沿用 ElfKingRightDistance 保存距離以相容舊設定，新增方向未保存時預設為前。
        關閉時釋放固定位置，仍持有原位置時返回重生基準。
    ]]
    function _ElfKingTeleport.Apply()
        if _bStopped then S.bElfKingTeleport = false end
        _ReleaseHold(not S.bElfKingTeleport, _ElfKingTeleport)
        S.ElfKingRightDistance = _Distance(S.ElfKingRightDistance, 100)
        if S.ElfKingDirection ~= '前' and S.ElfKingDirection ~= '後'
            and S.ElfKingDirection ~= '左' and S.ElfKingDirection ~= '右' then S.ElfKingDirection = '前' end
        if not _IsElfKingPhase() or (_ElfSpawn and (_ElfSpawn.Root ~= _GetLiveRoot()
            or _ElfSpawn.Map ~= workspace:FindFirstChild('Map'))) then
            _ElfSpawn = nil
        elseif S.bElfKingTeleport and _ElfSpawn then
            _ElfSpawn.bStarted = false
        end
        _ElfElapsed, _ElfKingTeleport._HoldError = 0, nil
        _SetStatus(_ElfKingTeleport, 'Elf King 重生傳送狀態', if S.bElfKingTeleport then '等待 Elf King 階段進入／重生' else '已關閉')
    end

    --[[
        等待重生落點穩定後，依設定方向直接傳送並保持固定位置；重生後重新記錄。
        @param Now 單調時間，供落點與朝向穩定等待使用。
        使用範例：
        ```lua
        S.bElfKingTeleport = true
        S.ElfKingDirection = '前'
        S.ElfKingRightDistance = 100
        _ElfKingTeleport.Apply()
        -- 在 Step 5 重生後往前傳送 100 studs，保持位置至重生或關閉。
        ```
    ]]
    local function _TeleportElfKing(Now)
        if _ElfKingTeleport._HoldError then
            local Message = _ElfKingTeleport._HoldError
            _ElfKingTeleport._HoldError = nil
            error(Message)
        end
        if not _IsElfKingPhase() then
            _ReleaseHold(false, _ElfKingTeleport)
            _ElfSpawn = nil
            _SetStatus(_ElfKingTeleport, 'Elf King 重生傳送狀態', '等待 KILL THE ELF KING 階段')
            return
        end
        local Root, Map = _GetLiveRoot(), workspace:FindFirstChild('Map')
        if not Root or not Map then
            _ReleaseHold(false, _ElfKingTeleport)
            _ElfSpawn = nil
            _SetStatus(_ElfKingTeleport, 'Elf King 重生傳送狀態', '等待進入回合並存活')
            return
        end
        if not _CanMove(Root) or _RegionTravel.IsTransitioning() or _RegionTravel.IsBusy() then
            _ReleaseHold(false, _ElfKingTeleport)
            _SetStatus(_ElfKingTeleport, 'Elf King 重生傳送狀態', '等待轉場、出場演出與角色狀態穩定')
            return
        end
        if _Hold and _Hold.Controller ~= _ElfKingTeleport then _ReleaseHold(false) end
        if not _ElfSpawn then
            _ReleaseHold(false, _ElfKingTeleport)
            _PresentCollector.Apply()
            if Root ~= _GetLiveRoot() or Map ~= workspace:FindFirstChild('Map') or not _IsElfKingPhase() then return end
            _ElfSpawn = {Root=Root, Map=Map, Frame=Root.CFrame, ReadyAt=Now+SPAWN_SETTLE_SECONDS, bCaptured=false, bStarted=false}
        end
        local Spawn = _ElfSpawn
        if not Spawn.bCaptured then
            local Frame = Root.CFrame
            if (Root.Position-Spawn.Frame.Position).Magnitude > 1 then
                Spawn.Frame, Spawn.ReadyAt = Frame, Now+SPAWN_SETTLE_SECONDS
            end
            if Now < Spawn.ReadyAt then
                _SetStatus(_ElfKingTeleport, 'Elf King 重生傳送狀態', '正在記錄 Elf King 區域的重生位置')
                return
            end
            Spawn.bCaptured = true
        end
        if not _Hold and not Spawn.bStarted then
            if not _StartHold(Spawn, _ElfKingTeleport) then return end
        end
        _SetStatus(_ElfKingTeleport, 'Elf King 重生傳送狀態', if _Hold then
            string.format('已從重生點往世界方向%s傳送 %d studs，保持固定位置', S.ElfKingDirection, S.ElfKingRightDistance)
            else '已讓出移動控制；等待下次重生或重新套用開關')
    end

    --[[
        同步獨立開關與四步方向、距離；重新套用時沿用原始重生基準，不累加角色目前位置。
        停用時釋放並在仍持有位置的情況下返回基準；舊閃避旗標不會啟用本功能。
    ]]
    function _FinalAreaTeleport.Apply()
        if _bStopped then S.bFinalAreaTeleport = false end
        _ReleaseHold(not S.bFinalAreaTeleport, _FinalAreaTeleport)
        S.FinalAreaForwardDistance = _Distance(S.FinalAreaForwardDistance, 50)
        S.FinalAreaUpDistance = _Distance(S.FinalAreaUpDistance, 75)
        S.FinalAreaBackDistance = _Distance(S.FinalAreaBackDistance, 50)
        S.FinalAreaStep4Distance = _Distance(S.FinalAreaStep4Distance, 50)
        -- 缺少方向欄位時，各步使用前、上、後、左；原有三步設定與已保存的新值優先。
        local Options = {'前','後','左','右','上','下'}
        for Key, DefaultDirection in pairs({FinalAreaStep1Direction='前',FinalAreaStep2Direction='上',FinalAreaStep3Direction='後',FinalAreaStep4Direction='左'}) do
            if type(S[Key]) ~= 'string' or not table.find(Options, S[Key]) then S[Key] = DefaultDirection end
        end
        if not _IsFinalAreaHoldRequested() then
            _FinalSpawn = nil
        elseif _FinalSpawn then
            _FinalSpawn.bStarted, _FinalSpawn.RetryAt = false, 0
            _FinalSpawn.Plan, _FinalSpawn.Phase = nil, 0
        end
        _FinalElapsed, _FinalAreaTeleport._HoldError = 0, nil
        _SetStatus(_FinalAreaTeleport, '最後區域重生傳送狀態', if S.bFinalAreaTeleport then '等待最後區域進入／重生' else '已關閉')
    end

    --[[
        記錄穩定重生落點、啟動依序傳送並顯示固定位置狀態。
        @param Now 單調時間，供重生落點穩定等待使用。
    ]]
    local function _TeleportFinalArea(Now)
        if _FinalAreaTeleport._HoldError then
            local Message = _FinalAreaTeleport._HoldError
            _FinalAreaTeleport._HoldError = nil
            error(Message)
        end
        local Root, Map = _GetLiveRoot(), workspace:FindFirstChild('Map')
        if not _IsFinalAreaHoldRequested() or not Root or not Map then
            _ReleaseHold(false, _FinalAreaTeleport)
            _FinalSpawn = nil
            _SetStatus(_FinalAreaTeleport, '最後區域重生傳送狀態', if Root and Map then '等待最後防守區域' else '等待進入回合並存活')
            return
        end
        if not _CanMove(Root) or _RegionTravel.IsTransitioning() or _RegionTravel.IsBusy() then
            _ReleaseHold(false, _FinalAreaTeleport)
            _SetStatus(_FinalAreaTeleport, '最後區域重生傳送狀態', '等待最後區域轉場完成與角色可移動')
            return
        end
        if _Hold and _Hold.Controller ~= _FinalAreaTeleport then _ReleaseHold(false) end
        if not _FinalSpawn or _FinalSpawn.Root ~= Root or _FinalSpawn.Map ~= Map then
            _ReleaseHold(false, _FinalAreaTeleport)
            _PresentCollector.Apply()
            if Root ~= _GetLiveRoot() or Map ~= workspace:FindFirstChild('Map') or not _IsFinalAreaHoldRequested() then return end
            _FinalSpawn = {Root=Root, Map=Map, Frame=Root.CFrame, ReadyAt=Now+SPAWN_SETTLE_SECONDS, CaptureBy=Now+MAX_SPAWN_CAPTURE_SECONDS, RetryAt=0, bCaptured=false, bStarted=false}
        end
        if not _FinalSpawn.bCaptured then
            local Frame = Root.CFrame
            if (Root.Position-_FinalSpawn.Frame.Position).Magnitude > 1 then
                _FinalSpawn.Frame, _FinalSpawn.ReadyAt = Frame, Now+SPAWN_SETTLE_SECONDS
            end
            if Now < _FinalSpawn.ReadyAt and Now < _FinalSpawn.CaptureBy then
                _SetStatus(_FinalAreaTeleport, '最後區域重生傳送狀態', '正在記錄最後區域的重生位置')
                return
            end
            _FinalSpawn.bCaptured = true
        end
        if not _Hold and Now < (_FinalSpawn.RetryAt or 0) then
            _SetStatus(_FinalAreaTeleport, '最後區域重生傳送狀態', '正在恢復原定位與已完成的傳送進度')
            return
        end
        if not _Hold and not _FinalSpawn.bStarted then
            if not _StartHold(_FinalSpawn, _FinalAreaTeleport) then return end
        end
        local Message = if not _Hold then '等待自動恢復固定位置'
            elseif _Hold.Phase == 1 then string.format('第 1 步完成：往%s %d studs；接著第 2 步往%s',
                S.FinalAreaStep1Direction, S.FinalAreaForwardDistance, S.FinalAreaStep2Direction)
            elseif _Hold.Phase == 2 then string.format('第 2 步完成：往%s %d studs；接著第 3 步往%s',
                S.FinalAreaStep2Direction, S.FinalAreaUpDistance, S.FinalAreaStep3Direction)
            elseif _Hold.Phase == 3 then string.format('第 3 步完成：往%s %d studs；接著第 4 步往%s',
                S.FinalAreaStep3Direction, S.FinalAreaBackDistance, S.FinalAreaStep4Direction)
            else string.format('已依序往%s %d、往%s %d、往%s %d、往%s %d studs，保持固定位置',
                S.FinalAreaStep1Direction, S.FinalAreaForwardDistance, S.FinalAreaStep2Direction, S.FinalAreaUpDistance,
                S.FinalAreaStep3Direction, S.FinalAreaBackDistance, S.FinalAreaStep4Direction, S.FinalAreaStep4Distance)
        _SetStatus(_FinalAreaTeleport, '最後區域重生傳送狀態', Message)
    end

    --[[
        單一功能失敗時只停用該開關，並顯示具體原因。
        @param Controller 發生錯誤的控制器。
        @param Key 對應設定旗標。
        @param Title 顯示的功能名稱。
        @param Message 原生錯誤內容。
    ]]
    local function _Fail(Controller, Key, Title, Message)
        S[Key] = false
        Controller.Apply()
        local Control = Window and Window.Flags and Window.Flags['TWR_'..Key]
        if Control then pcall(Control.Set, Control, false, true) end
        _SetStatus(Controller, Title..'狀態', '已停止：'..tostring(Message))
        if Window and not Window.bDestroyed then pcall(Window.Notify, Window, {Title=Title..'已停止',Content=tostring(Message)}) end
    end

    --[[
        獨立推進聖誕老人跟隨，未啟用時不掃描標籤。
        @param DeltaTime 這次更新經過的秒數。
    ]]
    function _SantaFollow.Update(DeltaTime)
        if _bStopped or not alive or not S.bAutoSanta then return end
        _SantaElapsed = _SantaElapsed+DeltaTime
        if _SantaElapsed < UPDATE_SECONDS then return end
        _SantaElapsed = 0
        local bSuccess, Message = pcall(_FollowSanta, os.clock())
        if not bSuccess then _Fail(_SantaFollow, 'bAutoSanta', '聖誕老人傳送', Message) end
    end

    --[[
        獨立推進 Elf King 重生傳送；關閉時僅清除已失效的舊階段記錄。
        @param DeltaTime 這次更新經過的秒數。
    ]]
    function _ElfKingTeleport.Update(DeltaTime)
        if _bStopped or not alive then return end
        if _ElfSpawn and (not _IsElfKingPhase() or _ElfSpawn.Root ~= _GetLiveRoot()
            or _ElfSpawn.Map ~= workspace:FindFirstChild('Map')) then _ElfSpawn = nil end
        if not S.bElfKingTeleport then return end
        _ElfElapsed = _ElfElapsed+DeltaTime
        if _ElfElapsed < UPDATE_SECONDS then return end
        _ElfElapsed = 0
        local bSuccess, Message = pcall(_TeleportElfKing, os.clock())
        if not bSuccess then _Fail(_ElfKingTeleport, 'bElfKingTeleport', 'Elf King 重生傳送', Message) end
    end

    --[[
        保留已記錄的重生基準，清理半完成的定位，暫時失敗後自動重試。
        @param Message 本次失敗原因；顯示於既有狀態段落。
    ]]
    local function _RecoverFinalArea(Message)
        _ReleaseHold(false, _FinalAreaTeleport)
        if _FinalSpawn then
            _FinalSpawn.bStarted = false
            _FinalSpawn.RetryAt = os.clock()+HOLD_RETRY_SECONDS
        end
        _FinalAreaTeleport._HoldError = nil
        _SetStatus(_FinalAreaTeleport, '最後區域重生傳送狀態', '定位暫時中斷：'..tostring(Message)..'；將自動重試')
    end

    --[[
        獨立推進重生偵測與四步定位；暫時錯誤會清理並重試，不要求重開開關。
        @param DeltaTime 這次更新經過的秒數。
    ]]
    function _FinalAreaTeleport.Update(DeltaTime)
        if _bStopped or not alive or not S.bFinalAreaTeleport then return end
        _FinalElapsed = _FinalElapsed+DeltaTime
        if _FinalElapsed < UPDATE_SECONDS then return end
        _FinalElapsed = 0
        local bSuccess, Message = pcall(_TeleportFinalArea, os.clock())
        if not bSuccess then
            if not Run.PreSimulation or type(Run.PreSimulation.Connect) ~= 'function' then
                _Fail(_FinalAreaTeleport, 'bFinalAreaTeleport', '最後區域重生傳送', Message)
            else
                _RecoverFinalArea(Message)
            end
        end
    end

    --[[ 關閉跟隨並釋放 UI 與舊角色引用，不變更區域傳送開關。 ]]
    function _SantaFollow.Stop()
        S.bAutoSanta = false
        _SantaFollow.Apply()
        _SantaFollow.Paragraph, _SantaFollow._LastStatus = nil, nil
    end

    --[[ 關閉 Elf King 重生傳送，釋放固定位置、角色狀態與介面引用。 ]]
    function _ElfKingTeleport.Stop()
        S.bElfKingTeleport = false
        _ElfKingTeleport.Apply()
        _ElfSpawn = nil
        _ElfKingTeleport.Paragraph, _ElfKingTeleport._LastStatus = nil, nil
    end

    --[[ 關閉最後區域重生傳送並還原持有的角色狀態；可重複呼叫。 ]]
    function _FinalAreaTeleport.Stop()
        S.bFinalAreaTeleport = false
        _FinalAreaTeleport.Apply()
        _FinalAreaTeleport.Paragraph, _FinalAreaTeleport._LastStatus = nil, nil
    end

    --[[
        只推進聖誕老人與 Elf King；最後區域使用獨立連線，避免被前項更新中斷。
        @param DeltaTime 這次 Heartbeat 經過的秒數。
    ]]
    local function _OnHeartbeat(DeltaTime)
        if _bStopped or not alive then return end
        if Window and Window.bDestroyed then _MovementAutomation.Stop(); return end
        _ElfKingTeleport.Update(DeltaTime)
        _SantaFollow.Update(DeltaTime)
    end

    --[[
        最後區域獨立更新，其他移動功能出錯或等待不會阻止重新定位。
        @param DeltaTime 這次 Heartbeat 經過的秒數。
    ]]
    local function _OnFinalHeartbeat(DeltaTime)
        if _bStopped or not alive then return end
        if Window and Window.bDestroyed then _MovementAutomation.Stop(); return end
        _FinalAreaTeleport.Update(DeltaTime)
    end

    --[[ 各連線只建立一次，卸載時由控制器與入口共同保證清理。 ]]
    function _MovementAutomation.Bind()
        if _bStopped then return end
        if not _HeartbeatConnection then
            _HeartbeatConnection = Run.Heartbeat:Connect(_OnHeartbeat)
            table.insert(connections, _HeartbeatConnection)
        end
        if not _FinalHeartbeatConnection then
            _FinalHeartbeatConnection = Run.Heartbeat:Connect(_OnFinalHeartbeat)
            table.insert(connections, _FinalHeartbeatConnection)
        end
    end

    --[[ 卸載時終止更新並清除三個控制器；只解除仍由自己持有的交接回呼。 ]]
    function _MovementAutomation.Stop()
        _bStopped = true
        if _HeartbeatConnection then _HeartbeatConnection:Disconnect(); _HeartbeatConnection = nil end
        if _FinalHeartbeatConnection then _FinalHeartbeatConnection:Disconnect(); _FinalHeartbeatConnection = nil end
        _SantaFollow.Stop()
        _ElfKingTeleport.Stop()
        _FinalAreaTeleport.Stop()
        if _ReleaseActivityHold == _FinalAreaTeleport.Release then _ReleaseActivityHold = nil end
    end
end



local function stop()
    if not alive then return end
    _MovementAutomation.Stop()
    _FpsBoost.Stop()
    _RegionTravel.Stop()
    _PresentCollector.Stop()
    _MouseLock.Stop()
    if cancelAdminGuard then cancelAdminGuard() end
    releaseAutoAttack()
    Run:UnbindFromRenderStep(autoRenderName)
    pcall(function() Run:Set3dRenderingEnabled(true) end)
    alive=false
    inventory=nil; ammoRows={}
    if rateCheckReady and checkRemote then
        local current=getCallback(checkRemote)
        if current==rateWrapper then pcall(function() checkRemote.OnClientInvoke=rateCallback end) end
    end
    for _, connection in ipairs(connections) do connection:Disconnect() end
    for _, item in ipairs(originals) do
        if item[1][item[2]]==item[4] then item[1][item[2]]=item[3] end
    end
    for tbl, fields in pairs(saved) do
        for key, entry in pairs(fields) do tbl[key]=entry.value end
    end
    for model in pairs(markers) do clearMarker(model) end
    resetLimbs(); clearItems(); resetDrinks(); clearBulletWalls(); restoreBossIntro()
    destroyFOV(); destroyAllOwned()
    targetCache={}; shotDataCache=setmetatable({},{__mode='k'})
    if Window and not Window.bDestroyed then Window:Destroy() end
    Env.__TWR_BJZ=nil
end
-- Group-based local exit rule. Non-members and Member-only users are allowed.
-- The modern roles API checks every assigned role, not just one legacy rank.
local ADMIN_GROUP_ID=2838077
local GroupService=game:GetService('GroupService')
local adminStatusTime=0
local function classifyAdminRoles(result)
    if type(result)~='table' or type(result.IsMember)~='boolean' then return nil,'群組回傳格式無效' end
    if not result.IsMember then return 'nonmember' end
    if type(result.Roles)~='table' or #result.Roles==0 then return nil,'社群成員缺少角色資料' end
    for _,role in ipairs(result.Roles) do
        if type(role)~='table' or type(role.Name)~='string' or type(role.Rank)~='number'
            or role.Name=='' or role.Rank<=0 then return nil,'角色名稱或等級資料無效' end
        local normalized=string.lower((role.Name:gsub('^%s+',''):gsub('%s+$','')))
        if normalized=='' then return nil,'角色名稱為空白' end
        if normalized~='member' then return 'staff',role.Name,role.Rank end
    end
    return 'member'
end
local function adminCheckActive(context,player)
    return alive and S.AdminGuard and context==adminContext and context.Active
        and (not player or (player~=LP and player.Parent==Players))
end
cancelAdminGuard=function()
    local context=adminContext
    if not context then return end
    context.Active=false
    context.Status=context.Detected and '已偵測到指定階層，正在退出' or '偵測已關閉'
    for timer in pairs(context.Timers) do
        pcall(task.cancel,timer)
        context.Timers[timer]=nil
    end
    context.Queue={}; context.Pending={}
end
local enqueueAdminCheck
local function inspectAdminPlayer(context,player)
    for attempt=1,3 do
        if not adminCheckActive(context,player) then return end
        local success,result=pcall(function()
            return GroupService:GetRolesInGroupAsync(player.UserId,ADMIN_GROUP_ID)
        end)
        if not adminCheckActive(context,player) then return end
        local category,name,rank
        if success then category,name,rank=classifyAdminRoles(result) end
        if category then
            context.Checked=context.Checked+1
            context.Records[player.UserId]={Category=category,Role=name,Rank=rank}
            if category=='staff' and not context.Detected then
                context.Detected={Name=player.Name,UserId=player.UserId,Role=name,Rank=rank}
                context.Status='偵測到 '..player.Name..'（'..name..'）'
                local message=string.format('[TWR] 偵測到社群 %d 的非 Member 階層，已自動退出。\n%s (@%s)｜%s｜Rank %d',
                    ADMIN_GROUP_ID,player.DisplayName,player.Name,name,rank)
                pcall(stop)
                local kicked,kickError=pcall(function() LP:Kick(message) end)
                if not kicked then warn('[TWR AdminGuard] 無法退出：'..tostring(kickError)) end
            else
                context.Status='已檢查 '..context.Checked..' 位玩家，監看新加入玩家'
            end
            return
        end
        context.Failures=context.Failures+1
        context.LastError=success and tostring(name) or tostring(result)
        context.Status='查詢失敗，重試 '..attempt..'/3'
        if attempt<3 then task.wait(attempt) end
    end
    if not adminCheckActive(context,player) then return end
    context.Status='部分玩家尚未確認，10 秒後重試'
    if not context.Warned and Window and not Window.bDestroyed then
        context.Warned=true
        Window:Notify({Title='社群階層查詢暫時失敗',Content='不會因查詢失敗而誤判；背景將重試，可複製 Debug 查看原因。'})
    end
    local timer
    timer=task.delay(10,function()
        context.Timers[timer]=nil
        if adminCheckActive(context,player) then enqueueAdminCheck(context,player,true) end
    end)
    context.Timers[timer]=true
end
local function pumpAdminChecks(context)
    while adminCheckActive(context) and context.Workers<3 and context.Queue[context.Head] do
        context.Workers=context.Workers+1
        task.spawn(function()
            while adminCheckActive(context) do
                local player=context.Queue[context.Head]
                if not player then break end
                context.Queue[context.Head]=false; context.Head=context.Head+1
                if adminCheckActive(context,player) then inspectAdminPlayer(context,player) end
                context.Pending[player]=nil
            end
            context.Workers=context.Workers-1
        end)
    end
end
enqueueAdminCheck=function(context,player,priority)
    if not adminCheckActive(context,player) or context.Pending[player] or context.Records[player.UserId] then return end
    context.Pending[player]=true
    if context.Head>#context.Queue then context.Queue={}; context.Head=1 end
    if priority then table.insert(context.Queue,context.Head,player)
    else context.Queue[#context.Queue+1]=player end
    pumpAdminChecks(context)
end
local function applyAdminGuard()
    if cancelAdminGuard then cancelAdminGuard() end
    if not alive or not S.AdminGuard then return end
    local context={Active=true,Queue={},Head=1,Pending={},Records={},Timers={},Workers=0,
        Checked=0,Failures=0,Status='正在檢查目前伺服器玩家'}
    adminContext=context
    for _,player in ipairs(Players:GetPlayers()) do enqueueAdminCheck(context,player) end
end
local function updateAdminStatus(dt)
    adminStatusTime=adminStatusTime+dt
    if not adminParagraph or adminStatusTime<1 then return end
    adminStatusTime=0
    local context=adminContext
    adminParagraph:Set('社群階層偵測狀態',string.format(
        '社群：%d｜允許階層：Member\n狀態：%s\n已檢查：%d｜查詢失敗：%d',
        ADMIN_GROUP_ID,S.AdminGuard and (context and context.Status or '等待啟動') or '已關閉',
        context and context.Checked or 0,context and context.Failures or 0))
end
connections[#connections+1]=Players.PlayerAdded:Connect(function(player)
    if adminContext then enqueueAdminCheck(adminContext,player,true) end
end)
connections[#connections+1]=Players.PlayerRemoving:Connect(function(player)
    if adminContext then
        adminContext.Pending[player]=nil
        adminContext.Records[player.UserId]=nil
    end
end)
Env.__TWR_BJZ={Stop=stop,Settings=S}
local setupOK, setupError=pcall(function()
    assert(Library.ConfigurationVersion == 2, "請同步更新 BjzUiLibrary_2.0.luau 後再執行")
    Window=Library:CreateWindow({Name='TWR · Delta',Brand='TWR',ConfigId="ThoseWhoRemain_" .. tostring(game.PlaceId), GameName = "ThoseWhoRemain", GameId = game.PlaceId, LegacyConfigIds = { 'TWR_Delta' },ToggleKey=Enum.KeyCode.Insert,OnUnload=stop})
    Window.ScreenGui.Parent=Parent
    local tab=Window:CreateTab('功能','settings')
    local gun=tab:CreateSection({Name='槍枝',Side='left'})
    local function toggle(section,label,key,description,callback)
        return section:CreateToggle({Name=label,Flag='TWR_'..key,bCurrentValue=S[key],Description=description,Callback=function(value)
            S[key]=value
            if callback then callback(value) end
        end})
    end
    toggle(gun,'無限彈藥','Ammo','逐次射擊後補回，並自動追蹤換槍與重生',function(value)
        if value then
            local success,message=scanAmmo()
            if not success then Window:Notify({Title='彈藥',Content=message}) end
        end
    end)
    local wallToggle=toggle(gun,'子彈穿牆','Wallbang',
        wallbangReady and '略過地圖、場景與地形；Silent Aim 可選取牆後殭屍' or '找不到相容子彈模組，已停用',
        function(value)
            if not wallbangReady then S.Wallbang=false end
            if not S.Wallbang then clearBulletWalls() end
        end)
    if not wallbangReady then wallToggle:SetEnabled(false) end
    toggle(gun,'無後座力','Recoil',nil,applyStats)
    toggle(gun,'全自動','Auto','半自動 → 自動；霰彈槍 → 自動霰彈槍',applyStats)
    local rateToggle=toggle(gun,'射速調整','FireRate',
        rateCheckReady and '已處理 GetCC 的 RPM 回報；伺服器仍可能限制射速' or '此執行器無法取得檢查回呼，射速調整已停用',
        function(value)
            if value and not rateCheckReady then
                S.FireRate=false
                Window:Notify({Title='射速調整不可用',Content='無法取得原始檢查回呼，維持原始射速。'})
            end
            applyStats()
        end)
    if not rateCheckReady then rateToggle:SetEnabled(false) end
    gun:CreateSlider({Name='射速倍率',Flag='TWR_FireRateMultiplier',Range={1,1000},Increment=.1,CurrentValue=S.FireRateMultiplier,
        Suffix='×',Callback=function(value)
            S.FireRateMultiplier=math.clamp(value,1,1000)
            applyStats()
        end})
    burstToggle=toggle(gun,'加速連射（實驗）','FastBurst',
        nativeFireCore and '正常射擊後追加發射；支援手動與自動攻擊，傷害須實測' or 'Delta 無法取得原始射擊函式，已停用',
        function(value)
            if not nativeFireCore then S.FastBurst=false end
        end)
    if not nativeFireCore then burstToggle:SetEnabled(false) end
    gun:CreateSlider({Name='每次額外發數',Flag='TWR_ExtraShots',Range={1,100},Increment=1,
        CurrentValue=S.ExtraShots,Callback=function(value) S.ExtraShots=math.clamp(math.floor(value),1,100) end})
    burstStatus=gun:CreateParagraph({Title='加速連射執行狀態',Content='等待射擊資料…'})
    gun:CreateButton({Name='複製 Debug 資訊',Callback=copyDebug})
    gun:CreateButton({Name='重新偵測連射函式',Callback=function()
        if burstQueued or burstRunning then return end
        nativeFireCore,burstResolveStatus=resolveFireCore()
        burstToggle:SetEnabled(nativeFireCore~=nil)
        if not nativeFireCore then S.FastBurst=false; burstToggle:Set(false,true) end
        burstDiag.Elapsed=1; updateBurstStatus(0)
    end})
    gun:CreateButton({Name='重設連射計數',Callback=function()
        burstDiag.Base=0; burstDiag.Calls=0; burstDiag.Projectiles=0; burstDiag.Skipped=0
        burstDiag.Reason='已重設，請開始射擊'; burstDiag.Elapsed=1; updateBurstStatus(0)
    end})
    gun:CreateButton({Name='重新掃描彈藥',Callback=function()
        local _,message=scanAmmo(); Window:Notify({Title='彈藥掃描',Content=message})
    end})
    local aim=tab:CreateSection({Name='殭屍 Silent Aim',Side='right'})
    toggle(aim,'Silent Aim','Silent','只調整本機玩家子彈方向，不移動鏡頭')
    local autoToggle=toggle(aim,'自動攻擊殭屍','AutoAttack','360° 自動射擊；觸發間隔隨射速倍率調整',function(value)
        if not autoAttackReady then S.AutoAttack=false end
        if not S.AutoAttack then releaseAutoAttack() end
    end)
    if not autoAttackReady then autoToggle:SetEnabled(false) end
    toggle(aim,'360° 目標選取','Aim360','手動射擊搭配 Silent Aim 時，也能選取鏡頭外目標')
    local function settingToggle(label,key)
        aim:CreateToggle({Name=label,Flag='TWR_'..key,bCurrentValue=S[key],Callback=function(v) S[key]=v end})
    end
    settingToggle('優先頭部','Head'); settingToggle('遮擋檢查','Visible'); settingToggle('顯示 FOV','ShowFOV')
    aim:CreateSlider({Name='FOV 半徑',Flag='TWR_FOV',Range={30,600},Increment=5,CurrentValue=S.FOV,Callback=function(v) S.FOV=v end})
    aim:CreateSlider({Name='最大距離 (studs)',Flag='TWR_Distance',Range={100,3000},Increment=50,CurrentValue=S.Distance,Callback=function(v) S.Distance=v end})
    local esp=tab:CreateSection({Name='殭屍 ESP',Side='left'})
    toggle(esp,'殭屍輪廓與距離','ESP','僅標示 Infected，不標示玩家或 Escort')
    local extras=Window:CreateTab('擴充功能','grid')
    local hitbox=extras:CreateSection({Name='殭屍命中範圍',Side='left'})
    toggle(hitbox,'擴大指定部位','Extender',nil,updateLimbs)
    hitbox:CreateDropdown({Name='目標部位',Flag='TWR_Limb',Options={'Head','Torso','Left Arm','Right Arm','Left Leg','Right Leg'},
        CurrentOption=S.Limb,Callback=function(value)
            resetLimbs(); S.Limb=value; updateLimbs()
        end})
    hitbox:CreateSlider({Name='部位大小 (studs)',Flag='TWR_LimbSize',Range={1,100},Increment=.5,CurrentValue=S.LimbSize,
        Callback=function(value) S.LimbSize=math.clamp(value,1,100); updateLimbs() end})
    hitbox:CreateSlider({Name='部位透明度',Flag='TWR_LimbTransparency',Range={0,1},Increment=.05,CurrentValue=S.LimbTransparency,
        Callback=function(value) S.LimbTransparency=value; updateLimbs() end})
    toggle(hitbox,'殭屍死亡時還原','ResetDead',nil,updateLimbs)
    local items=extras:CreateSection({Name='物品與補給',Side='right'})
    toggle(items,'物品 ESP','Items','標示 workspace.Ignore.Items 裡的物品',updateItems)
    toggle(items,'無限能量飲料','Energy','持續設定本機角色 Drinked；效果依遊戲判定',updateEnergy)
    local Activities=Window:CreateTab('聖誕活動','grid')
    local PresentsSection=Activities:CreateSection({Name='禮物拾取',Side='left'})
    toggle(PresentsSection,'自動拾取聖誕禮物','bAutoPresents',
        '自動 TP 到活動禮物旁；等待伺服器拾取後返回原位置',_PresentCollector.Apply)
    _PresentCollector.Paragraph=PresentsSection:CreateParagraph({Title='聖誕禮物拾取狀態',Content='已關閉'})
    local travel=Activities:CreateSection({Name='任務區域',Side='right'})
    toggle(travel,'自動進入下一個區域','bAutoRegions',
        '持續前往任務入口或出口；Boss 戰等待過關，最後登乘階段自動傳送到雪橇',_RegionTravel.Apply)
    _RegionTravel.Paragraph=travel:CreateParagraph({Title='自動區域傳送狀態',Content='已關閉'})
    local SantaSection=Activities:CreateSection({Name='聖誕老人',Side='left'})
    toggle(SantaSection,'自動傳送到聖誕老人旁邊','bAutoSanta',
        '最後防守跟隨聖誕老人；啟用最後區域重生傳送時讓出移動控制',_SantaFollow.Apply)
    _SantaFollow.Paragraph=SantaSection:CreateParagraph({Title='聖誕老人傳送狀態',Content='已關閉'})
    local ElfKingSection=Activities:CreateSection({Name='Elf King 重生傳送',Side='left'})
    toggle(ElfKingSection,'Elf King 重生傳送並固定位置','bElfKingTeleport',
        '僅 KILL THE ELF KING 階段；由重生點沿世界固定方向傳送並定位，不受第一人稱視角影響',_ElfKingTeleport.Apply)
    --[[
        選擇固定的世界方向；前 -Z、後 +Z、左 -X、右 +X，沿用原始重生位置。
        @param Value 前、後、左、右其中一項；預設為前。
    ]]
    ElfKingSection:CreateDropdown({Name='傳送方向',Flag='TWR_ElfKingDirection',Options={'前','後','左','右'},
        CurrentOption=S.ElfKingDirection,Callback=function(Value)
            S.ElfKingDirection=Value
            _ElfKingTeleport.Apply()
        end})
    --[[
        調整 Elf King 相對重生位置的水平距離；沿用舊距離旗標保存設定。
        @param Value 傳送距離，範圍 0–1000 studs。
    ]]
    ElfKingSection:CreateSlider({Name='傳送距離',Flag='TWR_ElfKingRightDistance',Range={0,1000},Increment=1,
        CurrentValue=S.ElfKingRightDistance,Suffix=' studs',Callback=function(Value)
            S.ElfKingRightDistance=Value
            _ElfKingTeleport.Apply()
        end})
    _ElfKingTeleport.Paragraph=ElfKingSection:CreateParagraph({Title='Elf King 重生傳送狀態',Content='已關閉'})
    local FinalAreaSection=Activities:CreateSection({Name='最後區域重生傳送',Side='right'})
    toggle(FinalAreaSection,'最後區域重生傳送','bFinalAreaTeleport',
        '進入／重生後依序執行四步並固定；方向採世界座標，與第一人稱視角無關',_FinalAreaTeleport.Apply)
    -- 前三步沿用原距離旗標，第 4 步新增獨立方向與距離；原設定不變。
    for Index, Step in ipairs({
        {DirectionKey='FinalAreaStep1Direction',DistanceKey='FinalAreaForwardDistance'},
        {DirectionKey='FinalAreaStep2Direction',DistanceKey='FinalAreaUpDistance'},
        {DirectionKey='FinalAreaStep3Direction',DistanceKey='FinalAreaBackDistance'},
        {DirectionKey='FinalAreaStep4Direction',DistanceKey='FinalAreaStep4Distance'},
    }) do
        --[[
            只更新這一步的方向，重新套用時沿用原始重生位置與朝向。
            @param Value 前、後、左、右、上、下其中一項。
        ]]
        FinalAreaSection:CreateDropdown({Name='第 '..Index..' 步方向',Flag='TWR_'..Step.DirectionKey,
            Options={'前','後','左','右','上','下'},CurrentOption=S[Step.DirectionKey],Callback=function(Value)
                S[Step.DirectionKey]=Value
                _FinalAreaTeleport.Apply()
            end})
        --[[
            只更新這一步的距離，保留四步的執行順序與各自方向。
            @param Value 此步傳送距離，範圍 0–1000 studs。
        ]]
        FinalAreaSection:CreateSlider({Name='第 '..Index..' 步距離',Flag='TWR_'..Step.DistanceKey,
            Range={0,1000},Increment=1,CurrentValue=S[Step.DistanceKey],Suffix=' studs',Callback=function(Value)
                S[Step.DistanceKey]=Value
                _FinalAreaTeleport.Apply()
            end})
    end
    _FinalAreaTeleport.Paragraph=FinalAreaSection:CreateParagraph({Title='最後區域重生傳送狀態',Content='已關閉'})
    local boss=extras:CreateSection({Name='Butcher BOSS',Side='right'})
    toggle(boss,'跳過 Butcher 出場演出','SkipBossIntro',
        '略過本機鏡頭與操作限制；演出期間能否造成傷害仍由伺服器決定',updateBossIntro)
    local system=tab:CreateSection({Name='控制',Side='right'})
    system:CreateParagraph({Title='滑鼠鎖定切換',Content='按 = 切換自由滑鼠與中央鎖定；輸入文字或開啟 Esc 選單時暫停接管。'})
    system:CreateButton({Name='卸載並還原',Callback=stop})
    -- The library restores initial controls silently. Synchronize runtime settings
    -- explicitly so restored toggles also activate features, not only their UI.
    local function applyConfiguration()
        local previousLimb=S.Limb
        targetCache={}; shotDataCache=setmetatable({},{__mode='k'})
        for key in pairs(S) do
            local control=Window.Flags['TWR_'..key]
            if control then S[key]=control:Get() end
        end
        if not nativeFireCore then S.FastBurst=false; burstToggle:Set(false,true) end
        S.ExtraShots=math.clamp(math.floor(S.ExtraShots),1,100)
        if not autoAttackReady then S.AutoAttack=false; autoToggle:Set(false,true) end
        if not S.AutoAttack then releaseAutoAttack() end
        S.FireRateMultiplier=math.clamp(S.FireRateMultiplier,1,1000)
        S.LimbSize=math.clamp(S.LimbSize,1,100)
        if not rateCheckReady then
            S.FireRate=false
            rateToggle:Set(false,true)
        end
        if not wallbangReady then
            S.Wallbang=false
            wallToggle:Set(false,true)
        end
        if not S.Wallbang then clearBulletWalls() end
        if previousLimb~=S.Limb then resetLimbs() end
        applyStats(); updateLimbs(); updateItems(); updateEnergy(); updateBossIntro(); applyRendering()
        if S.Ammo then scanAmmo() end
        applyAdminGuard()
        _FpsBoost.Apply()
        _PresentCollector.Apply()
        _RegionTravel.Apply()
        _SantaFollow.Apply()
        _ElfKingTeleport.Apply()
        _FinalAreaTeleport.Apply()
    end
    local configTab=Window:CreateTab('設定','settings')
    local configSection=configTab:CreateSection({Name='設定保存與載入',Side='full'})
    local adminSection=configTab:CreateSection({Name='指定社群階層自動退出',Side='full'})
    toggle(adminSection,'偵測非 Member 階層並退出','AdminGuard',
        '社群 2838077；非社群成員與 Member 不觸發，其他階層會讓本機玩家退出',applyAdminGuard)
    adminParagraph=adminSection:CreateParagraph({Title='社群階層偵測狀態',Content='準備查詢…'})
    adminSection:CreateButton({Name='重新檢查伺服器玩家',Callback=function()
        applyAdminGuard(); adminStatusTime=1; updateAdminStatus(0)
    end})
    toggle(configSection,'自動提高幀數','bFpsBoost',
        '移除非必要粒子、貼圖與光效，固定明亮早晨；關閉時還原，保留任務與互動物件',_FpsBoost.Apply)
    _FpsBoost.Paragraph=configSection:CreateParagraph({Title='FPS Boost 狀態',Content='準備收集幀率參考值…'})
    renderControl=toggle(configSection,'關閉 3D 渲染','Disable3D',
        '停止繪製 3D 場景；保留介面，關閉此開關即可恢復',applyRendering)
    configSection:CreateButton({Name='複製 Debug 資訊',Callback=copyDebug})
    configSection:CreateButton({Name='立即清理暫存資源',Callback=function()
        local before=optimization.RemovedInstances
        cleanupResources()
        Window:Notify({Title='資源清理完成',Content='本次移除 '..(optimization.RemovedInstances-before)..' 個腳本暫存 Instance。'})
    end})
    configSection:CreateButton({Name='儲存設定',Callback=function()
        local success,message=Window:SaveConfiguration()
        Window:Notify({Title=success and '儲存成功' or '儲存失敗',
            Content=success and '已保存功能開關、數值與介面設定。' or tostring(message)})
    end})
    configSection:CreateButton({Name='載入設定',Callback=function()
        -- Restore all controls before applying dependent functionality.
        local success,message=Window:LoadConfiguration(true)
        if success then applyConfiguration() end
        Window:Notify({Title=success and '載入成功' or '載入失敗',
            Content=success and '已載入並套用保存的設定。' or tostring(message)})
    end})
    applyConfiguration()
    if alive then _PresentCollector.Bind(); _MouseLock.Bind(); _RegionTravel.Bind(); _MovementAutomation.Bind() end
    if alive and not Window.bDestroyed then Window:Notify({Title='已載入',Content='已套用保存設定；社群階層偵測可在設定分頁切換。'}) end
end)
if not setupOK then stop(); error(setupError) end
if not alive then return end
-- Both frame boundaries and shot callbacks use the same cheap live-table refill.
Run:BindToRenderStep(autoRenderName,Enum.RenderPriority.Input.Value+1,function(dt)
    if not alive then return end
    _FpsBoost.Sample(dt)
    refillAmmo()
    if not S.Disable3D then updateAutoAttack(dt) end
end)
local espTime,extrasTime,cleanupTime=0,0,0
connections[#connections+1]=Run.Heartbeat:Connect(function(dt)
    if not alive then return end
    if Window.bDestroyed then stop(); return end
    refillAmmo()
    updateBurstStatus(dt)
    updateAdminStatus(dt)
    _PresentCollector.Update(dt)
    -- Keep our automation polling when 3D rendering is disabled.
    if S.Disable3D then updateAutoAttack(dt) end
    if S.Ammo and not inventory and os.clock()>=fallbackScanAt then
        fallbackScanAt=os.clock()+5
        scanAmmo()
    end
    extrasTime=extrasTime+dt
    if extrasTime>=.1 then
        extrasTime=0; updateLimbs(); updateItems(); updateEnergy()
    end
    cleanupTime=cleanupTime+dt
    if cleanupTime>=1 then cleanupTime=0; cleanupResources() end
    local cam=workspace.CurrentCamera
    if not cam then destroyFOV(); return end
    updateFOV(cam)
    espTime=espTime+dt
    if espTime>=.1 then espTime=0; updateMarkers(cam) end
end)
