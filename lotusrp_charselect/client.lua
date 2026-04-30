-- =====================================================================
-- lotusrp_charselect / client/main.lua
-- Guide: cache.ped, lib.callback, event naming, Wait() split
-- =====================================================================

local isOpen        = false
local currentChars  = {}
local previewCam    = nil
local previewActive = false
local currentSlot   = 0
local camHeading    = 0.0
local currentZoom   = 3.5
local targetZoom    = 3.5
local focusCoords   = nil
local focusHeading  = nil

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_charselect] ' .. tostring(msg))
    end
end

-- ─── Camera ──────────────────────────────────────────────────────────
local function computeCamPos(heading, zoom)
    local focus = focusCoords or Config.Studio.pedCoords
    local rad   = math.rad(heading)
    return focus.x + math.sin(rad) * zoom,
           focus.y + math.cos(rad) * zoom,
           focus.z + Config.Studio.camHeight
end

local function computeLookAt()
    local focus = focusCoords or Config.Studio.pedCoords
    return focus.x, focus.y, focus.z + Config.Studio.camLookHeightOffset
end

local function destroyPreviewCam()
    if not previewCam then return end
    RenderScriptCams(false, false, 0, true, true)
    DestroyCam(previewCam, false)
    previewCam = nil
end

local function takeoverIntroCamera(introCam)
    destroyPreviewCam()

    if introCam and DoesCamExist(introCam) then
        previewCam = introCam
        local camPos = GetCamCoord(introCam)
        local focus  = focusCoords or Config.Studio.pedCoords
        local dx, dy = camPos.x - focus.x, camPos.y - focus.y
        camHeading   = math.deg(math.atan(dx, dy))
        currentZoom  = math.sqrt(dx*dx + dy*dy)
        targetZoom   = currentZoom
        debug('Took over intro cam, heading=' .. camHeading)
    else
        currentZoom  = Config.Studio.camDistance
        targetZoom   = currentZoom
        camHeading   = (focusHeading or Config.Studio.pedHeading) + Config.Studio.camBackAngleOffset
        local cx, cy, cz = computeCamPos(camHeading, currentZoom)
        local lx, ly, lz = computeLookAt()
        previewCam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', cx, cy, cz, 0,0,0,
            Config.Studio.camFov, false, 0)
        PointCamAtCoord(previewCam, lx, ly, lz)
        SetCamActive(previewCam, true)
        RenderScriptCams(true, false, 0, true, true)
        debug('Created fallback cam (no intro cam)')
    end
end

local function updatePreviewCamera()
    if not previewCam or not DoesCamExist(previewCam) then return end
    -- §5.6: vector lerp
    currentZoom = currentZoom + (targetZoom - currentZoom) * 0.15
    local cx, cy, cz = computeCamPos(camHeading, currentZoom)
    local lx, ly, lz = computeLookAt()
    SetCamCoord(previewCam, cx, cy, cz)
    PointCamAtCoord(previewCam, lx, ly, lz)
end

local function updatePreviewForSlot(slot)
    currentSlot = slot
    local char  = currentChars[slot + 1]
    if GetResourceState('lotusrp_intro') == 'started' then
        local skin = char and char.skin or nil
        local gender = char and (char.gender or 0) or 0
        exports.lotusrp_intro:UpdatePreviewPedAppearance(skin, gender)
    end
end

local function startPreview()
    if previewActive then return end
    previewActive = true

    local introCam, introPed
    if GetResourceState('lotusrp_intro') == 'started' then
        introCam = exports.lotusrp_intro:GetSceneCamera()
        introPed = exports.lotusrp_intro:GetPreviewPed()
    end

    if introPed and DoesEntityExist(introPed) then
        local c = GetEntityCoords(introPed)
        focusCoords  = vector3(c.x, c.y, c.z)
        focusHeading = GetEntityHeading(introPed)
    else
        focusCoords  = nil
        focusHeading = nil
    end

    takeoverIntroCamera(introCam)

    -- §5.7: orbit + zoom at Wait(0) — render thread
    CreateThread(function()
        Wait(200)
        while previewActive do
            -- Disable all controls, whitelist camera controls
            DisableAllControlActions(0)
            DisableAllControlActions(1)
            DisableAllControlActions(2)
            EnableControlAction(0, 1, true)
            EnableControlAction(0, 2, true)
            EnableControlAction(0, 237, true)
            EnableControlAction(0, 241, true)
            EnableControlAction(0, 242, true)

            if IsDisabledControlPressed(0, 237) then
                local dx = GetDisabledControlNormal(0, 1)
                if math.abs(dx) > 0.001 then
                    camHeading = (camHeading - dx * Config.Interaction.rotationSensitivity) % 360
                end
            end

            if IsDisabledControlJustPressed(0, 241) then
                targetZoom = math.max(Config.Studio.zoom.min, targetZoom - Config.Studio.zoom.step)
            end
            if IsDisabledControlJustPressed(0, 242) then
                targetZoom = math.min(Config.Studio.zoom.max, targetZoom + Config.Studio.zoom.step)
            end

            updatePreviewCamera()
            Wait(0)
        end
    end)
end

local function stopPreview()
    if not previewActive then return end
    previewActive = false
    Wait(50)
    destroyPreviewCam()
    focusCoords  = nil
    focusHeading = nil
end

