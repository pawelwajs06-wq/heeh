# `lotusrp_intro` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Zbudować resource `lotusrp_intro` realizujący 5-sekundową cutscenkę dronem (z dźwigiem, SWAT-em i helikopterem) między splashem `lotusrp_splash` a charselectem `lotusrp_charselect`, z płynną integracją smart skin swapu (M↔F) i optymalizacją per-klient dla 200 graczy.

**Architecture:** Single client-side resource z modularną strukturą (scene/camera/appearance/main + server.lua). Wszystkie entity non-networked, każdy klient w swoim routing buckecie. Lifecycle: `lotusrp:splash:finished` → fetch char → setup → 5s cam flight → `lotusrp:intro:finished` → charselect overlay → `lotusrp:charselect:confirmed` → teardown → real spawn.

**Tech Stack:** FiveM (Lua, cerulean fxv), qbx_core (DB integration), oxmysql, native NUI (no framework). Spec ref: [`docs/superpowers/specs/2026-04-25-intro-cutscene-design.md`](../specs/2026-04-25-intro-cutscene-design.md).

**Konwencje plików:**
```
lotusrp_intro/
├── fxmanifest.lua
├── config.lua
├── client/
│   ├── scene.lua          (entity spawn/teardown, world state)
│   ├── camera.lua         (waypoint flight, interpolation)
│   ├── appearance.lua     (smart skin swap M↔F + same-gender)
│   └── main.lua           (orchestrator, event handlers, exports, skip)
└── server.lua             (fetchCharacters, anti-cheat gates)
```

**Wymagane modyfikacje istniejących plików:**
- `lotusrp_charselect/fxmanifest.lua:11` — `'lotusrp_spawn'` → `'lotusrp_intro'`
- `lotusrp_charselect/client.lua` — listener na `lotusrp:intro:finished`, wywołania exports `lotusrp_intro`

---

## Task 1: Resource scaffold (fxmanifest + struktura katalogów)

**Files:**
- Create: `lotusrp_intro/fxmanifest.lua`

- [ ] **Step 1: Utwórz katalog resource'a**

```bash
mkdir -p "lotusrp_intro/client"
```

- [ ] **Step 2: Napisz fxmanifest.lua**

```lua
fx_version 'cerulean'
game 'gta5'

author 'LotusRP'
description 'LotusRP Intro - 5s drone cutscene before charselect'
version '1.0.0'

dependencies {
    'lotusrp_shared',
    'lotusrp_splash',
    'qbx_core',
    'oxmysql',
}

shared_scripts {
    'config.lua',
}

client_scripts {
    'client/scene.lua',
    'client/camera.lua',
    'client/appearance.lua',
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua',
}
```

- [ ] **Step 3: Smoke test — resource ładuje się bez błędów**

W konsoli serwera FiveM:
```
ensure lotusrp_intro
```
Expected: `Started resource lotusrp_intro` bez czerwonych errorów. Klient nic nie robi (jeszcze nie ma logiki) — to OK.

- [ ] **Step 4: Commit**

```bash
git add lotusrp_intro/fxmanifest.lua
git commit -m "feat(intro): scaffold lotusrp_intro resource manifest"
```

---

## Task 2: Config.lua — pełna konfiguracja

**Files:**
- Create: `lotusrp_intro/config.lua`

- [ ] **Step 1: Napisz config.lua zgodnie ze spec sekcja 10**

```lua
Config = {}

Config.Debug = false

Config.RoutingBucket = {
    offset = 1000,
}

Config.PlayerPed = {
    coords = vector3(-171.7930, -1002.9616, 296.2059),
    heading = 39.49,
    scenario = 'WORLD_HUMAN_SIT_LEDGE',
    defaultModel = 'mp_m_freemode_01',
    appearanceUpdateRateLimitMs = 200,
}

Config.SwatCop = {
    coords = vector3(-168.6736, -1002.1746, 296.2059),
    heading = 113.51,
    model = 's_m_y_swat_01',
    weapon = 'weapon_carbinerifle',
}

Config.Helicopter = {
    coords = vector3(-168.2304, -996.8246, 317.4810),
    heading = 153.38,
    model = 'polmav',
    searchlight = true,
    siren = true,
}

Config.Camera = {
    waypoints = {
        { coords = vector3(-205.9452, -943.2021, 313.0765), fov = 60.0 },
        { coords = vector3(-188.1336, -975.0428, 303.0235), fov = 50.0 },
        { coords = vector3(-174.1641, -998.8011, 297.2723), fov = 40.0 },
    },
    lookAt = vector3(-171.7930, -1002.9616, 296.2059),
    segmentDurations = { 2000, 3000 },
    fadeInMs = 400,
    fadeOutMs = 600,
}

Config.WorldState = {
    timeH = 17,
    timeM = 0,
    weather = 'EXTRASUNNY',
}

Config.Streaming = {
    preStreamRadius = 60.0,
    preStreamTimeoutMs = 5000,
    modelLoadTimeoutMs = 5000,
}

Config.RealPlayer = {
    offMapCoords = vector3(0.0, 0.0, -500.0),
}

Config.Skip = {
    kvpKey = 'lotusrp_intro_seen',
    skipKey = 22,  -- Spacebar
    fastFadeMs = 400,
}

Config.Onboarding = {
    splashMinMs = 3500,
    introMinMs = 4500,
    introMinMsWithSkip = 100,
}

Config.AntiFlood = {
    maxInvalidEventsPer5s = 10,
    confirmRateLimitMs = 2000,
    fetchCharactersMaxPerSession = 1,
}
```

- [ ] **Step 2: Smoke test — config ładuje się**

```
ensure lotusrp_intro
```
W F8 wpisz: `print(json.encode(Config.PlayerPed))`. Expected: pełny obiekt PlayerPed z koordami.

- [ ] **Step 3: Commit**

```bash
git add lotusrp_intro/config.lua
git commit -m "feat(intro): add config with scene/camera/anti-cheat parameters"
```

---

## Task 3: Server-side fetchCharacters

**Files:**
- Create: `lotusrp_intro/server.lua`

- [ ] **Step 1: Napisz server.lua z fetchCharacters event**

```lua
local fetchedSessions = {}  -- [src] = true (1× per session)

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:server] ' .. tostring(msg))
    end
end

-- Anti-flood / sanity check helper
local function isValidSource(src)
    return src and src > 0 and GetPlayerName(src) ~= nil
end

RegisterNetEvent('lotusrp:intro:fetchCharacters', function()
    local src = source
    if not isValidSource(src) then return end

    -- Anti-flood: max 1 fetch per session
    if fetchedSessions[src] then
        debug('FLOOD: fetchCharacters powtórzony dla src=' .. src)
        return
    end
    fetchedSessions[src] = true

    local license = GetPlayerIdentifierByType(src, 'license')
    if not license then
        debug('FAIL: brak license identifier dla src=' .. src)
        TriggerClientEvent('lotusrp:intro:charactersResponse', src, nil)
        return
    end

    -- qbx_core schema: players.license, players.skin (JSON), players.charinfo (JSON)
    local result = MySQL.query.await(
        'SELECT skin, charinfo FROM players WHERE license = ? ORDER BY citizenid ASC LIMIT 1',
        { license }
    )

    if result and result[1] and result[1].skin then
        local ok, skin = pcall(json.decode, result[1].skin)
        local ok2, charinfo = pcall(json.decode, result[1].charinfo or '{}')
        if ok and skin then
            local gender = (charinfo and charinfo.gender) or 0
            debug('OK: zwracam slot 1 skin dla src=' .. src .. ' gender=' .. tostring(gender))
            TriggerClientEvent('lotusrp:intro:charactersResponse', src, {
                skin = skin,
                gender = gender,
            })
            return
        end
    end

    debug('OK: brak postaci dla src=' .. src .. ', wysyłam nil (nowy gracz)')
    TriggerClientEvent('lotusrp:intro:charactersResponse', src, nil)
end)

AddEventHandler('playerDropped', function()
    local src = source
    fetchedSessions[src] = nil
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        fetchedSessions = {}
    end
end)
```

