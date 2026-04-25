LotusIntro = LotusIntro or {}
LotusIntro.Scene = {}

-- Tracking handles dla teardown
local entities = {
    playerPed = nil,
    swatCop = nil,
    helicopter = nil,
}

local worldPopThread = nil
local worldPopActive = false
local realPlayerHidden = false

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:scene] ' .. tostring(msg))
    end
end

-- Ładuje model z timeout. Zwraca hash (number) lub nil.
function LotusIntro.Scene.loadModelAsync(modelName, timeoutMs)
    local hash = type(modelName) == 'string' and GetHashKey(modelName) or modelName
    if HasModelLoaded(hash) then return hash end

    RequestModel(hash)
    local deadline = GetGameTimer() + (timeoutMs or Config.Streaming.modelLoadTimeoutMs)
    while not HasModelLoaded(hash) and GetGameTimer() < deadline do
        Wait(50)
        RequestModel(hash)
    end

    if HasModelLoaded(hash) then
        return hash
    else
        debug('FAIL loadModel: ' .. tostring(modelName))
        return nil
    end
end

-- Preload wszystkich modeli przed startem cutscenki.
-- Modele freemode preloaded dla późniejszych M↔F swapów (sekcja 6 spec).
function LotusIntro.Scene.preloadAllModels()
    debug('preloading models...')
    local models = {
        'mp_m_freemode_01',
        'mp_f_freemode_01',
        Config.SwatCop.model,
        Config.Helicopter.model,
    }
    for _, name in ipairs(models) do
        local h = LotusIntro.Scene.loadModelAsync(name, Config.Streaming.modelLoadTimeoutMs)
        if not h then
            debug('preload PARTIAL FAIL: ' .. name)
        end
    end
    debug('preload done')
end

-- Akcesor entities dla appearance.lua i main.lua
function LotusIntro.Scene.getEntitiesAll()
    return entities
end

function LotusIntro.Scene.setPlayerPed(ped)
    entities.playerPed = ped
end

-- =====================================================================
-- Apply skin helpers (qbx_core skin format)
-- =====================================================================
-- skinData może mieć: components[i] = {drawable, texture}, headOverlays[i] = {value, opacity}, headBlend = {...}
function LotusIntro.Scene.applyComponents(ped, skinData)
    if not skinData or not skinData.components then return end
    for compId, data in pairs(skinData.components) do
        local id = tonumber(compId)
        if id then
            SetPedComponentVariation(ped, id, data.drawable or 0, data.texture or 0, 0)
        end
    end
end

function LotusIntro.Scene.applyHeadOverlay(ped, skinData)
    if not skinData or not skinData.headOverlays then return end
    for overlayId, data in pairs(skinData.headOverlays) do
        local id = tonumber(overlayId)
        if id then
            SetPedHeadOverlay(ped, id, data.value or 0, data.opacity or 1.0)
            if data.color then
                SetPedHeadOverlayColor(ped, id, data.colorType or 1, data.color, data.secondColor or 0)
            end
        end
    end
end

function LotusIntro.Scene.applyHeadBlend(ped, skinData)
    if not skinData or not skinData.headBlend then return end
    local b = skinData.headBlend
    SetPedHeadBlendData(
        ped,
        b.shapeFirst or 0, b.shapeSecond or 0, b.shapeThird or 0,
        b.skinFirst or 0, b.skinSecond or 0, b.skinThird or 0,
        b.shapeMix or 0.5, b.skinMix or 0.5, b.thirdMix or 0.0,
        false
    )
end

-- Default fallback dla nowych graczy bez postaci
function LotusIntro.Scene.applyDefaultSkin(ped, gender)
    -- Minimal sensible default — biała koszulka, jeansy
    SetPedComponentVariation(ped, 0, 0, 0, 0)   -- face
    SetPedComponentVariation(ped, 2, 0, 0, 0)   -- hair
    SetPedComponentVariation(ped, 3, 0, 0, 0)   -- torso
    SetPedComponentVariation(ped, 4, 0, 0, 0)   -- legs
    SetPedComponentVariation(ped, 6, 0, 0, 0)   -- shoes
    SetPedComponentVariation(ped, 8, 15, 0, 0)  -- undershirt
    SetPedComponentVariation(ped, 11, 15, 0, 0) -- torso2
end

