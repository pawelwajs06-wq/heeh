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

-- Próbuje znaleźć istniejący leżak w mapie (GetClosestObjectOfType).
-- Jeśli Config.Loungers.model = 0 (niezidentyfikowany) lub prop nie
-- znaleziony po retry → fallback: spawn własny leżak (vanilla prop).
-- Zwraca handle propa (existing lub freshly-spawned) lub nil.
local spawnedLoungers = {}  -- tracking fallback spawnów do cleanup

local function findOrCreateLounger(coords, heading)
    local cfg = Config.Loungers
    local hash = cfg.model

    if hash ~= 0 then
        -- Lookup istniejącego prop'a (jeśli user ustawił model)
        local existing = GetClosestObjectOfType(
            coords.x, coords.y, coords.z,
            cfg.searchRadius, hash, false, false, false
        )
        if existing and existing ~= 0 then
            debug('lounger: found existing prop handle=' .. existing)
            return existing
        end

        -- Retry raz po streamRetryMs (streaming race)
        Wait(cfg.streamRetryMs)
        existing = GetClosestObjectOfType(
            coords.x, coords.y, coords.z,
            cfg.searchRadius, hash, false, false, false
        )
        if existing and existing ~= 0 then
            debug('lounger: found after retry handle=' .. existing)
            return existing
        end
        debug('lounger: WARN — not found after retry, falling back to spawn')
    end

    -- Fallback: spawn własny leżak
    local fbHash = loadModelAsync(cfg.fallbackModel)
    if not fbHash then
        debug('lounger: FAIL — fallback model ' .. cfg.fallbackModel .. ' nie załadowany')
        return nil
    end

    local obj = CreateObject(fbHash, coords.x, coords.y, coords.z, false, true, false)
    SetEntityHeading(obj, heading)
    PlaceObjectOnGroundProperly(obj)
    FreezeEntityPosition(obj, true)
    SetModelAsNoLongerNeeded(fbHash)
    table.insert(spawnedLoungers, obj)
    debug('lounger: spawned fallback handle=' .. obj)
    return obj
end

local function destroySpawnedLoungers()
    for _, obj in ipairs(spawnedLoungers) do
        if DoesEntityExist(obj) then DeleteEntity(obj) end
    end
    spawnedLoungers = {}
end

-- Attach peda do propa leżaka. Ped ma pozycję startową na leżaku +
-- offset.z (żeby wisiał delikatnie nad powierzchnią, a animacja sunbathe
-- dociska do materaca). Po attach - scenariusz w miejscu (non-prop-seeking).
local function attachPedToLounger(ped, lounger, scenario)
    if not lounger or lounger == 0 then
        -- Degraded: brak leżaka, scenariusz w miejscu
        ClearPedTasks(ped)
        Wait(50)
        TaskStartScenarioInPlace(ped, scenario, 0, true)
        return
    end

    local o = Config.Loungers.attachOffset
    local r = Config.Loungers.attachRotation
    AttachEntityToEntity(
        ped, lounger, Config.Loungers.attachBone,
        o.x, o.y, o.z,
        r.x, r.y, r.z,
        false, false, false, false, 2, true
    )

    ClearPedTasks(ped)
    Wait(50)
    TaskStartScenarioInPlace(ped, scenario, 0, true)
end

-- Aplikuje preset bikini z Config.AppearancePresets do peda.
-- Używany dla NPC na bocznych leżakach.
local function applyAppearancePreset(ped, presetName)
    local preset = Config.AppearancePresets and Config.AppearancePresets[presetName]
    if not preset or not preset.components then
        debug('preset: brak presetu ' .. tostring(presetName))
        return
    end
    for compId, data in pairs(preset.components) do
        SetPedComponentVariation(ped, compId, data.drawable, data.texture, 0)
    end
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

local function showCinematicBars()
    SendNUIMessage({
        action = 'showBars',
        barHeightPercent = Config.CinematicV2.barHeightPercent,
        fadeInMs = Config.CinematicV2.fadeInMs,
    })
end

local function hideCinematicBars()
    SendNUIMessage({
        action = 'hideBars',
        fadeOutMs = Config.CinematicV2.fadeOutMs,
    })
end

AddEventHandler('lotusrp:splash:finished', function()
    debug('Splash finished, starting V2 spawn sequence')
    startV2SpawnSequence()
end)

