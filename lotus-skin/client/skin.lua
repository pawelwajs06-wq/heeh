-- =====================================================================
-- lotus-skin / client/skin.lua
-- Główna logika kreatora postaci. Proxy do illenium-appearance.
-- Otwiera NUI, słucha NUI fetchy, wszystkie zmiany robi przez illenium
-- (per-element setters). Save przez illenium-appearance:server:saveAppearance.
-- =====================================================================

local active = false
local p      = nil

local function debug(msg)
    if Config.Debug then print('[lotus-skin:skin] ' .. tostring(msg)) end
end

local function illeniumAvailable()
    return GetResourceState('illenium-appearance') == 'started'
end

local function getCurrentAppearance()
    return exports['illenium-appearance']:getPedAppearance(cache.ped)
end

-- illenium FACE_FEATURES — index ↔ name mapping. Order matches
-- illenium-appearance/game/constants.lua so callers can use 0..19 indices.
local FACE_FEATURE_NAMES = {
    [0]  = 'noseWidth',
    [1]  = 'nosePeakHigh',
    [2]  = 'nosePeakSize',
    [3]  = 'noseBoneHigh',
    [4]  = 'nosePeakLowering',
    [5]  = 'noseBoneTwist',
    [6]  = 'eyeBrownHigh',
    [7]  = 'eyeBrownForward',
    [8]  = 'cheeksBoneHigh',
    [9]  = 'cheeksBoneWidth',
    [10] = 'cheeksWidth',
    [11] = 'eyesOpening',
    [12] = 'lipsThickness',
    [13] = 'jawBoneWidth',
    [14] = 'jawBoneBackSize',
    [15] = 'chinBoneLowering',
    [16] = 'chinBoneLenght',  -- typo preserved as-is — that's how illenium spells it
    [17] = 'chinBoneSize',
    [18] = 'chinHole',
    [19] = 'neckThickness',
}

-- Map our generic overlay name → illenium key. Necessary because illenium
-- spells `makeUp` (camelCase) while we conventionally use `makeup`.
local function illeniumOverlayKey(name)
    if name == 'makeup' then return 'makeUp' end
    return name
end

-- Build initial payload for NUI: gender, current appearance, color palettes.
local function buildInitialPayload(gender)
    local current = getCurrentAppearance()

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
        eyeColors[i + 1] = i  -- illenium's EYE_COLORS is just numeric indices
    end

    return {
        gender       = gender,
        currentState = current,
        palettes     = {
            hair   = hairColors,
            makeup = makeupColors,
            eye    = eyeColors,
        },
    }
end

-- Global so main.lua's identity flow can call it directly. Also exposed
-- as a resource export for cross-resource use.
function OpenSkinCreator(gender)
    if active then return false end
    if not illeniumAvailable() then
        lib.notify({ type = 'error', description = 'Brak illenium-appearance — skontaktuj się z adminem.' })
        return false
    end

    -- Switch ped model based on gender (no-op if already correct)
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
-- NUI callbacks — proxy to illenium per-element setters
-- =====================================================================

RegisterNUICallback('setHeadShape', function(data, cb)
    local shape = math.max(0, math.min(45, math.floor(tonumber(data.shape) or 0)))
    -- All 9 fields required by illenium's setPedHeadBlend; we hide the
    -- "second parent" / "third parent" complexity from UI by mirroring the
    -- chosen shape into all parent slots and locking mix at 0.5/0.5/0.0.
    exports['illenium-appearance']:setPedHeadBlend(cache.ped, {
        shapeFirst  = shape,
        shapeSecond = shape,
        shapeThird  = shape,
        skinFirst   = shape,
        skinSecond  = shape,
        skinThird   = shape,
        shapeMix    = 0.5,
        skinMix     = 0.5,
        thirdMix    = 0.0,
    })
    cb({ ok = true })
end)

RegisterNUICallback('setFaceFeature', function(data, cb)
    local idx = math.floor(tonumber(data.index) or -1)
    local val = tonumber(data.value)
    if idx < 0 or idx > 19 or not val then cb({ ok = false }) return end
    val = math.max(-1.0, math.min(1.0, val))

    local key = FACE_FEATURE_NAMES[idx]
    if not key then cb({ ok = false }) return end

    -- Read current → mutate one key → push back. illenium's setPedFaceFeatures
    -- iterates ALL constant keys, so we must keep the others intact.
    local cur = getCurrentAppearance()
    cur.faceFeatures = cur.faceFeatures or {}
    cur.faceFeatures[key] = val
    exports['illenium-appearance']:setPedFaceFeatures(cache.ped, cur.faceFeatures)
    cb({ ok = true })
end)

