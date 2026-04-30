LotusIntro = LotusIntro or {}
LotusIntro.Scene = {}

local entities = {
    playerPed  = nil,
    swatCop    = nil,
    helicopter = nil,
}

local worldPopActive   = false
local realPlayerHidden = false
local focusAreaActive  = false

-- Dicts zaladowane przez lib.requestAnimDict — musimy je zwolnic w teardown
local loadedAnimDicts  = {}

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:scene] ' .. tostring(msg))
    end
end

-- =====================================================================
-- ox_lib model loader — zastepuje reczny RequestModel + petle while
-- lib.requestAnimDict() rzuca blad dla nieistniejacych dictów,
-- wiec opakowujemy w pcall
-- Docs: coxdocs.dev/ox_lib/Modules/Streaming/Client
-- =====================================================================
function LotusIntro.Scene.loadModelAsync(modelName, timeoutMs)
    local ok, err = pcall(lib.requestModel, modelName, timeoutMs or Config.Streaming.modelLoadTimeoutMs)
    if not ok then
        debug('FAIL loadModel: ' .. tostring(modelName) .. ' — ' .. tostring(err))
        return nil
    end
    return type(modelName) == 'string' and GetHashKey(modelName) or modelName
end

-- Laduje anim dict przez ox_lib, zapamietuje do zwolnienia w teardown
local function loadAnimDictOx(dict)
    if HasAnimDictLoaded(dict) then return true end
    local ok, err = pcall(lib.requestAnimDict, dict, 5000)
    if not ok then
        debug('FAIL loadAnimDict: ' .. dict .. ' — ' .. tostring(err))
        return false
    end
    loadedAnimDicts[dict] = true
    return true
end

local function releaseAllAnimDicts()
    for dict in pairs(loadedAnimDicts) do
        if HasAnimDictLoaded(dict) then
            RemoveAnimDict(dict)
        end
    end
    loadedAnimDicts = {}
end

-- =====================================================================
-- Preload
-- =====================================================================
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
        if not h then debug('preload PARTIAL FAIL: ' .. name) end
    end
    debug('preload done')
end

function LotusIntro.Scene.getEntitiesAll() return entities end
function LotusIntro.Scene.setPlayerPed(ped) entities.playerPed = ped end

-- =====================================================================
-- SetFocusArea — streaming HD tekstur wokól sceny
-- =====================================================================
function LotusIntro.Scene.setFocusArea()
    if focusAreaActive then return end
    focusAreaActive = true
    local p = Config.PlayerPed.coords
    SetFocusArea(p.x, p.y, p.z, 0.0, 0.0, 0.0)
    debug('SetFocusArea -> scene coords')
end

function LotusIntro.Scene.clearFocusArea()
    if not focusAreaActive then return end
    focusAreaActive = false
    ClearFocus()
    debug('ClearFocus')
end

-- =====================================================================
-- Skin helpers
-- =====================================================================
function LotusIntro.Scene.applyComponents(ped, skinData)
    if not skinData or not skinData.components then return end
    for compId, data in pairs(skinData.components) do
        local id = tonumber(compId)
        if id then SetPedComponentVariation(ped, id, data.drawable or 0, data.texture or 0, 0) end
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
    SetPedHeadBlendData(ped,
        b.shapeFirst or 0, b.shapeSecond or 0, b.shapeThird or 0,
        b.skinFirst  or 0, b.skinSecond  or 0, b.skinThird  or 0,
        b.shapeMix or 0.5, b.skinMix or 0.5, b.thirdMix or 0.0,
        false)
end

function LotusIntro.Scene.applyDefaultSkin(ped, gender)
    SetPedDefaultComponentVariation(ped)
end