RegisterNetEvent('lotusrp:spawn:end', function()
    endV2SpawnSequence()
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
exports('EndSpawnSequence', function() endV2SpawnSequence() end)
exports('GetCinematicCamera', function() return v2Cam end)
exports('GetFocusPoint', function() return Config.Scene.apartmentOrigin end)
exports('GetPreviewPed', function() return previewPed end)

exports('HandOffCamera', function()
    debug('Camera handed off to another resource')
    handedOff = true
    return v2Cam
end)

exports('HideCinematicBars', function() hideCinematicBars() end)

-- Debug exports for lotusrp_devtools
exports('DebugStartScene', function() startV2SpawnSequence() end)
exports('DebugEndScene', function() endV2SpawnSequence() end)
exports('DebugSaveCinematicCam', function()
    if not v2Cam or not DoesCamExist(v2Cam) then return nil end
    return {
        coords = GetCamCoord(v2Cam),
        rot = GetCamRot(v2Cam, 2),
        fov = GetCamFov(v2Cam),
    }
end)
exports('DebugTeleportToScene', function()
    local p = Config.Scene.apartmentOrigin
    streamSceneArea(p, 75.0, 5000)
    SetEntityCoords(PlayerPedId(), p.x, p.y, p.z, false, false, false, false)
end)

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
    debug('=== V2 SPAWN STATUS ===')
    debug('sceneActive=' .. tostring(sceneActive))
    debug('v2CamActive=' .. tostring(v2CamActive))
    debug('v2CurrentPhase=' .. tostring(v2CurrentPhase))
    debug('iplLoaded=' .. tostring(iplLoaded))
    debug('spawnReady=' .. tostring(spawnReady))
    debug('introFinished=' .. tostring(introFinished))
    debug('handedOff=' .. tostring(handedOff))
    debug('tvProp=' .. tostring(tvProp))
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

    -- ipl = nil/false/'' -> scena używa interioru który jest już w świecie
    -- (np. rezydencja Michaela) i nie wymaga dodatkowego ładowania.
    if not Config.Scene.ipl or Config.Scene.ipl == '' then
        iplLoaded = true
        debug('v2: no IPL configured, using always-loaded world interior')
        return true
    end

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

    -- MP apartamenty ładują tylko szkielet — prop sety włączają ściany/
    -- meble/fakturę. Dla zawsze-załadowanych interiorów (rezydencja
    -- Michaela) interiorPropSets jest nil i ten blok się pomija.
    if Config.Scene.interiorPropSets then
        local pos = Config.Scene.apartmentOrigin
        local interior = GetInteriorAtCoords(pos.x, pos.y, pos.z)

        if interior ~= 0 then
            debug('v2: interior id ' .. interior .. ' — enabling prop sets')
            for _, setName in ipairs(Config.Scene.interiorPropSets) do
                EnableInteriorProp(interior, setName)
                if ActivateInteriorEntitySet then
                    ActivateInteriorEntitySet(interior, setName)
                end
            end
            RefreshInterior(interior)
            debug('v2: interior props enabled, ' .. #Config.Scene.interiorPropSets .. ' sets attempted')
        else
            debug('v2: WARN — GetInteriorAtCoords returned 0, apartmentOrigin may be outside any interior')
        end
    end

    iplLoaded = true
    debug('v2: IPL active')
    return true
end

local function unloadSceneIpl()
    if not iplLoaded then return end
    if Config.Scene.ipl and Config.Scene.ipl ~= '' then
        RemoveIpl(Config.Scene.ipl)
    end
    iplLoaded = false
    debug('v2: IPL removed')
end

local function applyWorldStateV2()
    local h, m = Config.WorldState.timeH, Config.WorldState.timeM

    -- Two-layer clock override: NetworkOverrideClockTime is for MP sync,
    -- SetClockTime+PauseClock is a local hard override. Without the pause,
    -- server clock advance can drift our fixed night-time back toward day
    -- within seconds of the override call.
    NetworkOverrideClockTime(h, m, 0)
    SetClockTime(h, m, 0)
    PauseClock(true)

    -- Weather: clear all existing overrides, then set a single type.
    -- SetOverrideWeather + SetWeatherTypeNow is the combo that actually
    -- sticks on FiveM — SetWeatherTypeNowPersist alone tends to get
    -- overwritten by GTA's weather cycle.
    ClearOverrideWeather()
    ClearWeatherTypePersist()
    SetOverrideWeather(Config.WorldState.weather)
    SetWeatherTypeNow(Config.WorldState.weather)
    SetWeatherTypeNowPersist(Config.WorldState.weather)

    debug('v2: world state applied (time ' .. h .. ':' .. m .. ', weather ' .. Config.WorldState.weather .. ')')
end

local function clearWorldStateV2()
    PauseClock(false)
    ClearOverrideWeather()
    ClearWeatherTypePersist()
    debug('v2: world state cleared')
end

-- Wymusza strumieniowanie geometrii/prop'ów wokół coords PRZED teleportem.
-- Bez tego SetEntityCoords wkłada gracza w pusty szkielet interioru, bo
-- silnik nie zdążył wczytać mebli/ścian. NewLoadSceneStart to ten sam
-- mechanizm którego używają cutscene teleportów w GTA V.
local function streamSceneArea(coords, radius, timeoutMs)
    radius = radius or 50.0
    timeoutMs = timeoutMs or 5000

    NewLoadSceneStart(coords.x, coords.y, coords.z, 0.0, 0.0, 0.0, radius, 0)

    local deadline = GetGameTimer() + timeoutMs
    while not IsNewLoadSceneLoaded() and GetGameTimer() < deadline do
        Wait(50)
    end

    NewLoadSceneStop()

    if IsNewLoadSceneLoaded() then
        debug(('v2: streamed area within %.0fm of %.1f,%.1f,%.1f'):format(radius, coords.x, coords.y, coords.z))
    else
        debug(('v2: WARN streamSceneArea timed out after %dms'):format(timeoutMs))
    end
end

local function positionPlayerAtWindow()
    local ped = PlayerPedId()
    local pos = Config.LoftPed.coords

    -- Pre-stream area so interior meble/ściany wczytają się zanim
    -- teleportujemy — bez tego gracz ląduje w pustym szkielecie.
    streamSceneArea(pos, 75.0, 5000)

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
    if not Config.Tv then
        debug('v2: Config.Tv = nil, skipping TV spawn')
        return true
    end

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
        if Config.Tv then
            RemoveReplaceTexture(Config.Tv.model, Config.Tv.targetModelTexture)
        end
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

-- ============================================================
-- Extra NPC peds on side loungers (Config.ExtraPeds)
-- ============================================================

local extraPeds = {}

local function destroyExtraPeds()
    for _, ped in ipairs(extraPeds) do
        if DoesEntityExist(ped) then
            DetachEntity(ped, true, true)
            ClearPedTasks(ped)
            DeleteEntity(ped)
        end
    end
    extraPeds = {}
    destroySpawnedLoungers()  -- sprzątnij fallback leżaki
    debug('v2: extra peds destroyed')
end

local function spawnExtraPeds()
    if not Config.ExtraPeds or #Config.ExtraPeds == 0 then
        debug('v2: no extra peds configured')
        return
    end

    destroyExtraPeds()

    for _, spec in ipairs(Config.ExtraPeds) do
        local modelHash = loadModelAsync(spec.model)
        if not modelHash then
            debug('v2: FAIL — could not load extra ped model ' .. tostring(spec.model))
        else
            -- Znajdź (lub spawn fallback) leżak dla tego peda
            local lounger = findOrCreateLounger(spec.coords, spec.heading)

            -- Spawn peda w okolicy leżaka — attach zredefiniuje pozycję
            local c = spec.coords
            local ped = CreatePed(4, modelHash, c.x, c.y, c.z, spec.heading, false, true)
            if DoesEntityExist(ped) then
                SetBlockingOfNonTemporaryEvents(ped, true)
                SetPedCanRagdoll(ped, false)
                SetEntityInvincible(ped, true)
                SetPedFleeAttributes(ped, 0, false)
                SetPedConfigFlag(ped, 32, true)
                SetEntityAsMissionEntity(ped, true, true)

                if spec.preset then
                    applyAppearancePreset(ped, spec.preset)
                end

                attachPedToLounger(ped, lounger, spec.scenario)

                table.insert(extraPeds, ped)
                debug(('v2: extra ped %s spawned (%s), attached=%s'):format(
                    spec.name or '?', spec.model, tostring(lounger and lounger ~= 0)
                ))
            end
            SetModelAsNoLongerNeeded(modelHash)
        end
    end
end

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

    -- Pre-stream apartmentOrigin zanim ruszy kamera, żeby faza intro_wide
    -- już widziała załadowany interior (kamera leci w stronę apartamentu).
    streamSceneArea(Config.Scene.apartmentOrigin, 100.0, 5000)

    applyWorldStateV2()
    Wait(300)
    positionPlayerAtWindow()
    Wait(300)
    spawnTvWithLogo()
    spawnExtraPeds()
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
    destroyExtraPeds()
    clearWorldStateV2()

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
        destroyExtraPeds()
        unloadSceneIpl()
    end
end)
