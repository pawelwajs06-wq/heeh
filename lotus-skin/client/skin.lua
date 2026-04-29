-- =====================================================================
-- lotus-skin / client/skin.lua
-- Główna logika kreatora postaci. Proxy do illenium-appearance.
-- Otwiera NUI, słucha NUI fetchy, wszystkie zmiany robi przez illenium.
-- =====================================================================

local active = false
local p      = nil  -- promise żeby OpenSkinCreator() blokowało aż do save

local function debug(msg)
    if Config.Debug then print('[lotus-skin:skin] ' .. tostring(msg)) end
end

local function illeniumAvailable()
    return GetResourceState('illenium-appearance') == 'started'
end

local function getCurrentAppearance()
    return exports['illenium-appearance']:getPedAppearance(cache.ped)
end

-- Helper: budowa initial payload dla NUI
local function buildInitialPayload(gender)
    local current = getCurrentAppearance()

    -- Ładujemy palety kolorów RAZ (GTA natywy)
    local hairColors, makeupColors, eyeColors = {}, {}, {}
    for i = 0, GetNumHairColors() - 1 do
        local r, g, b = GetPedHairRgbColor(i)
        hairColors[i + 1] = { r, g, b }
    end
    for i = 0, GetNumMakeupColors() - 1 do
        local r, g, b = GetPedMakeupRgbColor(i)
        makeupColors[i + 1] = { r, g, b }
    end
    for i = 0, 31 do
        eyeColors[i + 1] = i  -- eye colors są indeksami, nie RGB w GTA
    end

    return {
        gender       = gender,
        currentState = current,
        palettes     = {
            hair   = hairColors,
            makeup = makeupColors,
            eye    = eyeColors,
        },
        -- variantCounts policzymy lazy gdy NUI poprosi (per kategoria)
    }
end

local function OpenSkinCreator(gender)
    if active then return false end
    if not illeniumAvailable() then
        lib.notify({ type = 'error', description = 'Brak illenium-appearance — skontaktuj się z adminem.' })
        return false
    end

    -- Ped model based on gender
    local model = (gender == 'female') and `mp_f_freemode_01` or `mp_m_freemode_01`
    if GetEntityModel(cache.ped) ~= model then
        lib.requestModel(model)
        SetPlayerModel(PlayerId(), model)
        SetModelAsNoLongerNeeded(model)
    end

    active = true
    p      = promise.new()
    LocalPlayer.state:set('inSkinCreator', true, true)

    LotusSkinCamera.Create()
    SendNUIMessage({
        action  = 'ShowSkinCreator',
        state   = true,
        payload = buildInitialPayload(gender),
    })
    SetNuiFocus(true, true)

    return Citizen.Await(p)
end
exports('OpenSkinCreator', OpenSkinCreator)

-- =====================================================================
-- NUI callbacks — proxied to illenium
-- =====================================================================

