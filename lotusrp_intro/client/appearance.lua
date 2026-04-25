LotusIntro = LotusIntro or {}
LotusIntro.Appearance = {}

local lastUpdateAt = 0

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:appearance] ' .. tostring(msg))
    end
end

-- Returns true jeśli rate limit pozwala, false jeśli za szybko
local function checkRateLimit()
    local now = GetGameTimer()
    if now - lastUpdateAt < Config.PlayerPed.appearanceUpdateRateLimitMs then
        return false
    end
    lastUpdateAt = now
    return true
end

function LotusIntro.Appearance.updatePreviewPed(skinData, gender)
    if not checkRateLimit() then
        debug('rate limited')
        return false
    end

    local entities = LotusIntro.Scene.getEntitiesAll()
    local previewPed = entities.playerPed

    if not previewPed or not DoesEntityExist(previewPed) then
        debug('no preview ped to update')
        return false
    end

    local currentModel = GetEntityModel(previewPed)
    local targetModelName = (gender == 1) and 'mp_f_freemode_01' or 'mp_m_freemode_01'
    local targetModel = GetHashKey(targetModelName)

    if currentModel == targetModel then
        -- TA SAMA PŁEĆ → component swap, instant, ped siedzi dalej
        if skinData then
            LotusIntro.Scene.applyHeadBlend(previewPed, skinData)
            LotusIntro.Scene.applyComponents(previewPed, skinData)
            LotusIntro.Scene.applyHeadOverlay(previewPed, skinData)
        else
            LotusIntro.Scene.applyDefaultSkin(previewPed, gender)
        end
        debug('same-gender swap done')
        return true
    end

    -- M↔F swap (Task 12)
    return LotusIntro.Appearance.crossGenderSwap(previewPed, skinData, gender, targetModel)
end

function LotusIntro.Appearance.crossGenderSwap(oldPed, skinData, gender, targetModel)
    -- Models są preloaded → instant CreatePed
    if not HasModelLoaded(targetModel) then
        debug('crossGenderSwap WARN: target model nie jest preloaded, request now')
        local hash = LotusIntro.Scene.loadModelAsync(targetModel, 1000)
        if not hash then
            debug('crossGenderSwap FAIL: target model load failed')
            return false
        end
    end

    -- Mikro NUI fade żeby zamaskować swap
    SendNUIMessage({
        action = 'previewSwapMask',
        durationMs = 150,
    })

    local pos = Config.PlayerPed.coords
    local newPed = CreatePed(4, targetModel, pos.x, pos.y, pos.z - 1.0, Config.PlayerPed.heading, false, true)

    if not DoesEntityExist(newPed) then
        debug('crossGenderSwap FAIL: CreatePed invalid')
        return false
    end

    SetEntityInvincible(newPed, true)
    SetEntityCollision(newPed, false, false)
    SetPedCanRagdoll(newPed, false)
    SetBlockingOfNonTemporaryEvents(newPed, true)
    SetEntityAsMissionEntity(newPed, true, true)
    SetPedFleeAttributes(newPed, 0, false)
    SetPedConfigFlag(newPed, 32, true)

    -- Apply skin
    if skinData then
        LotusIntro.Scene.applyHeadBlend(newPed, skinData)
        LotusIntro.Scene.applyComponents(newPed, skinData)
        LotusIntro.Scene.applyHeadOverlay(newPed, skinData)
    else
        LotusIntro.Scene.applyDefaultSkin(newPed, gender)
    end

    -- Anim na nowym
    Wait(50)
    ClearPedTasks(newPed)
    Wait(50)
    TaskStartScenarioInPlace(newPed, Config.PlayerPed.scenario, 0, true)

    -- Cop musi przekierować aim na nowego peda
    local entities = LotusIntro.Scene.getEntitiesAll()
    if entities.swatCop and DoesEntityExist(entities.swatCop) then
        ClearPedTasks(entities.swatCop)
        TaskAimGunAtEntity(entities.swatCop, newPed, -1, false)
    end

    -- Aktualizuj referencję
    LotusIntro.Scene.setPlayerPed(newPed)

    -- Dopiero teraz: usuń starego peda
    Wait(100)
    if DoesEntityExist(oldPed) then
        ClearPedTasks(oldPed)
        DeleteEntity(oldPed)
    end

    debug('crossGenderSwap done: oldHandle=' .. oldPed .. ' newHandle=' .. newPed)
    return true
end
