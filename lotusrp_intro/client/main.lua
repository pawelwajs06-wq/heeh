LotusIntro = LotusIntro or {}
LotusIntro.Main = {}

local introFinished    = false
local introInProgress  = false
local skipRequested    = false
local fetchedCharData  = nil
local serverCleared    = false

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

-- FIX C2: server gate
RegisterNetEvent('lotusrp:intro:serverCleared', function()
    serverCleared = true
    debug('serverCleared received')
end)

AddEventHandler('lotusrp:splash:finished', function()
    if introInProgress or introFinished then
        debug('splash:finished received but intro already in progress/finished, ignoring')
        return
    end
    introInProgress = true
    debug('splash:finished received — starting scene setup (splash NUI still visible)')

    -- Ekran jest jeszcze pokryty splashem — możemy spokojnie robić setup
    -- bez DoScreenFadeOut. Splash zostanie ukryty dopiero gdy my go o to poprosimy.

    TriggerServerEvent('lotusrp:intro:splashAck')

    -- 1. SetFocusArea przed wszystkim — streaming HD tekstur od razu
    LotusIntro.Scene.setFocusArea()

    -- 2. Fetch character data (async, 3 s timeout)
    fetchedCharData = nil
    TriggerServerEvent('lotusrp:intro:fetchCharacters')
    local fetchDeadline = GetGameTimer() + 3000
    while fetchedCharData == nil and GetGameTimer() < fetchDeadline do
        Wait(50)
    end

    -- 3. Preload models (ox_lib requestModel)
    LotusIntro.Scene.preloadAllModels()

    -- 4. Pre-stream area (blocking)
    LotusIntro.Scene.preStreamSceneArea()

    -- 5. Hide real player — po SetFocusArea i preStream
    LotusIntro.Scene.hideRealPlayerPed()

    -- 6. Spawn entities
    local skin    = (type(fetchedCharData) == 'table') and fetchedCharData.skin   or nil
    local gender  = (type(fetchedCharData) == 'table') and (fetchedCharData.gender or 0) or 0
    local playerPed = LotusIntro.Scene.spawnPlayerPed(skin, gender)
    LotusIntro.Scene.spawnSwatCop(playerPed)
    LotusIntro.Scene.spawnHelicopter()

    -- Uruchom tracking searchlightu PO spawnie obu pedów
    LotusIntro.Scene.startSearchlightOnPlayer()

    -- 7. World state + pop disable
    LotusIntro.Scene.setupWorldState()
    LotusIntro.Scene.startWorldPopulationDisableLoop()

    -- 8. Przygotuj kamery — W1 aktywna zanim cokolwiek pokażemy
    LotusIntro.Camera.prepareCameras()

    -- =====================================================================
    -- FIX SPLASH: Scena gotowa — informujemy splash że może się schować.
    -- Splash ukryje NUI (fade out), a my wtedy robimy DoScreenFadeIn.
    -- Dzięki temu gracz widzi splash przez CAŁY czas setupu (modele,
    -- streaming, spawn), a przejście splash→scenka jest płynne.
    -- =====================================================================
    debug('Scene ready — signaling splash to hide')
    TriggerEvent('lotusrp:splash:introReady')

    -- Daj splashowi chwilę na fade out swojego NUI (600 ms w client.lua)
    Wait(700)

    -- 9. Fade in — kamery aktywne, splash już ukryty
    DoScreenFadeIn(Config.Camera.fadeInMs)

    -- 10. Skip listener
    startSkipListener()

    -- 11. Drone flight
    local finalCam, wasSkipped = LotusIntro.Camera.flyDroneSequence(checkSkipKey)

    if wasSkipped then
        debug('intro SKIPPED')
        DoScreenFadeOut(Config.Skip.fastFadeMs)
        Wait(Config.Skip.fastFadeMs)
        LotusIntro.Camera.teleportToFinal()
        DoScreenFadeIn(Config.Skip.fastFadeMs)
    end

    -- 12. Mark seen
    markSkipAvailable()

    -- 13. Server gate (FIX C2, max 5 s)
    serverCleared = false
    TriggerServerEvent('lotusrp:intro:finishedAck', wasSkipped)

    local clearDeadline = GetGameTimer() + 5000
    while not serverCleared and GetGameTimer() < clearDeadline do
        Wait(50)
    end

    if not serverCleared then
        debug('WARN: serverCleared timeout — proceeding anyway')
    end

    introFinished   = true
    introInProgress = false
    TriggerEvent('lotusrp:intro:finished')
    debug('intro:finished fired')
end)

RegisterNetEvent('lotusrp:intro:charactersResponse', function(data)
    fetchedCharData = data or false
    debug('charactersResponse: ' .. tostring(data ~= nil))
end)

RegisterNetEvent('lotusrp:charselect:confirmedAck', function(slot)
    debug('charselect:confirmedAck slot=' .. tostring(slot))
    DoScreenFadeOut(Config.Camera.fadeOutMs)
    Wait(Config.Camera.fadeOutMs)
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()

    TriggerServerEvent('lotusrp:intro:requestBucketReset')
    Wait(100)

    TriggerEvent('lotusrp:spawn:start', slot)
end)

-- =====================================================================
-- Eksporty
-- =====================================================================
exports('GetPreviewPed', function()
    local e = LotusIntro.Scene.getEntitiesAll()
    return e.playerPed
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

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    debug('onResourceStop: emergency teardown')
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()
end)

if Config.Debug then
    RegisterCommand('lotus_intro_test', function()
        TriggerEvent('lotusrp:splash:finished')
    end, false)

    RegisterCommand('lotus_intro_teardown', function()
        LotusIntro.Camera.destroyAll()
        LotusIntro.Scene.teardownScene()
        introFinished   = false
        introInProgress = false
        serverCleared   = false
    end, false)

    RegisterCommand('lotus_intro_status', function()
        print('introFinished='  .. tostring(introFinished) ..
              ' inProgress='    .. tostring(introInProgress) ..
              ' serverCleared=' .. tostring(serverCleared) ..
              ' skipAvailable=' .. tostring(isSkipAvailable()))
    end, false)
end
