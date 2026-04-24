# Spawn Animation Rework Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Przebudować onboarding pipeline (loadingscreen → splash → cinematic scene na tarasie Vinewood Hills → charselect) żeby był płynny (zero "Michael before splash"), bezpieczny przed cheaterami (soft state machine + character ownership), i działał stabilnie pod 200+ graczy (routing bucket isolation, zoptymalizowane pre-stream).

**Architecture:** 4 resources FiveM Lua współpracują przez server-authoritative state machine. `lotusrp_spawn/server.lua` jest hostem stanu onboardingu — triggeruje kolejne fazy (splash → scene → charselect), waliduje ACK events z klienta (soft ignore, tylko flood detection = kick). Scena na Vinewood Hills rooftop: player niewidoczny off-map, osobny "actor ped" attached do istniejącego leżaka (lookup via `GetClosestObjectOfType` + fallback na CreateObject), 2 NPC freemode bikini na bocznych leżakach, cinematic kamera 7.2s z poprawionym pitch. Charselect dzieli scenę — interpoluje kamerę do close-up na actor pedzie, hot-swap wyglądu przy zmianie slota.

**Tech Stack:** Lua (FiveM CFX), HTML/CSS/JS (NUI), qbx_core (player data), oxmysql (DB), illenium-appearance (skin apply).

---

## File Structure

Każdy plik ma jedną odpowiedzialność. Pliki zmieniane w tym planie:

**`lotusrp_splash/client.lua`** — Blackout guard od pierwszego client frame (fix "Michael before splash"), listener na server event `lotusrp:onboard:showSplash`, fire `lotusrp:onboard:splashDone` ACK.

**`lotusrp_spawn/config.lua`** — Pełna restrukturyzacja: `Config.Loungers`, `Config.AppearancePresets`, `Config.OnboardingTimings`, `Config.OnboardingFlood`, zaktualizowane `CameraWaypoints` z poprawionym pitch, wycięcie `Config.Scene.ipl` (setting na `nil`).

**`lotusrp_spawn/client.lua`** — Scene lifecycle: player off-map + actor ped + 2 NPC z attach pattern (lookup leżaka + `WORLD_HUMAN_SUNBATHE_BACK`), listener na server events (`startScene`, `openCharselect`), usunięcie duplikatów debug komend, dodanie exports (`DebugStartScene`/`End`/`SaveCinematicCam`/`TeleportToScene`), client-side restart recovery.

**`lotusrp_spawn/server.lua`** — State machine per player (`CONNECTING`→`LOADING`→`SPLASH`→`SCENE`→`CHARSELECT`→`SPAWNED`), server-triggered client events, min dwell time gates, flood detection.

**`lotusrp_charselect/config.lua`** — `Config.Studio` zmieniony na coord actor peda na tarasie (usunięcie Zancudo studio).

**`lotusrp_charselect/client.lua`** — Handoff kamery interpoluje z "settle" do close-up na actor peda; hot-swap wyglądu przy zmianie slota (już wywołuje `UpdatePreviewPedAppearance`, zostaje).

**`lotusrp_charselect/server.lua`** — Upgrade ownership check z soft error na `DropPlayer` (anti-cheat); trigger `lotusrp:onboard:characterSelected` po udanej selekcji.

**`lotusrp_devtools/client.lua`** — Nowe komendy: `/lotus_lounger` (ray trace dla identyfikacji modelu leżaka), `/lotus_scene_start/end/cam/tp` (wrappery nad exports z `lotusrp_spawn`).

---

## Faza 1 — Devtools Foundation

### Task 1: Dodać `/lotus_lounger` ray trace command w devtools

**Files:**
- Modify: `lotusrp_devtools/client.lua`

- [ ] **Step 1: Zainspektuj obecny stan pliku**

Sprawdź że `/lotus_pos`, `/lotus_cam`, `/lotus_int`, `/lotus_scan` są tam i działają jako reference. Plik kończy się na linii `print('[lotusrp_devtools] loaded — commands: /lotus_pos /lotus_cam /lotus_int /lotus_scan')`.

- [ ] **Step 2: Dodaj komendę przed linią `print('[lotusrp_devtools] loaded')`**

```lua
-- Ray trace z gameplay cam → model hash obiektu pod celownikiem.
-- Użyj żeby zidentyfikować dokładny model leżaka na tarasie (do wklejenia
-- do Config.Loungers.model w lotusrp_spawn). Zasięg 50m.
RegisterCommand('lotus_lounger', function()
    local camCoord = GetGameplayCamCoord()
    local camRot = GetGameplayCamRot(2)
    local pitch = math.rad(camRot.x)
    local yaw = math.rad(camRot.z)
    local dx = -math.sin(yaw) * math.cos(pitch)
    local dy = math.cos(yaw) * math.cos(pitch)
    local dz = math.sin(pitch)
    local endCoord = vector3(
        camCoord.x + dx * 50.0,
        camCoord.y + dy * 50.0,
        camCoord.z + dz * 50.0
    )

    local ray = StartShapeTestRay(
        camCoord.x, camCoord.y, camCoord.z,
        endCoord.x, endCoord.y, endCoord.z,
        16, 0, 0  -- flag 16 = objects
    )
    local _, hit, endPos, _, entity = GetShapeTestResult(ray)

    if hit == 0 or entity == 0 then
        out('lounger', 'nie trafiono zadnego obiektu (zasieg 50m)')
        return
    end

    local model = GetEntityModel(entity)
    local entityCoord = GetEntityCoords(entity)
    local heading = GetEntityHeading(entity)
    out('lounger', ('model=%d, coords=(%.4f, %.4f, %.4f), heading=%.2f'):format(
        model, entityCoord.x, entityCoord.y, entityCoord.z, heading
    ))
    out('lounger', ('dist hit=%.2fm, net=%s'):format(
        #(endPos - camCoord),
        tostring(NetworkGetEntityIsNetworked(entity))
    ))
end, false)
```

- [ ] **Step 3: Zaktualizuj print na końcu pliku**

```lua
print('[lotusrp_devtools] loaded — commands: /lotus_pos /lotus_cam /lotus_int /lotus_scan /lotus_lounger')
```

- [ ] **Step 4: Verify w grze**

Uruchom FiveM, `ensure lotusrp_devtools`, wejdź w noclip, celuj na jakikolwiek prop (np. ławka), wpisz `/lotus_lounger`. Expected: F8 console pokazuje `[lotusrp_devtools lounger] model=<hash>, coords=(...), heading=...`.

- [ ] **Step 5: Commit**

```bash
git add lotusrp_devtools/client.lua
git commit -m "feat(devtools): add /lotus_lounger ray trace for model identification"
```

---

### Task 2: Przenieść debug komendy z `lotusrp_spawn` do devtools + dodać exports

**Files:**
- Modify: `lotusrp_spawn/client.lua`
- Modify: `lotusrp_devtools/client.lua`

- [ ] **Step 1: Usuń duplikaty z `lotusrp_spawn/client.lua`**

Usuń następujące `RegisterCommand` bloki (linie ~548-612 w obecnym pliku):
- `/lotusrp_spawn_v2_save_pos`
- `/lotusrp_spawn_v2_save_cam`
- `/lotusrp_spawn_v2_save_gameplaycam`
- `/lotusrp_spawn_v2_tp_to_origin`
- `/lotusrp_spawn_v2_identify_interior`

Usuń też `/lotusrp_spawn_v2_scene_test` i `/lotusrp_spawn_v2_scene_cleanup` (linie ~514-540).

**Zostaje:** `/lotusrp_spawn_test`, `/lotusrp_spawn_end`, `/lotusrp_spawn_status` (core runtime toggles).

- [ ] **Step 2: Dodaj exports w `lotusrp_spawn/client.lua`**

W sekcji exports (koło linii 148-159), dodaj:

```lua
-- Debug exports for lotusrp_devtools
exports('DebugStartScene', function() startV2SpawnSequence() end)
exports('DebugEndScene', function() endV2SpawnSequence() end)
exports('DebugSaveCinematicCam', function()
    if not v2Cam or not DoesCamExist(v2Cam) then return nil end
    return {
        coords = GetCamCoord(v2Cam),
        rot = GetCamRot(v2Cam, 2),
        fov = GetCamFov(v2Cam),
    }
end)
exports('DebugTeleportToScene', function()
    local p = Config.Scene.apartmentOrigin
    streamSceneArea(p, 75.0, 5000)
    SetEntityCoords(PlayerPedId(), p.x, p.y, p.z, false, false, false, false)
end)
```

- [ ] **Step 3: Dodaj wrapper komendy w `lotusrp_devtools/client.lua`**

Przed linią `print('[lotusrp_devtools] loaded...')`:

```lua
-- Scene debug commands - wrappers nad exports z lotusrp_spawn
RegisterCommand('lotus_scene_start', function()
    if GetResourceState('lotusrp_spawn') ~= 'started' then
        out('scene', 'lotusrp_spawn nie jest uruchomiony')
        return
    end
    exports.lotusrp_spawn:DebugStartScene()
    out('scene', 'scene started')
end, false)

RegisterCommand('lotus_scene_end', function()
    if GetResourceState('lotusrp_spawn') ~= 'started' then
        out('scene', 'lotusrp_spawn nie jest uruchomiony')
        return
    end
    exports.lotusrp_spawn:DebugEndScene()
    out('scene', 'scene ended')
end, false)

RegisterCommand('lotus_scene_cam', function()
    if GetResourceState('lotusrp_spawn') ~= 'started' then
        out('scene', 'lotusrp_spawn nie jest uruchomiony')
        return
    end
    local cam = exports.lotusrp_spawn:DebugSaveCinematicCam()
    if not cam then
        out('scene', 'brak aktywnej kamery script (scena nie trwa?)')
        return
    end
    out('scene', ('cam coords=vector3(%.4f, %.4f, %.4f), rot=vector3(%.4f, %.4f, %.4f), fov=%.2f'):format(
        cam.coords.x, cam.coords.y, cam.coords.z,
        cam.rot.x, cam.rot.y, cam.rot.z,
        cam.fov
    ))
end, false)

RegisterCommand('lotus_scene_tp', function()
    if GetResourceState('lotusrp_spawn') ~= 'started' then
        out('scene', 'lotusrp_spawn nie jest uruchomiony')
        return
    end
    exports.lotusrp_spawn:DebugTeleportToScene()
    out('scene', 'tp do apartmentOrigin')
end, false)
```

- [ ] **Step 4: Zaktualizuj końcowy print**

```lua
print('[lotusrp_devtools] loaded — commands: /lotus_pos /lotus_cam /lotus_int /lotus_scan /lotus_lounger /lotus_scene_start /lotus_scene_end /lotus_scene_cam /lotus_scene_tp')
```

- [ ] **Step 5: Verify w grze**

`restart lotusrp_spawn lotusrp_devtools`. Odpal `/lotus_scene_start` → powinno odpalić scenę. `/lotus_scene_cam` podczas cinematic → powinno wypisać aktualny coord kamery. `/lotus_scene_end` → scena się kończy.

- [ ] **Step 6: Commit**

```bash
git add lotusrp_spawn/client.lua lotusrp_devtools/client.lua
git commit -m "refactor(devtools): centralize scene debug commands via exports"
```

---

## Faza 2 — Scene fixes: peds + attach pattern

### Task 3: Zaktualizować `Config.Loungers` strukturę + appearance presets

**Files:**
- Modify: `lotusrp_spawn/config.lua`

- [ ] **Step 1: Zastąp obecną sekcję `Config.ExtraPeds` nowymi polami + extra peds z freemode**

Znajdź linie 63-78 (obecne `Config.ExtraPeds`) i zastąp:

```lua
-- Lounger props - lookup istniejącego leżaka w mapie + attach ped.
-- model hash ustawiany po jednorazowym /lotus_lounger w grze (devtools).
-- Gdy = 0 kod użyje fallback (spawn vanilla prop_beach_lounge_01).
Config.Loungers = {
    model = 0,
    fallbackModel = 'prop_beach_lounge_01',
    attachBone = 0,
    attachOffset = vector3(0.0, 0.0, 0.3),
    attachRotation = vector3(0.0, 0.0, 0.0),
    searchRadius = 2.5,
    streamRetryMs = 500,
}

-- Appearance presets dla NPC (mp_f_freemode_01 bikini).
-- Component IDs: 0=face, 2=hair, 3=torso, 4=legs, 6=feet, 8=undershirt, 11=torso2
Config.AppearancePresets = {
    bikini_1 = {
        components = {
            [0]  = {drawable=0,  texture=0},
            [2]  = {drawable=15, texture=0},
            [3]  = {drawable=15, texture=0},
            [4]  = {drawable=15, texture=0},
            [6]  = {drawable=35, texture=0},
            [8]  = {drawable=15, texture=0},
            [11] = {drawable=15, texture=0},
        },
    },
    bikini_2 = {
        components = {
            [0]  = {drawable=1,  texture=0},
            [2]  = {drawable=20, texture=3},
            [3]  = {drawable=14, texture=0},
            [4]  = {drawable=14, texture=0},
            [6]  = {drawable=34, texture=0},
            [8]  = {drawable=15, texture=0},
            [11] = {drawable=27, texture=0},
        },
    },
}

-- NPC na bocznych leżakach - zamiana stripperek na mp_f_freemode_01
-- (zawsze-w-pamieci, brak streaming lag przy 200 graczach).
Config.ExtraPeds = {
    {
        name = 'lewy_lezak',
        model = 'mp_f_freemode_01',
        coords = vector3(-1032.64, 655.85, 156.44),
        heading = 208.30,
        scenario = 'WORLD_HUMAN_SUNBATHE_BACK',
        preset = 'bikini_1',
    },
    {
        name = 'prawy_lezak',
        model = 'mp_f_freemode_01',
        coords = vector3(-1030.07, 655.75, 156.44),
        heading = 179.13,
        scenario = 'WORLD_HUMAN_SUNBATHE_BACK',
        preset = 'bikini_2',
    },
}
```

- [ ] **Step 2: Zaktualizuj `Config.LoftPed` — scenariusz na sunbathe**

Znajdź `Config.LoftPed` (linia ~53) i zamień `scenario = 'PROP_HUMAN_SEAT_SUNLOUNGER'` na:

```lua
Config.LoftPed = {
    coords = vector3(-1031.35, 656.00, 156.44),
    heading = 196.99,
    scenario = 'WORLD_HUMAN_SUNBATHE_BACK',
    defaultModel = 'mp_m_freemode_01',
}
```

- [ ] **Step 3: Dodaj `Config.OnboardingTimings` i `Config.OnboardingFlood`**

Na końcu pliku (po `Config.CinematicV2 = {...}`):

```lua
-- Minimum czas w każdej fazie onboardingu (server-side gate, nie kick).
-- Jeśli client ACK przyjdzie wcześniej, server ignoruje i czeka.
Config.OnboardingTimings = {
    splashMinMs = 3500,
    sceneMinMs = 6500,
}

-- Flood detection: >N invalid events w oknie → kick jako anty-cheat.
Config.OnboardingFlood = {
    maxInvalidEventsPer5s = 10,
}

-- Pre-stream: jeden raz w startV2SpawnSequence, radius 60m.
Config.Scene.preStreamRadius = 60.0
Config.Scene.preStreamTimeoutMs = 5000
```

- [ ] **Step 4: Dodaj `offMapCoords` do `Config.Player`**

Znajdź `Config.Player = {...}` (linia ~8) i zamień na:

```lua
Config.Player = {
    invisible = true,
    noCollision = true,
    invincible = true,
    frozen = true,
    offMapCoords = vector3(0.0, 0.0, -500.0),
}
```

- [ ] **Step 5: Set `Config.Debug = false` (production default)**

Usuń duplikat `Config.Debug = true` na linii 26. Zostaw pierwszy `Config.Debug = ... != false` na linii 6 i zmień na `Config.Debug = false`.

- [ ] **Step 6: Verify (code inspection)**

Przeczytaj cały `lotusrp_spawn/config.lua` od początku do końca. Upewnij się że:
- Brak duplikatu `Config.Debug`
- `Config.Loungers`, `Config.AppearancePresets`, `Config.OnboardingTimings`, `Config.OnboardingFlood` istnieją
- `Config.ExtraPeds` używa `mp_f_freemode_01` i `bikini_*` presetów
- `Config.Player.offMapCoords` istnieje
- Sekcja `Config.Scene` ma pola `preStreamRadius` i `preStreamTimeoutMs`

- [ ] **Step 7: Commit**

```bash
git add lotusrp_spawn/config.lua
git commit -m "config(spawn): add Loungers, AppearancePresets, OnboardingTimings"
```

---

### Task 4: Zaimplementować lounger lookup + attach helper w `lotusrp_spawn/client.lua`

**Files:**
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Dodaj helper `findOrCreateLounger`**

Znajdź sekcję helperów (koło linii 29 gdzie jest `loadModelAsync`). Dodaj po nim:

```lua
-- Próbuje znaleźć istniejący leżak w mapie (GetClosestObjectOfType).
-- Jeśli Config.Loungers.model = 0 (niezidentyfikowany) lub prop nie
-- znaleziony po retry → fallback: spawn własny leżak (vanilla prop).
-- Zwraca handle propa (existing lub freshly-spawned) lub nil.
local spawnedLoungers = {}  -- tracking fallback spawnów do cleanup

local function findOrCreateLounger(coords, heading)
    local cfg = Config.Loungers
    local hash = cfg.model

    if hash ~= 0 then
        -- Lookup istniejącego prop'a (jeśli user ustawił model)
        local existing = GetClosestObjectOfType(
            coords.x, coords.y, coords.z,
            cfg.searchRadius, hash, false, false, false
        )
        if existing and existing ~= 0 then
            debug('lounger: found existing prop handle=' .. existing)
            return existing
        end

        -- Retry raz po streamRetryMs (streaming race)
        Wait(cfg.streamRetryMs)
        existing = GetClosestObjectOfType(
            coords.x, coords.y, coords.z,
            cfg.searchRadius, hash, false, false, false
        )
        if existing and existing ~= 0 then
            debug('lounger: found after retry handle=' .. existing)
            return existing
        end
        debug('lounger: WARN — not found after retry, falling back to spawn')
    end

    -- Fallback: spawn własny leżak
    local fbHash = loadModelAsync(cfg.fallbackModel)
    if not fbHash then
        debug('lounger: FAIL — fallback model ' .. cfg.fallbackModel .. ' nie załadowany')
        return nil
    end

    local obj = CreateObject(fbHash, coords.x, coords.y, coords.z, false, true, false)
    SetEntityHeading(obj, heading)
    PlaceObjectOnGroundProperly(obj)
    FreezeEntityPosition(obj, true)
    SetModelAsNoLongerNeeded(fbHash)
    table.insert(spawnedLoungers, obj)
    debug('lounger: spawned fallback handle=' .. obj)
    return obj
end

local function destroySpawnedLoungers()
    for _, obj in ipairs(spawnedLoungers) do
        if DoesEntityExist(obj) then DeleteEntity(obj) end
    end
    spawnedLoungers = {}
end
```