-- ─── UI ──────────────────────────────────────────────────────────────
local function openUI()
    if isOpen then return end
    isOpen = true

    ShutdownLoadingScreenNui()
    ShutdownLoadingScreen()
    pcall(function()
        if exports.mm_radio then exports.mm_radio:SetVisible(false) end
    end)

    SetNuiFocus(true, true)

    -- §3.2: lib.callback replaces TriggerServerEvent + response event
    CreateThread(function()
        local characters = lib.callback.await('lotusrp:server:getCharacterList', false)
        TriggerEvent('lotusrp:charselect:receiveList', characters)
    end)
end

local function closeUI()
    if not isOpen then return end
    isOpen = false
    stopPreview()
    SendNUIMessage({ action = 'hide' })
    SetNuiFocus(false, false)
end

local function showUI(characters)
    currentChars = characters
    startPreview()
    updatePreviewForSlot(0)

    SendNUIMessage({
        action     = 'show',
        characters = characters,
        config = {
            maxCharacters = Config.MaxCharacters,
            currency      = Config.Currency,
            fadeInMs      = Config.FadeInMs,
            locale        = Config.Locale,
        },
    })
end

AddEventHandler('lotusrp:charselect:receiveList', function(characters)
    debug('Received ' .. #characters .. ' characters')
    showUI(characters)
end)

-- ─── NUI Callbacks ───────────────────────────────────────────────────
RegisterNUICallback('selectCharacter', function(data, cb)
    local citizenid = data.citizenid
    if type(citizenid) ~= 'string' or #citizenid == 0 then cb({ ok = false }); return end

    -- §10.4: server validates ownership & logs in
    local ok, reason = lib.callback.await('lotusrp:server:selectCharacter', false, citizenid)

    if not ok then
        SendNUIMessage({ action = 'showError', message = 'Błąd logowania (' .. (reason or '?') .. ')' })
        cb({ ok = false })
        return
    end

    if reason == 'needs_identity' or reason == 'needs_skin' then
        -- Server-side flow took over (lotus-skin handles either case);
        -- close charselect NUI and let it own the screen.
        closeUI()
        cb({ ok = true })
        return
    end

    -- Normal flow — character loaded, tear down
    closeUI()
    if GetResourceState('lotusrp_intro') == 'started' then
        exports.lotusrp_intro:TeardownScene()
    end
    cb({ ok = true })
end)

RegisterNUICallback('createCharacter', function(data, cb)
    -- Server returns (ok, citizenid) — we use citizenid to jump straight
    -- into the identity flow for the new slot, skipping the "refresh list →
    -- click empty slot → Przejdź dalej" round-trip (where the user usually
    -- clicked the wrong slot and accidentally logged into an existing char).
    local ok, citizenid = lib.callback.await('lotusrp:server:createCharacter', false)
    if not ok or not citizenid then
        SendNUIMessage({ action = 'showError', message = 'Nie można utworzyć postaci' })
        cb({ ok = false })
        return
    end

    -- Same path that "Przejdź dalej" on an empty slot would take: server
    -- detects needsIdentity, fires lotusrp:client:startIdentityFlow and the
    -- skin resource takes over from there.
    local selectOk, reason = lib.callback.await('lotusrp:server:selectCharacter', false, citizenid)
    if not selectOk then
        SendNUIMessage({ action = 'showError', message = 'Błąd tworzenia postaci (' .. tostring(reason) .. ')' })
        cb({ ok = false })
        return
    end

    -- needs_identity is the expected reason for a freshly created slot.
    -- Tear down the charselect UI; lotus-skin owns the screen now.
    closeUI()
    cb({ ok = true })
end)

RegisterNUICallback('changeSlot', function(data, cb)
    local slot = tonumber(data.slot) or 0
    updatePreviewForSlot(slot)
    cb({ ok = true })
end)

RegisterNUICallback('uiReady', function(data, cb)
    cb({ ok = true })
end)

-- ─── Lifecycle ───────────────────────────────────────────────────────
AddEventHandler('lotusrp:intro:finished', function()
    debug('Intro finished — opening charselect')
    Wait(300)
    openUI()
end)

-- §4.2: only server can trigger identity flow
RegisterNetEvent('lotusrp:client:startIdentityFlow', function()
    if GetInvokingResource() then return end
    debug('Identity flow started')
    closeUI()
    -- lotusrp_skin handles the flow from here
    -- It fires lotusrp:server:identityFlowComplete when done
end)

-- After identity flow: re-open charselect or proceed to spawn
RegisterNetEvent('lotusrp:client:identityFlowComplete', function()
    if GetInvokingResource() then return end
    debug('Identity flow complete — tearing down')
    if GetResourceState('lotusrp_intro') == 'started' then
        exports.lotusrp_intro:TeardownScene()
    end
end)

-- ─── Dev commands ────────────────────────────────────────────────────
if Config.Debug then
    lib.addCommand('lotusrp_charselect_test', {
        help = 'Toggle charselect',
        restricted = false,
    }, function()
        if isOpen then closeUI() else openUI() end
    end)

    lib.addCommand('lotusrp_charselect_debug', {
        help = 'Debug charselect state',
        restricted = false,
    }, function()
        debug('isOpen=' .. tostring(isOpen) .. ' previewActive=' .. tostring(previewActive) ..
              ' heading=' .. camHeading .. ' zoom=' .. currentZoom)
    end)
end

AddEventHandler('onResourceStop', function(res)
    if res ~= cache.resource then return end
    if isOpen then closeUI() end
    destroyPreviewCam()
end)