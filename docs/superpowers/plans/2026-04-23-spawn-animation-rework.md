# Spawn Animation Rework Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Zastąpić obecny 6-sekundowy orbit kamery na Mt. Chiliad nowym 7-sekundowym filmowym intro w Eclipse Towers MP penthouse z per-player routing bucket isolation, logo LotusRP na TV prop i zabezpieczeniami serwerowymi.

**Architecture:** Istniejący `lotusrp_spawn` resource zostaje rozbudowany in-place. Server-side (NOWY `server.lua`) zarządza routing bucketami i exportem do zdejmowania izolacji. Client-side rozbudowujemy `client.lua` o waypoint-based camera system, IPL load, TV prop z DUI texture replacement. Incremental refactor — każdy task pozostawia resource runnable, żeby dało się iterować w grze.

**Tech Stack:** FiveM (CitizenFX Lua), natywne GTA V APIs (IPL streaming, DUI/NUI, Cam system, Routing Buckets v2), qbx_core, oxmysql (nie dotykamy w tym sub-projekcie).

**Spec reference:** `docs/superpowers/specs/2026-04-23-spawn-animation-rework-design.md`

---

## File Structure

```
lotusrp_spawn/
├── fxmanifest.lua              [MODIFY: add server_script + html/tv.html]
├── config.lua                  [EXTEND: dodaje Scene/WorldState/CameraWaypoints/Tv/RoutingBucket (nie usuwa starych pól dopóki client.lua nie zostanie migrated)]
├── client.lua                  [MODIFY: nowe funkcje + swap startCinematicCamera → waypoint system w Task 6]
├── server.lua                  [CREATE: routing bucket management, watchdog, export]
└── html/
    ├── index.html              [unchanged]
    ├── script.js               [unchanged]
    ├── style.css               [unchanged]
    └── tv.html                 [CREATE: DUI content — logo + red glow]
```

## Testing Notes for FiveM

FiveM nie ma unit-test frameworka. "Test" w tym planie oznacza:
1. W server console: `refresh && restart lotusrp_spawn`
2. Dołączenie do serwera jako klient
3. Triggerowanie stanu (`/lotusrp_spawn_test`, albo join flow splash→spawn)
4. Obserwacja zachowania in-game + logów serwera/klienta
5. Sprawdzenie `/lotusrp_spawn_status`

Każdy task kończy się sekcją "Test ingame" z konkretnymi krokami i oczekiwanym rezultatem.

---

## Task 1: Server.lua + fxmanifest with routing bucket assignment

**Files:**
- Modify: `lotusrp_spawn/fxmanifest.lua`
- Create: `lotusrp_spawn/server.lua`

- [ ] **Step 1: Update fxmanifest.lua**

Replace entire contents of `lotusrp_spawn/fxmanifest.lua` with:

```lua
fx_version 'cerulean'
game 'gta5'

author 'LotusRP'
description 'LotusRP Spawn Controller - cinematic camera & player freeze'
version '2.0.0'

dependencies {
    'lotusrp_shared',
    'lotusrp_splash'
}

client_scripts {
    'config.lua',
    'client.lua'
}

server_scripts {
    'config.lua',
    'server.lua'
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/tv.html'
}
```

- [ ] **Step 2: Create server.lua with routing bucket assignment**

Create `lotusrp_spawn/server.lua`:

```lua
-- lotusrp_spawn server-side: routing bucket isolation per player
-- Every player joining the server is placed in a unique routing bucket so
-- that 200 concurrent players do not see each other during onboarding
-- (spawn intro → charselect → skin creator). Bucket is reset to 0 only
-- when another server script calls the MarkPlayerOnboardingComplete export.

local BUCKET_OFFSET = (Config.RoutingBucket and Config.RoutingBucket.offset) or 1000

local playerInOnboarding = {}

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_spawn:server] ' .. tostring(msg))
    end
end

local function bucketFor(src)
    return src + BUCKET_OFFSET
end

AddEventHandler('playerJoining', function()
    local src = source
    local bucket = bucketFor(src)

    SetPlayerRoutingBucket(src, bucket)
    SetRoutingBucketPopulationEnabled(bucket, false)
    SetRoutingBucketEntityLockdownMode(bucket, 'relaxed')

    playerInOnboarding[src] = true
    debug(('player %d -> routing bucket %d'):format(src, bucket))
end)

AddEventHandler('playerDropped', function()
    local src = source
    playerInOnboarding[src] = nil
    debug(('player %d dropped, state cleared'):format(src))
end)

exports('MarkPlayerOnboardingComplete', function(src)
    if not src or not playerInOnboarding[src] then
        debug(('MarkPlayerOnboardingComplete called for %s but not in onboarding'):format(tostring(src)))
        return false
    end

    SetPlayerRoutingBucket(src, 0)
    playerInOnboarding[src] = nil
    debug(('player %d onboarding complete, moved to bucket 0'):format(src))
    return true
end)

exports('IsPlayerInOnboarding', function(src)
    return playerInOnboarding[src] == true
end)
```

- [ ] **Step 3: Ensure Config.RoutingBucket exists (temporary stub until Task 2)**