- [ ] **Step 2: Dodaj helper `attachPedToLounger`**

Tuż pod `destroySpawnedLoungers`:

```lua
-- Attach peda do propa leżaka. Ped ma pozycję startową na leżaku +
-- offset.z (żeby wisiał delikatnie nad powierzchnią, a animacja sunbathe
-- dociska do materaca). Po attach - scenariusz w miejscu (non-prop-seeking).
local function attachPedToLounger(ped, lounger, scenario)
    if not lounger or lounger == 0 then
        -- Degraded: brak leżaka, scenariusz w miejscu
        ClearPedTasks(ped)
        Wait(50)
        TaskStartScenarioInPlace(ped, scenario, 0, true)
        return
    end

    local o = Config.Loungers.attachOffset
    local r = Config.Loungers.attachRotation
    AttachEntityToEntity(
        ped, lounger, Config.Loungers.attachBone,
        o.x, o.y, o.z,
        r.x, r.y, r.z,
        false, false, false, false, 2, true
    )

    ClearPedTasks(ped)
    Wait(50)
    TaskStartScenarioInPlace(ped, scenario, 0, true)
end
```

- [ ] **Step 3: Dodaj helper `applyAppearancePreset`**

Pod `attachPedToLounger`:

```lua
-- Aplikuje preset bikini z Config.AppearancePresets do peda.
-- Używany dla NPC na bocznych leżakach.
local function applyAppearancePreset(ped, presetName)
    local preset = Config.AppearancePresets and Config.AppearancePresets[presetName]
    if not preset or not preset.components then
        debug('preset: brak presetu ' .. tostring(presetName))
        return
    end
    for compId, data in pairs(preset.components) do
        SetPedComponentVariation(ped, compId, data.drawable, data.texture, 0)
    end
end
```

- [ ] **Step 4: Verify (code inspection)**

Przeczytaj dodane helpers. Sprawdź że:
- `findOrCreateLounger` ma fallback (prop niezidentyfikowany) i retry
- `attachPedToLounger` ma degraded path (bez leżaka)
- `applyAppearancePreset` waliduje obecność preseta

- [ ] **Step 5: Commit**

```bash
git add lotusrp_spawn/client.lua
git commit -m "feat(spawn): add lounger lookup+attach and preset helpers"
```

---

### Task 5: Zastąpić `spawnExtraPeds` nowym attach pattern + presety

**Files:**
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Zastąp funkcję `spawnExtraPeds`**

Znajdź `local function spawnExtraPeds()` (linia ~479) i zamień całość (do `end`) na:

```lua
local function spawnExtraPeds()
    if not Config.ExtraPeds or #Config.ExtraPeds == 0 then
        debug('v2: no extra peds configured')
        return
    end

    destroyExtraPeds()

    for _, spec in ipairs(Config.ExtraPeds) do
        local modelHash = loadModelAsync(spec.model)
        if not modelHash then
            debug('v2: FAIL — could not load extra ped model ' .. tostring(spec.model))
        else
            -- Znajdź (lub spawn fallback) leżak dla tego peda
            local lounger = findOrCreateLounger(spec.coords, spec.heading)

            -- Spawn peda w okolicy leżaka — attach zredefiniuje pozycję
            local c = spec.coords
            local ped = CreatePed(4, modelHash, c.x, c.y, c.z, spec.heading, false, true)
            if DoesEntityExist(ped) then
                SetBlockingOfNonTemporaryEvents(ped, true)
                SetPedCanRagdoll(ped, false)
                SetEntityInvincible(ped, true)
                SetPedFleeAttributes(ped, 0, false)
                SetPedConfigFlag(ped, 32, true)
                SetEntityAsMissionEntity(ped, true, true)

                if spec.preset then
                    applyAppearancePreset(ped, spec.preset)
                end

                attachPedToLounger(ped, lounger, spec.scenario)

                table.insert(extraPeds, ped)
                debug(('v2: extra ped %s spawned (%s), attached=%s'):format(
                    spec.name or '?', spec.model, tostring(lounger and lounger ~= 0)
                ))
            end
            SetModelAsNoLongerNeeded(modelHash)
        end
    end
end
```

- [ ] **Step 2: Rozszerz `destroyExtraPeds` o detach + destroySpawnedLoungers**

Znajdź `destroyExtraPeds` (linia ~468) i zamień na:

```lua
local function destroyExtraPeds()
    for _, ped in ipairs(extraPeds) do
        if DoesEntityExist(ped) then
            DetachEntity(ped, true, true)
            ClearPedTasks(ped)
            DeleteEntity(ped)
        end
    end
    extraPeds = {}
    destroySpawnedLoungers()  -- sprzątnij fallback leżaki
    debug('v2: extra peds destroyed')
end
```

- [ ] **Step 3: Verify w grze**

`restart lotusrp_spawn`. `/lotus_scene_start`. Obserwuj: 2 NPC powinny leżeć na bocznych leżakach w pozycji sunbathe. Jeśli `Config.Loungers.model == 0` (niezidentyfikowany), widać 2 beach loungers obok siebie (fallback spawn). Jeśli user wcześniej ustawił hash → używa istniejących z mapy.

`/lotus_scene_end`. Peds i leżaki (fallback) powinny zniknąć.

- [ ] **Step 4: Commit**

```bash
git add lotusrp_spawn/client.lua
git commit -m "feat(spawn): extra NPCs use attach pattern + appearance presets"
```

---

### Task 6: Zaktualizować `Config.CameraWaypoints` (poprawiony pitch)

**Files:**
- Modify: `lotusrp_spawn/config.lua`

- [ ] **Step 1: Zastąp sekcję `Config.CameraWaypoints`**

Znajdź linie 88-121 (`Config.CameraWaypoints = {...}`) i zastąp:

```lua
-- Waypointy kamery z poprawionym pitch — patrzenie W DÓŁ na leżaki.
-- rot.x (pitch) ujemny = w dół. Z kamery podniesione o 10-15m vs v1
-- żeby kompensować ostrzejszy pitch i trzymać taras w kadrze.
Config.CameraWaypoints = {
    {
        phase = 'intro_wide',
        coords = vector3(-1106.35, 555.08, 205.0),
        rot = vector3(-35.0, 0.0, 321.08),
        fov = 55.0,
        duration = 1800,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'approach',
        coords = vector3(-1061.32, 606.16, 180.0),
        rot = vector3(-28.0, 0.0, 325.72),
        fov = 48.0,
        duration = 2200,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'enter',
        coords = vector3(-1031.47, 627.43, 165.0),
        rot = vector3(-20.0, 0.0, 357.93),
        fov = 44.0,
        duration = 2000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'settle',
        coords = vector3(-1030.84, 654.80, 159.5),
        rot = vector3(-18.0, 0.0, 10.0),
        fov = 36.0,
        duration = 1200,
        easing_in = 1, easing_out = 1,
    },
}
```

- [ ] **Step 2: Verify w grze**

`restart lotusrp_spawn`. `/lotus_scene_start`. Obserwuj kamerę:
- Intro wide: widać willę z dużej wysokości, taras w dolnej 1/3 kadru
- Approach: zbliżenie z góry, leżaki stają się widoczne
- Enter: kadr już nad tarasem, 3 leżaki wyraźnie widoczne
- Settle: close-up na leżakach, NPC po bokach, środkowy leżak w centrum

Jeśli któryś kadr jest źle skadrowany — użyj `/lotus_scene_cam` podczas danej fazy, skopiuj wartości, dostroj w `Config.CameraWaypoints`, restart.

- [ ] **Step 3: Commit**

```bash
git add lotusrp_spawn/config.lua
git commit -m "config(spawn): camera waypoints with corrected pitch for lounger view"
```

---

## Faza 3 — Fix "Michael before splash"

### Task 7: Blackout guard w `lotusrp_splash/client.lua`

**Files:**
- Modify: `lotusrp_splash/client.lua`

- [ ] **Step 1: Dodaj blackout guard jako PIERWSZĄ rzecz w pliku**

Na samej górze `lotusrp_splash/client.lua` (przed `local splashShown = false`):

```lua
-- ============================================================
-- BLACKOUT GUARD — uruchamiane od pierwszego client frame
-- Fix "Michael before splash": default FiveM spawn pokazuje Michaela
-- na ~1.5s zanim splash się pojawi. Eliminujemy to windows:
--   1. DoScreenFadeOut(0) natychmiast (ekran czarny)
--   2. Teleport playera off-map + invisible + freeze
-- Ekran jest czarny od pierwszego frame'a aż do fade-in w spawn scene.
-- ============================================================

local blackoutApplied = false

local function applyBlackoutGuard()
    if blackoutApplied then return end
    blackoutApplied = true

    DoScreenFadeOut(0)
    HideHudAndRadarThisFrame()

    local ped = PlayerPedId()
    if ped and ped ~= 0 then
        SetEntityVisible(ped, false, false)
        SetEntityAlpha(ped, 0, false)
        FreezeEntityPosition(ped, true)
        SetEntityInvincible(ped, true)
        SetEntityCollision(ped, false, false)
        NetworkSetEntityInvisibleToNetwork(ped, true)
        -- Teleport pod mapę (z = -500)
        SetEntityCoords(ped, 0.0, 0.0, -500.0, false, false, false, false)
    end
end

-- Odpal przy client resource start (pierwszy frame client-side)
CreateThread(function()
    applyBlackoutGuard()

    -- Loop żeby HideHudAndRadarThisFrame działał continuously przez całe
    -- onboarding (HideHud is per-frame flag)
    while not blackoutApplied or GetResourceState('lotusrp_spawn') ~= 'started'
          or not exports.lotusrp_spawn:IsSpawnReady() do
        HideHudAndRadarThisFrame()
        Wait(0)
    end
end)
```

