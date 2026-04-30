-- =====================================================================
-- lotus-skin / client/camera.lua
-- Kamera dla skin creatora: orbit (LMB) / vertical (RMB) / zoom (scroll).
-- Wszystkie ruchy sterowane przez NUI fetchami → te eksporty.
-- =====================================================================

local cam        = nil
local pedCoords  = nil  -- punkt który kamera obserwuje (środek peda, pas wzwyż)
local heading    = 0.0  -- aktualny kąt orbity wokół peda
local distance   = 1.6  -- aktualny dystans (zoom)
local height     = 0.5  -- aktualna wysokość kamery względem peda

local MIN_DIST   = 0.8
local MAX_DIST   = 3.0
local ZOOM_STEP  = 0.12
local MIN_HEIGHT = -0.4   -- relative to ped center (kolana)
local MAX_HEIGHT = 1.4    -- (czubek głowy)
local HEIGHT_STEP= 0.06
local ROT_STEP   = 4.0    -- stopnie per LMB drag tick

local function recompute()
    if not cam then return end
    local ped = cache.ped
    if not ped or ped == 0 then return end
    pedCoords = GetEntityCoords(ped)
    local rad = math.rad(heading)
    local cx = pedCoords.x + math.sin(rad) * distance
    local cy = pedCoords.y + math.cos(rad) * distance
    local cz = pedCoords.z + height
    SetCamCoord(cam, cx, cy, cz)
    PointCamAtCoord(cam, pedCoords.x, pedCoords.y, pedCoords.z + 0.2)
end

local function CreateCreatorCam()
    if cam then return cam end
    local ped = cache.ped
    pedCoords = GetEntityCoords(ped)
    heading   = (GetEntityHeading(ped) + 180.0) % 360
    distance  = 1.6
    height    = 0.5

    cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamFov(cam, 45.0)
    SetCamActive(cam, true)
    RenderScriptCams(true, true, 500, true, true)

    recompute()
    return cam
end

local function DestroyCreatorCam()
    if not cam then return end
    SetCamActive(cam, false)
    RenderScriptCams(false, true, 500, true, true)
    DestroyCam(cam, false)
    cam = nil
end

local function Orbit(direction)
    if not cam then return end
    if direction == 'left'  then heading = (heading - ROT_STEP) % 360 end
    if direction == 'right' then heading = (heading + ROT_STEP) % 360 end
    recompute()
end

local function Vertical(direction)
    if not cam then return end
    if direction == 'up'   then height = math.min(MAX_HEIGHT, height + HEIGHT_STEP) end
    if direction == 'down' then height = math.max(MIN_HEIGHT, height - HEIGHT_STEP) end
    recompute()
end

local function Zoom(direction)
    if not cam then return end
    -- direction: -1 = bliżej, +1 = dalej (matching scroll deltaY sign)
    if direction < 0 then distance = math.max(MIN_DIST, distance - ZOOM_STEP) end
    if direction > 0 then distance = math.min(MAX_DIST, distance + ZOOM_STEP) end
    recompute()
end

LotusSkinCamera = {
    Create  = CreateCreatorCam,
    Destroy = DestroyCreatorCam,
    Orbit   = Orbit,
    Vertical= Vertical,
    Zoom    = Zoom,
}