Append to the top of `lotusrp_spawn/config.lua` (before any existing content):

```lua
Config = Config or {}
Config.RoutingBucket = Config.RoutingBucket or {
    offset = 1000,
    disableWorldPopulation = true,
}
Config.Debug = Config.Debug ~= false
```

- [ ] **Step 4: Test ingame**

1. Start FiveM server, `ensure lotusrp_spawn`
2. Join as client
3. Server console should show: `[lotusrp_spawn:server] player 1 -> routing bucket 1001`
4. From server console run: `refresh` then `restart lotusrp_spawn`
5. Log should reappear on rejoin

- [ ] **Step 5: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/fxmanifest.lua lotusrp_spawn/server.lua lotusrp_spawn/config.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "feat(spawn): add server-side routing bucket assignment per player"
```

---

## Task 2: Extend config.lua with new scene/world/camera/tv fields

**Files:**
- Modify: `lotusrp_spawn/config.lua`

Nowe pola są DODAWANE obok istniejących (`Config.Location`, `Config.Camera`, `Config.Cinematic`, `Config.Player`, `Config.PreviewPed`), bo client.lua wciąż używa starych dopóki go nie zmigrujemy w Task 6+.

- [ ] **Step 1: Append new config blocks**

Append to `lotusrp_spawn/config.lua` (after existing content):

```lua
-- ============================================================
-- v2 config (nowa scena — rework per 2026-04-23 spec)
-- Stare pola (Config.Location, Config.Camera itd.) pozostają aktywne
-- dopóki client.lua nie zostanie w pełni zmigrowany (Task 6+).
-- ============================================================

Config.Scene = {
    -- Eclipse Towers MP Penthouse. Alternatywy do przetestowania:
    -- 'apa_v_mp_h_01_a' (High-End 1 / Modern)
    -- 'apa_v_mp_h_08_a' (Eclipse Towers Apt 3 / High-End 8) — domyślny
    -- 'apa_v_mp_h_09_a' (High-End 9)
    ipl = 'apa_v_mp_h_08_a',

    -- Dokładne coords apartamentu Eclipse Apt 3 (potwierdzić po IPL load):
    apartmentOrigin = vector3(-774.0131, 342.0518, 196.6864),
    apartmentHeading = 0.0,
}

Config.WorldState = {
    timeH = 22,
    timeM = 0,
    weather = 'CLEAR',
}

-- Pose przy oknie lofta. Konkretne coords do dostrojenia in-game
-- (użyj vMenu albo LambdaMenu + /save, wklej tutaj).
Config.LoftPed = {
    coords = vector3(-774.9, 342.8, 196.69),
    heading = 180.0,
    scenario = 'WORLD_HUMAN_SMOKING',
    defaultModel = 'mp_m_freemode_01',
}

-- Waypoints kamery dla 7s animacji (spec §4):
-- phase, coords, rot (euler xyz), fov, duration_ms, easing_in, easing_out
-- easing: 0=linear, 1=ease in-out (smooth), zalecane 1,1 dla filmowego
Config.CameraWaypoints = {
    {
        phase = 'intro_wide',
        coords = vector3(-750.0, 340.0, 400.0),
        rot = vector3(-25.0, 0.0, 90.0),
        fov = 50.0,
        duration = 1500,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'approach',
        coords = vector3(-770.0, 341.0, 250.0),
        rot = vector3(-10.0, 0.0, 90.0),
        fov = 45.0,
        duration = 2000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'enter_loft',
        coords = vector3(-773.5, 341.5, 200.0),
        rot = vector3(0.0, 0.0, 90.0),
        fov = 42.0,
        duration = 1000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'orbit',
        coords = vector3(-774.8, 343.2, 197.5),
        rot = vector3(0.0, 0.0, 160.0),
        fov = 42.0,
        duration = 1500,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'settle',
        coords = vector3(-775.4, 343.5, 197.2),
        rot = vector3(-2.0, 0.0, 205.0),
        fov = 40.0,
        duration = 1000,
        easing_in = 1, easing_out = 1,
    },
}

Config.Tv = {
    model = 'prop_tv_flat_01',
    coords = vector3(-773.7, 344.0, 197.1),
    heading = 270.0,
    logoUrl = 'nui://lotusrp_spawn/html/tv.html',
    textureDict = 'lotusrp_tv_dict',
    textureName = 'lotusrp_tv_logo',
    -- Nazwa texture w modelu TV do podmiany (zweryfikuj w OpenIV
    -- jeśli nie działa — często 'Screen' lub 'tvscreen')
    targetModelTexture = 'Screen',
}

Config.CinematicV2 = {
    barHeightPercent = 8,
    fadeInMs = 800,
    fadeOutMs = 600,
    removeAtPhase = 'settle',  -- cinematic bars znikają w fazie Settle
}
```

- [ ] **Step 2: Test — config loads without syntax error**

Server console:
```
refresh
ensure lotusrp_spawn
```

Should print no syntax errors. If `Config.Scene` is not visible in `/lotusrp_spawn_status`, that's fine — we haven't wired it up yet.

- [ ] **Step 3: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/config.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "feat(spawn): extend config with v2 scene/waypoints/tv fields"
```