- [ ] **Step 2: Usuń `Wait(1500)` z początku playSplash CreateThread**

Znajdź funkcję `CreateThread(function() ... Wait(1500) ... end)` koło linii 95-107 i zamień na:

```lua
CreateThread(function()
    debug('Splash controller started')

    -- Czekaj na session start (gra zainicjalizowana) — minimal
    while not NetworkIsSessionStarted() do Wait(100) end

    killLoadingScreen()
    Wait(300)

    if not splashShown then
        debug('Triggering splash NOW')
        playSplash()
    end
end)
```

- [ ] **Step 3: Zmodyfikuj `playSplash` — blackout już jest, nie robimy fade-out drugi raz**

Znajdź `local function playSplash()` i usuń linie `DoScreenFadeOut(0)` + `Wait(200)` (bo blackout jest już aktywny od guardu). Nie usuwaj `DoScreenFadeIn(400)`.

Wait, actually — fade in w splash wczytuje splash wizualnie gdy NUI wysyła się pierwszy raz. Let me check — splash używa CSS transitions w NUI, nie DoScreenFadeIn. OK, DoScreenFadeIn(400) otwiera **game** (tło). Ale my chcemy żeby tło było CZARNE nadal (splash overlay jest na wierzchu). Więc musimy NIE robić DoScreenFadeIn w splash.

Zmień `playSplash` tak:

```lua
local function playSplash()
    if splashShown then
        debug('playSplash called but splashShown=true, aborting')
        return
    end
    splashShown = true
    debug('playSplash: starting')

    -- NIE DoScreenFadeOut — blackout guard już zablokował ekran
    -- NIE DoScreenFadeIn — chcemy trzymać blackout do momentu spawn fade-in

    killLoadingScreen()

    debug('playSplash: sending NUI show')
    SendNUIMessage({
        action = 'show',
        config = Config
    })

    -- Splash NUI renderuje na top of blackout — widać tylko splash content,
    -- a background gameplay jest ukryty pod czarnym fade-out

    if Config.FreezePlayer then
        local playerPed = PlayerPedId()
        FreezeEntityPosition(playerPed, true)
        SetEntityInvincible(playerPed, true)
    end

    local totalDuration = Config.Timing.blackFadeIn
        + Config.Timing.logoAppear
        + Config.Timing.textAppear
        + Config.Timing.hold
        + Config.Timing.fadeOut

    debug('playSplash: total duration ' .. totalDuration .. 'ms')

    CreateThread(function()
        local startTime = GetGameTimer()
        while GetGameTimer() - startTime < totalDuration do
            if Config.DisableControls then
                DisableAllControlActions(0)
                DisableAllControlActions(1)
                DisableAllControlActions(2)
            end
            Wait(0)
        end

        debug('playSplash: timing complete, hiding')
        SendNUIMessage({ action = 'hide' })

        Wait(800)

        if Config.FreezePlayer then
            local playerPed = PlayerPedId()
            FreezeEntityPosition(playerPed, false)
            SetEntityInvincible(playerPed, false)
        end

        splashFinished = true
        TriggerEvent('lotusrp:splash:finished')
        debug('playSplash: finished - event triggered')
    end)
end
```

- [ ] **Step 4: Verify w grze**

`restart lotusrp_splash`, fresh reconnect. Obserwuj:
- Loading screen działa
- Loading kończy się → **natychmiast** splash (brak flash Michaela na tarasie)
- Splash trwa ~4s
- Po splashu ekran wciąż czarny (blackout guard) — scena spawn się setupuje

Jeśli widać Michaela przed splashem → sprawdź że blackout guard CreateThread jest przed innymi CreateThread'ami w pliku.

- [ ] **Step 5: Commit**

```bash
git add lotusrp_splash/client.lua
git commit -m "fix(splash): blackout guard from first frame eliminates Michael flash"
```

---

## Faza 4 — Actor ped architecture

### Task 8: Zaimplementować actor ped w miejscu real player peda

**Files:**
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Dodaj zmienne stanu actor peda na górze pliku**

Znajdź sekcję zmiennych stanu (koło linii 5-12, obok `previewPed`, `v2Cam` itd.) i dodaj:

```lua
local actorPed = nil         -- ped na środkowym leżaku (reprezentuje gracza)
local actorGender = nil      -- 0=male, 1=female (do decyzji czy reload model)
local actorSkinCache = nil   -- ostatnio zaaplikowany skin (dla debug)
local actorLounger = nil     -- handle leżaka do którego attached
```

- [ ] **Step 2: Zastąp `positionPlayerAtWindow` nową funkcją `spawnActorPed` + `hidePlayerOffMap`**

Znajdź `local function positionPlayerAtWindow()` (linia ~365) i zamień na:

```lua
-- Player real jest niewidzialny i teleportowany off-map (z = -500)
-- od client start przez lotusrp_splash blackout guard. Tutaj dodatkowo
-- zabezpieczamy wartości na wypadek gdyby inny resource je nadpisał.
local function hidePlayerOffMap()
    local ped = PlayerPedId()
    if Config.Player.frozen     then FreezeEntityPosition(ped, true) end
    if Config.Player.invincible then SetEntityInvincible(ped, true) end
    if Config.Player.noCollision then SetEntityCollision(ped, false, false) end
    if Config.Player.invisible  then setPlayerInvisible(ped, true) end
    NetworkSetEntityInvisibleToNetwork(ped, true)

    local off = Config.Player.offMapCoords
    SetEntityCoords(ped, off.x, off.y, off.z, false, false, false, false)

    ClearPedTasks(ped)
    debug('v2: player hidden off-map at ' .. tostring(off))
end

-- Spawn actor peda na środkowym leżaku. Gender/skin pochodzą z argsów,
-- default to male freemode (pierwsze logowanie). Pre-streaming już był
-- w startV2SpawnSequence, więc mesh/tekstury są załadowane.
local function spawnActorPed(gender, skinData)
    gender = gender or 0  -- 0 = male, 1 = female
    local modelName = (gender == 1) and 'mp_f_freemode_01' or 'mp_m_freemode_01'

    local modelHash = loadModelAsync(modelName)
    if not modelHash then
        debug('v2: FAIL — actor model nie załadowany ' .. modelName)
        return nil
    end

    local c = Config.LoftPed.coords
    actorPed = CreatePed(4, modelHash, c.x, c.y, c.z, Config.LoftPed.heading, false, true)
    if not actorPed or actorPed == 0 then
        debug('v2: FAIL — CreatePed actor returned 0')
        return nil
    end

    SetEntityInvincible(actorPed, true)
    SetBlockingOfNonTemporaryEvents(actorPed, true)
    SetPedCanRagdoll(actorPed, false)
    SetPedFleeAttributes(actorPed, 0, false)
    SetPedConfigFlag(actorPed, 32, true)
    SetEntityAsMissionEntity(actorPed, true, true)

    -- Aplikuj skin (jeśli dostarczony) lub default dressing
    if skinData and type(skinData) == 'table' then
        pcall(function()
            if exports['illenium-appearance'] then
                exports['illenium-appearance']:setPedAppearance(actorPed, skinData)
            end
        end)
    else
        dressPedDefault(actorPed, gender)
    end

    -- Attach do leżaka + scenariusz
    actorLounger = findOrCreateLounger(c, Config.LoftPed.heading)
    attachPedToLounger(actorPed, actorLounger, Config.LoftPed.scenario)

    actorGender = gender
    actorSkinCache = skinData
    SetModelAsNoLongerNeeded(modelHash)

    debug(('v2: actor ped spawned gender=%d, attached=%s'):format(
        gender, tostring(actorLounger and actorLounger ~= 0)
    ))
    return actorPed
end

local function destroyActorPed()
    if actorPed and DoesEntityExist(actorPed) then
        DetachEntity(actorPed, true, true)
        ClearPedTasks(actorPed)
        DeleteEntity(actorPed)
    end
    actorPed = nil
    actorLounger = nil
    actorGender = nil
    actorSkinCache = nil
    debug('v2: actor ped destroyed')
end
```

- [ ] **Step 3: Zaktualizuj `startV2SpawnSequence` — użyj actor peda zamiast positionPlayerAtWindow**

Znajdź `startV2SpawnSequence = function()` (linia ~684) i zamień `positionPlayerAtWindow()` wywołanie na nową sekwencję. Pełna zamiana funkcji (od `sceneActive = true` do przed `applyWorldStateV2`):

Zastąp linie:
```lua
    -- Pre-stream apartmentOrigin zanim ruszy kamera, żeby faza intro_wide
    -- już widziała załadowany interior (kamera leci w stronę apartamentu).
    streamSceneArea(Config.Scene.apartmentOrigin, 100.0, 5000)

    applyWorldStateV2()
    Wait(300)
    positionPlayerAtWindow()
    Wait(300)
    spawnTvWithLogo()
    spawnExtraPeds()
    Wait(200)
```

