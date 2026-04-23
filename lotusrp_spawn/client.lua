local cinematicCam = nil
local cinematicActive = false
local spawnReady = false
local introFinished = false
local handedOff = false

local previewPed = nil

-- v2 camera / scene state (declared early so all closures can close over them)
local v2Cam = nil
local v2CamActive = false
local v2CurrentPhase = nil
local sceneActive = false
local iplLoaded = false

-- v2 sequence forward declarations (defined after scene/camera helpers below)
local startV2SpawnSequence
local endV2SpawnSequence

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_spawn] ' .. tostring(msg))
    end
end

local function setPlayerInvisible(ped, invisible)
    SetEntityVisible(ped, not invisible, false)
    SetEntityAlpha(ped, invisible and 0 or 255, false)
end

local function loadModelAsync(modelHash)
    if type(modelHash) == 'string' then
        modelHash = GetHashKey(modelHash)
    end
    if HasModelLoaded(modelHash) then return modelHash end

    RequestModel(modelHash)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(modelHash) and GetGameTimer() < timeout do
        RequestModel(modelHash)
        Wait(50)
    end
    return HasModelLoaded(modelHash) and modelHash or nil
end

local function dressPedDefault(ped, gender)
    if gender == 1 then
        SetPedComponentVariation(ped, 0, 0, 0, 0)
        SetPedComponentVariation(ped, 2, 0, 0, 0)
        SetPedComponentVariation(ped, 3, 0, 0, 0)
        SetPedComponentVariation(ped, 4, 15, 0, 0)
        SetPedComponentVariation(ped, 6, 35, 0, 0)
        SetPedComponentVariation(ped, 8, 15, 0, 0)
        SetPedComponentVariation(ped, 11, 15, 0, 0)
    else
        SetPedComponentVariation(ped, 0, 0, 0, 0)
        SetPedComponentVariation(ped, 2, 1, 0, 0)
        SetPedComponentVariation(ped, 3, 0, 0, 0)
        SetPedComponentVariation(ped, 4, 14, 0, 0)
        SetPedComponentVariation(ped, 6, 34, 0, 0)
        SetPedComponentVariation(ped, 8, 15, 0, 0)
        SetPedComponentVariation(ped, 11, 15, 0, 0)
    end
end

local function destroyPreviewPed()
    if previewPed and DoesEntityExist(previewPed) then
        ClearPedTasks(previewPed)
        DeleteEntity(previewPed)
    end
    previewPed = nil
end

local function spawnPreviewPed()
    if not Config.PreviewPed.enabled then return end
    destroyPreviewPed()

    local modelName = Config.PreviewPed.defaultModel
    debug('Spawning preview ped: ' .. tostring(modelName))

    local modelHash = loadModelAsync(modelName)
    if not modelHash then
        debug('FAIL: could not load model')
        return
    end

    local pos = Config.PreviewPed.coords

    previewPed = CreatePed(4, modelHash, pos.x, pos.y, pos.z - 1.0, Config.PreviewPed.heading, false, true)
    if not DoesEntityExist(previewPed) then
        debug('FAIL: CreatePed returned invalid')
        return
    end

    SetEntityInvincible(previewPed, true)
    SetEntityCollision(previewPed, false, false)
    SetPedCanRagdoll(previewPed, false)
    SetBlockingOfNonTemporaryEvents(previewPed, true)
    SetEntityAsMissionEntity(previewPed, true, true)
    SetPedDefaultComponentVariation(previewPed)
    SetPedFleeAttributes(previewPed, 0, false)
    SetPedConfigFlag(previewPed, 32, true)

    dressPedDefault(previewPed, 0)

    Wait(100)
    ClearPedTasks(previewPed)
    Wait(100)
    TaskStartScenarioInPlace(previewPed, Config.PreviewPed.emote, 0, true)

    SetModelAsNoLongerNeeded(modelHash)

    debug('Preview ped spawned at barierka')
end

local function prepPlayer()
    local ped = PlayerPedId()
    local pos = Config.Location.playerSpawn

    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    local attempts = 0
    while not HasCollisionLoadedAroundEntity(ped) and attempts < 50 do
        Wait(100)
        attempts = attempts + 1
    end

    SetEntityCoords(ped, pos.x + 3.0, pos.y + 3.0, pos.z + 2.0, false, false, false, false)
    SetEntityHeading(ped, Config.Location.playerHeading)

    if Config.Player.frozen then FreezeEntityPosition(ped, true) end
    if Config.Player.invincible then SetEntityInvincible(ped, true) end
    if Config.Player.noCollision then SetEntityCollision(ped, false, false) end
    if Config.Player.invisible then setPlayerInvisible(ped, true) end

    NetworkSetEntityInvisibleToNetwork(ped, true)

    debug('Player prepped at ' .. tostring(pos))