---

## Task 3: Client — IPL load + world state override functions

**Files:**
- Modify: `lotusrp_spawn/client.lua`

Dodaj NOWE funkcje obok istniejących (stare `setWorldState` zostaje). Nowe funkcje będą wywołane w Task 6 przy pełnym podpięciu.

- [ ] **Step 1: Add IPL loader and new world state function**

Append to `lotusrp_spawn/client.lua`:

```lua
-- ============================================================
-- v2 scene loading (per 2026-04-23 spec)
-- ============================================================

local iplLoaded = false
local sceneActive = false

local function loadSceneIpl()
    if iplLoaded then return true end

    debug('v2: loading MP DLC maps...')
    LoadMpDlcMaps()

    debug('v2: requesting IPL ' .. Config.Scene.ipl)
    RequestIpl(Config.Scene.ipl)

    local timeout = GetGameTimer() + 5000
    while not IsIplActive(Config.Scene.ipl) and GetGameTimer() < timeout do
        Wait(100)
    end

    if not IsIplActive(Config.Scene.ipl) then
        debug('v2: FAIL — IPL did not activate within 5s')
        return false
    end

    iplLoaded = true
    debug('v2: IPL active')
    return true
end

local function unloadSceneIpl()
    if not iplLoaded then return end
    RemoveIpl(Config.Scene.ipl)
    iplLoaded = false
    debug('v2: IPL removed')
end

local function applyWorldStateV2()
    NetworkOverrideClockTime(
        Config.WorldState.timeH,
        Config.WorldState.timeM,
        0
    )
    ClearOverrideWeather()
    ClearWeatherTypePersist()
    SetWeatherTypeNowPersist(Config.WorldState.weather)
    SetWeatherTypeNow(Config.WorldState.weather)
    debug('v2: world state applied (time ' .. Config.WorldState.timeH .. ':00, weather ' .. Config.WorldState.weather .. ')')
end
```

- [ ] **Step 2: Add test command that triggers v2 scene load only**

Append to same file:

```lua
RegisterCommand('lotusrp_spawn_v2_scene_test', function()
    debug('v2 scene test: loading IPL + world state')
    if loadSceneIpl() then
        applyWorldStateV2()
        local pos = Config.Scene.apartmentOrigin
        SetEntityCoords(PlayerPedId(), pos.x, pos.y, pos.z, false, false, false, false)
        debug('v2 scene test: teleported to apartment origin')
    end
end, false)
```

- [ ] **Step 3: Test ingame**

1. `restart lotusrp_spawn`
2. In game: `/lotusrp_spawn_v2_scene_test`
3. Expected: console shows `v2: IPL active`, world becomes night, you teleport into apartment interior
4. Walk around — should be inside penthouse
5. If walls look "broken" / you see outside through the floor: IPL didn't load all pieces. Try a different IPL from the Config.Scene comment list.

- [ ] **Step 4: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/client.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "feat(spawn): add v2 IPL loader and world state override"
```

---

## Task 4: Client — position player ped at window + pose

**Files:**
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Add player positioning function**

Append to `lotusrp_spawn/client.lua`:

```lua
local function positionPlayerAtWindow()
    local ped = PlayerPedId()
    local pos = Config.LoftPed.coords

    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    local attempts = 0
    while not HasCollisionLoadedAroundEntity(ped) and attempts < 50 do
        Wait(100)
        attempts = attempts + 1
    end

    SetEntityCoords(ped, pos.x, pos.y, pos.z, false, false, false, false)
    SetEntityHeading(ped, Config.LoftPed.heading)

    if Config.Player.frozen     then FreezeEntityPosition(ped, true) end
    if Config.Player.invincible then SetEntityInvincible(ped, true) end
    if Config.Player.noCollision then SetEntityCollision(ped, false, false) end
    if Config.Player.invisible  then setPlayerInvisible(ped, true) end
    NetworkSetEntityInvisibleToNetwork(ped, true)

    ClearPedTasks(ped)
    Wait(200)
    TaskStartScenarioInPlace(ped, Config.LoftPed.scenario, 0, true)

    debug('v2: player positioned at window with scenario ' .. Config.LoftPed.scenario)
end
```

- [ ] **Step 2: Extend test command from Task 3**

Find in `lotusrp_spawn/client.lua`:

```lua
RegisterCommand('lotusrp_spawn_v2_scene_test', function()
    debug('v2 scene test: loading IPL + world state')
    if loadSceneIpl() then
        applyWorldStateV2()
        local pos = Config.Scene.apartmentOrigin
        SetEntityCoords(PlayerPedId(), pos.x, pos.y, pos.z, false, false, false, false)
        debug('v2 scene test: teleported to apartment origin')
    end
end, false)
```

Replace with:

```lua
RegisterCommand('lotusrp_spawn_v2_scene_test', function()
    debug('v2 scene test: loading IPL + world state + player pose')
    if loadSceneIpl() then
        applyWorldStateV2()
        Wait(500)
        positionPlayerAtWindow()
        debug('v2 scene test: complete')
    end
end, false)
```

- [ ] **Step 3: Test ingame**

1. `restart lotusrp_spawn`
2. `/lotusrp_spawn_v2_scene_test`
3. Expected: teleport do apartamentu, postać staje przy oknie, zaczyna scenariusz (palenie). Powinieneś widzieć peda przy szklanej ścianie patrzącego na miasto.
4. Jeśli pozycja nie wygląda dobrze (wystaje przez ścianę, stoi tyłem do okna, itp.) — otwórz `Config.LoftPed.coords` + `heading` i dostosuj (użyj F8 + menu koordynat, spisz wartości).

- [ ] **Step 4: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/client.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "feat(spawn): add v2 player positioning at loft window"
```