- [ ] **Step 2: Smoke test — verify schema fetchCharacters**

W konsoli serwera FiveM jako admin:
```
restart lotusrp_intro
```
Następnie z konta gracza w F8:
```
TriggerServerEvent('lotusrp:intro:fetchCharacters')
RegisterNetEvent('lotusrp:intro:charactersResponse', function(data) print('RESP:', json.encode(data)) end)
```
Expected: `RESP: { "skin": {...}, "gender": 0 }` jeśli gracz ma postać, lub `RESP: null` jeśli nowy.

**⚠️ Verify qbx_core schema:** Jeśli kolumny `skin`/`charinfo` nie istnieją w `players`, sprawdź schemat — qbx może używać oddzielnej tabeli `playerskins`. Adaptuj query w razie potrzeby.

- [ ] **Step 3: Commit**

```bash
git add lotusrp_intro/server.lua
git commit -m "feat(intro): server-side fetchCharacters with qbx schema lookup"
```

---

## Task 4: Server anti-cheat gates (intro min-time, charselect rate limit)

**Files:**
- Modify: `lotusrp_intro/server.lua` (append)

- [ ] **Step 1: Dopisz min-time gate dla intro:finished**

Dodaj na koniec `server.lua`:

```lua
-- Per-client state for anti-cheat gates
local clientState = {}  -- [src] = { splashFinishedAt, introFinishedAt, lastConfirmAt, invalidEventsWindow }

local function getOrInitState(src)
    if not clientState[src] then
        clientState[src] = {
            splashFinishedAt = 0,
            introFinishedAt = 0,
            lastConfirmAt = 0,
            invalidEventsWindow = {},
        }
    end
    return clientState[src]
end

local function recordInvalidEvent(src, reason)
    local state = getOrInitState(src)
    local now = GetGameTimer()
    table.insert(state.invalidEventsWindow, now)

    -- Trim events older than 5s
    local cutoff = now - 5000
    local fresh = {}
    for _, ts in ipairs(state.invalidEventsWindow) do
        if ts >= cutoff then table.insert(fresh, ts) end
    end
    state.invalidEventsWindow = fresh

    debug('INVALID(' .. tostring(reason) .. ') src=' .. src .. ' count=' .. #fresh)

    if #fresh > Config.AntiFlood.maxInvalidEventsPer5s then
        DropPlayer(src, 'lotusrp:antiflood — too many invalid events')
    end
end

-- Klient sygnalizuje splash:finished (timestamp source dla intro min-time gate)
RegisterNetEvent('lotusrp:intro:splashAck', function()
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    state.splashFinishedAt = GetGameTimer()
    debug('splashAck src=' .. src)
end)

-- Klient sygnalizuje intro:finished (musi być >= introMinMs po splashAck, chyba że skipped)
RegisterNetEvent('lotusrp:intro:finishedAck', function(skipped)
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    local now = GetGameTimer()
    local elapsed = now - state.splashFinishedAt

    local minMs = skipped and Config.Onboarding.introMinMsWithSkip or Config.Onboarding.introMinMs
    if elapsed < minMs then
        recordInvalidEvent(src, 'introFinishedAck too early (' .. elapsed .. 'ms < ' .. minMs .. ')')
        return
    end

    state.introFinishedAt = now
    debug('introFinishedAck OK src=' .. src .. ' elapsed=' .. elapsed .. 'ms skipped=' .. tostring(skipped))
end)

-- Charselect confirm — rate limited
RegisterNetEvent('lotusrp:charselect:confirmed', function(slot)
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    local now = GetGameTimer()

    if state.introFinishedAt == 0 then
        recordInvalidEvent(src, 'confirm before intro finished')
        return
    end

    if now - state.lastConfirmAt < Config.AntiFlood.confirmRateLimitMs then
        recordInvalidEvent(src, 'confirm rate limit (' .. (now - state.lastConfirmAt) .. 'ms)')
        return
    end
    state.lastConfirmAt = now

    if type(slot) ~= 'number' or slot < 1 or slot > 5 then
        recordInvalidEvent(src, 'invalid slot=' .. tostring(slot))
        return
    end

    debug('confirm OK src=' .. src .. ' slot=' .. slot)
    TriggerClientEvent('lotusrp:charselect:confirmedAck', src, slot)
end)

AddEventHandler('playerDropped', function()
    local src = source
    clientState[src] = nil
end)
```

- [ ] **Step 2: Smoke test — gate odrzuca zbyt szybki ACK**

W F8 jako gracz:
```lua
TriggerServerEvent('lotusrp:intro:splashAck')
Wait(100)
TriggerServerEvent('lotusrp:intro:finishedAck', false)  -- powinno zostać odrzucone (100ms < 4500ms)
```
Expected w server console: `INVALID(introFinishedAck too early (100ms < 4500))`.

Następnie test z `skipped=true` (po pierwszym joinie KVP=seen, gracz spamuje):
```lua
TriggerServerEvent('lotusrp:intro:splashAck')
Wait(50)
TriggerServerEvent('lotusrp:intro:finishedAck', true)  -- 50ms < 100ms = invalid
```
Expected: `INVALID(introFinishedAck too early (50ms < 100))`.

Po 5+ takich eventach w 5s — `DropPlayer`.

- [ ] **Step 3: Commit**

```bash
git add lotusrp_intro/server.lua
git commit -m "feat(intro): server anti-cheat gates (min-time, rate limit, flood)"
```

---

## Task 5: Scene module — model preload helpers

**Files:**
- Create: `lotusrp_intro/client/scene.lua`

- [ ] **Step 1: Napisz scene.lua z helpers do ładowania modeli**

**Konwencja namespace:** FiveM client_scripts to osobne globalne scope per-plik — nie ma `require()`. Używamy globalnego namespace `LotusIntro` jako bridge między plikami. Każdy plik dopisuje swój sub-namespace (`LotusIntro.Scene`, `LotusIntro.Camera`, `LotusIntro.Appearance`).

```lua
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
```

- [ ] **Step 2: Smoke test — preload nie crashuje**

```
ensure lotusrp_intro
```
W F8: `LotusIntro.Scene.preloadAllModels()`.
Expected: brak errorów. W F8 sprawdź: `print(HasModelLoaded(GetHashKey('polmav')))` → `true`.

- [ ] **Step 3: Commit**

```bash
git add lotusrp_intro/client/scene.lua
git commit -m "feat(intro): scene module with model preload helpers"
```

---

## Task 6: Scene module — player ped spawn z WORLD_HUMAN_SIT_LEDGE + apply skin helpers

**Files:**
- Modify: `lotusrp_intro/client/scene.lua` (append)

- [ ] **Step 1: Dopisz funkcje apply skin (component variation, head overlay, head blend)**

Dodaj do `LotusIntro.Scene`:

```lua
-- qbx_core skin format support
-- skinData może mieć: components[i] = {drawable, texture}, head[i] = {value, opacity}, blend = {...}
function LotusIntro.Scene.applyComponents(ped, skinData)
    if not skinData or not skinData.components then return end
    for compId, data in pairs(skinData.components) do
        local id = tonumber(compId)
        if id then
            SetPedComponentVariation(ped, id, data.drawable or 0, data.texture or 0, 0)
        end
    end
end

function LotusIntro.Scene.applyHeadOverlay(ped, skinData)
    if not skinData or not skinData.headOverlays then return end
    for overlayId, data in pairs(skinData.headOverlays) do
        local id = tonumber(overlayId)
        if id then
            SetPedHeadOverlay(ped, id, data.value or 0, data.opacity or 1.0)
            if data.color then
                SetPedHeadOverlayColor(ped, id, data.colorType or 1, data.color, data.secondColor or 0)
            end
        end
    end
end

function LotusIntro.Scene.applyHeadBlend(ped, skinData)
    if not skinData or not skinData.headBlend then return end
    local b = skinData.headBlend
    SetPedHeadBlendData(
        ped,
        b.shapeFirst or 0, b.shapeSecond or 0, b.shapeThird or 0,
        b.skinFirst or 0, b.skinSecond or 0, b.skinThird or 0,
        b.shapeMix or 0.5, b.skinMix or 0.5, b.thirdMix or 0.0,
        false
    )
end

-- Default fallback dla nowych graczy bez postaci
function LotusIntro.Scene.applyDefaultSkin(ped, gender)
    -- Minimal sensible default — biała koszulka, jeansy
    SetPedComponentVariation(ped, 0, 0, 0, 0)   -- face
    SetPedComponentVariation(ped, 2, 0, 0, 0)   -- hair
    SetPedComponentVariation(ped, 3, 0, 0, 0)   -- torso
    SetPedComponentVariation(ped, 4, 0, 0, 0)   -- legs
    SetPedComponentVariation(ped, 6, 0, 0, 0)   -- shoes
    SetPedComponentVariation(ped, 8, 15, 0, 0)  -- undershirt
    SetPedComponentVariation(ped, 11, 15, 0, 0) -- torso2
end
```

- [ ] **Step 2: Dopisz `spawnPlayerPed(skinData, gender)`**

```lua
function LotusIntro.Scene.spawnPlayerPed(skinData, gender)
    local modelName = (gender == 1) and 'mp_f_freemode_01' or 'mp_m_freemode_01'
    local hash = LotusIntro.Scene.loadModelAsync(modelName)
    if not hash then
        debug('spawnPlayerPed FAIL: model load failed')
        return nil
    end

    local pos = Config.PlayerPed.coords
    local ped = CreatePed(4, hash, pos.x, pos.y, pos.z - 1.0, Config.PlayerPed.heading, false, true)
    if not DoesEntityExist(ped) then
        debug('spawnPlayerPed FAIL: CreatePed returned invalid')
        return nil
    end

    SetEntityInvincible(ped, true)
    SetEntityCollision(ped, false, false)
    SetPedCanRagdoll(ped, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityAsMissionEntity(ped, true, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedConfigFlag(ped, 32, true) -- ped używa pełnych anim sets

    -- Apply skin albo fallback
    if skinData then
        LotusIntro.Scene.applyHeadBlend(ped, skinData)
        LotusIntro.Scene.applyComponents(ped, skinData)
        LotusIntro.Scene.applyHeadOverlay(ped, skinData)
    else
        LotusIntro.Scene.applyDefaultSkin(ped, gender or 0)
    end

    -- Scenariusz "siedzenie z nogami w dół"
    Wait(100)
    ClearPedTasks(ped)
    Wait(100)
    TaskStartScenarioInPlace(ped, Config.PlayerPed.scenario, 0, true)

    LotusIntro.Scene.setPlayerPed(ped)
    debug('player ped spawned: handle=' .. ped .. ' model=' .. modelName)
    return ped
end
```

- [ ] **Step 3: Smoke test — ped pojawia się i siedzi**

W F8:
```lua
LotusIntro.Scene.preloadAllModels()
Wait(2000)
local ped = LotusIntro.Scene.spawnPlayerPed(nil, 0)
print('ped:', ped, 'pos:', GetEntityCoords(ped))
SetEntityCoords(PlayerPedId(), -171.7930, -1002.9616, 296.2059)
```
Po teleporcie noclipuj na obok i sprawdź wzrokowo: ped siedzi na krawędzi z nogami zwisającymi w dół.

**Możliwy issue:** scenariusz `WORLD_HUMAN_SIT_LEDGE` wymaga że pod pedem nie ma kolizji (siedzi "w powietrzu" wisząc nogami). Jeśli ped stoi zamiast siedzieć — zaaplikuj fallback z spec sekcji 13 (custom anim z `amb@world_human_sit_ledge_drinking@male@smoking@idle_a`).

- [ ] **Step 4: Cleanup**

```lua
DeleteEntity(ped)
```

- [ ] **Step 5: Commit**

```bash
git add lotusrp_intro/client/scene.lua
git commit -m "feat(intro): player ped spawn with sit-ledge scenario + skin helpers"
```

---

## Task 7: Scene module — SWAT cop + helicopter spawn

**Files:**
- Modify: `lotusrp_intro/client/scene.lua` (append)

- [ ] **Step 1: Dopisz `spawnSwatCop(playerPed)`**

```lua
function LotusIntro.Scene.spawnSwatCop(playerPed)
    local hash = LotusIntro.Scene.loadModelAsync(Config.SwatCop.model)
    if not hash then
        debug('spawnSwatCop FAIL: model load failed (' .. Config.SwatCop.model .. ')')
        return nil
    end

    local pos = Config.SwatCop.coords
    local cop = CreatePed(4, hash, pos.x, pos.y, pos.z - 1.0, Config.SwatCop.heading, false, true)
    if not DoesEntityExist(cop) then
        debug('spawnSwatCop FAIL: CreatePed returned invalid')
        return nil
    end

    SetEntityInvincible(cop, true)
    SetPedCanRagdoll(cop, false)
    SetBlockingOfNonTemporaryEvents(cop, true)
    SetEntityAsMissionEntity(cop, true, true)
    SetPedAccuracy(cop, 100)

    -- Daj broń
    GiveWeaponToPed(cop, GetHashKey(Config.SwatCop.weapon), 250, false, true)

    -- Aim na peda gracza
    if playerPed and DoesEntityExist(playerPed) then
        TaskAimGunAtEntity(cop, playerPed, -1, false)
    end

    entities.swatCop = cop
    debug('SWAT cop spawned: handle=' .. cop)
    return cop
end
```

- [ ] **Step 2: Dopisz `spawnHelicopter()`**

```lua
function LotusIntro.Scene.spawnHelicopter()
    local hash = LotusIntro.Scene.loadModelAsync(Config.Helicopter.model)
    if not hash then
        debug('spawnHelicopter FAIL: ' .. Config.Helicopter.model .. ' load failed — DEGRADED scene without heli')
        return nil
    end

    local pos = Config.Helicopter.coords
    local heli = CreateVehicle(hash, pos.x, pos.y, pos.z, Config.Helicopter.heading, false, true)
    if not DoesEntityExist(heli) then
        debug('spawnHelicopter FAIL: CreateVehicle returned invalid')
        return nil
    end

    SetVehicleEngineOn(heli, true, true, false)
    SetHeliBladesFullSpeed(heli)
    FreezeEntityPosition(heli, true)
    SetEntityInvincible(heli, true)
    SetEntityAsMissionEntity(heli, true, true)

    if Config.Helicopter.searchlight then
        SetVehicleSearchlight(heli, true, true)
    end
    if Config.Helicopter.siren then
        SetVehicleSiren(heli, true)
    end

    entities.helicopter = heli
    debug('helicopter spawned: handle=' .. heli)
    return heli
end
```

- [ ] **Step 3: Smoke test — cop celuje, heli wisi z reflektorem**

W F8:
```lua
LotusIntro.Scene.preloadAllModels()
Wait(2000)
local ped = LotusIntro.Scene.spawnPlayerPed(nil, 0)
local cop = LotusIntro.Scene.spawnSwatCop(ped)
local heli = LotusIntro.Scene.spawnHelicopter()
SetEntityCoords(PlayerPedId(), -171.79, -1002.96, 296.20)
print('all spawned. teleporting near...')
```
Wzrokowo:
- Cop stoi w SWAT mundurze, trzyma karabin, celuje w peda
- Heli wisi 20m wyżej, rotory się kręcą, syrena z migającymi światłami, reflektor świeci w dół

- [ ] **Step 4: Cleanup**

```lua
DeleteEntity(ped); DeleteEntity(cop); DeleteEntity(heli)
```

- [ ] **Step 5: Commit**

