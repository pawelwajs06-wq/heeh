LotusIntro = LotusIntro or {}
LotusIntro.Camera = {}

local cams = {}  -- list of created cameras for cleanup
local currentCam = nil
local sceneCameraHandle = nil  -- final cam (W3) handed off to charselect

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:camera] ' .. tostring(msg))
    end
end

function LotusIntro.Camera.createWaypoint(coords, fov, lookAt)
    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, coords.x, coords.y, coords.z)
    SetCamFov(cam, fov)
    PointCamAtCoord(cam, lookAt.x, lookAt.y, lookAt.z)
    table.insert(cams, cam)
    return cam
end

function LotusIntro.Camera.startCutscene()
    local wps = Config.Camera.waypoints
    local lookAt = Config.Camera.lookAt

    -- Create all 3 cams upfront
    local cam1 = LotusIntro.Camera.createWaypoint(wps[1].coords, wps[1].fov, lookAt)
    local cam2 = LotusIntro.Camera.createWaypoint(wps[2].coords, wps[2].fov, lookAt)
    local cam3 = LotusIntro.Camera.createWaypoint(wps[3].coords, wps[3].fov, lookAt)

    -- Activate W1
    SetCamActive(cam1, true)
    RenderScriptCams(true, false, 0, true, true)
    currentCam = cam1
    debug('startCutscene: cam1 active at W1')

    return cam1, cam2, cam3
end

-- Główny "drone flight" — blocking, returns when reaches W3
function LotusIntro.Camera.flyDroneSequence(skipFlag)
    local cam1, cam2, cam3 = LotusIntro.Camera.startCutscene()
    sceneCameraHandle = cam3

    -- Segment 1: W1 → W2 (Config.Camera.segmentDurations[1] = 2000ms)
    SetCamActiveWithInterp(cam2, cam1, Config.Camera.segmentDurations[1], 1, 1)
    local seg1Start = GetGameTimer()
    while GetGameTimer() - seg1Start < Config.Camera.segmentDurations[1] do
        if skipFlag and skipFlag() then
            debug('skip detected during segment 1')
            return cam3, true
        end
        Wait(0)
    end
    currentCam = cam2

    -- Segment 2: W2 → W3 (3000ms)
    SetCamActiveWithInterp(cam3, cam2, Config.Camera.segmentDurations[2], 1, 1)
    local seg2Start = GetGameTimer()
    while GetGameTimer() - seg2Start < Config.Camera.segmentDurations[2] do
        if skipFlag and skipFlag() then
            debug('skip detected during segment 2')
            return cam3, true
        end
        Wait(0)
    end
    currentCam = cam3

    debug('flyDroneSequence: reached W3')
    return cam3, false
end

-- Skip case: teleport camera to W3 instant (after fade)
function LotusIntro.Camera.teleportToFinal()
    if not sceneCameraHandle then
        local wp3 = Config.Camera.waypoints[3]
        sceneCameraHandle = LotusIntro.Camera.createWaypoint(wp3.coords, wp3.fov, Config.Camera.lookAt)
    end
    SetCamActive(sceneCameraHandle, true)
    RenderScriptCams(true, false, 0, true, true)
    currentCam = sceneCameraHandle
    debug('teleportToFinal: cam at W3')
end

function LotusIntro.Camera.getSceneCamera()
    return sceneCameraHandle
end

function LotusIntro.Camera.destroyAll()
    RenderScriptCams(false, false, 0, true, true)
    for _, cam in ipairs(cams) do
        if DoesCamExist(cam) then
            DestroyCam(cam, false)
        end
    end
    cams = {}
    currentCam = nil
    sceneCameraHandle = nil
    debug('destroyAll cameras')
end