---

## Task 5: TV prop + DUI logo texture replacement

**Files:**
- Create: `lotusrp_spawn/html/tv.html`
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Create html/tv.html**

Create `lotusrp_spawn/html/tv.html`:

```html
<!DOCTYPE html>
<html>
<head>
<style>
*{margin:0;padding:0;box-sizing:border-box;}
html,body{
  width:100vw;height:100vh;overflow:hidden;
  background:#11070B;
  display:flex;align-items:center;justify-content:center;
}
.logo-wrap{
  width:60%;height:60%;
  display:flex;align-items:center;justify-content:center;
}
.logo{
  max-width:100%;max-height:100%;
  object-fit:contain;
  filter:
    drop-shadow(0 0 30px rgba(255,64,88,0.80))
    drop-shadow(0 0 70px rgba(255,64,88,0.45))
    drop-shadow(0 0 120px rgba(255,64,88,0.20));
  animation:logoPulse 3s ease-in-out infinite;
}
@keyframes logoPulse{
  0%,100%{
    filter:
      drop-shadow(0 0 25px rgba(255,64,88,0.60))
      drop-shadow(0 0 60px rgba(255,64,88,0.28))
      drop-shadow(0 0 110px rgba(255,64,88,0.12));
  }
  50%{
    filter:
      drop-shadow(0 0 40px rgba(255,64,88,0.85))
      drop-shadow(0 0 90px rgba(255,64,88,0.45))
      drop-shadow(0 0 150px rgba(255,64,88,0.20));
  }
}
</style>
</head>
<body>
<div class="logo-wrap">
  <img class="logo" src="https://cfx-nui-lotusrp_splash/html/assets/logo.gif" alt="LotusRP"
       onerror="this.onerror=null;this.src='https://cfx-nui-lotusrp_charselect/html/assets/logo.svg'">
</div>
</body>
</html>
```

- [ ] **Step 2: Add TV spawn + DUI functions in client.lua**

Append to `lotusrp_spawn/client.lua`:

```lua
local tvProp = nil
local tvDui = nil
local tvTxd = nil

local function spawnTvWithLogo()
    -- Spawn TV prop
    local modelHash = loadModelAsync(Config.Tv.model)
    if not modelHash then
        debug('v2: FAIL — could not load TV model ' .. Config.Tv.model)
        return false
    end

    local p = Config.Tv.coords
    tvProp = CreateObject(modelHash, p.x, p.y, p.z, false, true, false)
    SetEntityHeading(tvProp, Config.Tv.heading)
    FreezeEntityPosition(tvProp, true)
    SetModelAsNoLongerNeeded(modelHash)
    debug('v2: TV prop spawned')

    -- Create DUI
    tvDui = CreateDui(Config.Tv.logoUrl, 1920, 1080)
    if not tvDui then
        debug('v2: FAIL — CreateDui returned nil')
        return false
    end

    -- Create runtime txd + texture from DUI
    tvTxd = CreateRuntimeTxd(Config.Tv.textureDict)
    local duiHandle = GetDuiHandle(tvDui)
    CreateRuntimeTextureFromDuiHandle(tvTxd, Config.Tv.textureName, duiHandle)

    -- Replace TV screen texture
    AddReplaceTexture(
        Config.Tv.model,
        Config.Tv.targetModelTexture,
        Config.Tv.textureDict,
        Config.Tv.textureName
    )

    debug('v2: TV logo DUI attached')
    return true
end

local function destroyTv()
    if tvProp and DoesEntityExist(tvProp) then
        RemoveReplaceTexture(Config.Tv.model, Config.Tv.targetModelTexture)
        DeleteEntity(tvProp)
    end
    tvProp = nil

    if tvDui then
        DestroyDui(tvDui)
        tvDui = nil
    end
    -- tvTxd nie ma explicit destroy — GCowane przez game
    tvTxd = nil
    debug('v2: TV destroyed')
end
```

- [ ] **Step 3: Extend v2 test command**

Find and replace the v2 test command in `lotusrp_spawn/client.lua`:

```lua
RegisterCommand('lotusrp_spawn_v2_scene_test', function()
    debug('v2 scene test: full scene (IPL + world + player + TV)')
    if loadSceneIpl() then
        applyWorldStateV2()
        Wait(500)
        positionPlayerAtWindow()
        Wait(300)
        spawnTvWithLogo()
        debug('v2 scene test: complete')
    end
end, false)

RegisterCommand('lotusrp_spawn_v2_scene_cleanup', function()
    destroyTv()
    unloadSceneIpl()
    local ped = PlayerPedId()
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    SetEntityCollision(ped, true, true)
    setPlayerInvisible(ped, false)
    NetworkSetEntityInvisibleToNetwork(ped, false)
    ClearPedTasks(ped)
    debug('v2 scene test: cleaned up')
end, false)
```

- [ ] **Step 4: Test ingame**

1. `restart lotusrp_spawn`
2. `/lotusrp_spawn_v2_scene_test`
3. Expected: scena jak w Task 4 + TV prop spawnuje się w Config.Tv.coords z logo LotusRP z czerwonym glow
4. Jeśli ekran TV jest czarny / pokazuje standardową teksturę: nazwa `targetModelTexture` jest zła. Otwórz OpenIV, znajdź model `prop_tv_flat_01` w `platform:/models/cdimages/props.rpf/`, zobacz texture dict names. Typowe: `Screen`, `tvscreen`, `monitor`. Poprawić w `Config.Tv.targetModelTexture`.
5. Jeśli TV prop jest w złym miejscu: dostosuj `Config.Tv.coords` i `heading`
6. `/lotusrp_spawn_v2_scene_cleanup` — powinno odrestartować do normalnej pozycji / teksturów

- [ ] **Step 5: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/html/tv.html lotusrp_spawn/client.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "feat(spawn): add TV prop with DUI logo texture replacement"
```

---

## Task 6: Waypoint-based camera system — replaces startCinematicCamera

**Files:**
- Modify: `lotusrp_spawn/client.lua`

To jest duża zmiana — zastępujemy istniejący `startCinematicCamera` nowym systemem waypointów. Stary orbit kod usuwamy.

- [ ] **Step 1: Add waypoint camera system**

Append to `lotusrp_spawn/client.lua`:

```lua
-- ============================================================
-- v2 waypoint camera system (per 2026-04-23 spec §4)
-- ============================================================

local v2Cam = nil
local v2CamActive = false
local v2CurrentPhase = nil

local function createCamFromWaypoint(wp)
    return CreateCamWithParams(
        'DEFAULT_SCRIPTED_CAMERA',
        wp.coords.x, wp.coords.y, wp.coords.z,
        wp.rot.x, wp.rot.y, wp.rot.z,
        wp.fov,
        false, 0
    )
end

local function runWaypointSequence(onPhaseEnter)
    local waypoints = Config.CameraWaypoints
    if #waypoints == 0 then
        debug('v2: no waypoints configured')
        return
    end

    v2Cam = createCamFromWaypoint(waypoints[1])
    SetCamActive(v2Cam, true)
    RenderScriptCams(true, false, 0, true, true)
    v2CurrentPhase = waypoints[1].phase
    if onPhaseEnter then onPhaseEnter(v2CurrentPhase) end

    for i = 2, #waypoints do
        if not v2CamActive then break end
        local wp = waypoints[i]
        local nextCam = createCamFromWaypoint(wp)

        SetCamActiveWithInterp(nextCam, v2Cam, wp.duration, wp.easing_in, wp.easing_out)

        local sleepTime = wp.duration
        local waited = 0
        while waited < sleepTime and v2CamActive do
            Wait(50)
            waited = waited + 50
        end

        DestroyCam(v2Cam, false)
        v2Cam = nextCam
        v2CurrentPhase = wp.phase
        if onPhaseEnter then onPhaseEnter(v2CurrentPhase) end
    end

    debug('v2: waypoint sequence complete, final phase = ' .. tostring(v2CurrentPhase))
end

local function startV2Camera(onPhaseEnter)
    if v2CamActive then return end
    v2CamActive = true
    CreateThread(function()
        runWaypointSequence(onPhaseEnter)
    end)
end

local function stopV2Camera()
    v2CamActive = false
    Wait(50)
    if v2Cam and DoesCamExist(v2Cam) then
        RenderScriptCams(false, false, 0, true, true)
        DestroyCam(v2Cam, false)
        v2Cam = nil
    end
    v2CurrentPhase = nil
    debug('v2: camera stopped')
end
```

- [ ] **Step 2: Add v2 full sequence function that uses waypoints**

Append to `lotusrp_spawn/client.lua`:

```lua
local function startV2SpawnSequence()
    debug('v2: starting full spawn sequence')
    sceneActive = true

    if not loadSceneIpl() then
        debug('v2: IPL load failed, aborting — falling back to v1')
        return
    end

    applyWorldStateV2()
    Wait(300)
    positionPlayerAtWindow()
    Wait(300)
    spawnTvWithLogo()
    Wait(200)

    showCinematicBars()

    startV2Camera(function(phase)
        debug('v2 phase: ' .. phase)
        if phase == Config.CinematicV2.removeAtPhase then
            hideCinematicBars()
        end
    end)

    CreateThread(function()
        while v2CamActive do
            DisableAllControlActions(0)
            DisableAllControlActions(1)
            DisableAllControlActions(2)
            Wait(0)
        end
    end)

    CreateThread(function()
        local total = 0
        for _, wp in ipairs(Config.CameraWaypoints) do
            total = total + wp.duration
        end
        Wait(total + 200)
        TriggerEvent('lotusrp:spawn:introFinished')
        TriggerEvent('lotusrp:spawn:ready')
        spawnReady = true
        introFinished = true
        debug('v2: intro finished + ready event fired')
    end)