```bash
git add lotusrp_intro/client/scene.lua
git commit -m "feat(intro): SWAT cop with aim + polmav helicopter with searchlight"
```

---

## Task 8: Scene module — world state (time/weather/wind) + world pop disable loop

**Files:**
- Modify: `lotusrp_intro/client/scene.lua` (append)

- [ ] **Step 1: Dopisz `setupWorldState()` i `clearWorldState()`**

```lua
function LotusIntro.Scene.setupWorldState()
    NetworkOverrideClockTime(Config.WorldState.timeH, Config.WorldState.timeM, 0)
    SetWeatherTypeNowPersist(Config.WorldState.weather)
    SetWeatherTypePersist(Config.WorldState.weather)
    SetWeatherTypeNow(Config.WorldState.weather)
    ClearOverrideWeather()
    SetWeatherTypePersist(Config.WorldState.weather)  -- redundant safety
    SetWind(0.0)
    SetWindSpeed(0.0)
    SetWindDirection(0.0)
    debug('world state set: time=' .. Config.WorldState.timeH .. ':00 weather=' .. Config.WorldState.weather)
end

function LotusIntro.Scene.clearWorldState()
    NetworkClearClockTimeOverride()
    ClearWeatherTypePersist()
    ClearOverrideWeather()
    debug('world state cleared')
end
```

- [ ] **Step 2: Dopisz `startWorldPopulationDisableLoop()` i `stopWorldPopulationDisableLoop()`**

```lua
function LotusIntro.Scene.startWorldPopulationDisableLoop()
    if worldPopActive then return end
    worldPopActive = true

    worldPopThread = CreateThread(function()
        while worldPopActive do
            SetPedDensityMultiplierThisFrame(0.0)
            SetVehicleDensityMultiplierThisFrame(0.0)
            SetRandomVehicleDensityMultiplierThisFrame(0.0)
            SetParkedVehicleDensityMultiplierThisFrame(0.0)
            SetScenarioPedDensityMultiplierThisFrame(0.0, 0.0)
            Wait(0)
        end
    end)
    debug('world pop disable loop started')
end

function LotusIntro.Scene.stopWorldPopulationDisableLoop()
    worldPopActive = false
    worldPopThread = nil
    debug('world pop disable loop stopped')
end
```

- [ ] **Step 3: Smoke test — czas i pogoda zmieniają się**

W F8:
```lua
LotusIntro.Scene.setupWorldState()
print('hour:', GetClockHours(), 'weather:', GetPrevWeatherTypeHashName())
LotusIntro.Scene.startWorldPopulationDisableLoop()
Wait(3000)
LotusIntro.Scene.stopWorldPopulationDisableLoop()
LotusIntro.Scene.clearWorldState()
```
Expected: `hour: 17 weather: extrasunny`. Po starcie pętli noclipuj — brak randomowych pedów/aut przez 3s.

- [ ] **Step 4: Commit**

```bash
git add lotusrp_intro/client/scene.lua
git commit -m "feat(intro): world state override + population disable loop"
```

---

## Task 9: Scene module — pre-streaming + real player handling + TeardownScene

**Files:**
- Modify: `lotusrp_intro/client/scene.lua` (append)

- [ ] **Step 1: Dopisz `preStreamSceneArea()`**

```lua
function LotusIntro.Scene.preStreamSceneArea()
    local p = Config.PlayerPed.coords
    NewLoadSceneStartSphere(p.x, p.y, p.z, Config.Streaming.preStreamRadius, 0)
    local deadline = GetGameTimer() + Config.Streaming.preStreamTimeoutMs
    while not IsNewLoadSceneLoaded() and GetGameTimer() < deadline do
        Wait(0)
    end
    NewLoadSceneStop()
    if IsNewLoadSceneLoaded() then
        debug('pre-stream OK')
    else
        debug('pre-stream TIMEOUT — degraded')
    end
end
```

- [ ] **Step 2: Dopisz `hideRealPlayerPed()` i `restoreRealPlayerPed()`**

```lua
function LotusIntro.Scene.hideRealPlayerPed()
    if realPlayerHidden then return end
    realPlayerHidden = true

    local realPed = PlayerPedId()
    local off = Config.RealPlayer.offMapCoords
    SetEntityCoords(realPed, off.x, off.y, off.z, false, false, false, false)
    SetEntityVisible(realPed, false, false)
    SetEntityAlpha(realPed, 0, false)
    FreezeEntityPosition(realPed, true)
    SetEntityInvincible(realPed, true)
    SetEntityCollision(realPed, false, false)
    SetPlayerInvincible(PlayerId(), true)
    debug('real player hidden + offmap')
end

function LotusIntro.Scene.restoreRealPlayerPed()
    if not realPlayerHidden then return end
    realPlayerHidden = false

    local realPed = PlayerPedId()
    SetEntityVisible(realPed, true, false)
    SetEntityAlpha(realPed, 255, false)
    ResetEntityAlpha(realPed)
    FreezeEntityPosition(realPed, false)
    SetEntityCollision(realPed, true, true)
    SetEntityInvincible(realPed, false)
    SetPlayerInvincible(PlayerId(), false)
    debug('real player restored')
end
```

- [ ] **Step 3: Dopisz `teardownScene()` (pełny cleanup)**

```lua
function LotusIntro.Scene.teardownScene()
    debug('teardownScene START')

    -- Stop world pop loop
    LotusIntro.Scene.stopWorldPopulationDisableLoop()

    -- Delete spawned entities (kolejność: ped → cop → heli żeby cop nie szukał aim target)
    if entities.swatCop and DoesEntityExist(entities.swatCop) then
        ClearPedTasks(entities.swatCop)
        DeleteEntity(entities.swatCop)
    end
    entities.swatCop = nil

    if entities.playerPed and DoesEntityExist(entities.playerPed) then
        ClearPedTasks(entities.playerPed)
        DeleteEntity(entities.playerPed)
    end
    entities.playerPed = nil

    if entities.helicopter and DoesEntityExist(entities.helicopter) then
        DeleteEntity(entities.helicopter)
    end
    entities.helicopter = nil

    -- Clear world overrides
    LotusIntro.Scene.clearWorldState()

    -- Restore real player
    LotusIntro.Scene.restoreRealPlayerPed()

    debug('teardownScene DONE')
end

function LotusIntro.Scene.getEntitiesAll()
    return entities
end
```

- [ ] **Step 4: Smoke test — full lifecycle: setup → wait → teardown**

W F8:
```lua
LotusIntro.Scene.preloadAllModels()
Wait(2000)
LotusIntro.Scene.preStreamSceneArea()
LotusIntro.Scene.hideRealPlayerPed()
local ped = LotusIntro.Scene.spawnPlayerPed(nil, 0)
LotusIntro.Scene.spawnSwatCop(ped)
LotusIntro.Scene.spawnHelicopter()
LotusIntro.Scene.setupWorldState()
LotusIntro.Scene.startWorldPopulationDisableLoop()

-- Sprawdź wzrokowo (teleport z innego okna):
-- SetEntityCoords(PlayerPedId(), -171.79, -1002.96, 296.20)

Wait(8000)
LotusIntro.Scene.teardownScene()
print('teardown done. entities:', json.encode(LotusIntro.Scene.getEntitiesAll()))
```
Expected: po teardown wszystkie entities = nil, gracz wraca na widok normalny, no orphans.

- [ ] **Step 5: Commit**

```bash
git add lotusrp_intro/client/scene.lua
git commit -m "feat(intro): pre-streaming, real player handling, full teardown"
```

---

## Task 10: Camera module — waypoint setup + 2-segment interpolation

**Files:**
- Create: `lotusrp_intro/client/camera.lua`

- [ ] **Step 1: Napisz camera.lua z `LotusIntro.Camera`**

```lua
LotusIntro = LotusIntro or {}
LotusIntro.Camera = {}

local cams = {}  -- list of created cameras for cleanup
local currentCam = nil
local sceneCameraHandle = nil  -- final cam (W3) handed off do charselect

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

-- Skip case: teleport kamery na W3 instant (po fade)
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
```