Na:
```lua
    -- Single pre-stream (§7.2 spec): radius 60m z Config.Scene.preStreamRadius
    streamSceneArea(
        Config.Scene.apartmentOrigin,
        Config.Scene.preStreamRadius or 60.0,
        Config.Scene.preStreamTimeoutMs or 5000
    )

    applyWorldStateV2()
    Wait(300)

    -- Player real → off-map invisible (blackout guard już go ukrył, to backup)
    hidePlayerOffMap()
    Wait(100)

    -- Actor ped na środkowym leżaku (default: male freemode, no skin —
    -- charselect hot-swap przez UpdatePreviewPedAppearance gdy user klika slot)
    spawnActorPed(0, nil)
    Wait(200)

    spawnExtraPeds()
    spawnTvWithLogo()  -- no-op gdy Config.Tv = nil
    Wait(200)
```

- [ ] **Step 4: Zaktualizuj `endV2SpawnSequence` — sprzątnij actor ped**

Znajdź `endV2SpawnSequence = function()` (linia ~737). Przed `local ped = PlayerPedId()` dodaj:

```lua
    destroyActorPed()
```

Sekwencja powinna wyglądać:
```lua
endV2SpawnSequence = function()
    debug('v2: ending sequence')
    sceneActive = false

    hideCinematicBars()
    stopV2Camera()
    destroyTv()
    destroyExtraPeds()
    destroyActorPed()  -- NEW
    clearWorldStateV2()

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

Dodaj też `destroyActorPed()` w `onResourceStop` (linia ~761):

```lua
AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        if sceneActive then endV2SpawnSequence() end
        destroyPreviewPed()
        destroyActorPed()
        destroyTv()
        destroyExtraPeds()
        unloadSceneIpl()
    end
end)
```

- [ ] **Step 5: Verify w grze**

`restart lotusrp_spawn`. `/lotus_scene_start`. Obserwuj:
- Player real gdzieś znika (teleport na z=-500, invisible)
- Na środkowym leżaku pojawia się FREEMODE MALE (nie Michael!) leżący
- Po bokach NPC bikini
- Kamera robi cinematic

`/lotus_scene_end`. Actor ped znika, player real wraca do widoczności.

- [ ] **Step 6: Commit**

```bash
git add lotusrp_spawn/client.lua
git commit -m "feat(spawn): actor ped on center lounger, player real hidden off-map"
```

---

### Task 9: Zastąpić `UpdatePreviewPedAppearance` dla actor peda (hot-swap)

**Files:**
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Zastąp istniejący export `UpdatePreviewPedAppearance`**

Znajdź `exports('UpdatePreviewPedAppearance', function(skinData, gender)` (linia ~161). Zamień całą funkcję (do closing `end)`):

```lua
exports('UpdatePreviewPedAppearance', function(skinData, gender)
    gender = gender or 0

    -- Jeśli actor nie istnieje jeszcze (np. charselect wywołuje przed
    -- fully-loaded scene) — spawn z od razu podanym wyglądem
    if not actorPed or not DoesEntityExist(actorPed) then
        debug('UpdatePreviewPedAppearance: actor nie istnieje, spawn fresh')
        spawnActorPed(gender, skinData)
        return true
    end

    -- Gender nie zmienił się — tylko swap komponentów (tani)
    if actorGender == gender then
        if skinData and type(skinData) == 'table' then
            pcall(function()
                if exports['illenium-appearance'] then
                    exports['illenium-appearance']:setPedAppearance(actorPed, skinData)
                end
            end)
        else
            dressPedDefault(actorPed, gender)
        end
        actorSkinCache = skinData
        debug('v2: actor skin hot-swapped (same gender)')
        return true
    end

    -- Gender zmienił się — destroy + recreate (model load ~100ms)
    debug(('v2: actor gender change %d→%d, respawn'):format(actorGender, gender))
    destroyActorPed()
    Wait(100)
    spawnActorPed(gender, skinData)
    return true
end)
```

- [ ] **Step 2: Zaktualizuj export `GetPreviewPed` żeby zwracał actor peda**

Znajdź `exports('GetPreviewPed', function() return previewPed end)` (linia ~151). Zamień na:

```lua
exports('GetPreviewPed', function() return actorPed or previewPed end)
```

(Używamy actorPed jako primary, zostawiamy fallback na legacy previewPed dla bezpieczeństwa.)

- [ ] **Step 3: Verify w grze**

`/lotus_scene_start` → actor ped male leży. W konsoli F8:
```
exports.lotusrp_spawn:UpdatePreviewPedAppearance(nil, 1)
```
(Fake call żeby zmienić na female.) Actor ped powinien zniknąć i pojawić się nowy freemode female na tym samym leżaku.

- [ ] **Step 4: Commit**

```bash
git add lotusrp_spawn/client.lua
git commit -m "feat(spawn): UpdatePreviewPedAppearance hot-swaps actor ped"
```

---

## Faza 5 — Server authority

### Task 10: Scaffolding state machine w `lotusrp_spawn/server.lua`

**Files:**
- Modify: `lotusrp_spawn/server.lua`

- [ ] **Step 1: Dodaj state machine i helpers**

Po linii `local playerInOnboarding = {}` (linia 9):

```lua
-- Per-player state onboardingu. Kolejność: CONNECTING → LOADING →
-- SPLASH → SCENE → CHARSELECT → SPAWNED. Transitions sterowane server-side,
-- client tylko ACK'uje zakończenie fazy.
local onboardState = {}

-- Moment rozpoczęcia fazy (GetGameTimer). Używane do min dwell gate.
local phaseStartTime = {}

-- Licznik invalid events per player (flood detection).
local floodCounter = {}
local floodWindowStart = {}

local FLOOD_WINDOW_MS = 5000
local MAX_INVALID_PER_WINDOW = (Config.OnboardingFlood and Config.OnboardingFlood.maxInvalidEventsPer5s) or 10
local SPLASH_MIN_MS = (Config.OnboardingTimings and Config.OnboardingTimings.splashMinMs) or 3500
local SCENE_MIN_MS = (Config.OnboardingTimings and Config.OnboardingTimings.sceneMinMs) or 6500

local function setPhase(src, phase)
    onboardState[src] = phase
    phaseStartTime[src] = GetGameTimer()
    debug(('player %d → phase %s'):format(src, phase))
end

local function recordInvalidEvent(src)
    local now = GetGameTimer()
    if not floodWindowStart[src] or (now - floodWindowStart[src]) > FLOOD_WINDOW_MS then
        floodWindowStart[src] = now
        floodCounter[src] = 1
        return false
    end

    floodCounter[src] = (floodCounter[src] or 0) + 1
    if floodCounter[src] > MAX_INVALID_PER_WINDOW then
        debug(('FLOOD: player %d sent %d invalid events in %dms — KICKING'):format(
            src, floodCounter[src], now - floodWindowStart[src]
        ))
        DropPlayer(src, 'Anti-cheat: onboarding event flood')
        return true
    end
    return false
end
```

- [ ] **Step 2: Zaktualizuj `applyBucketToPlayer` — set state**

Znajdź `applyBucketToPlayer` (linia ~21) i dodaj na końcu funkcji (po `playerInOnboarding[src] = true`):

```lua
    setPhase(src, 'CONNECTING')
```

- [ ] **Step 3: Dodaj cleanup w `playerDropped`**

Znajdź `AddEventHandler('playerDropped', ...)` (linia ~38) i zamień na:

```lua
AddEventHandler('playerDropped', function()
    local src = source
    playerInOnboarding[src] = nil
    onboardState[src] = nil
    phaseStartTime[src] = nil
    floodCounter[src] = nil
    floodWindowStart[src] = nil
    debug(('player %d dropped, state cleared'):format(src))
end)
```

- [ ] **Step 4: Dodaj rebuild onboardState w `onResourceStart`**

Znajdź `AddEventHandler('onResourceStart', ...)` (linia ~48) i dodaj po `playerInOnboarding[src] = true`:

```lua
                setPhase(src, 'SCENE')  -- konserwatywny rewind po restart
```

Finalnie blok powinien wyglądać:

```lua
AddEventHandler('onResourceStart', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end

    for _, idStr in ipairs(GetPlayers()) do
        local src = tonumber(idStr)
        if src then
            local currentBucket = GetPlayerRoutingBucket(src)
            if currentBucket >= BUCKET_OFFSET then
                playerInOnboarding[src] = true
                setPhase(src, 'SCENE')
                debug(('resumed onboarding tracking for player %d (bucket %d)'):format(src, currentBucket))
            end
        end
    end
end)
```

- [ ] **Step 5: Verify (code inspection)**

Przeczytaj zmodyfikowany `server.lua`. Sprawdź że:
- `onboardState`, `phaseStartTime`, `floodCounter`, `floodWindowStart` są zadeklarowane na górze
- `setPhase`, `recordInvalidEvent` są zdefiniowane
- `applyBucketToPlayer` woła `setPhase(src, 'CONNECTING')`
- `playerDropped` czyści wszystkie 4 tables
- `onResourceStart` rebuilduje z `setPhase(..., 'SCENE')`

- [ ] **Step 6: Commit**

```bash
git add lotusrp_spawn/server.lua
git commit -m "feat(spawn/server): add onboardState machine scaffolding"
```

---

### Task 11: Server-triggered client events (onboard flow)

**Files:**
- Modify: `lotusrp_spawn/server.lua`

- [ ] **Step 1: Dodaj event handlers dla client ACK'ów**

Na końcu `lotusrp_spawn/server.lua` (po watchdog thread):

```lua
-- ============================================================
-- Client ACK handlers — state machine transitions
-- Wszystkie walidacje są soft: out-of-order event = ignore + log.
-- Flood detection (>N invalid events w 5s) → kick.
-- Min dwell time: jeśli ACK przyjdzie za wcześnie, server CZEKA
-- (setTimeout-style) zanim triggerne następny event.
-- ============================================================