-- =====================================================================
-- Animacja siedzenia
--
-- Uzywamy animacji zweryfikowanych w dpemotes/rpemotes-reborn (open source).
-- lib.playAnim() z ox_lib automatycznie laduje dict przed odtworzeniem,
-- NIE musimy recznie wolac lib.requestAnimDict przed lib.playAnim.
-- Docs: coxdocs.dev/ox_lib/Modules/PlayAnim/Client
--
-- Priorytet animacji:
-- 1. anim@amb@business@bgen@bgen_no_work@ / sit_phone_phoneputdown_idle_nowork
--    ? generyczne siedzenie na podlodze/krawedzi, basegame, loop, potwierdzone
-- 2. switch@michael@sitting / idle
--    ? Michael na lawce, basegame, potwierdzone w Pleb Masters (Roleplay/Sit Bench)
-- 3. anim@amb@nightclub@lazlow@lo_alone@ / lowalone_base_laz
--    ? siedzenie przy scianie, basegame, z dpemotes
--
-- animFlags=49 = LOOP (1) + UPPER_BODY (16) + ALLOW_ROTATION (32)
-- Uzywamy flagi 1 (LOOP) — najprostsza, dziala bez dodatkowych constraints
-- =====================================================================
local SIT_ANIMS = {
    { dict = 'anim@amb@business@bgen@bgen_no_work@', clip = 'sit_phone_phoneputdown_idle_nowork' },
    { dict = 'switch@michael@sitting',               clip = 'idle'                              },
    { dict = 'anim@amb@nightclub@lazlow@lo_alone@',  clip = 'lowalone_base_laz'                 },
}

function LotusIntro.Scene.applyBestSitAnim(ped)
    for _, entry in ipairs(SIT_ANIMS) do
        -- lib.playAnim laduje dict automatycznie
        local ok = pcall(lib.playAnim,
            ped,
            entry.dict,
            entry.clip,
            3.0,   -- blendInSpeed
            -1.0,  -- blendOutSpeed (nigdy nie wygasa)
            -1,    -- duration: nieskonczona
            1,     -- animFlags: LOOP
            0.0,   -- startPhase
            false, -- phaseControlled
            0,     -- controlFlags
            false  -- overrideCloneUpdate
        )
        if ok then
            debug('sit anim OK: ' .. entry.dict .. ' / ' .. entry.clip)
            return true
        end
        debug('sit anim FAIL: ' .. entry.dict .. ', próbuje nastepny')
    end
    debug('WARN: zadna animacja siedzenia nie zadzialala')
    return false
end

