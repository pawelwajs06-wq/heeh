local isOpen = false
local currentCharacters = {}
local previewCam = nil
local previewActive = false
local currentSlot = 0

local camHeading = 0.0
local currentZoom = 3.5
local targetZoom = 3.5

-- Preview cam focus — set from intro's ped position when available
-- (orbit around crane ped instead of static studio coords)
local focusCoords = nil
local focusHeading = nil

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_charselect] ' .. tostring(msg))
    end
end

local function computeCamPosition(heading, zoom)
    local focus = focusCoords or Config.Studio.pedCoords
    local rad = math.rad(heading)
    local camX = focus.x + math.sin(rad) * zoom
    local camY = focus.y + math.cos(rad) * zoom
    local camZ = focus.z + Config.Studio.camHeight
    return camX, camY, camZ
end

local function computeLookAt()
    local focus = focusCoords or Config.Studio.pedCoords
    return focus.x, focus.y, focus.z + Config.Studio.camLookHeightOffset
end

local function destroyPreviewCam()
    if previewCam then
        RenderScriptCams(false, false, 0, true, true)
        DestroyCam(previewCam, false)
    end
    previewCam = nil
end

local function createPreviewCameraWithInterpolation(fromCam)
    destroyPreviewCam()

    currentZoom = Config.Studio.camDistance
    targetZoom = currentZoom
    -- TUTAJ JEST ZMIANA: Usuniete dodawanie 180 stopni do kata poczatkowego, wiec kamera bedzie od przodu.
    camHeading = (focusHeading or Config.Studio.pedHeading) + Config.Studio.camBackAngleOffset

    local targetCamX, targetCamY, targetCamZ = computeCamPosition(camHeading, currentZoom)
    local lookX, lookY, lookZ = computeLookAt()

    if fromCam and DoesCamExist(fromCam) then
        local fromCoords = GetCamCoord(fromCam)
        local fromRot = GetCamRot(fromCam, 2)
        local fromFov = GetCamFov(fromCam)

        local interpFromCam = CreateCamWithParams(
            'DEFAULT_SCRIPTED_CAMERA',
            fromCoords.x, fromCoords.y, fromCoords.z,
            fromRot.x, fromRot.y, fromRot.z,
            fromFov,
            false, 0
        )

        local interpToCam = CreateCamWithParams(
            'DEFAULT_SCRIPTED_CAMERA',
            targetCamX, targetCamY, targetCamZ,
            0.0, 0.0, 0.0,
            Config.Studio.camFov,
            false, 0
        )
        PointCamAtCoord(interpToCam, lookX, lookY, lookZ)

        SetCamActive(interpFromCam, true)
        RenderScriptCams(true, false, 0, true, true)

        Wait(50)

        SetCamActiveWithInterp(interpToCam, interpFromCam, Config.Studio.transitionMs, 1, 1)

        debug('Camera interpolating (' .. Config.Studio.transitionMs .. 'ms)')

        CreateThread(function()
            Wait(Config.Studio.transitionMs + 100)

            previewCam = CreateCamWithParams(
                'DEFAULT_SCRIPTED_CAMERA',
                targetCamX, targetCamY, targetCamZ,
                0.0, 0.0, 0.0,
                Config.Studio.camFov,
                false, 0
            )
            PointCamAtCoord(previewCam, lookX, lookY, lookZ)

            SetCamActive(previewCam, true)
            RenderScriptCams(true, false, 0, true, true)

            DestroyCam(interpFromCam, false)
            DestroyCam(interpToCam, false)

            debug('Interpolation done, user controls active')
        end)
    else
        previewCam = CreateCamWithParams(
            'DEFAULT_SCRIPTED_CAMERA',
            targetCamX, targetCamY, targetCamZ,
            0.0, 0.0, 0.0,
            Config.Studio.camFov,
            false, 0
        )
        PointCamAtCoord(previewCam, lookX, lookY, lookZ)
        SetCamActive(previewCam, true)
        RenderScriptCams(true, false, 0, true, true)
        debug('Camera created directly (no handoff)')
    end
end

local function updatePreviewCamera()
    if not previewCam or not DoesCamExist(previewCam) then return end

    currentZoom = currentZoom + (targetZoom - currentZoom) * 0.15

    local camX, camY, camZ = computeCamPosition(camHeading, currentZoom)
    local lookX, lookY, lookZ = computeLookAt()

    SetCamCoord(previewCam, camX, camY, camZ)
    PointCamAtCoord(previewCam, lookX, lookY, lookZ)
end

local function updatePreviewForSlot(slotIndex)
    currentSlot = slotIndex
    local char = currentCharacters[slotIndex + 1]

    if GetResourceState('lotusrp_intro') == 'started' then
        if char then
            exports.lotusrp_intro:UpdatePreviewPedAppearance(char.skin, char.gender or 0)
        else
            exports.lotusrp_intro:UpdatePreviewPedAppearance(nil, 0)
        end
    end
end