- [ ] **Step 2: Smoke test — drone flight 5s**

Najpierw setup sceny w F8:
```lua
LotusIntro.Scene.preloadAllModels(); Wait(2000)
LotusIntro.Scene.preStreamSceneArea()
LotusIntro.Scene.hideRealPlayerPed()
local ped = LotusIntro.Scene.spawnPlayerPed(nil, 0)
LotusIntro.Scene.spawnSwatCop(ped)
LotusIntro.Scene.spawnHelicopter()
LotusIntro.Scene.setupWorldState()
LotusIntro.Scene.startWorldPopulationDisableLoop()
Wait(500)

-- Cam flight
local finalCam, skipped = LotusIntro.Camera.flyDroneSequence(nil)
print('flight done. skipped=', skipped, 'cam=', finalCam)

Wait(3000)  -- pokazuje finałowy kadr
LotusIntro.Camera.destroyAll()
LotusIntro.Scene.teardownScene()
```

Expected:
- 0-2s: kamera startuje daleko, leci medium
- 2-5s: kamera dojeżdża blisko peda
- Po 5s: zostaje na W3 z pedem siedzącym, cop celuje, heli z boku w kadrze

Jeśli kadr finałowy nie jest wycentrowany na pedzie — sprawdź czy `Config.Camera.lookAt` faktycznie jest na pozycji peda (powinno być `vector3(-171.7930, -1002.9616, 296.2059)`).

- [ ] **Step 3: Update fxmanifest.lua żeby ładował camera.lua**

Już jest `'client/camera.lua'` w `client_scripts` z Task 1. Nic do zrobienia.

- [ ] **Step 4: Commit**

```bash
git add lotusrp_intro/client/camera.lua
git commit -m "feat(intro): camera module with 5s drone flight + skip support"
```

---

## Task 11: Appearance module — same-gender component swap

**Files:**
- Create: `lotusrp_intro/client/appearance.lua`

- [ ] **Step 1: Napisz appearance.lua z rate limiting i same-gender swap**

```lua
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
```

- [ ] **Step 2: Smoke test — same-gender swap nie respawnuje**

```lua
LotusIntro.Scene.preloadAllModels(); Wait(2000)
local ped = LotusIntro.Scene.spawnPlayerPed(nil, 0)  -- mp_m_freemode_01
print('ped before:', ped, 'model:', GetEntityModel(ped))

-- Same gender update
LotusIntro.Appearance.updatePreviewPed({
    components = { [3] = {drawable=15, texture=0}, [11] = {drawable=43, texture=0} }
}, 0)

local ped2 = LotusIntro.Scene.getEntitiesAll().playerPed
print('ped after:', ped2, 'same?', ped == ped2)
-- Expected: ped == ped2 (TEN SAM HANDLE), nowe ciuchy zaaplikowane

DeleteEntity(ped)
```

- [ ] **Step 3: Commit**

```bash
git add lotusrp_intro/client/appearance.lua
git commit -m "feat(intro): same-gender component swap with rate limiting"
```

---

## Task 12: Appearance module — M↔F respawn z mask

**Files:**
- Modify: `lotusrp_intro/client/appearance.lua` (append)

- [ ] **Step 1: Dopisz `crossGenderSwap`**

```lua
function LotusIntro.Appearance.crossGenderSwap(oldPed, skinData, gender, targetModel)
    -- Models są preloaded → instant CreatePed
    if not HasModelLoaded(targetModel) then
        debug('crossGenderSwap WARN: target model nie jest preloaded, request now')
        local hash = LotusIntro.Scene.loadModelAsync(targetModel, 1000)
        if not hash then
            debug('crossGenderSwap FAIL: target model load failed')
            return false
        end
    end

    -- Mikro NUI fade żeby zamaskować swap
    SendNUIMessage({
        action = 'previewSwapMask',
        durationMs = 150,
    })

    local pos = Config.PlayerPed.coords
    local newPed = CreatePed(4, targetModel, pos.x, pos.y, pos.z - 1.0, Config.PlayerPed.heading, false, true)

    if not DoesEntityExist(newPed) then
        debug('crossGenderSwap FAIL: CreatePed invalid')
        return false
    end

    SetEntityInvincible(newPed, true)
    SetEntityCollision(newPed, false, false)
    SetPedCanRagdoll(newPed, false)
    SetBlockingOfNonTemporaryEvents(newPed, true)
    SetEntityAsMissionEntity(newPed, true, true)
    SetPedFleeAttributes(newPed, 0, false)
    SetPedConfigFlag(newPed, 32, true)

    -- Apply skin
    if skinData then
        LotusIntro.Scene.applyHeadBlend(newPed, skinData)
        LotusIntro.Scene.applyComponents(newPed, skinData)
        LotusIntro.Scene.applyHeadOverlay(newPed, skinData)
    else
        LotusIntro.Scene.applyDefaultSkin(newPed, gender)
    end

    -- Anim na nowym
    Wait(50)
    ClearPedTasks(newPed)
    Wait(50)
    TaskStartScenarioInPlace(newPed, Config.PlayerPed.scenario, 0, true)

    -- Cop musi przekierować aim na nowego peda
    local entities = LotusIntro.Scene.getEntitiesAll()
    if entities.swatCop and DoesEntityExist(entities.swatCop) then
        ClearPedTasks(entities.swatCop)
        TaskAimGunAtEntity(entities.swatCop, newPed, -1, false)
    end

    -- Aktualizuj referencję
    LotusIntro.Scene.setPlayerPed(newPed)

    -- Dopiero teraz: usuń starego peda
    Wait(100)
    if DoesEntityExist(oldPed) then
        ClearPedTasks(oldPed)
        DeleteEntity(oldPed)
    end

    debug('crossGenderSwap done: oldHandle=' .. oldPed .. ' newHandle=' .. newPed)
    return true
end
```

- [ ] **Step 2: Smoke test — M→F swap z fade mask**

Pre-warunek: charselect (lub testowy NUI panel) musi handlować `previewSwapMask` action. Tymczasowo można skipnąć NUI i tylko sprawdzić wymianę pedów:

```lua
LotusIntro.Scene.preloadAllModels(); Wait(2000)
local oldHandle = LotusIntro.Scene.spawnPlayerPed(nil, 0)
print('M ped:', oldHandle, 'model:', GetEntityModel(oldHandle))
Wait(1000)

LotusIntro.Appearance.updatePreviewPed(nil, 1)  -- gender=1 → F
Wait(500)

local newHandle = LotusIntro.Scene.getEntitiesAll().playerPed
print('F ped:', newHandle, 'model:', GetEntityModel(newHandle))
print('different?:', oldHandle ~= newHandle)
print('old still exists?:', DoesEntityExist(oldHandle))  -- false po 100ms cleanup
```

Expected: nowy handle różny od starego, model = `mp_f_freemode_01` hash, stary już nie istnieje.

- [ ] **Step 3: Commit**

```bash
git add lotusrp_intro/client/appearance.lua
git commit -m "feat(intro): cross-gender ped respawn with NUI mask + cop aim retarget"
```

---

## Task 13: Main client — event chain orchestrator

**Files:**
- Create: `lotusrp_intro/client/main.lua`

- [ ] **Step 1: Napisz main.lua z full lifecycle**