-- =====================================================================
-- Spawn player preview ped at crane edge
-- =====================================================================
function LotusIntro.Scene.spawnPlayerPed(skinData, gender)
    local modelName = (gender == 1) and 'mp_f_freemode_01' or 'mp_m_freemode_01'
    local hash = LotusIntro.Scene.loadModelAsync(modelName)
    if not hash then
        debug('spawnPlayerPed FAIL: model load failed')
        return nil
    end

    local pos = Config.PlayerPed.coords
    local ped = CreatePed(4, hash, pos.x, pos.y, pos.z - 1.0, Config.PlayerPed.heading, false, true)
    if not DoesEntityExist(ped) then
        debug('spawnPlayerPed FAIL: CreatePed returned invalid')
        return nil
    end

    SetEntityInvincible(ped, true)
    SetEntityCollision(ped, false, false)
    SetPedCanRagdoll(ped, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityAsMissionEntity(ped, true, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedConfigFlag(ped, 32, true) -- ped używa pełnych anim sets

    -- Apply skin albo fallback
    if skinData then
        LotusIntro.Scene.applyHeadBlend(ped, skinData)
        LotusIntro.Scene.applyComponents(ped, skinData)
        LotusIntro.Scene.applyHeadOverlay(ped, skinData)
    else
        LotusIntro.Scene.applyDefaultSkin(ped, gender or 0)
    end

    -- Scenariusz "siedzenie z nogami w dół"
    Wait(100)
    ClearPedTasks(ped)
    Wait(100)
    TaskStartScenarioInPlace(ped, Config.PlayerPed.scenario, 0, true)

    LotusIntro.Scene.setPlayerPed(ped)
    debug('player ped spawned: handle=' .. ped .. ' model=' .. modelName)
    return ped
end

-- =====================================================================
-- Spawn SWAT cop with weapon + aim at player ped
-- =====================================================================
function LotusIntro.Scene.spawnSwatCop(playerPed)
    local hash = LotusIntro.Scene.loadModelAsync(Config.SwatCop.model)
    if not hash then
        debug('spawnSwatCop FAIL: model load failed (' .. Config.SwatCop.model .. ')')
        return nil
    end

    local pos = Config.SwatCop.coords
    local cop = CreatePed(4, hash, pos.x, pos.y, pos.z - 1.0, Config.SwatCop.heading, false, true)
    if not DoesEntityExist(cop) then
        debug('spawnSwatCop FAIL: CreatePed returned invalid')
        return nil
    end

    SetEntityInvincible(cop, true)
    SetPedCanRagdoll(cop, false)
    SetBlockingOfNonTemporaryEvents(cop, true)
    SetEntityAsMissionEntity(cop, true, true)
    SetPedAccuracy(cop, 100)

    -- Daj broń
    GiveWeaponToPed(cop, GetHashKey(Config.SwatCop.weapon), 250, false, true)

    -- Aim na peda gracza
    if playerPed and DoesEntityExist(playerPed) then
        TaskAimGunAtEntity(cop, playerPed, -1, false)
    end

    entities.swatCop = cop
    debug('SWAT cop spawned: handle=' .. cop)
    return cop
end

-- =====================================================================
-- Spawn police helicopter (hovering, searchlight, siren)
-- =====================================================================
function LotusIntro.Scene.spawnHelicopter()
    local hash = LotusIntro.Scene.loadModelAsync(Config.Helicopter.model)
    if not hash then
        debug('spawnHelicopter FAIL: ' .. Config.Helicopter.model .. ' load failed — DEGRADED scene without heli')
        return nil
    end

    local pos = Config.Helicopter.coords
    local heli = CreateVehicle(hash, pos.x, pos.y, pos.z, Config.Helicopter.heading, false, true)
    if not DoesEntityExist(heli) then
        debug('spawnHelicopter FAIL: CreateVehicle returned invalid')
        return nil
    end

    SetVehicleEngineOn(heli, true, true, false)
    SetHeliBladesFullSpeed(heli)
    FreezeEntityPosition(heli, true)
    SetEntityInvincible(heli, true)
    SetEntityAsMissionEntity(heli, true, true)

    if Config.Helicopter.searchlight then
        SetVehicleSearchlight(heli, true, true)
    end
    if Config.Helicopter.siren then
        SetVehicleSiren(heli, true)
    end

    entities.helicopter = heli
    debug('helicopter spawned: handle=' .. heli)
    return heli
end

-- =====================================================================
-- World state: time, weather, wind override
-- =====================================================================
function LotusIntro.Scene.setupWorldState()
    NetworkOverrideClockTime(Config.WorldState.timeH, Config.WorldState.timeM, 0)
    SetWeatherTypeNowPersist(Config.WorldState.weather)
    SetWeatherTypePersist(Config.WorldState.weather)
    SetWeatherTypeNow(Config.WorldState.weather)
    ClearOverrideWeather()
    SetWeatherTypePersist(Config.WorldState.weather)  -- redundant safety
    SetWind(0.0)
    SetWindSpeed(0.0)
    SetWindDirection(0.0)
    debug('world state set: time=' .. Config.WorldState.timeH .. ':00 weather=' .. Config.WorldState.weather)
end

function LotusIntro.Scene.clearWorldState()
    NetworkClearClockTimeOverride()
    ClearWeatherTypePersist()
    ClearOverrideWeather()
    debug('world state cleared')
end

-- =====================================================================
-- World population disable loop (per-frame multiplier zero)
-- =====================================================================
function LotusIntro.Scene.startWorldPopulationDisableLoop()
    if worldPopActive then return end
    worldPopActive = true

    worldPopThread = CreateThread(function()
        while worldPopActive do
            SetPedDensityMultiplierThisFrame(0.0)
            SetVehicleDensityMultiplierThisFrame(0.0)
            SetRandomVehicleDensityMultiplierThisFrame(0.0)
            SetParkedVehicleDensityMultiplierThisFrame(0.0)
            SetScenarioPedDensityMultiplierThisFrame(0.0, 0.0)
            Wait(0)
        end
    end)
    debug('world pop disable loop started')
end

function LotusIntro.Scene.stopWorldPopulationDisableLoop()
    worldPopActive = false
    worldPopThread = nil
    debug('world pop disable loop stopped')
end

-- =====================================================================
-- Pre-streaming scene area (eliminates texture flicker)
-- =====================================================================
function LotusIntro.Scene.preStreamSceneArea()
    local p = Config.PlayerPed.coords
    NewLoadSceneStartSphere(p.x, p.y, p.z, Config.Streaming.preStreamRadius, 0)
    local deadline = GetGameTimer() + Config.Streaming.preStreamTimeoutMs
    while not IsNewLoadSceneLoaded() and GetGameTimer() < deadline do
        Wait(0)
    end
    NewLoadSceneStop()
    if IsNewLoadSceneLoaded() then
        debug('pre-stream OK')
    else
        debug('pre-stream TIMEOUT — degraded')
    end
end

-- =====================================================================
-- Real player ped — hide off-map during cutscene, restore after
-- =====================================================================
function LotusIntro.Scene.hideRealPlayerPed()
    if realPlayerHidden then return end
    realPlayerHidden = true

    local realPed = PlayerPedId()
    local off = Config.RealPlayer.offMapCoords
    SetEntityCoords(realPed, off.x, off.y, off.z, false, false, false, false)
    SetEntityVisible(realPed, false, false)
    SetEntityAlpha(realPed, 0, false)
    FreezeEntityPosition(realPed, true)
    SetEntityInvincible(realPed, true)
    SetEntityCollision(realPed, false, false)
    SetPlayerInvincible(PlayerId(), true)
    debug('real player hidden + offmap')
end

function LotusIntro.Scene.restoreRealPlayerPed()
    if not realPlayerHidden then return end
    realPlayerHidden = false

    local realPed = PlayerPedId()
    SetEntityVisible(realPed, true, false)
    SetEntityAlpha(realPed, 255, false)
    ResetEntityAlpha(realPed)
    FreezeEntityPosition(realPed, false)
    SetEntityCollision(realPed, true, true)
    SetEntityInvincible(realPed, false)
    SetPlayerInvincible(PlayerId(), false)
    debug('real player restored')
end

-- =====================================================================
-- Full scene teardown (called by main.lua on charselect confirm or onResourceStop)
-- =====================================================================
function LotusIntro.Scene.teardownScene()
    debug('teardownScene START')

    -- Stop world pop loop
    LotusIntro.Scene.stopWorldPopulationDisableLoop()

    -- Delete spawned entities (kolejność: cop → ped → heli żeby cop nie szukał aim target)
    if entities.swatCop and DoesEntityExist(entities.swatCop) then
        ClearPedTasks(entities.swatCop)
        DeleteEntity(entities.swatCop)
    end
    entities.swatCop = nil

    if entities.playerPed and DoesEntityExist(entities.playerPed) then
        ClearPedTasks(entities.playerPed)
        DeleteEntity(entities.playerPed)
    end
    entities.playerPed = nil

    if entities.helicopter and DoesEntityExist(entities.helicopter) then
        DeleteEntity(entities.helicopter)
    end
    entities.helicopter = nil

    -- Clear world overrides
    LotusIntro.Scene.clearWorldState()

    -- Restore real player
    LotusIntro.Scene.restoreRealPlayerPed()

    debug('teardownScene DONE')
end