local function startPreview()
    if previewActive then return end
    previewActive = true

    debug('Starting preview (taking over from intro)...')

    local introCam = nil
    local introPed = nil
    if GetResourceState('lotusrp_intro') == 'started' then
        introCam = exports.lotusrp_intro:GetSceneCamera()
        introPed = exports.lotusrp_intro:GetPreviewPed()
        debug('Took control from lotusrp_intro')
    end

    -- Set orbit focus to intro's preview ped position (crane edge)
    -- Fallback to Config.Studio.pedCoords if intro not running (manual test mode)
    if introPed and DoesEntityExist(introPed) then
        local pedC = GetEntityCoords(introPed)
        focusCoords = vector3(pedC.x, pedC.y, pedC.z)
        focusHeading = GetEntityHeading(introPed)
        debug('Orbit focus set to intro ped: ' .. focusCoords.x .. ', ' .. focusCoords.y .. ', ' .. focusCoords.z)
    else
        focusCoords = nil
        focusHeading = nil
        debug('No intro ped found, falling back to Config.Studio coords')
    end

    createPreviewCameraWithInterpolation(introCam)

    CreateThread(function()
        Wait(Config.Studio.transitionMs + 200)

        while previewActive do
            DisableAllControlActions(0)
            DisableAllControlActions(1)
            DisableAllControlActions(2)

            EnableControlAction(0, 1, true)
            EnableControlAction(0, 2, true)
            EnableControlAction(0, 237, true)
            EnableControlAction(0, 241, true)
            EnableControlAction(0, 242, true)

            if IsDisabledControlPressed(0, 237) then
                local mouseDx = GetDisabledControlNormal(0, 1)
                if math.abs(mouseDx) > 0.001 then
                    camHeading = camHeading - (mouseDx * Config.Interaction.rotationSensitivity)
                    if camHeading > 360 then camHeading = camHeading - 360 end
                    if camHeading < 0 then camHeading = camHeading + 360 end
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

    debug('Preview started')
end

local function stopPreview()
    if not previewActive then return end
    previewActive = false
    Wait(50)

    destroyPreviewCam()
    focusCoords = nil
    focusHeading = nil
    debug('Preview stopped')
end

local function openUI()
    if isOpen then return end
    isOpen = true
    debug('Opening character select UI')

    ShutdownLoadingScreenNui()
    ShutdownLoadingScreen()

    pcall(function()
        if exports.mm_radio then
            exports.mm_radio:SetVisible(false)
        end
    end)

    SetNuiFocus(true, true)
    TriggerServerEvent('lotusrp:charselect:requestList')
end

local function closeUI()
    if not isOpen then return end
    isOpen = false
    debug('Closing character select UI')

    stopPreview()
    SendNUIMessage({ action = 'hide' })
    SetNuiFocus(false, false)
end

local function showUI(characters)
    currentCharacters = characters
    debug('Showing UI with ' .. #characters .. ' characters')

    startPreview()
    updatePreviewForSlot(0)

    SendNUIMessage({
        action = 'show',
        characters = characters,
        config = {
            maxCharacters = Config.MaxCharacters,
            currency = Config.Currency,
            fadeInMs = Config.FadeInMs,
            locale = Config.Locale,
        }
    })
end

RegisterNetEvent('lotusrp:charselect:receiveList', function(characters)
    debug('Received character list (' .. #characters .. ' characters)')
    showUI(characters)
end)

RegisterNetEvent('lotusrp:charselect:selected', function()
    debug('Character selected - tearing down intro scene')
    closeUI()
    if GetResourceState('lotusrp_intro') == 'started' then
        exports.lotusrp_intro:TeardownScene()
    end
end)

RegisterNetEvent('lotusrp:charselect:error', function(errorMsg)
    debug('Server error: ' .. tostring(errorMsg))
    SendNUIMessage({ action = 'showError', message = errorMsg })
end)

RegisterNetEvent('lotusrp:charselect:createReady', function()
    debug('Server ready for character creation')
    closeUI()

    if GetResourceState('lotusrp_identity') == 'started' then
        TriggerEvent('lotusrp:identity:open')
    else
        SendNUIMessage({
            action = 'showError',
            message = Config.Locale.errors.identityNotReady
        })

        isOpen = true
        SetNuiFocus(true, true)
        Wait(3000)

        startPreview()
        updatePreviewForSlot(currentSlot)

        SendNUIMessage({
            action = 'show',
            characters = currentCharacters,
            config = {
                maxCharacters = Config.MaxCharacters,
                currency = Config.Currency,
                fadeInMs = Config.FadeInMs,
                locale = Config.Locale,
            }
        })
    end
end)

AddEventHandler('lotusrp:intro:finished', function()
    debug('Intro finished - opening UI')
    Wait(300)
    openUI()
end)

RegisterNUICallback('selectCharacter', function(data, cb)
    if data.citizenid then
        TriggerServerEvent('lotusrp:charselect:select', data.citizenid)
    end
    cb({ ok = true })
end)

RegisterNUICallback('createCharacter', function(data, cb)
    TriggerServerEvent('lotusrp:charselect:requestCreate')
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

RegisterCommand('lotusrp_charselect_test', function()
    if isOpen then closeUI() else openUI() end
end, false)

RegisterCommand('lotusrp_charselect_force', function()
    isOpen = false
    openUI()
end, false)

RegisterCommand('lotusrp_charselect_debug', function()
    debug('=== DEBUG ===')
    debug('isOpen=' .. tostring(isOpen))
    debug('previewActive=' .. tostring(previewActive))
    debug('previewCam=' .. tostring(previewCam))
    debug('camHeading=' .. camHeading .. ' zoom=' .. currentZoom)
    local ped = exports.lotusrp_intro and exports.lotusrp_intro:GetPreviewPed()
    if ped and DoesEntityExist(ped) then
        local c = GetEntityCoords(ped)
        debug('Preview ped at: ' .. c.x .. ', ' .. c.y .. ', ' .. c.z)
    else
        debug('No preview ped from intro')
    end
end, false)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        if isOpen then closeUI() end
        destroyPreviewCam()
    end
end)