-- =====================================================================
-- Spawn player preview ped
-- =====================================================================
function LotusIntro.Scene.spawnPlayerPed(skinData, gender)
    local modelName = (gender == 1) and 'mp_f_freemode_01' or 'mp_m_freemode_01'
    local hash = LotusIntro.Scene.loadModelAsync(modelName)
    if not hash then
        debug('spawnPlayerPed FAIL: model load failed')
        return nil
    end

    local pos    = Config.PlayerPed.coords
    -- coords pobrane z poziomu glowy gracza ? odejmujemy 1.0 dla stóp
    local spawnZ = pos.z - 1.0

    local ped = CreatePed(4, hash, pos.x, pos.y, spawnZ, Config.PlayerPed.heading, false, true)
    if not DoesEntityExist(ped) then
        debug('spawnPlayerPed FAIL: CreatePed invalid')
        return nil
    end

    -- Natychmiastowe zamrozenie na spawnZ
    FreezeEntityPosition(ped, true)
    SetEntityCoords(ped, pos.x, pos.y, spawnZ, false, false, false, false)
    SetEntityHeading(ped, Config.PlayerPed.heading)

    SetEntityInvincible(ped, true)
    SetEntityCollision(ped, false, false)
    SetPedCanRagdoll(ped, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityAsMissionEntity(ped, true, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedConfigFlag(ped, 32, true)

    if skinData then
        LotusIntro.Scene.applyHeadBlend(ped, skinData)
        LotusIntro.Scene.applyComponents(ped, skinData)
        LotusIntro.Scene.applyHeadOverlay(ped, skinData)
    else
        LotusIntro.Scene.applyDefaultSkin(ped, gender or 0)
    end

    -- Chwila zeby silnik zarejestrowal peda zanim odpalimy anim
    Wait(100)
    ClearPedTasks(ped)
    LotusIntro.Scene.applyBestSitAnim(ped)

    -- Zwolnij model — ped trzyma wlasna referencje
    SetModelAsNoLongerNeeded(hash)

    LotusIntro.Scene.setPlayerPed(ped)
    debug('player ped spawned: ' .. ped .. ' @ ' .. pos.x .. ',' .. pos.y .. ',' .. spawnZ)
    return ped
end

-- =====================================================================
-- Spawn SWAT cop
-- =====================================================================
function LotusIntro.Scene.spawnSwatCop(playerPed)
    local hash = LotusIntro.Scene.loadModelAsync(Config.SwatCop.model)
    if not hash then
        debug('spawnSwatCop FAIL: ' .. Config.SwatCop.model)
        return nil
    end

    local pos    = Config.SwatCop.coords
    local spawnZ = pos.z - 1.0

    local cop = CreatePed(4, hash, pos.x, pos.y, spawnZ, Config.SwatCop.heading, false, true)
    if not DoesEntityExist(cop) then
        debug('spawnSwatCop FAIL: CreatePed invalid')
        return nil
    end

    FreezeEntityPosition(cop, true)
    SetEntityCoords(cop, pos.x, pos.y, spawnZ, false, false, false, false)
    SetEntityHeading(cop, Config.SwatCop.heading)

    SetEntityInvincible(cop, true)
    SetPedCanRagdoll(cop, false)
    SetBlockingOfNonTemporaryEvents(cop, true)
    SetEntityAsMissionEntity(cop, true, true)
    SetPedAccuracy(cop, 100)

    GiveWeaponToPed(cop, GetHashKey(Config.SwatCop.weapon), 250, false, true)

    if playerPed and DoesEntityExist(playerPed) then
        TaskAimGunAtEntity(cop, playerPed, -1, false)
    end

    SetModelAsNoLongerNeeded(hash)

    entities.swatCop = cop
    debug('SWAT cop spawned: ' .. cop)
    return cop
end

-- =====================================================================
-- Searchlight — DrawSpotLightWithShadow
--
-- SetVehicleSearchlight() bez kierowcy w helikopterze NIE DZIALA —
-- native wymaga pilota do celowania. Zamiast tego renderujemy
-- DrawSpotLightWithShadow co klatke z pozycji helikoptera w kierunku
-- gracza. Efekt identyczny wizualnie, dziala bez pilota.
-- =====================================================================
local searchlightActive = false

local function startSearchlightTracking(heli, targetPed)
    if not Config.Helicopter.searchlight then return end
    searchlightActive = true

    CreateThread(function()
        while searchlightActive do
            if not DoesEntityExist(heli) then break end

            -- Odswiez referencje do peda (moze sie zmienic przy crossGenderSwap)
            local target = entities.playerPed or targetPed

            if target and DoesEntityExist(target) then
                local heliPos   = GetEntityCoords(heli)
                local targetPos = GetEntityCoords(target)

                -- Wektor kierunkowy heli ? gracz (znormalizowany)
                local dx  = targetPos.x - heliPos.x
                local dy  = targetPos.y - heliPos.y
                local dz  = targetPos.z - heliPos.z
                local len = math.sqrt(dx*dx + dy*dy + dz*dz)
                if len > 0.1 then
                    dx = dx / len
                    dy = dy / len
                    dz = dz / len
                end

                -- DrawSpotLightWithShadow(x,y,z, dirX,dirY,dirZ, r,g,b,
                --   distance, brightness, roundness, radius, falloff, shadowId)
                DrawSpotLightWithShadow(
                    heliPos.x, heliPos.y, heliPos.z,  -- zródlo: pozycja helikoptera
                    dx, dy, dz,                         -- kierunek: normalizowany wektor
                    255, 255, 220,                      -- kolor: cieple biale (R,G,B)
                    120.0,                              -- distance: zasieg wiazki
                    10.0,                               -- brightness
                    0.0,                                -- roundness
                    8.0,                                -- radius: szerokosc stozka
                    35.0,                               -- falloff
                    10                                  -- shadowId (unikalny per zródlo)
                )
            end

            Wait(0)
        end
        debug('searchlight tracking stopped')
    end)

    debug('searchlight tracking started (DrawSpotLightWithShadow)')
end

function LotusIntro.Scene.stopSearchlightTracking()
    searchlightActive = false
end

-- =====================================================================
-- Spawn helicopter
-- =====================================================================
function LotusIntro.Scene.spawnHelicopter()
    local hash = LotusIntro.Scene.loadModelAsync(Config.Helicopter.model)
    if not hash then
        debug('spawnHelicopter FAIL: DEGRADED without heli')
        return nil
    end

    local pos  = Config.Helicopter.coords
    local heli = CreateVehicle(hash, pos.x, pos.y, pos.z, Config.Helicopter.heading, false, true)
    if not DoesEntityExist(heli) then
        debug('spawnHelicopter FAIL: CreateVehicle invalid')
        return nil
    end

    SetVehicleEngineOn(heli, true, true, false)
    SetHeliBladesFullSpeed(heli)
    FreezeEntityPosition(heli, true)
    SetEntityInvincible(heli, true)
    SetEntityAsMissionEntity(heli, true, true)

    -- Searchlight: obslugiwany przez DrawSpotLightWithShadow w startSearchlightTracking()
    -- SetVehicleSearchlight bez kierowcy nie dziala — pomijamy

    if Config.Helicopter.siren then SetVehicleSiren(heli, true) end

    SetModelAsNoLongerNeeded(hash)

    entities.helicopter = heli
    debug('helicopter spawned: ' .. heli)

    -- Uruchom tracking searchlightu po spawnie gracza
    -- (wywolane z main.lua po spawnPlayerPed)
    return heli
end

-- Wywolaj PO spawnPlayerPed zeby miec referencje do peda
function LotusIntro.Scene.startSearchlightOnPlayer()
    local heli = entities.helicopter
    local ped  = entities.playerPed
    if not heli or not ped then return end
    if not DoesEntityExist(heli) or not DoesEntityExist(ped) then return end
    startSearchlightTracking(heli, ped)
end

-- =====================================================================
-- World state
-- =====================================================================
function LotusIntro.Scene.setupWorldState()
    NetworkOverrideClockTime(Config.WorldState.timeH, Config.WorldState.timeM, 0)
    SetWeatherTypeNowPersist(Config.WorldState.weather)
    SetWeatherTypePersist(Config.WorldState.weather)
    SetWeatherTypeNow(Config.WorldState.weather)
    ClearOverrideWeather()
    SetWeatherTypePersist(Config.WorldState.weather)
    SetWind(0.0)
    SetWindSpeed(0.0)
    SetWindDirection(0.0)
    debug('world state: ' .. Config.WorldState.timeH .. ':00 ' .. Config.WorldState.weather)
end

function LotusIntro.Scene.clearWorldState()
    NetworkClearClockTimeOverride()
    ClearWeatherTypePersist()
    ClearOverrideWeather()
    debug('world state cleared')
end

-- =====================================================================
-- World population disable loop
-- =====================================================================
-- =====================================================================
-- World population disable loop + world state enforce
--
-- OPTYMALIZACJA: Dwa osobne watki z róznymi interwalami:
-- 1. Population disable — Wait(0) bo SetXxxDensityMultiplierThisFrame
--    musi byc wywolywane co klatke (per-frame multiplier, resetuje sie)
-- 2. Czas i pogoda — Wait(1000) wystarczy. NetworkOverrideClockTime
--    i SetWeatherTypePersist nie resetuja sie co klatke — wywolanie
--    raz na sekunde w zupelnosci wystarczy zeby zablokowac qbx weather
--    sync który dziala co kilka sekund.
-- =====================================================================
function LotusIntro.Scene.startWorldPopulationDisableLoop()
    if worldPopActive then return end
    worldPopActive = true

    -- Watek 1: population — musi byc Wait(0)
    CreateThread(function()
        while worldPopActive do
            SetPedDensityMultiplierThisFrame(0.0)
            SetVehicleDensityMultiplierThisFrame(0.0)
            SetRandomVehicleDensityMultiplierThisFrame(0.0)
            SetParkedVehicleDensityMultiplierThisFrame(0.0)
            SetScenarioPedDensityMultiplierThisFrame(0.0, 0.0)
            Wait(0)
        end
    end)

    -- Watek 2: czas i pogoda — Wait(1000) wystarczy
    CreateThread(function()
        while worldPopActive do
            NetworkOverrideClockTime(Config.WorldState.timeH, Config.WorldState.timeM, 0)
            SetWeatherTypePersist(Config.WorldState.weather)
            SetWeatherTypeNowPersist(Config.WorldState.weather)
            Wait(0)
        end
    end)

    debug('pop disable loop + world state enforce started')
end

function LotusIntro.Scene.stopWorldPopulationDisableLoop()
    worldPopActive = false
    debug('pop disable loop stopped')
end

-- =====================================================================
-- Pre-streaming
-- =====================================================================
function LotusIntro.Scene.preStreamSceneArea()
    local p = Config.PlayerPed.coords
    NewLoadSceneStartSphere(p.x, p.y, p.z, Config.Streaming.preStreamRadius, 0)
    local deadline = GetGameTimer() + Config.Streaming.preStreamTimeoutMs
    while not IsNewLoadSceneLoaded() and GetGameTimer() < deadline do
        Wait(0)
    end
    NewLoadSceneStop()
    debug(IsNewLoadSceneLoaded() and 'pre-stream OK' or 'pre-stream TIMEOUT')
end

-- =====================================================================
-- Real player ped
-- =====================================================================
function LotusIntro.Scene.hideRealPlayerPed()
    if realPlayerHidden then return end
    realPlayerHidden = true
    local realPed = PlayerPedId()
    local off     = Config.RealPlayer.offMapCoords
    SetEntityCoords(realPed, off.x, off.y, off.z, false, false, false, false)
    SetEntityVisible(realPed, false, false)
    SetEntityAlpha(realPed, 0, false)
    FreezeEntityPosition(realPed, true)
    SetEntityInvincible(realPed, true)
    SetEntityCollision(realPed, false, false)
    SetPlayerInvincible(PlayerId(), true)
    debug('real player hidden')
end

function LotusIntro.Scene.restoreRealPlayerPed(safeCoords)
    if not realPlayerHidden then return end
    realPlayerHidden = false
    local realPed = PlayerPedId()
    local coords  = safeCoords or Config.PlayerPed.coords
    SetEntityCoords(realPed, coords.x, coords.y, coords.z, false, false, false, false)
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
-- Teardown
-- =====================================================================
function LotusIntro.Scene.teardownScene()
    debug('teardownScene START')

    LotusIntro.Scene.stopWorldPopulationDisableLoop()
    LotusIntro.Scene.stopSearchlightTracking()
    LotusIntro.Scene.clearFocusArea()

    -- Zwolnij anim dicts zaladowane przez lib.requestAnimDict
    -- (lib.playAnim laduje automatycznie ale nie zwalnia — robimy to sami)
    releaseAllAnimDicts()

    local safeCoords = nil
    if entities.playerPed and DoesEntityExist(entities.playerPed) then
        local c = GetEntityCoords(entities.playerPed)
        safeCoords = vector3(c.x, c.y, c.z)
    end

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

    LotusIntro.Scene.clearWorldState()
    LotusIntro.Scene.restoreRealPlayerPed(safeCoords)

    debug('teardownScene DONE')
end
