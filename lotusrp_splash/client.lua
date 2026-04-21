local splashShown = false
local splashFinished = false
local loadingScreenKilled = false

local function debug(msg)
    print('[lotusrp_splash] ' .. tostring(msg))
end

local function killLoadingScreen()
    if loadingScreenKilled then return end
    loadingScreenKilled = true

    debug('Killing loading screen')
    ShutdownLoadingScreenNui()
    ShutdownLoadingScreen()

    for i = 1, 5 do
        Wait(200)
        if GetIsLoadingScreenActive() then
            debug('Loading screen still active, retry ' .. i)
            ShutdownLoadingScreenNui()
            ShutdownLoadingScreen()
        else
            debug('Loading screen confirmed dead')
            break
        end
    end
end

local function playSplash()
    if splashShown then
        debug('playSplash called but splashShown=true, aborting')
        return
    end
    splashShown = true
    debug('playSplash: starting')

    DoScreenFadeOut(0)
    Wait(200)

    killLoadingScreen()

    debug('playSplash: sending NUI show')
    SendNUIMessage({
        action = 'show',
        config = Config
    })

    Wait(300)

    DoScreenFadeIn(400)

    if Config.FreezePlayer then
        local playerPed = PlayerPedId()
        FreezeEntityPosition(playerPed, true)
        SetEntityInvincible(playerPed, true)
    end

    local totalDuration = Config.Timing.blackFadeIn
        + Config.Timing.logoAppear
        + Config.Timing.textAppear
        + Config.Timing.hold
        + Config.Timing.fadeOut

    debug('playSplash: total duration ' .. totalDuration .. 'ms')

    CreateThread(function()
        local startTime = GetGameTimer()
        while GetGameTimer() - startTime < totalDuration do
            if Config.DisableControls then
                DisableAllControlActions(0)
                DisableAllControlActions(1)
                DisableAllControlActions(2)
            end
            Wait(0)
        end

        debug('playSplash: timing complete, hiding')
        SendNUIMessage({ action = 'hide' })

        Wait(800)

        if Config.FreezePlayer then
            local playerPed = PlayerPedId()
            FreezeEntityPosition(playerPed, false)
            SetEntityInvincible(playerPed, false)
        end

        splashFinished = true
        TriggerEvent('lotusrp:splash:finished')
        debug('playSplash: finished - event triggered')
    end)
end

CreateThread(function()
    debug('Splash controller started')

    Wait(1500)

    killLoadingScreen()
    Wait(300)

    if not splashShown then
        debug('Triggering splash NOW')
        playSplash()
    end
end)

RegisterNetEvent('lotusrp:splash:play', function()
    debug('lotusrp:splash:play event received')
    splashShown = false
    splashFinished = false
    playSplash()
end)

exports('IsSplashFinished', function()
    return splashFinished
end)

exports('WaitForSplash', function()
    while not splashFinished do
        Wait(100)
    end
    return true
end)

RegisterCommand('lotusrp_splash_test', function()
    debug('Test command triggered')
    splashShown = false
    splashFinished = false
    playSplash()
end, false)

RegisterCommand('lotusrp_splash_force_finish', function()
    debug('Force finish command triggered')
    splashFinished = true
    TriggerEvent('lotusrp:splash:finished')
    SendNUIMessage({ action = 'hide' })
    local playerPed = PlayerPedId()
    FreezeEntityPosition(playerPed, false)
    SetEntityInvincible(playerPed, false)
end, false)

RegisterCommand('lotusrp_splash_kill_loading', function()
    loadingScreenKilled = false
    killLoadingScreen()
end, false)

RegisterCommand('lotusrp_splash_status', function()
    debug('splashShown=' .. tostring(splashShown) .. ' splashFinished=' .. tostring(splashFinished))
    debug('loadingScreenKilled=' .. tostring(loadingScreenKilled))
    debug('Session started=' .. tostring(NetworkIsSessionStarted()))
    debug('Screen faded in=' .. tostring(IsScreenFadedIn()))
    debug('Screen faded out=' .. tostring(IsScreenFadedOut()))
    debug('Loading screen active=' .. tostring(GetIsLoadingScreenActive()))
end, false)