-- Klient raportuje że loading screen skończył się (session started)
RegisterNetEvent('lotusrp:onboard:loadingDone', function()
    local src = source
    if onboardState[src] ~= 'CONNECTING' then
        debug(('loadingDone: invalid state %s for player %d'):format(tostring(onboardState[src]), src))
        recordInvalidEvent(src)
        return
    end
    setPhase(src, 'SPLASH')
    TriggerClientEvent('lotusrp:onboard:showSplash', src)
end)

-- Klient raportuje że splash się skończył
RegisterNetEvent('lotusrp:onboard:splashDone', function()
    local src = source
    if onboardState[src] ~= 'SPLASH' then
        debug(('splashDone: invalid state %s for player %d'):format(tostring(onboardState[src]), src))
        recordInvalidEvent(src)
        return
    end

    -- Min dwell gate: czekaj aż minie SPLASH_MIN_MS od rozpoczęcia fazy
    local elapsed = GetGameTimer() - (phaseStartTime[src] or 0)
    local waitMs = math.max(0, SPLASH_MIN_MS - elapsed)
    if waitMs > 0 then
        debug(('splashDone: waiting %dms for min dwell'):format(waitMs))
        SetTimeout(waitMs, function()
            -- Re-check że player wciąż istnieje i w tym samym state
            if onboardState[src] ~= 'SPLASH' then return end
            setPhase(src, 'SCENE')
            TriggerClientEvent('lotusrp:onboard:startScene', src)
        end)
    else
        setPhase(src, 'SCENE')
        TriggerClientEvent('lotusrp:onboard:startScene', src)
    end
end)

-- Klient raportuje że cinematic scene się skończyła
RegisterNetEvent('lotusrp:onboard:sceneDone', function()
    local src = source
    if onboardState[src] ~= 'SCENE' then
        debug(('sceneDone: invalid state %s for player %d'):format(tostring(onboardState[src]), src))
        recordInvalidEvent(src)
        return
    end

    local elapsed = GetGameTimer() - (phaseStartTime[src] or 0)
    local waitMs = math.max(0, SCENE_MIN_MS - elapsed)
    if waitMs > 0 then
        debug(('sceneDone: waiting %dms for min dwell'):format(waitMs))
        SetTimeout(waitMs, function()
            if onboardState[src] ~= 'SCENE' then return end
            setPhase(src, 'CHARSELECT')
            TriggerClientEvent('lotusrp:onboard:openCharselect', src)
        end)
    else
        setPhase(src, 'CHARSELECT')
        TriggerClientEvent('lotusrp:onboard:openCharselect', src)
    end
end)

-- Klient raportuje że wybrał postać (emitowane przez lotusrp_charselect/server.lua
-- po walidacji ownership — patrz Task 13)
RegisterNetEvent('lotusrp:onboard:characterSelected', function()
    local src = source
    if onboardState[src] ~= 'CHARSELECT' then
        debug(('characterSelected: invalid state %s for player %d'):format(tostring(onboardState[src]), src))
        recordInvalidEvent(src)
        return
    end
    setPhase(src, 'SPAWNED')

    -- Mark complete — bucket = 0 (patrz istniejący export MarkPlayerOnboardingComplete)
    exports.lotusrp_spawn:MarkPlayerOnboardingComplete(src)

    TriggerClientEvent('lotusrp:onboard:spawnComplete', src)
end)
```

- [ ] **Step 2: Verify (code inspection)**

Przeczytaj dodany blok. Sprawdź że:
- Wszystkie 4 RegisterNetEvent handlers istnieją
- Każdy waliduje expected state
- `splashDone` i `sceneDone` używają SetTimeout dla dwell gate
- `characterSelected` wywołuje MarkPlayerOnboardingComplete i triggeruje spawnComplete

- [ ] **Step 3: Commit**

```bash
git add lotusrp_spawn/server.lua
git commit -m "feat(spawn/server): add client ACK handlers with state validation + dwell gates"
```

---

### Task 12: Zmiana `lotusrp_splash/client.lua` — słuchaj server event zamiast auto-start

**Files:**
- Modify: `lotusrp_splash/client.lua`

- [ ] **Step 1: Usuń auto-start CreateThread i zastąp server event listenerem**

Znajdź blok `CreateThread(function() ... Wait(1500) ... end)` (zmodyfikowany w Task 7) koło linii 95. Zamień na:

```lua
-- Splash nie startuje sam — czeka na server event 'lotusrp:onboard:showSplash'.
-- Kiedy deferrals się zakończą i session zacznie, klient emituje ACK do servera.
CreateThread(function()
    debug('Splash controller started, waiting for server event')

    while not NetworkIsSessionStarted() do Wait(100) end

    -- Session started — poinformuj server że loading się skończył
    debug('Session started, sending loadingDone ACK')
    TriggerServerEvent('lotusrp:onboard:loadingDone')
end)

-- Server triggeruje to gdy state machine przechodzi do SPLASH fazy
RegisterNetEvent('lotusrp:onboard:showSplash', function()
    debug('Server triggered showSplash')
    killLoadingScreen()
    Wait(300)
    if not splashShown then
        playSplash()
    end
end)
```

- [ ] **Step 2: Zmodyfikuj koniec `playSplash` — wyślij ACK do servera**

W `playSplash`, znajdź thread który robi `splashFinished = true; TriggerEvent('lotusrp:splash:finished')` (koło linii 89-91). Zamień na:

```lua
        splashFinished = true
        TriggerEvent('lotusrp:splash:finished')  -- local event dla spawn client (zachowujemy legacy)
        TriggerServerEvent('lotusrp:onboard:splashDone')  -- server ACK
        debug('playSplash: finished - events triggered')
```

- [ ] **Step 3: Verify (code inspection)**

- Splash już nie startuje w Wait(1500) → czeka na `lotusrp:onboard:showSplash` z servera
- Po splashu wysyła `lotusrp:onboard:splashDone` do servera

- [ ] **Step 4: Commit**

```bash
git add lotusrp_splash/client.lua
git commit -m "refactor(splash): server-controlled start via onboard events"
```

---

### Task 13: Zmiana `lotusrp_spawn/client.lua` — słuchaj server event startScene

**Files:**
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Zamień listener na local event `lotusrp:splash:finished` na server event**

Znajdź:
```lua
AddEventHandler('lotusrp:splash:finished', function()
    debug('Splash finished, starting V2 spawn sequence')
    startV2SpawnSequence()
end)
```

Zamień na:

```lua
-- Server-controlled: czekamy na 'lotusrp:onboard:startScene' zamiast bezpośrednio
-- słuchać splash. Splash nadal emituje 'lotusrp:splash:finished' dla legacy
-- listenerów ale sam scene flow jest server-authoritative.
RegisterNetEvent('lotusrp:onboard:startScene', function()
    debug('Server triggered startScene')
    startV2SpawnSequence()
end)

