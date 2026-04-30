LotusIntro = LotusIntro or {}
LotusIntro.Appearance = {}

local lastUpdateAt = 0

local LEDGE_ANIM_DICT = 'switch@franklin@sitting_with_legs_dangling'
local LEDGE_ANIM_NAME = 'sit'

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:appearance] ' .. tostring(msg))
    end
end

local function checkRateLimit()
    local now = GetGameTimer()
    if now - lastUpdateAt < Config.PlayerPed.appearanceUpdateRateLimitMs then
        return false
    end
    lastUpdateAt = now
    return true
end

local function applyLedgeAnim(ped)
    if not HasAnimDictLoaded(LEDGE_ANIM_DICT) then
        RequestAnimDict(LEDGE_ANIM_DICT)
        local deadline = GetGameTimer() + 2000
        while not HasAnimDictLoaded(LEDGE_ANIM_DICT) and GetGameTimer() < deadline do
            Wait(50)
        end
    end
    if HasAnimDictLoaded(LEDGE_ANIM_DICT) then
        TaskPlayAnim(ped, LEDGE_ANIM_DICT, LEDGE_ANIM_NAME,
            2.0, -1.0, -1, 1 | 16, 0.0, false, false, false)
    end
end

function LotusIntro.Appearance.updatePreviewPed(skinData, gender)
    if not checkRateLimit() then
        debug('rate limited')
        return false
    end

    local entities   = LotusIntro.Scene.getEntitiesAll()
    local previewPed = entities.playerPed

    if not previewPed or not DoesEntityExist(previewPed) then
        debug('no preview ped to update')
        return false
    end

    local currentModel = GetEntityModel(previewPed)
    local targetModelName = (gender == 1) and 'mp_f_freemode_01' or 'mp_m_freemode_01'
    local targetModel = GetHashKey(targetModelName)

    if currentModel == targetModel then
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

    return LotusIntro.Appearance.crossGenderSwap(previewPed, skinData, gender, targetModel)
end

function LotusIntro.Appearance.crossGenderSwap(oldPed, skinData, gender, targetModel)
    if not HasModelLoaded(targetModel) then
        debug('crossGenderSwap: target model not preloaded, requesting')
        local hash = LotusIntro.Scene.loadModelAsync(targetModel, 1000)
        if not hash then
            debug('crossGenderSwap FAIL: model load failed')
            return false
        end
    end

    SendNUIMessage({ action = 'previewSwapMask', durationMs = 150 })

    local pos    = Config.PlayerPed.coords
    local newPed = CreatePed(4, targetModel, pos.x, pos.y, pos.z - 0.5, Config.PlayerPed.heading, false, true)

    if not DoesEntityExist(newPed) then
        debug('crossGenderSwap FAIL: CreatePed invalid')
        return false
    end

    SetEntityInvincible(newPed, true)
    SetEntityCollision(newPed, false, false)
    FreezeEntityPosition(newPed, true)
    SetPedCanRagdoll(newPed, false)
    SetBlockingOfNonTemporaryEvents(newPed, true)
    SetEntityAsMissionEntity(newPed, true, true)
    SetPedFleeAttributes(newPed, 0, false)
    SetPedConfigFlag(newPed, 32, true)

    if skinData then
        LotusIntro.Scene.applyHeadBlend(newPed, skinData)
        LotusIntro.Scene.applyComponents(newPed, skinData)
        LotusIntro.Scene.applyHeadOverlay(newPed, skinData)
    else
        LotusIntro.Scene.applyDefaultSkin(newPed, gender)
    end

    -- Odtwórz ten sam ledge-sit anim na nowym pedzie
    Wait(50)
    applyLedgeAnim(newPed)

    -- Cop celuje w nowego peda
    local entities = LotusIntro.Scene.getEntitiesAll()
    if entities.swatCop and DoesEntityExist(entities.swatCop) then
        ClearPedTasks(entities.swatCop)
        TaskAimGunAtEntity(entities.swatCop, newPed, -1, false)
    end

    LotusIntro.Scene.setPlayerPed(newPed)

    Wait(100)
    if DoesEntityExist(oldPed) then
        ClearPedTasks(oldPed)
        DeleteEntity(oldPed)
    end

    debug('crossGenderSwap done: old=' .. oldPed .. ' new=' .. newPed)
    return true
end