end

local function setWorldState()
    if Config.Location.worldTime then
        NetworkOverrideClockTime(Config.Location.worldTime, 0, 0)
    end
    if Config.Location.worldWeather then
        ClearOverrideWeather()
        ClearWeatherTypePersist()
        SetWeatherTypeNowPersist(Config.Location.worldWeather)
        SetWeatherTypeNow(Config.Location.worldWeather)
    end
    debug('World state set')
end

local function showCinematicBars()
    SendNUIMessage({
        action = 'showBars',
        barHeightPercent = Config.Cinematic.barHeightPercent,
        fadeInMs = Config.Cinematic.fadeInMs,
    })
end

local function hideCinematicBars()
    SendNUIMessage({
        action = 'hideBars',
        fadeOutMs = Config.Cinematic.fadeOutMs,
    })
end

local function startCinematicCamera()
    if cinematicActive then return end
    cinematicActive = true

    local focus = Config.Location.focusPoint
    local cam = Config.Camera

    local initialX = focus.x + math.cos(math.rad(cam.startAngle)) * cam.startRadius
    local initialY = focus.y + math.sin(math.rad(cam.startAngle)) * cam.startRadius
    local initialZ = focus.z + cam.height

    cinematicCam = CreateCamWithParams(
        'DEFAULT_SCRIPTED_CAMERA',
        initialX, initialY, initialZ,
        0.0, 0.0, 0.0,
        cam.fov,
        false, 0
    )

    PointCamAtCoord(
        cinematicCam,
        focus.x + cam.lookOffset.x,
        focus.y + cam.lookOffset.y,
        focus.z + cam.lookOffset.z
    )

    SetCamActive(cinematicCam, true)
    RenderScriptCams(true, false, 0, true, true)

    debug('Cinematic camera activated')

    CreateThread(function()
        local startTime = GetGameTimer()

        while cinematicActive and not handedOff do
            local elapsedSec = (GetGameTimer() - startTime) / 1000.0
            local angle = cam.startAngle + (elapsedSec * cam.rotationSpeed * 10.0)
            local zoomPhase = (elapsedSec % cam.zoomCycleSeconds) / cam.zoomCycleSeconds
            local zoomCurve = 0.5 - 0.5 * math.cos(zoomPhase * 2 * math.pi)
            local radius = cam.startRadius + (cam.endRadius - cam.startRadius) * zoomCurve

            local x = focus.x + math.cos(math.rad(angle)) * radius
            local y = focus.y + math.sin(math.rad(angle)) * radius
            local z = focus.z + cam.height

            SetCamCoord(cinematicCam, x, y, z)
            PointCamAtCoord(
                cinematicCam,
                focus.x + cam.lookOffset.x,
                focus.y + cam.lookOffset.y,
                focus.z + cam.lookOffset.z
            )

            Wait(0)
        end

        debug('Camera orbit loop exited (handedOff=' .. tostring(handedOff) .. ')')
    end)
end

local function stopCinematicCamera()
    cinematicActive = false
    Wait(50)
    if cinematicCam then
        RenderScriptCams(false, false, 0, true, true)
        DestroyCam(cinematicCam, false)
        cinematicCam = nil
        debug('Cinematic camera destroyed')
    end
end

local function disableControlsLoop()
    CreateThread(function()
        while cinematicActive do
            DisableAllControlActions(0)
            DisableAllControlActions(1)
            DisableAllControlActions(2)
            EnableControlAction(0, 245, true)
            Wait(0)
        end
    end)
end

local function startSpawnSequence()
    debug('Starting spawn sequence')
    introFinished = false
    handedOff = false

    prepPlayer()
    setWorldState()
    spawnPreviewPed()
    startCinematicCamera()
    showCinematicBars()
    disableControlsLoop()

    spawnReady = true
    TriggerEvent('lotusrp:spawn:cameraReady')
    debug('Camera ready - starting intro delay (' .. Config.Cinematic.introDurationMs .. 'ms)')

    CreateThread(function()
        Wait(Config.Cinematic.introDurationMs)
        introFinished = true
        TriggerEvent('lotusrp:spawn:introFinished')
        TriggerEvent('lotusrp:spawn:ready')
        debug('Intro finished - UI resources can now show')
    end)
end

