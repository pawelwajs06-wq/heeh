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