```lua
LotusIntro = LotusIntro or {}
LotusIntro.Main = {}

local introFinished = false
local introInProgress = false
local skipRequested = false
local fetchedCharData = nil  -- { skin, gender } albo nil

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:main] ' .. tostring(msg))
    end
end

local function isSkipAvailable()
    return GetResourceKvpString(Config.Skip.kvpKey) == '1'
end

local function markSkipAvailable()
    SetResourceKvp(Config.Skip.kvpKey, '1')
end

local function checkSkipKey()
    return skipRequested or (
        isSkipAvailable() and IsControlJustPressed(0, Config.Skip.skipKey)
    )
end

-- Skip key listener (oddzielny thread, aktywny tylko w trakcie cutscenki)
local function startSkipListener()
    skipRequested = false
    if not isSkipAvailable() then
        debug('skip nieaktywne (pierwsze obejrzenie)')
        return
    end
    CreateThread(function()
        while introInProgress and not skipRequested do
            if IsControlJustPressed(0, Config.Skip.skipKey) then
                skipRequested = true
                debug('SKIP requested via Spacebar')
                return
            end
            Wait(0)
        end
    end)
end

-- Routing bucket isolation - musi być triggerowane przez serwer
RegisterNetEvent('lotusrp:intro:setRoutingBucket', function(bucket)
    -- Server bumpa klienta do unikalnego bucketu PRZED rozpoczęciem
    debug('routing bucket set to ' .. bucket)
end)

-- Główny event chain
AddEventHandler('lotusrp:splash:finished', function()
    if introInProgress or introFinished then
        debug('splash:finished received but intro already in progress/finished, ignoring')
        return
    end
    introInProgress = true
    debug('splash:finished received, starting intro sequence')

    -- ACK do servera (timestamp dla anti-cheat)
    TriggerServerEvent('lotusrp:intro:splashAck')

    -- 1. Fetch character data (async, ze timeoutem)
    fetchedCharData = nil
    TriggerServerEvent('lotusrp:intro:fetchCharacters')
    local fetchDeadline = GetGameTimer() + 3000
    while fetchedCharData == nil and GetGameTimer() < fetchDeadline do
        Wait(50)
    end
    -- fetchedCharData is now: { skin=..., gender=... } albo false (timeout) albo nil (fresh)

    -- 2. Preload models
    LotusIntro.Scene.preloadAllModels()

    -- 3. Pre-stream area (blocking, max 5s)
    LotusIntro.Scene.preStreamSceneArea()

    -- 4. Hide real player off-map
    LotusIntro.Scene.hideRealPlayerPed()

    -- 5. Spawn entities
    local skin = (type(fetchedCharData) == 'table') and fetchedCharData.skin or nil
    local gender = (type(fetchedCharData) == 'table') and (fetchedCharData.gender or 0) or 0
    local playerPed = LotusIntro.Scene.spawnPlayerPed(skin, gender)
    LotusIntro.Scene.spawnSwatCop(playerPed)
    LotusIntro.Scene.spawnHelicopter()

    -- 6. World state + pop disable
    LotusIntro.Scene.setupWorldState()
    LotusIntro.Scene.startWorldPopulationDisableLoop()

    -- 7. Camera setup at W1, render
    -- (cameras created inside flyDroneSequence)

    -- 8. Fade in (splash zostawił czarny screen)
    DoScreenFadeIn(Config.Camera.fadeInMs)

    -- 9. Start skip listener
    startSkipListener()

    -- 10. Drone flight (blocking 5s)
    local finalCam, wasSkipped = LotusIntro.Camera.flyDroneSequence(checkSkipKey)

    if wasSkipped then
        debug('intro SKIPPED, fast-fade and teleport to W3')
        DoScreenFadeOut(Config.Skip.fastFadeMs)
        Wait(Config.Skip.fastFadeMs)
        LotusIntro.Camera.teleportToFinal()
        DoScreenFadeIn(Config.Skip.fastFadeMs)
    end

    -- 11. Mark seen w KVP
    markSkipAvailable()

    -- 12. Fire intro:finished + ACK do servera
    introFinished = true
    introInProgress = false
    TriggerServerEvent('lotusrp:intro:finishedAck', wasSkipped)
    TriggerEvent('lotusrp:intro:finished')
    debug('intro:finished fired')
end)

RegisterNetEvent('lotusrp:intro:charactersResponse', function(data)
    fetchedCharData = data or false  -- false = timeout sentinel, nil = w trakcie
    debug('charactersResponse received: ' .. tostring(data ~= nil))
end)

-- Charselect potwierdza wybór → teardown + spawn handoff
RegisterNetEvent('lotusrp:charselect:confirmedAck', function(slot)
    debug('charselect:confirmedAck, tearing down. slot=' .. tostring(slot))
    DoScreenFadeOut(Config.Camera.fadeOutMs)
    Wait(Config.Camera.fadeOutMs)
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()
    -- Hand off do real spawn
    TriggerEvent('lotusrp:spawn:start', slot)
end)
```

- [ ] **Step 2: Smoke test — full chain**

```bash
restart lotusrp_intro
```

Następnie wyloguj się i zaloguj na serwer. Expected:
1. Loading screen
2. Splash WITAJ NA LOTUSRP (3.2s)
3. Splash kończy się fade-outem
4. Bez prześwitów: rusza cutscenka 5s (drone z daleka, kończy na pedzie na dźwigu)
5. Po 5s kamera stoi na W3, charselect (jeszcze niezintegrowany) — ale event `lotusrp:intro:finished` powinien być widoczny w F8 jeśli dorzucisz `AddEventHandler('lotusrp:intro:finished', function() print('GOT IT!') end)`

- [ ] **Step 3: Commit**

```bash
git add lotusrp_intro/client/main.lua
git commit -m "feat(intro): main orchestrator with full lifecycle + skip integration"
```

---

## Task 14: Main client — exports + onResourceStop safety net

**Files:**
- Modify: `lotusrp_intro/client/main.lua` (append)

- [ ] **Step 1: Dopisz exports**

```lua
-- =====================================================================
-- Eksporty publiczne
-- =====================================================================

exports('GetPreviewPed', function()
    local entities = LotusIntro.Scene.getEntitiesAll()
    return entities.playerPed
end)

exports('GetSceneCamera', function()
    return LotusIntro.Camera.getSceneCamera()
end)

exports('UpdatePreviewPedAppearance', function(skinData, gender)
    return LotusIntro.Appearance.updatePreviewPed(skinData, gender)
end)

exports('TeardownScene', function()
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()
end)

exports('WaitForIntroFinished', function()
    while not introFinished do Wait(100) end
    return true
end)

exports('IsIntroFinished', function()
    return introFinished
end)
```

- [ ] **Step 2: Dopisz onResourceStop safety net**

```lua
-- =====================================================================
-- Safety net — resource stop = full teardown
-- =====================================================================

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end
    debug('onResourceStop: emergency teardown')
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()
end)

-- Debug exports (tylko jeśli Config.Debug = true)
if Config.Debug then
    RegisterCommand('lotus_intro_test', function()
        TriggerEvent('lotusrp:splash:finished')
    end, false)

    RegisterCommand('lotus_intro_teardown', function()
        LotusIntro.Camera.destroyAll()
        LotusIntro.Scene.teardownScene()
        introFinished = false
        introInProgress = false
    end, false)

    RegisterCommand('lotus_intro_status', function()
        print('introFinished=' .. tostring(introFinished) ..
              ' introInProgress=' .. tostring(introInProgress) ..
              ' skipAvailable=' .. tostring(isSkipAvailable()))
    end, false)
end
```

- [ ] **Step 3: Smoke test — restart resource w trakcie cutscenki**

W F8: `Config.Debug = true; ExecuteCommand('refresh')`. Następnie odpal:
```
restart lotusrp_intro
```
Wyloguj-zaloguj — pierwsze wejście na serwer. Zaraz po starcie cutscenki (np. po 1s) wpisz w server console:
```
restart lotusrp_intro
```
Expected: `onResourceStop: emergency teardown` w logach klienta, gracz wraca na widok normalny bez orphanów (heli/cop/ped znikają).

- [ ] **Step 4: Commit**

```bash
git add lotusrp_intro/client/main.lua
git commit -m "feat(intro): public exports + onResourceStop safety net + debug cmds"
```

---

## Task 15: Routing bucket isolation (server-side bump)

**Files:**
- Modify: `lotusrp_intro/server.lua` (append)