end

local function endV2SpawnSequence()
    debug('v2: ending sequence')
    sceneActive = false

    hideCinematicBars()
    stopV2Camera()
    destroyTv()

    local ped = PlayerPedId()
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    SetEntityCollision(ped, true, true)
    setPlayerInvisible(ped, false)
    NetworkSetEntityInvisibleToNetwork(ped, false)
    ClearPedTasks(ped)

    spawnReady = false
    introFinished = false
    handedOff = false
    TriggerEvent('lotusrp:spawn:ended')
end
```

- [ ] **Step 3: Swap event handler from v1 to v2**

Find this in `lotusrp_spawn/client.lua`:

```lua
AddEventHandler('lotusrp:splash:finished', function()
    debug('Splash finished, starting spawn sequence')
    startSpawnSequence()
end)
```

Replace with:

```lua
AddEventHandler('lotusrp:splash:finished', function()
    debug('Splash finished, starting V2 spawn sequence')
    startV2SpawnSequence()
end)
```

Also find:

```lua
RegisterCommand('lotusrp_spawn_test', function()
    if cinematicActive then
        endSpawnSequence()
    else
        startSpawnSequence()
    end
end, false)
```

Replace with:

```lua
RegisterCommand('lotusrp_spawn_test', function()
    if sceneActive then
        endV2SpawnSequence()
    else
        startV2SpawnSequence()
    end
end, false)
```

And:

```lua
RegisterCommand('lotusrp_spawn_end', function()
    endSpawnSequence()
end, false)
```

Replace with:

```lua
RegisterCommand('lotusrp_spawn_end', function()
    endV2SpawnSequence()
end, false)
```

- [ ] **Step 4: Update HandOffCamera export to use v2 cam**

Find:

```lua
exports('HandOffCamera', function()
    debug('Camera handed off to another resource')
    handedOff = true
    return cinematicCam
end)
```

Replace with:

```lua
exports('HandOffCamera', function()
    debug('Camera handed off to another resource')
    handedOff = true
    return v2Cam  -- charselect będzie interpolować od tej kamery
end)

exports('GetCinematicCamera', function()
    return v2Cam
end)
```

(the old `exports('GetCinematicCamera', ...)` returning `cinematicCam` must also be deleted — search and remove.)

- [ ] **Step 5: Update onResourceStop**

Find:

```lua
AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        if cinematicActive then endSpawnSequence() end
        destroyPreviewPed()
    end
end)
```

Replace with:

```lua
AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        if sceneActive then endV2SpawnSequence() end
        destroyPreviewPed()
        destroyTv()
        unloadSceneIpl()
    end
end)
```

- [ ] **Step 6: Test ingame**

1. `restart lotusrp_spawn`
2. Dołącz do serwera (normalny join flow): powinien być splash → czarne tło → v2 animacja → finalny kadr po 7 s
3. Jeśli kamera przeskakuje między waypointami zamiast smooth interpolacji: sprawdź czy `easing_in / easing_out` są `1, 1` — nie `0, 0`
4. Jeśli pozycje waypointów wyglądają źle (kamera w ścianie, za daleko): dostosuj coords/rot w `Config.CameraWaypoints` iteracyjnie, używając `/lotusrp_spawn_test` do replay'a
5. `/lotusrp_spawn_status` powinno pokazywać v2 state (faza, sceneActive)

- [ ] **Step 7: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/client.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "feat(spawn): replace cinematic orbit with v2 waypoint sequence"
```

---

## Task 7: Remove dead v1 code + update debug commands

**Files:**
- Modify: `lotusrp_spawn/client.lua`
- Modify: `lotusrp_spawn/config.lua`

Po pełnej weryfikacji że v2 działa, usuwamy stary orbit camera kod + stare pola config.

- [ ] **Step 1: Remove v1 functions from client.lua**

Usuń z `lotusrp_spawn/client.lua` następujące funkcje / zmienne (nie są już używane):