RegisterNUICallback('setHeadOverlay', function(data, cb)
    local kind = illeniumOverlayKey(tostring(data.type or ''))
    if kind == '' then cb({ ok = false }) return end

    local cur = getCurrentAppearance()
    cur.headOverlays = cur.headOverlays or {}
    cur.headOverlays[kind] = cur.headOverlays[kind] or { style = 0, opacity = 0.0, color = 0, secondColor = 0 }

    if data.style   ~= nil then cur.headOverlays[kind].style   = math.floor(data.style) end
    if data.opacity ~= nil then cur.headOverlays[kind].opacity = math.max(0, math.min(1, tonumber(data.opacity) or 0)) end
    if data.color   ~= nil then cur.headOverlays[kind].color   = math.floor(data.color) end

    -- illenium expects ALL overlays present in the table (it iterates
    -- HEAD_OVERLAYS constant and reads each). Push the merged dict.
    exports['illenium-appearance']:setPedHeadOverlays(cache.ped, cur.headOverlays)
    cb({ ok = true })
end)

RegisterNUICallback('setHair', function(data, cb)
    local cur = getCurrentAppearance()
    cur.hair = cur.hair or { style = 0, color = 0, highlight = 0, texture = 0 }
    if data.style     ~= nil then cur.hair.style     = math.floor(data.style)     end
    if data.color     ~= nil then cur.hair.color     = math.floor(data.color)     end
    if data.highlight ~= nil then cur.hair.highlight = math.floor(data.highlight) end
    exports['illenium-appearance']:setPedHair(cache.ped, cur.hair)
    cb({ ok = true })
end)

RegisterNUICallback('setEyeColor', function(data, cb)
    local color = math.max(0, math.min(31, math.floor(tonumber(data.color) or 0)))
    exports['illenium-appearance']:setPedEyeColor(cache.ped, color)
    cb({ ok = true })
end)

RegisterNUICallback('setComponent', function(data, cb)
    local slot     = math.floor(tonumber(data.slot)     or -1)
    local drawable = math.floor(tonumber(data.drawable) or 0)
    local texture  = math.floor(tonumber(data.texture)  or 0)
    if slot < 0 or slot > 11 then cb({ ok = false }) return end
    -- illenium expects {component_id, drawable, texture}; per-element setter
    -- handles the freemode head/hair guard internally.
    exports['illenium-appearance']:setPedComponent(cache.ped, {
        component_id = slot,
        drawable     = drawable,
        texture      = texture,
    })
    cb({ ok = true })
end)

RegisterNUICallback('setProp', function(data, cb)
    local propId   = math.floor(tonumber(data.propId)   or -1)
    local drawable = math.floor(tonumber(data.drawable) or -1)
    local texture  = math.floor(tonumber(data.texture)  or 0)
    if propId < 0 or propId > 7 then cb({ ok = false }) return end
    exports['illenium-appearance']:setPedProp(cache.ped, {
        prop_id  = propId,
        drawable = drawable,
        texture  = texture,
    })
    cb({ ok = true })
end)

RegisterNUICallback('toggleSlot', function(_, cb)
    -- Stateless on Lua side: NUI tracks toggle state and sends the equivalent
    -- setComponent / setProp call when hiding/unhiding. This callback exists
    -- only to ack the message.
    cb({ ok = true })
end)

RegisterNUICallback('cameraOrbit',    function(data, cb) LotusSkinCamera.Orbit(data.direction)    cb({ ok = true }) end)
RegisterNUICallback('cameraVertical', function(data, cb) LotusSkinCamera.Vertical(data.direction) cb({ ok = true }) end)
RegisterNUICallback('cameraZoom',     function(data, cb) LotusSkinCamera.Zoom(tonumber(data.direction) or 1) cb({ ok = true }) end)

RegisterNUICallback('saveSkin', function(_, cb)
    if not active then cb({ ok = false }) return end

    -- illenium-appearance expects the FULL appearance table sent over the
    -- network event. The server-side handler in illenium writes it to the
    -- playerskins table for the current citizenid.
    local appearance = getCurrentAppearance()
    local ok = pcall(TriggerServerEvent, 'illenium-appearance:server:saveAppearance', appearance)
    if not ok then
        SendNUIMessage({ action = 'SkinSaveResult', ok = false, message = 'Zapis nie powiódł się.' })
        cb({ ok = false })
        return
    end

    -- Mark the row as skin-finalized for our charselect resume detection.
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
-- (charselect detected an identity-complete row with no playerskins entry)
-- =====================================================================
RegisterNetEvent('lotusrp:client:resumeSkinFlow', function()
    if GetInvokingResource() then return end
    debug('resumeSkinFlow received')

    local pd = exports.qbx_core:GetPlayerData()
    local gender = (pd and pd.charinfo and pd.charinfo.gender == 1) and 'female' or 'male'

    OpenSkinCreator(gender)

    local locations = lib.callback.await('lotusrp:server:getSpawnLocations', false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = true, locations = locations })
    SetNuiFocus(true, true)
end)