-- Zachowujemy local splash listener jako fallback dla dev test
-- (/lotusrp_splash_test) — tylko gdy scene nie jest jeszcze aktywna
AddEventHandler('lotusrp:splash:finished', function()
    debug('Local splash:finished received (dev fallback)')
    if not sceneActive then
        -- Nie auto-startujemy, server decyduje. Debug log only.
        debug('WARN: local splash finished ale scene server-managed — ignorowanie')
    end
end)
```

- [ ] **Step 2: Dodaj ACK wysyłany po zakończeniu intro**

Znajdź `CreateThread(function() ...total... TriggerEvent('lotusrp:spawn:introFinished')...`  w `startV2SpawnSequence` (linia ~723). Dodaj ACK do servera:

```lua
    CreateThread(function()
        local total = 0
        for _, wp in ipairs(Config.CameraWaypoints) do
            total = total + wp.duration
        end
        Wait(total + 200)
        TriggerEvent('lotusrp:spawn:introFinished')
        TriggerEvent('lotusrp:spawn:ready')
        TriggerServerEvent('lotusrp:onboard:sceneDone')  -- NEW: server ACK
        spawnReady = true
        introFinished = true
        debug('v2: intro finished + ready event fired')
    end)
```

- [ ] **Step 3: Listener na spawnComplete (teleport + cleanup)**

Na końcu client.lua (przed `AddEventHandler('onResourceStop'...)`) dodaj:

```lua
-- Server triggeruje to po characterSelected — bucket = 0, teleport do gameplay
RegisterNetEvent('lotusrp:onboard:spawnComplete', function()
    debug('Server triggered spawnComplete — ending scene')
    endV2SpawnSequence()
    -- qbx_core przejmuje spawn po stronie gameplayu — tu tylko cleanup
end)
```

- [ ] **Step 4: Verify (code inspection)**

- `startScene` event listener wywołuje `startV2SpawnSequence`
- `sceneDone` ACK wysyłany po intro
- `spawnComplete` event listener czyści scenę

- [ ] **Step 5: Commit**

```bash
git add lotusrp_spawn/client.lua
git commit -m "refactor(spawn): server-controlled scene start + sceneDone ACK"
```

---

## Faza 6 — Charselect integration

### Task 14: Charselect — server ownership hard-check + characterSelected ACK

**Files:**
- Modify: `lotusrp_charselect/server.lua`

- [ ] **Step 1: Upgrade ownership check z soft error na DropPlayer**

Znajdź `RegisterNetEvent('lotusrp:charselect:select', function(citizenid)` (linia 71-101). Zamień na:

```lua
RegisterNetEvent('lotusrp:charselect:select', function(citizenid)
    local src = source
    debug('Player ' .. src .. ' selecting character ' .. tostring(citizenid))

    if not citizenid or type(citizenid) ~= 'string' then
        debug('ERROR: no/invalid citizenid provided')
        DropPlayer(src, 'Anti-cheat: invalid character selection payload')
        return
    end

    local license = GetPlayerIdentifierByType(src, 'license')
    if not license then
        debug('ERROR: player ' .. src .. ' has no license identifier')
        DropPlayer(src, 'Anti-cheat: missing identifier')
        return
    end

    local result = MySQL.single.await([[
        SELECT citizenid FROM players
        WHERE license = ? AND citizenid = ?
    ]], { license, citizenid })

    if not result then
        -- HARD: client próbuje załadować cudzą postać
        debug(('ANTI-CHEAT: player %d (license %s) próbował załadować citizenid %s — KICKING'):format(
            src, license, citizenid
        ))
        DropPlayer(src, 'Anti-cheat: character ownership mismatch')
        return
    end

    local loaded = exports.qbx_core:Login(src, citizenid)

    if loaded then
        debug('Character ' .. citizenid .. ' loaded successfully for ' .. src)
        TriggerClientEvent('lotusrp:charselect:selected', src)
        -- NEW: ACK do lotusrp_spawn state machine
        TriggerEvent('lotusrp:onboard:characterSelected', src)
    else
        debug('ERROR: qbx_core:Login failed for ' .. citizenid)
        TriggerClientEvent('lotusrp:charselect:error', src, 'Login failed')
    end
end)
```

Uwaga: TriggerEvent na tym samym serwerze wywoła handler z `lotusrp_spawn/server.lua` (z Task 11) który waliduje state i robi `MarkPlayerOnboardingComplete` + `spawnComplete` do klienta.

Problem: `TriggerEvent` w ramach servera NIE przekazuje `source` automatycznie do handlera w innym resource. Trzeba jawnie przekazać:

Poprawione wywołanie:

```lua
        TriggerEvent('lotusrp:onboard:characterSelected', src)
```

A handler w `lotusrp_spawn/server.lua` musi być AddEventHandler (server-side) zamiast RegisterNetEvent:

- [ ] **Step 2: Zaktualizuj handler w `lotusrp_spawn/server.lua`**

Znajdź `RegisterNetEvent('lotusrp:onboard:characterSelected', function()` (z Task 11) i zamień na:

```lua
-- AddEventHandler (nie Net) — event wywoływany przez inny server-side resource
AddEventHandler('lotusrp:onboard:characterSelected', function(src)
    if not src then return end
    if onboardState[src] ~= 'CHARSELECT' then
        debug(('characterSelected: invalid state %s for player %d'):format(tostring(onboardState[src]), src))
        return
    end
    setPhase(src, 'SPAWNED')
    exports.lotusrp_spawn:MarkPlayerOnboardingComplete(src)
    TriggerClientEvent('lotusrp:onboard:spawnComplete', src)
end)
```

- [ ] **Step 3: Verify w grze (scenariusz legit + cheat)**

Legit: wejdź przez pełny flow, wybierz postać → powinno przejść do gameplayu bez error.

Cheat test: otwórz F8, wpisz:
```
TriggerServerEvent('lotusrp:charselect:select', 'FAKE123')
```
(W stanie CHARSELECT). Expected: drop z "character ownership mismatch".

- [ ] **Step 4: Commit**

```bash
git add lotusrp_charselect/server.lua lotusrp_spawn/server.lua
git commit -m "feat(charselect): hard ownership check + onboard state transition on select"
```

---

### Task 15: Charselect — kamera close-up na actor peda (zamiast Zancudo)

**Files:**
- Modify: `lotusrp_charselect/config.lua`

- [ ] **Step 1: Zastąp `Config.Studio` nowymi coord na tarasie**

Zamień cały `Config.Studio = {...}` (linie 14-34) na:

```lua
-- Charselect kamera jest close-up na actor pedzie NA ŚCENIE TARASOWEJ
-- (dzielona z lotusrp_spawn). Koordy matchują Config.LoftPed.coords
-- w lotusrp_spawn — jeśli tam się zmienią, zmień i tutaj.
Config.Studio = {
    pedCoords = vector3(-1031.35, 656.00, 156.44),
    pedHeading = 196.99,

    camDistance = 2.8,
    camHeight = 0.8,              -- kamera patrzy lekko z góry (ped leży)
    camBackAngleOffset = 0.0,
    camSideOffset = 1.2,

    camLookHeightOffset = -0.1,   -- cel = głowa peda, nieco nad ziemią

    camFov = 36.0,

    transitionMs = 1500,

    zoom = {
        min = 2.0,
        max = 4.5,
        step = 0.3,
    },
}
```

- [ ] **Step 2: Verify (code inspection)**

- `pedCoords` matcha `Config.LoftPed.coords` w `lotusrp_spawn/config.lua` (vector3(-1031.35, 656.00, 156.44))
- `camHeight = 0.8` (wyższa niż ped leżący)
- `camFov = 36.0` matcha settle waypoint

- [ ] **Step 3: Commit**

```bash
git add lotusrp_charselect/config.lua
git commit -m "config(charselect): share scene coords with spawn actor ped"
```

---

### Task 16: Charselect — listener na `openCharselect` zamiast local `spawn:ready`

**Files:**
- Modify: `lotusrp_charselect/client.lua`

- [ ] **Step 1: Zmień event który otwiera UI**

Znajdź `AddEventHandler('lotusrp:spawn:ready', function()` (linia ~301) i zamień na:

```lua
-- Server-controlled: otwieramy UI tylko gdy server triggeruje openCharselect.
-- Local 'lotusrp:spawn:ready' zostaje jako legacy event (inne resource mogą
-- nasłuchiwać) ale nie decyduje o otwarciu charselect.
RegisterNetEvent('lotusrp:onboard:openCharselect', function()
    debug('Server triggered openCharselect')
    Wait(300)
    openUI()
end)

AddEventHandler('lotusrp:spawn:ready', function()
    debug('Local spawn:ready received (legacy) — ignorowanie, server decyduje')
end)
```

- [ ] **Step 2: Verify w grze**

Pełny flow: loading → splash → scene → po ~7s cinematic kończy się → charselect UI pojawia się z kamerą close-up na actor pedzie. Actor ped leży na środkowym leżaku, po bokach NPC bikini widoczne.

Klik na slot (jeśli są postacie) → actor ped zmienia wygląd. "PRZEJDŹ DALEJ" → przejście do gameplay.

- [ ] **Step 3: Commit**

```bash
git add lotusrp_charselect/client.lua
git commit -m "refactor(charselect): open via server openCharselect event"
```

---

## Faza 7 — Resilience & Optimization

### Task 17: Client-side resource restart recovery

**Files:**
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Dodaj `onClientResourceStart` handler**

Na samym dole `lotusrp_spawn/client.lua` (po `onResourceStop` handler):

```lua
-- Recovery po resource restart mid-onboarding. Jeśli restart zdarzył się
-- gdy gracz był w scene/charselect (routing bucket > offset), client
-- rebuilduje scenę za blackoutem żeby user nie utknął w pustym świecie.
AddEventHandler('onClientResourceStart', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end

    -- Czekaj moment żeby GetPlayerRoutingBucket zwrócił wartość (client fully loaded)
    CreateThread(function()
        Wait(2000)

        local myBucket = GetPlayerRoutingBucket(PlayerId())
        if myBucket and myBucket >= (Config.RoutingBucket.offset or 1000) then
            if not sceneActive then
                debug('v2: detected resource restart mid-onboarding (bucket=' .. myBucket .. ') — rebuild')
                DoScreenFadeOut(0)
                Wait(300)
                startV2SpawnSequence()
                -- startV2SpawnSequence nie robi fade-in — ale po intro kamera działa,
                -- robimy fade-in ręcznie po chwili
                CreateThread(function()
                    Wait(1000)
                    DoScreenFadeIn(800)
                end)
            end
        end
    end)
end)
```

- [ ] **Step 2: Verify w grze**

Pełny flow do fazy SCENE (gracz w trakcie cinematic). Admin: `restart lotusrp_spawn`. Expected: blackout, potem scena się rebuilduje, user widzi ją ponownie.

- [ ] **Step 3: Commit**

```bash
git add lotusrp_spawn/client.lua
git commit -m "feat(spawn): client-side restart recovery rebuilds scene"
```

---

### Task 18: Usunięcie kodu IPL (no-op dla Vinewood Hills)

**Files:**
- Modify: `lotusrp_spawn/client.lua`

- [ ] **Step 1: Uprość `loadSceneIpl` do no-op**

Znajdź `local function loadSceneIpl()` (linia ~247) i zamień na:

```lua
-- Vinewood Hills nie wymaga IPL request — scena jest częścią zawsze-załadowanej
-- mapy. Zostawiamy funkcję jako no-op dla kompatybilności kodu startV2.
-- Gdy w przyszłości pivotujemy na spot z IPL — tu wracamy do full loader.
local function loadSceneIpl()
    iplLoaded = true
    return true
end

local function unloadSceneIpl()
    iplLoaded = false
end
```

Usuń wszystko między starą deklaracją a `applyWorldStateV2` (pętla IPL load, propSets) — linie ~247-308.

- [ ] **Step 2: Verify (code inspection)**

`loadSceneIpl` to 4-liner no-op. `unloadSceneIpl` to 3-liner. Brak `LoadMpDlcMaps`, `RequestIpl`, `IsIplActive` w pliku.

- [ ] **Step 3: Verify w grze**

`restart lotusrp_spawn`. `/lotus_scene_start`. Scena startuje bez IPL warningów w konsoli. Performance: brak 500ms load dla IPL.

- [ ] **Step 4: Commit**

```bash
git add lotusrp_spawn/client.lua
git commit -m "refactor(spawn): IPL code reduced to no-op (Vinewood Hills doesn't need)"
```

---

### Task 19: Fxmanifest dependencies check + version bumps

**Files:**
- Modify: `lotusrp_spawn/fxmanifest.lua`
- Modify: `lotusrp_devtools/fxmanifest.lua`

- [ ] **Step 1: Sprawdź `lotusrp_spawn/fxmanifest.lua`**

Obecnie:
```lua
dependencies {
    'lotusrp_shared',
    'lotusrp_splash'
}
```

Zostaw bez zmian (nie dodajemy twardej zależności od `lotusrp_devtools`, bo devtools jest opcjonalny dev-only).

- [ ] **Step 2: Bump version w `lotusrp_spawn/fxmanifest.lua`**

Zamień `version '2.0.0'` na:
```lua
version '2.1.0'
```

- [ ] **Step 3: Bump version w `lotusrp_devtools/fxmanifest.lua`**

Zamień `version '1.0.0'` na:
```lua
version '1.1.0'
```

- [ ] **Step 4: Commit**

```bash
git add lotusrp_spawn/fxmanifest.lua lotusrp_devtools/fxmanifest.lua
git commit -m "chore: version bump 2.1.0/1.1.0 after rework"
```

---

## Faza 8 — Final verification

### Task 20: Manual end-to-end test per spec §13

**Files:** (no code changes — verification only)

- [ ] **Step 1: Setup**

Upewnij się że:
- `Config.Debug = false` w `lotusrp_spawn/config.lua` (dla czystych logów)
- Wszystkie resources uruchomione: `lotusrp_shared`, `lotusrp_loadingscreen`, `lotusrp_splash`, `lotusrp_spawn`, `lotusrp_charselect`, `lotusrp_devtools`, `qbx_core`, `oxmysql`, `illenium-appearance`
- DB zainicjalizowana (qbx_core tables)

- [ ] **Step 2: Lounger model identification (one-time)**

Uruchom tymczasowo `Config.Debug = true` w spawn. Połącz się. Po zakończeniu onboardingu (lub bez: `/lotus_scene_tp`), wejdź w noclip, stań obok leżaka w scenie, wpisz `/lotus_lounger`.

Z F8 console skopiuj `model=<hash>`. Edytuj `lotusrp_spawn/config.lua`:
```lua
Config.Loungers.model = <hash>
```

Restart `lotusrp_spawn`.

- [ ] **Step 3: Happy path E2E (single player)**

Fresh reconnect. Zweryfikuj:

- [ ] **Zero Michael flash przed splashem** (blackout od startu klienta)
- [ ] Splash "WITAJ NA LOTUSRP" pojawia się po loading
- [ ] Po splashu ekran wciąż czarny przez ~1s (scene setupuje)
- [ ] Fade-in na gotową scenę — widać 3 peds na leżakach
- [ ] Kamera robi 4 fazy (wide → approach → enter → settle), każda waypoint widoczna
- [ ] Peds leżą NA leżakach (nie wiszą, nie stoją)
- [ ] Actor ped (środkowy) = freemode male, NPC bikini po bokach
- [ ] Po 7.2s cinematic → UI charselect pojawia się z prawej, kamera close-up
- [ ] Klik na slot (jeśli postacie) → actor ped zmienia wygląd płynnie
- [ ] "PRZEJDŹ DALEJ" → teleport do gameplay spawn
- [ ] Routing bucket = 0 (sprawdź w server console print)

- [ ] **Step 4: Anti-cheat happy path**

Uruchom 2 klientów równolegle:
- [ ] Każdy widzi tylko swoją scenę (zero peds z drugiego gracza)
- [ ] Oba przechodzą flow niezależnie

- [ ] **Step 5: Anti-cheat negative paths**

Klient 1 w F8:
```
TriggerServerEvent('lotusrp:onboard:splashDone')
```
W stanie CONNECTING/LOADING. Expected: server log "invalid state", klient nadal w swojej fazie (nie przeszedł dalej).

Klient 1 w F8 (spam):
```
for i=1,20 do TriggerServerEvent('lotusrp:onboard:splashDone') end
```
Expected: drop z "onboarding event flood".

Klient 2 w F8:
```
TriggerServerEvent('lotusrp:charselect:select', 'FAKECITIZENID123')
```
(w fazie CHARSELECT) Expected: drop z "character ownership mismatch".

- [ ] **Step 6: Resource restart test**

Klient w fazie CHARSELECT. Admin:
```
restart lotusrp_spawn
```
Expected: blackout → rebuild sceny → klient wraca do sceny, nie do czarnego ekranu.

- [ ] **Step 7: Edge: pierwsze logowanie (brak postaci)**

Nowy license (np. test license w DB). Full flow. Expected:
- Charselect pokazuje puste sloty z "STWÓRZ NOWĄ"
- Actor ped ma default freemode male (brak postaci do mirror'owania)
- Klik "STWÓRZ" → modal "identity not ready" (bo etap 4 poza scope)
- Po 3s wraca do charselect

- [ ] **Step 8: Performance sanity**

Z `Config.Debug = false`:
- [ ] Server console: < 20 linii log per pełny onboarding gracza
- [ ] txAdmin resource monitor: `lotusrp_spawn` < 1ms/frame
- [ ] F8 `profiler record 10` podczas onboardingu — brak stutterów > 30ms
- [ ] FiveM memory: nie rośnie o >50MB w ciągu 10 minut idle w charselect

- [ ] **Step 9: Commit test log**

Jeśli wszystko przeszło, stwórz plik `docs/superpowers/plans/2026-04-24-test-log.md` z krótkim summary (jakie steps przeszły, jakie miały problem, jakie zmiany doprecyzowujące były potrzebne). Commit:

```bash
git add docs/superpowers/plans/2026-04-24-test-log.md
git commit -m "docs: final test log for spawn animation rework"
```

---

## Zakończenie

Po Task 20 cały pipeline powinien działać zgodnie ze spec'iem. Jeśli znajdziesz issue podczas testowania:

1. **Visual glitch** (ped w złym miejscu, kamera źle skadrowana): użyj `/lotus_scene_cam` i `/lotus_pos` w devtools żeby zebrać poprawne coordynaty, edytuj `Config.CameraWaypoints` / `Config.LoftPed` / `Config.ExtraPeds`, restart resource.

2. **Anti-cheat false positive** (legit gracz kickowany): zwiększ `Config.OnboardingFlood.maxInvalidEventsPer5s` (default 10 → try 20). Sprawdź logi co było triggerem.

3. **Lounger fallback spawnuje zbyt często**: oznacza że `Config.Loungers.model` jest niepoprawny lub streaming radius jest za mały. Re-run `/lotus_lounger` na jednym z leżaków, sprawdź czy hash się zgadza.

4. **Actor ped appearance nie aktualizuje się przy kliku slota**: sprawdź że `lotusrp_charselect/client.lua` wywołuje `exports.lotusrp_spawn:UpdatePreviewPedAppearance` (patrz `updatePreviewForSlot` w obecnym kodzie).

---

## Self-Review

**Spec coverage:**
- §1 (Goal) — cały plan
- §2 (Non-goals) — respektowane (identity/skin creator poza scope)
- §3 (Scene Definition) — Task 3 (peds/loungers), Task 6 (kamera), Task 8 (actor ped)
- §4 (Flow Architecture) — Task 10-13 (server state), Task 12-13, 16 (client handshake)
- §5 (Camera) — Task 6
- §6 (Anti-cheat) — Task 10 (state machine), Task 11 (dwell gates, flood), Task 14 (ownership)
- §7 (Performance) — Task 18 (IPL removal), Task 8 (single pre-stream), Task 3 (Debug false, model caching)
- §8 (Error Handling) — Task 17 (restart recovery)
- §9 (Dev Commands Policy) — Task 1, Task 2
- §10 (Config Surface) — Task 3 (spawn config), Task 15 (charselect config)
- §11 (Appearance Presets) — Task 3 (presets), Task 5 (applied)
- §12 (File Structure) — wszystkie taski
- §13 (Testing Plan) — Task 20

**Placeholder scan:** Zero TBD/TODO. Wszystkie Config wartości mają konkretne liczby (albo explicit user-tunes w step Verify).

**Type consistency:** `findOrCreateLounger`, `attachPedToLounger`, `applyAppearancePreset`, `spawnActorPed`, `destroyActorPed`, `hidePlayerOffMap` — wszystkie konsystentne między taskami.

**Gap check:** `Config.OnboardingFlood` definiowany w Task 3, używany w Task 10. `Config.OnboardingTimings` tak samo. `offMapCoords` definiowany w Task 3, używany w Task 8 (`hidePlayerOffMap`). `actorPed` state declaration (Task 8), używane przez export (Task 9). OK.

Plan kompletny.