local function endSpawnSequence()
    debug('Ending spawn sequence')

    hideCinematicBars()
    stopCinematicCamera()
    destroyPreviewPed()

    local ped = PlayerPedId()
    if Config.Player.frozen then FreezeEntityPosition(ped, false) end
    if Config.Player.invincible then SetEntityInvincible(ped, false) end
    if Config.Player.noCollision then SetEntityCollision(ped, true, true) end
    if Config.Player.invisible then setPlayerInvisible(ped, false) end

    NetworkSetEntityInvisibleToNetwork(ped, false)

    spawnReady = false
    introFinished = false
    handedOff = false
    TriggerEvent('lotusrp:spawn:ended')
end

AddEventHandler('lotusrp:splash:finished', function()
    debug('Splash finished, starting V2 spawn sequence')
    startV2SpawnSequence()
end)

RegisterNetEvent('lotusrp:spawn:end', function()
    endSpawnSequence()
end)

exports('IsSpawnReady', function() return spawnReady end)
exports('IsIntroFinished', function() return introFinished end)
exports('WaitForSpawn', function()
    while not spawnReady do Wait(100) end
    return true
end)
exports('WaitForIntro', function()
    while not introFinished do Wait(100) end
    return true
end)
exports('EndSpawnSequence', function() endSpawnSequence() end)
exports('GetCinematicCamera', function() return v2Cam end)
exports('GetFocusPoint', function() return Config.Location.focusPoint end)
exports('GetPreviewPed', function() return previewPed end)

exports('HandOffCamera', function()
    debug('Camera handed off to another resource')
    handedOff = true
    return v2Cam
end)

exports('HideCinematicBars', function() hideCinematicBars() end)

exports('UpdatePreviewPedAppearance', function(skinData, gender)
    if not previewPed or not DoesEntityExist(previewPed) then
        debug('UpdatePreviewPedAppearance called but no previewPed')
        return false
    end

    local needNewModel = false
    local currentModel = GetEntityModel(previewPed)
    local expectedModel = (gender == 1) and GetHashKey('mp_f_freemode_01') or GetHashKey('mp_m_freemode_01')

    if currentModel ~= expectedModel then
        needNewModel = true
    end

    if needNewModel then
        local modelName = (gender == 1) and 'mp_f_freemode_01' or 'mp_m_freemode_01'
        local modelHash = loadModelAsync(modelName)
        if not modelHash then return false end

        destroyPreviewPed()
        Wait(100)

        local pos = Config.PreviewPed.coords
        previewPed = CreatePed(4, modelHash, pos.x, pos.y, pos.z - 1.0, Config.PreviewPed.heading, false, true)

        SetEntityInvincible(previewPed, true)
        SetEntityCollision(previewPed, false, false)
        SetPedCanRagdoll(previewPed, false)
        SetBlockingOfNonTemporaryEvents(previewPed, true)
        SetEntityAsMissionEntity(previewPed, true, true)
        SetPedDefaultComponentVariation(previewPed)
        SetPedConfigFlag(previewPed, 32, true)

        SetModelAsNoLongerNeeded(modelHash)
    end

    if skinData and type(skinData) == 'table' then
        pcall(function()
            if exports['illenium-appearance'] then
                exports['illenium-appearance']:setPedAppearance(previewPed, skinData)
            end
        end)
    else
        dressPedDefault(previewPed, gender or 0)
    end

    ClearPedTasks(previewPed)
    Wait(100)
    TaskStartScenarioInPlace(previewPed, Config.PreviewPed.emote, 0, true)

    return true
end)

RegisterCommand('lotusrp_spawn_test', function()
    if sceneActive then
        endV2SpawnSequence()
    else
        startV2SpawnSequence()
    end
end, false)

RegisterCommand('lotusrp_spawn_end', function()
    endV2SpawnSequence()
end, false)

RegisterCommand('lotusrp_spawn_status', function()
    debug('cinematicActive=' .. tostring(cinematicActive))
    debug('spawnReady=' .. tostring(spawnReady))
    debug('introFinished=' .. tostring(introFinished))
    debug('handedOff=' .. tostring(handedOff))
    debug('previewPed=' .. tostring(previewPed))
    if previewPed and DoesEntityExist(previewPed) then
        local c = GetEntityCoords(previewPed)
        debug('Preview ped at: ' .. c.x .. ', ' .. c.y .. ', ' .. c.z)
    end
end, false)

-- ============================================================
-- v2 scene loading (per 2026-04-23 spec)
-- ============================================================