RegisterNUICallback('setHeadShape', function(data, cb)
    local shape = math.max(0, math.min(45, math.floor(tonumber(data.shape) or 0)))
    local cur = getCurrentAppearance()
    cur.headBlend = cur.headBlend or {}
    cur.headBlend.shapeFirst  = shape
    cur.headBlend.shapeSecond = shape
    cur.headBlend.shapeMix    = 0.5
    cur.headBlend.skinFirst   = shape
    cur.headBlend.skinSecond  = shape
    cur.headBlend.skinMix     = 0.5
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setFaceFeature', function(data, cb)
    local idx = math.floor(tonumber(data.index) or -1)
    local val = tonumber(data.value)
    if idx < 0 or idx > 19 or not val then cb({ ok = false }) return end
    val = math.max(-1.0, math.min(1.0, val))
    local cur = getCurrentAppearance()
    cur.faceFeatures = cur.faceFeatures or {}
    cur.faceFeatures[idx + 1] = val   -- Lua 1-indexed; illenium może być 0/1
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setHeadOverlay', function(data, cb)
    -- data.type ∈ {'complexion','moleAndFreckles','ageing','sunDamage','eyebrows','beard','makeup','blush','lipstick'}
    local cur = getCurrentAppearance()
    cur.headOverlays = cur.headOverlays or {}
    cur.headOverlays[data.type] = cur.headOverlays[data.type] or {}
    if data.style   ~= nil then cur.headOverlays[data.type].style   = math.floor(data.style)   end
    if data.opacity ~= nil then cur.headOverlays[data.type].opacity = math.max(0, math.min(1, tonumber(data.opacity) or 0)) end
    if data.color   ~= nil then cur.headOverlays[data.type].color   = math.floor(data.color)   end
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setHair', function(data, cb)
    local cur = getCurrentAppearance()
    cur.hair = cur.hair or {}
    if data.style     ~= nil then cur.hair.style     = math.floor(data.style)     end
    if data.color     ~= nil then cur.hair.color     = math.floor(data.color)     end
    if data.highlight ~= nil then cur.hair.highlight = math.floor(data.highlight) end
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setEyeColor', function(data, cb)
    local color = math.max(0, math.min(31, math.floor(tonumber(data.color) or 0)))
    local cur = getCurrentAppearance()
    cur.eyeColor = color
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setComponent', function(data, cb)
    local slot     = math.floor(tonumber(data.slot)     or -1)
    local drawable = math.floor(tonumber(data.drawable) or 0)
    local texture  = math.floor(tonumber(data.texture)  or 0)
    if slot < 0 or slot > 11 then cb({ ok = false }) return end
    local cur = getCurrentAppearance()
    cur.components = cur.components or {}
    cur.components[tostring(slot)] = { drawable, texture }
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setProp', function(data, cb)
    local propId   = math.floor(tonumber(data.propId)   or -1)
    local drawable = math.floor(tonumber(data.drawable) or -1)
    local texture  = math.floor(tonumber(data.texture)  or 0)
    if propId < 0 or propId > 7 then cb({ ok = false }) return end
    local cur = getCurrentAppearance()
    cur.props = cur.props or {}
    cur.props[tostring(propId)] = { drawable, texture }
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('toggleSlot', function(data, cb)
    -- Ukrywanie: drawable na 0 (komponent) lub -1 (prop). Stan trzymamy w NUI.
    -- Server dostaje już zmienioną wartość przez setComponent/setProp z NUI.
    cb({ ok = true })
end)

RegisterNUICallback('cameraOrbit',    function(data, cb) LotusSkinCamera.Orbit(data.direction)    cb({ ok = true }) end)
RegisterNUICallback('cameraVertical', function(data, cb) LotusSkinCamera.Vertical(data.direction) cb({ ok = true }) end)
RegisterNUICallback('cameraZoom',     function(data, cb) LotusSkinCamera.Zoom(tonumber(data.direction) or 1) cb({ ok = true }) end)

RegisterNUICallback('saveSkin', function(data, cb)
    if not active then cb({ ok = false }) return end
    local ok = pcall(function()
        exports['illenium-appearance']:savePlayerAppearance()
    end)
    if not ok then
        SendNUIMessage({ action = 'SkinSaveResult', ok = false, message = 'Zapis nie powiódł się.' })
        cb({ ok = false })
        return
    end
    -- Powiadom server (audyt + skin_finalized_at)
    TriggerServerEvent('lotusrp:server:skinFinalized')

    SendNUIMessage({ action = 'SkinSaveResult', ok = true })
    SendNUIMessage({ action = 'HideSkinCreator' })
    SetNuiFocus(false, false)
    LotusSkinCamera.Destroy()
    LocalPlayer.state:set('inSkinCreator', false, true)
    active = false
    if p and p.state == 'pending' then p:resolve(true) end
    cb({ ok = true })
end)

-- =====================================================================
-- Resume from disconnect — server fires lotusrp:client:resumeSkinFlow
-- =====================================================================
RegisterNetEvent('lotusrp:client:resumeSkinFlow', function()
    if GetInvokingResource() then return end
    debug('resumeSkinFlow received')

    -- Czytamy gender z PlayerData (qbx_core)
    local pd = exports.qbx_core:GetPlayerData()
    local gender = (pd and pd.charinfo and pd.charinfo.gender == 1) and 'female' or 'male'

    OpenSkinCreator(gender)

    -- Po save: spawn select (taki sam pattern jak w main.lua identityFlow)
    local locations = lib.callback.await('lotusrp:server:getSpawnLocations', false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = true, locations = locations })
    SetNuiFocus(true, true)
end)