- [ ] **Step 1: Dopisz routing bucket setup w server.lua**

```lua
-- =====================================================================
-- Routing bucket isolation per-player
-- =====================================================================

-- Setup gdy gracz dołącza (ale po sesji session start)
AddEventHandler('playerJoining', function()
    local src = source
    -- Defer setup do momentu gdy klient jest gotowy do otrzymywania eventów
    SetTimeout(2000, function()
        if not isValidSource(src) then return end
        local bucket = Config.RoutingBucket.offset + src
        SetPlayerRoutingBucket(src, bucket)
        SetRoutingBucketEntityLockdownMode(bucket, 'inactive')  -- klient może spawnować lokalne entity
        SetRoutingBucketPopulationEnabled(bucket, false)         -- brak NPC/ruchu w buckecie
        debug('routing bucket set: src=' .. src .. ' bucket=' .. bucket)
    end)
end)

-- Reset bucket gdy charselect potwierdzony (przed real spawnem)
RegisterNetEvent('lotusrp:intro:requestBucketReset', function()
    local src = source
    if not isValidSource(src) then return end
    SetPlayerRoutingBucket(src, 0)
    debug('routing bucket reset to 0 for src=' .. src)
end)

AddEventHandler('playerDropped', function()
    -- Bucket auto-cleanup gdy gracz wychodzi (FiveM handles)
end)
```

- [ ] **Step 2: Dopisz w main.lua wywołanie bucket reset przed spawnem**

W `main.lua` modyfikuj handler `lotusrp:charselect:confirmedAck`:

```lua
RegisterNetEvent('lotusrp:charselect:confirmedAck', function(slot)
    debug('charselect:confirmedAck, tearing down. slot=' .. tostring(slot))
    DoScreenFadeOut(Config.Camera.fadeOutMs)
    Wait(Config.Camera.fadeOutMs)
    LotusIntro.Camera.destroyAll()
    LotusIntro.Scene.teardownScene()

    -- Reset routing bucket przed real spawnem
    TriggerServerEvent('lotusrp:intro:requestBucketReset')
    Wait(100)  -- daj serwerowi chwilę na propagation

    TriggerEvent('lotusrp:spawn:start', slot)
end)
```

- [ ] **Step 3: Smoke test — gracze nie widzą siebie nawzajem w cutscence**

Wymaga 2 graczy. Loguj się na serwer równocześnie z 2 kont. Każdy widzi swój dźwig + cop + heli, nie widzi peda drugiego gracza w kadrze.

Sprawdzenie: w F8: `print('bucket:', GetPlayerRoutingBucket(PlayerId()))` → wartość >= 1001.

- [ ] **Step 4: Commit**

```bash
git add lotusrp_intro/server.lua lotusrp_intro/client/main.lua
git commit -m "feat(intro): routing bucket isolation per-player + reset before spawn"
```

---

## Task 16: lotusrp_charselect — update dependency + intro:finished listener

**Files:**
- Modify: `lotusrp_charselect/fxmanifest.lua:11`
- Modify: `lotusrp_charselect/client.lua` (event handlers)

- [ ] **Step 1: Zmiana fxmanifest dependency**

```bash
# Edit lotusrp_charselect/fxmanifest.lua linia 11
```

Zamień:
```lua
    'lotusrp_spawn',
```
Na:
```lua
    'lotusrp_intro',
```

- [ ] **Step 2: Read client.lua charselect żeby znaleźć stare miejsca odpalenia**

```bash
cat lotusrp_charselect/client.lua | head -80
```

Zidentyfikuj miejsce gdzie charselect aktualnie startuje (np. `AddEventHandler('lotusrp:splash:finished', ...)` lub podobny). Tam podmień listener z `lotusrp:splash:finished` na `lotusrp:intro:finished`.

- [ ] **Step 3: Modify charselect client.lua — listen na intro:finished**

W `lotusrp_charselect/client.lua` znajdź lub dodaj:

```lua
AddEventHandler('lotusrp:intro:finished', function()
    print('[lotusrp_charselect] intro:finished, mounting NUI overlay')

    -- Reuse cam z intro (już stoi na W3)
    -- Charselect NIE tworzy własnej kamery — exports.lotusrp_intro:GetSceneCamera()

    SendNUIMessage({
        action = 'show',
    })
    SetNuiFocus(true, true)
end)

-- Slot switch handler — call intro export żeby update peda
local function onSlotSwitch(slot)
    local skin, gender = GetSlotData(slot)  -- twoja istniejąca funkcja DB lookup
    exports.lotusrp_intro:UpdatePreviewPedAppearance(skin, gender)
end

-- Confirm button — fire server event, czekaj na ACK
RegisterNUICallback('confirmCharacter', function(data, cb)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'hide' })
    TriggerServerEvent('lotusrp:charselect:confirmed', data.slot)
    cb({ ok = true })
end)
```

⚠️ **Adaptacja:** charselect może mieć inne nazwy callbacków — dostosuj do istniejącej implementacji `lotusrp_charselect/html/script.js`.

- [ ] **Step 4: Smoke test — charselect mountuje się po cutscence**

Pełen flow: wyloguj-zaloguj. Expected:
1. Loading screen
2. Splash 3.2s
3. Cutscena 5s
4. Po 5s: kamera stoi na W3, NUI charselect alpha fade-in się pojawia, ped widoczny przez UI overlay
5. Można hoverować sloty → ped aktualizuje appearance
6. Confirm → fade out → real spawn

- [ ] **Step 5: Commit**

```bash
git add lotusrp_charselect/fxmanifest.lua lotusrp_charselect/client.lua
git commit -m "feat(charselect): integrate with lotusrp_intro for cutscene → charselect handoff"
```

---

## Task 17: NUI mask handler dla previewSwapMask (charselect)

**Files:**
- Modify: `lotusrp_charselect/html/index.html` (DOM)
- Modify: `lotusrp_charselect/html/script.js` (NUI message listener)
- Modify: `lotusrp_charselect/html/style.css` (mask styling)

- [ ] **Step 1: Dodaj mask div w index.html**

W `<body>` przed UI panelu charselect:

```html
<div id="preview-swap-mask" class="hidden"></div>
```

- [ ] **Step 2: Style w style.css**

```css
#preview-swap-mask {
    position: fixed;
    inset: 0;
    background: black;
    pointer-events: none;
    opacity: 0;
    transition: opacity linear;
    z-index: 100;
}

#preview-swap-mask.fade-in {
    opacity: 1;
}
```

- [ ] **Step 3: Listener w script.js**

```javascript
window.addEventListener('message', (e) => {
    const data = e.data;

    if (data.action === 'previewSwapMask') {
        const mask = document.getElementById('preview-swap-mask');
        const dur = data.durationMs || 150;
        // Fade in
        mask.style.transitionDuration = (dur / 2) + 'ms';
        mask.classList.add('fade-in');
        // Fade out po połowie czasu
        setTimeout(() => {
            mask.classList.remove('fade-in');
            // Po fade out usuń klasę reset
            setTimeout(() => {
                mask.style.transitionDuration = '';
            }, dur / 2);
        }, dur / 2);
    }

    // ... istniejące handlery 'show', 'hide', etc.
});
```

- [ ] **Step 4: Smoke test — fade mask przy M↔F swapie**

W F8 jako gracz w trakcie charselectu:
```lua
exports.lotusrp_intro:UpdatePreviewPedAppearance(nil, 1)  -- M→F
```
Expected: krótkie 150ms zaciemnienie ekranu, pod nim ped się przekształca, mask znika gdy nowy ped już siedzi.

- [ ] **Step 5: Commit**

```bash
git add lotusrp_charselect/html/index.html lotusrp_charselect/html/script.js lotusrp_charselect/html/style.css
git commit -m "feat(charselect): NUI mask overlay for cross-gender ped swap"
```

---

## Task 18: Manual QA test pass — 10 scenariuszy ze spec sekcji 11

**Files:**
- Test: pełna integracja przez UI gry

