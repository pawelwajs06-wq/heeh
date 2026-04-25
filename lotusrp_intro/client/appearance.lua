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
