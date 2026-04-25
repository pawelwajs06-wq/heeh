LotusIntro = LotusIntro or {}
LotusIntro.Main = {}

local introFinished = false
local introInProgress = false
local skipRequested = false
local fetchedCharData = nil  -- { skin, gender } albo nil albo false (timeout sentinel)

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:main] ' .. tostring(msg))
    end
end

local function isSkipAvailable()
    return GetResourceKvpString(Config.Skip.kvpKey) == '1'
end

local function markSkipAvailable()
    SetResourceKvp(Config.Skip.kvpKey, '1')
end

local function checkSkipKey()
    return skipRequested or (
        isSkipAvailable() and IsControlJustPressed(0, Config.Skip.skipKey)
    )
end

-- Skip key listener (oddzielny thread, aktywny tylko w trakcie cutscenki)
local function startSkipListener()
    skipRequested = false
    if not isSkipAvailable() then
        debug('skip nieaktywne (pierwsze obejrzenie)')
        return
    end
    CreateThread(function()
        while introInProgress and not skipRequested do
            if IsControlJustPressed(0, Config.Skip.skipKey) then
                skipRequested = true
                debug('SKIP requested via Spacebar')
                return
            end
            Wait(0)
        end
    end)
end

-- Główny event chain
AddEventHandler('lotusrp:splash:finished', function()
    if introInProgress or introFinished then
        debug('splash:finished received but intro already in progress/finished, ignoring')
        return
    end
    introInProgress = true
    debug('splash:finished received, starting intro sequence')

    -- ACK do servera (timestamp dla anti-cheat)
    TriggerServerEvent('lotusrp:intro:splashAck')

    -- 1. Fetch character data (async, ze timeoutem)
    fetchedCharData = nil
    TriggerServerEvent('lotusrp:intro:fetchCharacters')
    local fetchDeadline = GetGameTimer() + 3000
    while fetchedCharData == nil and GetGameTimer() < fetchDeadline do
        Wait(50)
    end
    -- fetchedCharData is now: { skin=..., gender=... } albo false (timeout) albo nil (fresh)

    -- 2. Preload models
    LotusIntro.Scene.preloadAllModels()

    -- 3. Pre-stream area (blocking, max 5s)
    LotusIntro.Scene.preStreamSceneArea()

    -- 4. Hide real player off-map
    LotusIntro.Scene.hideRealPlayerPed()

    -- 5. Spawn entities
    local skin = (type(fetchedCharData) == 'table') and fetchedCharData.skin or nil
    local gender = (type(fetchedCharData) == 'table') and (fetchedCharData.gender or 0) or 0
    local playerPed = LotusIntro.Scene.spawnPlayerPed(skin, gender)
    LotusIntro.Scene.spawnSwatCop(playerPed)
    LotusIntro.Scene.spawnHelicopter()

    -- 6. World state + pop disable
    LotusIntro.Scene.setupWorldState()
    LotusIntro.Scene.startWorldPopulationDisableLoop()

    -- 7. Camera setup at W1, render
    -- (cameras created inside flyDroneSequence)

    -- 8. Fade in (splash zostawił czarny screen)
    DoScreenFadeIn(Config.Camera.fadeInMs)

    -- 9. Start skip listener
    startSkipListener()

    -- 10. Drone flight (blocking 5s)
    local finalCam, wasSkipped = LotusIntro.Camera.flyDroneSequence(checkSkipKey)

    if wasSkipped then
        debug('intro SKIPPED, fast-fade and teleport to W3')
        DoScreenFadeOut(Config.Skip.fastFadeMs)
        Wait(Config.Skip.fastFadeMs)
        LotusIntro.Camera.teleportToFinal()
        DoScreenFadeIn(Config.Skip.fastFadeMs)
    end

    -- 11. Mark seen w KVP
    markSkipAvailable()

    -- 12. Fire intro:finished + ACK do servera
    introFinished = true
    introInProgress = false
    TriggerServerEvent('lotusrp:intro:finishedAck', wasSkipped)
    TriggerEvent('lotusrp:intro:finished')
    debug('intro:finished fired')
end)

RegisterNetEvent('lotusrp:intro:charactersResponse', function(data)
    fetchedCharData = data or false  -- false = timeout sentinel, nil = w trakcie
    debug('charactersResponse received: ' .. tostring(data ~= nil))
end)

-- Charselect potwierdza wybór → teardown + spawn handoff
RegisterNetEvent('lotusrp:charselect:confirmedAck', function(slot)
    debug('charselect:confirmedAck, tearing down. slot=' .. tostring(slot))
    DoScreenFadeOut(Config.Camera.fadeOutMs)
    Wait(Config.Camera.fadeOutMs)
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()

    -- Reset routing bucket przed real spawnem
    TriggerServerEvent('lotusrp:intro:requestBucketReset')
    Wait(100)  -- daj serwerowi chwilę na propagation

    TriggerEvent('lotusrp:spawn:start', slot)
end)

-- =====================================================================
-- Eksporty publiczne
-- =====================================================================

exports('GetPreviewPed', function()
    local entities = LotusIntro.Scene.getEntitiesAll()
    return entities.playerPed
end)

exports('GetSceneCamera', function()
    return LotusIntro.Camera.getSceneCamera()
end)

exports('UpdatePreviewPedAppearance', function(skinData, gender)
    return LotusIntro.Appearance.updatePreviewPed(skinData, gender)
end)

exports('TeardownScene', function()
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()
end)

exports('WaitForIntroFinished', function()
    while not introFinished do Wait(100) end
    return true
end)

exports('IsIntroFinished', function()
    return introFinished
end)

-- =====================================================================
-- Safety net — resource stop = full teardown
-- =====================================================================

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    debug('onResourceStop: emergency teardown')
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()
end)

-- Debug exports (tylko jeśli Config.Debug = true)
if Config.Debug then
    RegisterCommand('lotus_intro_test', function()
        TriggerEvent('lotusrp:splash:finished')
    end, false)

    RegisterCommand('lotus_intro_teardown', function()
        LotusIntro.Camera.destroyAll()
        LotusIntro.Scene.teardownScene()
        introFinished = false
        introInProgress = false
    end, false)

    RegisterCommand('lotus_intro_status', function()
        print('introFinished=' .. tostring(introFinished) ..
              ' introInProgress=' .. tostring(introInProgress) ..
              ' skipAvailable=' .. tostring(isSkipAvailable()))
    end, false)
end