local function loadSceneIpl()
    if iplLoaded then return true end

    debug('v2: loading MP DLC maps...')
    LoadMpDlcMaps()

    debug('v2: requesting IPL ' .. Config.Scene.ipl)
    RequestIpl(Config.Scene.ipl)

    local timeout = GetGameTimer() + 5000
    while not IsIplActive(Config.Scene.ipl) and GetGameTimer() < timeout do
        Wait(100)
    end

    if not IsIplActive(Config.Scene.ipl) then
        debug('v2: FAIL — IPL did not activate within 5s')
        return false
    end

    iplLoaded = true
    debug('v2: IPL active')
    return true
end

local function unloadSceneIpl()
    if not iplLoaded then return end
    RemoveIpl(Config.Scene.ipl)
    iplLoaded = false
    debug('v2: IPL removed')
end

local function applyWorldStateV2()
    NetworkOverrideClockTime(
        Config.WorldState.timeH,
        Config.WorldState.timeM,
        0
    )
    ClearOverrideWeather()
    ClearWeatherTypePersist()
    SetWeatherTypeNowPersist(Config.WorldState.weather)
    SetWeatherTypeNow(Config.WorldState.weather)
    debug('v2: world state applied (time ' .. Config.WorldState.timeH .. ':00, weather ' .. Config.WorldState.weather .. ')')
end

local function positionPlayerAtWindow()
    local ped = PlayerPedId()
    local pos = Config.LoftPed.coords

    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    local attempts = 0
    while not HasCollisionLoadedAroundEntity(ped) and attempts < 50 do
        Wait(100)
        attempts = attempts + 1
    end

    SetEntityCoords(ped, pos.x, pos.y, pos.z, false, false, false, false)
    SetEntityHeading(ped, Config.LoftPed.heading)

    if Config.Player.frozen     then FreezeEntityPosition(ped, true) end
    if Config.Player.invincible then SetEntityInvincible(ped, true) end
    if Config.Player.noCollision then SetEntityCollision(ped, false, false) end
    if Config.Player.invisible  then setPlayerInvisible(ped, true) end
    NetworkSetEntityInvisibleToNetwork(ped, true)

    ClearPedTasks(ped)
    Wait(200)
    TaskStartScenarioInPlace(ped, Config.LoftPed.scenario, 0, true)

    debug('v2: player positioned at window with scenario ' .. Config.LoftPed.scenario)
end

local tvProp = nil
local tvDui = nil
local tvTxd = nil

local function spawnTvWithLogo()
    -- Spawn TV prop
    local modelHash = loadModelAsync(Config.Tv.model)
    if not modelHash then
        debug('v2: FAIL — could not load TV model ' .. Config.Tv.model)
        return false
    end

    local p = Config.Tv.coords
    tvProp = CreateObject(modelHash, p.x, p.y, p.z, false, true, false)
    SetEntityHeading(tvProp, Config.Tv.heading)
    FreezeEntityPosition(tvProp, true)
    SetModelAsNoLongerNeeded(modelHash)
    debug('v2: TV prop spawned')

    -- Create DUI
    tvDui = CreateDui(Config.Tv.logoUrl, 1920, 1080)
    if not tvDui then
        debug('v2: FAIL — CreateDui returned nil')
        return false
    end

    -- Create runtime txd + texture from DUI
    tvTxd = CreateRuntimeTxd(Config.Tv.textureDict)
    local duiHandle = GetDuiHandle(tvDui)
    CreateRuntimeTextureFromDuiHandle(tvTxd, Config.Tv.textureName, duiHandle)

    -- Replace TV screen texture
    AddReplaceTexture(
        Config.Tv.model,
        Config.Tv.targetModelTexture,
        Config.Tv.textureDict,
        Config.Tv.textureName
    )

    debug('v2: TV logo DUI attached')
    return true
end

local function destroyTv()
    if tvProp and DoesEntityExist(tvProp) then
        RemoveReplaceTexture(Config.Tv.model, Config.Tv.targetModelTexture)
        DeleteEntity(tvProp)
    end
    tvProp = nil

    if tvDui then
        DestroyDui(tvDui)
        tvDui = nil
    end
    -- tvTxd nie ma explicit destroy — GCowane przez game
    tvTxd = nil
    debug('v2: TV destroyed')
end

RegisterCommand('lotusrp_spawn_v2_scene_test', function()
    debug('v2 scene test: full scene (IPL + world + player + TV)')
    if loadSceneIpl() then
        applyWorldStateV2()
        Wait(500)
        positionPlayerAtWindow()
        Wait(300)
        spawnTvWithLogo()
        debug('v2 scene test: complete')
    end
end, false)