- zmienne `cinematicCam` (zastąpiona `v2Cam`), `cinematicActive` (zastąpiona `sceneActive`)
- function `startCinematicCamera`
- function `stopCinematicCamera`
- function `setWorldState` (stary, zastąpiony `applyWorldStateV2`)
- function `prepPlayer` (stary, zastąpiony `positionPlayerAtWindow`)
- function `startSpawnSequence` (stary)
- function `endSpawnSequence` (stary)
- function `disableControlsLoop` (inline'owana teraz w `startV2SpawnSequence`)

**Zachowaj (te wciąż są używane):**
- zmienne `handedOff`, `spawnReady`, `introFinished` — używane przez `HandOffCamera` export i status command
- `destroyPreviewPed`, `spawnPreviewPed`, `dressPedDefault`, `loadModelAsync`, `setPlayerInvisible`, `UpdatePreviewPedAppearance` — używane przez charselect przez exports

- [ ] **Step 2: Remove v1 fields from config.lua**

Usuń z `lotusrp_spawn/config.lua`:
- `Config.Location` block
- `Config.Camera` block
- `Config.Cinematic` block (zostaje `Config.CinematicV2`)

Zachowaj: `Config.Scene`, `Config.WorldState`, `Config.LoftPed`, `Config.CameraWaypoints`, `Config.Tv`, `Config.CinematicV2`, `Config.Player`, `Config.PreviewPed`, `Config.RoutingBucket`, `Config.Debug`.

- [ ] **Step 3: Update /lotusrp_spawn_status command**

Find in `lotusrp_spawn/client.lua`:

```lua
RegisterCommand('lotusrp_spawn_status', function()
    debug('cinematicActive=' .. tostring(cinematicActive))
    ...
```

Replace with:

```lua
RegisterCommand('lotusrp_spawn_status', function()
    debug('=== V2 SPAWN STATUS ===')
    debug('sceneActive=' .. tostring(sceneActive))
    debug('v2CamActive=' .. tostring(v2CamActive))
    debug('v2CurrentPhase=' .. tostring(v2CurrentPhase))
    debug('iplLoaded=' .. tostring(iplLoaded))
    debug('spawnReady=' .. tostring(spawnReady))
    debug('introFinished=' .. tostring(introFinished))
    debug('handedOff=' .. tostring(handedOff))
    debug('tvProp=' .. tostring(tvProp))
    debug('previewPed=' .. tostring(previewPed))
    if previewPed and DoesEntityExist(previewPed) then
        local c = GetEntityCoords(previewPed)
        debug('Preview ped at: ' .. c.x .. ', ' .. c.y .. ', ' .. c.z)
    end
end, false)
```

- [ ] **Step 4: Test ingame**

1. `restart lotusrp_spawn`
2. Dołącz do serwera
3. Expected: taki sam flow jak Task 6, ale bez dead code warnings
4. `/lotusrp_spawn_status` pokazuje tylko v2 pola

- [ ] **Step 5: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/client.lua lotusrp_spawn/config.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "refactor(spawn): remove v1 cinematic orbit code and stale config"
```

---

## Task 8: Server — anti-teleport watchdog thread

**Files:**
- Modify: `lotusrp_spawn/server.lua`

- [ ] **Step 1: Add watchdog to server.lua**

Append to `lotusrp_spawn/server.lua`:

```lua
-- ============================================================
-- Anti-teleport watchdog (per 2026-04-23 spec §13)
-- Every 5s, for each player in onboarding, verify their ped is near
-- the apartment origin. If >50m away they've either been injected by
-- a client-side teleport cheat or have glitched. Reset them.
-- ============================================================

local WATCHDOG_INTERVAL_MS = 5000
local MAX_DRIFT_M          = 50.0

local function apartmentOrigin()
    return Config.Scene and Config.Scene.apartmentOrigin
        or vector3(0.0, 0.0, 0.0)
end

CreateThread(function()
    while true do
        Wait(WATCHDOG_INTERVAL_MS)

        for src, _ in pairs(playerInOnboarding) do
            local ped = GetPlayerPed(src)
            if ped and ped ~= 0 then
                local coords = GetEntityCoords(ped)
                local origin = apartmentOrigin()
                local dist = #(coords - origin)

                if dist > MAX_DRIFT_M then
                    debug(('[watchdog] player %d drifted %.1fm from origin — resetting position'):format(src, dist))
                    SetEntityCoords(
                        ped,
                        origin.x, origin.y, origin.z,
                        false, false, false, false
                    )
                end
            end
        end
    end
end)
```

- [ ] **Step 2: Test ingame**

1. `restart lotusrp_spawn`
2. Dołącz jako gracz, poczekaj na zakończenie animacji
3. Normalnie gracz jest w lofcie → dist ~ 0, no log
4. Test cheatera: użyj komendy `/tp` z admin menu (np. vMenu) żeby teleportować się daleko
5. W ciągu 5 sekund server console powinien wypisać `[watchdog] player X drifted ...` i teleportować Cię z powrotem

- [ ] **Step 3: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/server.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "feat(spawn): add anti-teleport watchdog on server"
```

---

## Task 9: Test multi-player isolation with 2 clients

**Files:**
- None (manual verification)

- [ ] **Step 1: Prepare test environment**

1. Uruchom lokalny FiveM server z resource'ami LotusRP
2. Uruchom **dwa oddzielne FiveM clients** (zainstaluj drugi przez FiveM CMD `fivem.exe -pure_1`) — gracz A i gracz B
3. Upewnij się, że `lotusrp_spawn` + `lotusrp_splash` są ensure'd

- [ ] **Step 2: Test procedure**

1. Gracz A dołącza → widzi splash → v2 animację → kończy w lofcie przy oknie. Nie widzi nikogo innego.
2. W ciągu następnych 5 sekund gracz B dołącza → widzi własnego peda przy tym samym oknie. **NIE** widzi gracza A.
3. `/lotusrp_spawn_status` na obu klientach — każdy pokazuje jednego `previewPed` (tylko swojego)
4. Serwer console pokazuje bucket assignment:
   ```
   [lotusrp_spawn:server] player 1 -> routing bucket 1001
   [lotusrp_spawn:server] player 2 -> routing bucket 1002
   ```
5. Po zakończeniu sekwencji, `lotusrp_charselect` przejmie kamerę (wywołuje `HandOffCamera()`) — gracz A wciąż nie widzi gracza B
6. Gracz A wybiera postać → charselect woła `exports.lotusrp_spawn:MarkPlayerOnboardingComplete(src)` (to będzie dodane w kolejnym sub-projekcie charselect; dla tego testu symulujemy manualnym server command — zobacz Step 3)

- [ ] **Step 3: Add server-side test command**

Append to `lotusrp_spawn/server.lua`:

```lua
RegisterCommand('lotusrp_spawn_debug_complete', function(source, args)
    local target = tonumber(args[1]) or source
    if target == 0 then
        print('[lotusrp_spawn:server] debug_complete needs a player id arg or in-game source')
        return
    end
    local ok = exports.lotusrp_spawn:MarkPlayerOnboardingComplete(target)
    print(('[lotusrp_spawn:server] debug_complete for %d -> %s'):format(target, tostring(ok)))
end, true)
```

(`true` means admin-only by default, adjust `ace_perm` if needed).

- [ ] **Step 4: Test command from console**

W server console:
```
lotusrp_spawn_debug_complete 1
```
Expected: gracz 1 wychodzi z izolowanego bucket do 0, zaczyna widzieć gracza 2 (jeśli ten nie jest jeszcze w trakcie animacji / zakończył swoją).

- [ ] **Step 5: Update SUCCESS CRITERIA verification document**

Append to `docs/superpowers/specs/2026-04-23-spawn-animation-rework-design.md` nothing — success criteria tam już są. Tylko zaznacz checkboxy w spec §15 po weryfikacji.

- [ ] **Step 6: Commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add lotusrp_spawn/server.lua
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "feat(spawn): add admin debug command for forcing onboarding complete"
```

---

## Task 10: Final integration sanity check + docs update

**Files:**
- Modify: `docs/superpowers/specs/2026-04-23-spawn-animation-rework-design.md` (check off success criteria)

- [ ] **Step 1: Run full verification checklist from spec §15**

In `docs/superpowers/specs/2026-04-23-spawn-animation-rework-design.md` section 15, for each item:

- [ ] Nowy gracz joinujący: splash → czarny → 7s animacja w Eclipse Towers → kadr z postacią prawa 2/3 + okno lewa 1/3 + TV logo
- [ ] 2+ graczy testujących: nie widzą siebie (Task 9 procedure)
- [ ] `lotusrp_charselect` przejmuje kamerę bez cięć (sprawdź `HandOffCamera()` return `v2Cam`)
- [ ] Debug commands (`/lotusrp_spawn_test`, `/lotusrp_spawn_status`) działają
- [ ] Brak orphan entities po `stop lotusrp_spawn` lub disconnect (sprawdź w OneSync state viewer / in-game walk around)
- [ ] 60 FPS stabilne (monitoruj w-game `resmon` — `lotusrp_spawn` powinno być < 0.5ms per tick)

Po weryfikacji każdego punktu, zmień `[ ]` na `[x]` w pliku spec + commit.

- [ ] **Step 2: Update MEMORY.md if needed**

Jeśli masz persistent memory — notuj wybrany IPL / pozycje waypointów jako reference (nie wymagane, opcjonalne).

- [ ] **Step 3: Final commit**

```bash
git -C "C:/Users/gamer/Desktop/[lotusrp]" add docs/superpowers/specs/2026-04-23-spawn-animation-rework-design.md
git -C "C:/Users/gamer/Desktop/[lotusrp]" commit -m "docs(spawn): check off success criteria after full verification"
```

---

## Summary

Po wykonaniu wszystkich 10 tasków:
- `lotusrp_spawn` v2.0 używa Eclipse Towers MP penthouse jako scenerii
- Animacja kamery jest waypoint-based, 5 faz, 7s total
- TV z logo LotusRP świeci przez DUI texture replacement
- Wszyscy gracze są izolowani przez routing buckets (200+ scalable)
- Server watchdog wykrywa teleport cheaty
- Export `MarkPlayerOnboardingComplete` jest gotowy do wywołania przez charselect/skin creator w kolejnych sub-projektach

## Known Follow-ups (NIE w scope tego planu)

Te rzeczy zostają na kolejne cykle brainstorm → spec → plan:
- `lotusrp_charselect`: update `HandOffCamera` integration + wywołanie `MarkPlayerOnboardingComplete` po finalnym wyborze
- `lotusrp_skincreator` (NOWY): użyje tej samej sceny loftu + routing bucket
- `lotusrp_identity` (NOWY): imię/nazwisko/data urodzenia/płeć
- `lotusrp_faction` (NOWY): CRIME/CYWIL/PD wybór + DB persistence