Pełny test pass — bez code changes. Po każdym scenariuszu zapisuj wynik (PASS/FAIL + uwagi).

- [ ] **Step 1: Test 1 — Pierwsze wejście świeżego konta**

Pre: usuń wpis tego konta z `players` table w DB. Wyloguj-zaloguj.

Expected:
- Full 5s cutscenka, brak skipa (Spacebar nie reaguje)
- Ped = `mp_m_freemode_01` z default componentami
- Charselect pokazuje opcje "stwórz nową postać"
- KVP `lotusrp_intro_seen` po cutscence ustawione na `'1'`

- [ ] **Step 2: Test 2 — Drugie wejście tego samego konta z 1 postacią (po stworzeniu)**

Po Test 1 stwórz postać, potwierdź, wejdź do gry. Wyloguj. Zaloguj ponownie.

Expected:
- Full 5s cutscenka (lub Spacebar skip dostępny — zależy od wyboru testera)
- Ped = appearance slotu 1 od początku (nie default freemode)

- [ ] **Step 3: Test 3 — Switch slotów same-gender**

Pre: konto z 2 postaciami tej samej płci (M+M lub F+F).

W charselect: hover slot 1, hover slot 2, hover slot 1.

Expected:
- Instant component swap, kamera nie drgnie
- Brak NUI mask fade
- Anim siedzenia kontynuuje się bez przerwy

- [ ] **Step 4: Test 4 — Switch slotów cross-gender M↔F**

Pre: konto z 1× M postać + 1× F postać.

W charselect: hover M, hover F, hover M.

Expected:
- 150ms NUI fade czarny przy każdej zmianie
- Pod fade peda się respawnuje, anim wraca, cop ponownie celuje
- Total visual disruption ~150ms, akceptowalne

- [ ] **Step 5: Test 5 — Skip podczas cutscenki (drugie+ wejście)**

Pre: KVP `lotusrp_intro_seen = '1'` (po pierwszym joinie).

W trakcie cutscenki naciśnij Spacebar.

Expected:
- 400ms fast fade out
- Kamera teleportuje na W3
- Fade in
- `lotusrp:intro:finished` event firuje natychmiast
- Charselect mountuje się normalnie

- [ ] **Step 6: Test 6 — Resource restart `lotusrp_intro` w trakcie cutscenki**

W trakcie cutscenki (np. po 2s) w server console:
```
restart lotusrp_intro
```

Expected:
- `onResourceStop` triggeruje TeardownScene
- Wszystkie entity (ped/cop/heli) usunięte
- Real player widoczny + unfrozen
- Routing bucket NIE jest resetowany (server keeps it dla bezpieczeństwa)
- Gracz musi się przelogować żeby wrócić do flow

- [ ] **Step 7: Test 7 — 200 graczy stress test**

⚠️ Wymaga test environment z 200 dummy klientami (test bot scripts albo manualny zmasowany login). Jeśli niemożliwe technically, zrób z minimum 10 graczami i ekstrapoluj.

Expected:
- Każdy gracz widzi swoją scenę (peda + cop + heli)
- Żaden gracz nie widzi peda/cop/heli innego gracza w kadrze
- Server CPU < 50% peak podczas masowego logowania
- Brak desyncu, duplikatów entity, lub crash logów

- [ ] **Step 8: Test 8 — DB timeout (sztucznie 4s opóźnienie)**

Modyfikuj `server.lua` tymczasowo: dodaj `Wait(4000)` przed `MySQL.query.await`. Restart resource. Wyloguj-zaloguj.

Expected:
- Klient czeka max 3s na response (`fetchDeadline`)
- Po timeout: `fetchedCharData = false`, fallback do default skin
- Cutscenka leci normalnie z `mp_m_freemode_01` default

Po teście usuń `Wait(4000)`.

- [ ] **Step 9: Test 9 — Heli `polmav` nie załaduje się**

Pre: tymczasowo zablokuj model. W F8 jako admin:
```lua
SetModelAsNoLongerNeeded(GetHashKey('polmav'))
-- + zatrzymaj request modelu jeśli możliwe (FiveM debug)
```

Lub zmień `Config.Helicopter.model = 'invalid_model_hash_xyz'`. Restart resource.

Expected:
- Cutscenka leci dalej z pedem + cop, bez heli
- Log warning `polmav load failed, scene degraded`
- Ped/cop działają normalnie

Po teście przywróć config.

- [ ] **Step 10: Test 10 — Anti-cheat: client wysłał intro:finished przed gate'em**

W F8 jako gracz w trakcie cutscenki (po 200ms od splash:finished):
```lua
TriggerServerEvent('lotusrp:intro:finishedAck', false)
```

Expected:
- Server log: `INVALID(introFinishedAck too early (200ms < 4500))`
- ACK ignorowany — `state.introFinishedAt` zostaje 0
- Po prawidłowym ACK po 5s (z normalnego flow): server akceptuje
- Po 5+ takich invalid eventach w 5s: kick z reason `lotusrp:antiflood`

- [ ] **Step 11: Spisz wyniki + commit**

Utwórz `docs/superpowers/qa/2026-04-25-intro-cutscene-qa-pass-1.md` z 10 scenariuszami i wynikami (PASS/FAIL + screenshoty jeśli FAIL).

```bash
git add docs/superpowers/qa/2026-04-25-intro-cutscene-qa-pass-1.md
git commit -m "qa(intro): pass 1 manual test results — 10 scenarios"
```

Jeśli wszystkie PASS → `superpowers:finishing-a-development-branch` → merge / PR.
Jeśli FAILe → debug per failed test, fix, re-test.

---

## Self-review checkpoint (before merge)

Po wszystkich taskach:
1. ✅ Wszystkie 10 testów PASS
2. ✅ `Config.Debug = false` w finalnym commicie
3. ✅ Dependency `lotusrp_charselect` zaktualizowana
4. ✅ Brak orphan entities po `restart lotusrp_intro`
5. ✅ Routing bucket isolation działa (gracze nie widzą siebie)
6. ✅ Smart skin swap działa M↔F i same-gender
7. ✅ Skip mechanism działa od drugiego obejrzenia
8. ✅ Server anti-cheat gates blokują invalid ACK
9. ✅ Spec sekcja 13 (ryzyka) — zaobserwowane podczas QA + mitigation zapisane

---

## Spec coverage map

| Spec sekcja | Pokryte przez task(i) |
|---|---|
| 1. Cel | Cały plan |
| 2. Architektura — resource boundaries | Task 1 (manifest), Task 16 (charselect dep update) |
| 2. Architektura — eksporty | Task 14 |
| 3. Scena — entities | Task 6, 7 |
| 3. Scena — world state | Task 8 |
| 3. Scena — pre-streaming | Task 9 |
| 4. Kamera | Task 10 |
| 5. Lifecycle | Task 13 |
| 6. Appearance swap — same gender | Task 11 |
| 6. Appearance swap — M↔F | Task 12, 17 (NUI mask) |
| 7. Skip | Task 13 (skip listener) |
| 8. Optymalizacja — non-networked | Task 6, 7 (CreatePed networked=false) |
| 8. Optymalizacja — routing bucket | Task 15 |
| 8. Optymalizacja — world pop | Task 8 |
| 8. Optymalizacja — pre-stream | Task 9 |
| 8. Optymalizacja — mission entity | Task 6, 7 |
| 8. Optymalizacja — anti-cheat | Task 4, 15 |
| 8. Optymalizacja — cleanup | Task 9, 14 (onResourceStop) |
| 9. Error handling | Task 5 (model load timeout), Task 6 (default skin), Task 7 (heli graceful skip), Task 13 (fetch timeout) |
| 10. Konfiguracja | Task 2 |
| 11. Plan testów | Task 18 |
| 12. Out of scope | Wykluczone z planu |
| 13. Ryzyka | Mitigation zapisane w taskach (sit ledge, siren, pre-stream radius) |