RegisterCommand('lotusrp_spawn_v2_scene_cleanup', function()
    destroyTv()
    unloadSceneIpl()
    local ped = PlayerPedId()
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    SetEntityCollision(ped, true, true)
    setPlayerInvisible(ped, false)
    NetworkSetEntityInvisibleToNetwork(ped, false)
    ClearPedTasks(ped)
    debug('v2 scene test: cleaned up')
end, false)

-- ============================================================
-- v2 waypoint camera system (per 2026-04-23 spec §4)
-- ============================================================

local function createCamFromWaypoint(wp)
    return CreateCamWithParams(
        'DEFAULT_SCRIPTED_CAMERA',
        wp.coords.x, wp.coords.y, wp.coords.z,
        wp.rot.x, wp.rot.y, wp.rot.z,
        wp.fov,
        false, 0
    )
end

local function runWaypointSequence(onPhaseEnter)
    local waypoints = Config.CameraWaypoints
    if #waypoints == 0 then
        debug('v2: no waypoints configured')
        return
    end

    v2Cam = createCamFromWaypoint(waypoints[1])
    SetCamActive(v2Cam, true)
    RenderScriptCams(true, false, 0, true, true)
    v2CurrentPhase = waypoints[1].phase
    if onPhaseEnter then onPhaseEnter(v2CurrentPhase) end

    for i = 2, #waypoints do
        if not v2CamActive then break end
        local wp = waypoints[i]
        local nextCam = createCamFromWaypoint(wp)

        SetCamActiveWithInterp(nextCam, v2Cam, wp.duration, wp.easing_in, wp.easing_out)

        local sleepTime = wp.duration
        local waited = 0
        while waited < sleepTime and v2CamActive do
            Wait(50)
            waited = waited + 50
        end

        DestroyCam(v2Cam, false)
        v2Cam = nextCam
        v2CurrentPhase = wp.phase
        if onPhaseEnter then onPhaseEnter(v2CurrentPhase) end
    end

    debug('v2: waypoint sequence complete, final phase = ' .. tostring(v2CurrentPhase))
end

local function startV2Camera(onPhaseEnter)
    if v2CamActive then return end
    v2CamActive = true
    CreateThread(function()
        runWaypointSequence(onPhaseEnter)
    end)
end

local function stopV2Camera()
    v2CamActive = false
    Wait(50)
    if v2Cam and DoesCamExist(v2Cam) then
        RenderScriptCams(false, false, 0, true, true)
        DestroyCam(v2Cam, false)
        v2Cam = nil
    end
    v2CurrentPhase = nil
    debug('v2: camera stopped')
end

startV2SpawnSequence = function()
    debug('v2: starting full spawn sequence')
    sceneActive = true

    if not loadSceneIpl() then
        debug('v2: IPL load failed, aborting — falling back to v1')
        return
    end

    applyWorldStateV2()
    Wait(300)
    positionPlayerAtWindow()
    Wait(300)
    spawnTvWithLogo()
    Wait(200)

    showCinematicBars()

    startV2Camera(function(phase)
        debug('v2 phase: ' .. phase)
        if phase == Config.CinematicV2.removeAtPhase then
            hideCinematicBars()
        end
    end)

    CreateThread(function()
        while v2CamActive do
            DisableAllControlActions(0)
            DisableAllControlActions(1)
            DisableAllControlActions(2)
            Wait(0)
        end
    end)

    CreateThread(function()
        local total = 0
        for _, wp in ipairs(Config.CameraWaypoints) do
            total = total + wp.duration
        end
        Wait(total + 200)
        TriggerEvent('lotusrp:spawn:introFinished')
        TriggerEvent('lotusrp:spawn:ready')
        spawnReady = true
        introFinished = true
        debug('v2: intro finished + ready event fired')
    end)
end

endV2SpawnSequence = function()
    debug('v2: ending sequence')
    sceneActive = false

    hideCinematicBars()
    stopV2Camera()
    destroyTv()

    local ped = PlayerPedId()
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    SetEntityCollision(ped, true, true)
    setPlayerInvisible(ped, false)
    NetworkSetEntityInvisibleToNetwork(ped, false)
    ClearPedTasks(ped)

    spawnReady = false
    introFinished = false
    handedOff = false
    TriggerEvent('lotusrp:spawn:ended')
end

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        if sceneActive then endV2SpawnSequence() end
        destroyPreviewPed()
        destroyTv()
        unloadSceneIpl()
    end
end)
