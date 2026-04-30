# Spec: `lotusrp_intro` — drone cut-scenka przed wyborem postaci

**Data:** 2026-04-25
**Branch:** `feature/spawn-animation-rework-2026-04-24`
**Status:** Design ready for review
**Research base:** [`docs/superpowers/research/2026-04-25-fivem-intro-cutscene-research.md`](../research/2026-04-25-fivem-intro-cutscene-research.md)

---

## 1. Cel

Wstawić cinematyczną cut-scenkę pomiędzy splash screenem a charselectem. Każde wejście na serwer:

```
loadingscreen → WITAJ NA LOTUSRP (splash) → drone cutscene (5s) → charselect
```

Bez prześwitów między fazami, każdy gracz widzi swoją kopię sceny lokalnie (non-networked), wszystko wytrzymuje 200+ równoczesnych połączeń.

## 2. Architektura

### 2.1 Nowy resource `lotusrp_intro`

Siedzi pomiędzy `lotusrp_splash` a `lotusrp_charselect` w event chain.

**`fxmanifest.lua` dependencies:**
```
lotusrp_shared
lotusrp_splash
qbx_core
oxmysql
```

**Eksporty (klient):**
- `GetPreviewPed() → entity` — handle peda gracza dla `lotusrp_charselect`
- `GetSceneCamera() → camera` — handle finałowej kamery W3
- `UpdatePreviewPedAppearance(skinData, gender) → bool` — smart swap z auto-decyzją component vs respawn (sekcja 6)
- `TeardownScene()` — destrukcja całej sceny + reset routing bucket
- `WaitForIntroFinished() → bool` — blocking wait export

**Eksporty (serwer):**
- żaden zewnętrzny; wewnętrzne handlery to `lotusrp:intro:fetchCharacters`, `lotusrp:intro:finished`, `lotusrp:charselect:confirmed`.

### 2.2 Zmiana w `lotusrp_charselect`

`fxmanifest.lua` linia 11: `'lotusrp_spawn'` → `'lotusrp_intro'`. To urywa zepsutą zależność od usuniętego spawnu.

`lotusrp_charselect` przestaje być dependency dla intro. Zamiast tego nasłuchuje eventu `lotusrp:intro:finished`, mountuje swoje NUI overlay i przy switchu slotów woła `exports.lotusrp_intro:UpdatePreviewPedAppearance(...)`.

### 2.3 Struktura plików

```
lotusrp_intro/
├── fxmanifest.lua
├── config.lua
├── client.lua            (główna logika sceny + cutscenki)
├── server.lua            (fetch characters, anti-cheat gates, flood detection)
└── README.md
```

## 3. Scena (per-klient, non-networked)

Wszystkie entity tworzone z `networked=false`. Każdy z 200 klientów ma własną kopię w pamięci. Żaden klient nie widzi sceny drugiego.

### 3.1 Entity

| Entity | Coords | Heading | Model | Stan początkowy |
|---|---|---|---|---|
| **Player ped** (preview) | `vector3(-171.7930, -1002.9616, 296.2059)` | 39.49 | `mp_m_freemode_01` lub `mp_f_freemode_01` (zależnie od slot 1 z DB) | `WORLD_HUMAN_SIT_LEDGE` scenario, invincible, no ragdoll, frozen in attached pose |
| **SWAT cop** | `vector3(-168.6736, -1002.1746, 296.2059)` | 113.51 | `s_m_y_swat_01` | `weapon_carbinerifle` w ręku, `TaskAimGunAtEntity(cop, playerPed, -1, false)`, invincible |
| **Police helicopter** | `vector3(-168.2304, -996.8246, 317.4810)` | 153.38 | `polmav` | Engine on, rotors spin, `SetVehicleSearchlight(heli, true, true)` w dół na scenę, `SetVehicleSiren(heli, true)`, frozen position, no driver entity (pust kokpit ok dla heli) |
| **Real PlayerPedId()** | `vector3(0.0, 0.0, -500.0)` | — | gracza istniejący | Invisible, frozen, invincible, no collision |

### 3.2 World state (per-klient w routing buckecie)

- **Routing bucket:** `SetPlayerRoutingBucket(src, 1000 + src)` — izolacja weather/time/blip stateu między klientami
- **Czas:** `NetworkOverrideClockTime(17, 0, 0)` (17:00 = późne popołudnie, długie cienie)
- **Pogoda:** `SetWeatherTypeNowPersist('EXTRASUNNY')` (czytelne kontrasty z daleka)
- **Wiatr:** `SetWind(0.0)` + `SetWindSpeed(0.0)` (heli stabilnie zawisa)
- **World population disabled** w obszarze sceny — pętla `Wait(0)` przez czas trwania intro+charselectu wywołująca `SetPedDensityMultiplierThisFrame(0.0)`, `SetVehicleDensityMultiplierThisFrame(0.0)`, `SetRandomVehicleDensityMultiplierThisFrame(0.0)`, `SetParkedVehicleDensityMultiplierThisFrame(0.0)`, `SetScenarioPedDensityMultiplierThisFrame(0.0, 0.0)`

### 3.3 Pre-streaming

Przed `RenderScriptCams(true, ...)`:
```lua
NewLoadSceneStartSphere(-171.79, -1002.96, 296.20, 60.0, 0)
local timeout = GetGameTimer() + 5000
while not IsNewLoadSceneLoaded() and GetGameTimer() < timeout do Wait(0) end
NewLoadSceneStop()
```

Bez tego pierwsze 1-2s mają migotki tekstur wieżowców i samego dźwigu.

## 4. Kamera (5s drone flight)

### 4.1 Wzorzec

Kamera = pojedynczy `DEFAULT_SCRIPTED_CAMERA`. **Brak fizycznego propa drona** w świecie. Look-at target przez cały lot = pozycja peda gracza `vector3(-171.7930, -1002.9616, 296.2059)`. `PointCamAtCoord(cam, ...)` ustawiony raz na początku, kamera automatycznie tilts/yaws gdy interpoluje między waypointami — pitch wyłania się z geometrii (drone tracking pattern).

### 4.2 Waypointy

| # | Coords | FOV | Faza | Czas dotarcia |
|---|---|---|---|---|
| W1 | `vector3(-205.9452, -943.2021, 313.0765)` | 60° | Wide shot — dron daleko | 0.0s (start) |
| W2 | `vector3(-188.1336, -975.0428, 303.0235)` | 50° | Medium — przelot | 2.0s |
| W3 | `vector3(-174.1641, -998.8011, 297.2723)` | 40° | Close-up na pedzie | 5.0s (finał) |

### 4.3 Interpolacja

```lua
-- Setup
local cam = CreateCam("DEFAULT_SCRIPTED_CAMERA", true)
SetCamCoord(cam, W1.x, W1.y, W1.z)
SetCamFov(cam, 60.0)
PointCamAtCoord(cam, target.x, target.y, target.z)
RenderScriptCams(true, false, 0, true, true)

-- Segment 1: W1 → W2 (2000ms)
local cam2 = CreateCam("DEFAULT_SCRIPTED_CAMERA", true)
SetCamCoord(cam2, W2.x, W2.y, W2.z)
SetCamFov(cam2, 50.0)
PointCamAtCoord(cam2, target.x, target.y, target.z)
SetCamActiveWithInterp(cam2, cam, 2000, 1, 1)
Wait(2000)

-- Segment 2: W2 → W3 (3000ms, slower for cinematic settle)
local cam3 = CreateCam("DEFAULT_SCRIPTED_CAMERA", true)
SetCamCoord(cam3, W3.x, W3.y, W3.z)
SetCamFov(cam3, 40.0)
PointCamAtCoord(cam3, target.x, target.y, target.z)
SetCamActiveWithInterp(cam3, cam2, 3000, 1, 1)
Wait(3000)

-- Po dotarciu W3: kamera ZOSTAJE, charselect mountuje NUI overlay
DestroyCam(cam, false)
DestroyCam(cam2, false)
-- cam3 zostaje aktywny, eksportowany jako GetSceneCamera()
```

**Wolniejsze settle (3s vs 2s)** = filmowe lądowanie zamiast machania. Po 5s kamera stoi na W3, scena żyje.

## 5. Lifecycle / event flow

```
[1] FiveM connect → loadingscreen
        ↓ ShutdownLoadingScreenNui()
[2] lotusrp_splash:
    - SendNUIMessage('show')
    - WITAJ NA LOTUSRP (3.2s timing z Config.Timing)
    - DoScreenFadeOut na końcu (Config.Timing.fadeOut = 800ms)
    - TriggerEvent('lotusrp:splash:finished')
        ↓
[3] lotusrp_intro AddEventHandler('lotusrp:splash:finished'):
    a. TriggerServerEvent('lotusrp:intro:fetchCharacters')
       ← server zwraca { skin, gender } slotu 1, lub nil dla nowego gracza
    b. SetPlayerRoutingBucket isolation (1000 + src)
    c. RequestModel('mp_m_freemode_01') + RequestModel('mp_f_freemode_01')
       (preload obu dla późniejszych M↔F swapów w sekcji 6)
    d. RequestModel('s_m_y_swat_01') + RequestModel(`polmav`)
    e. NewLoadSceneStartSphere (60m pre-stream)
    f. SetEntityVisible(realPed, false), FreezeEntityPosition, SetEntityCoords offmap
    g. CreatePed(player) z properModel, applyComponents/headOverlay,
       TaskStartScenarioInPlace WORLD_HUMAN_SIT_LEDGE,
       SetEntityInvincible, SetBlockingOfNonTemporaryEvents
    h. CreatePed(cop) s_m_y_swat_01, GiveWeaponToPed weapon_carbinerifle,
       TaskAimGunAtEntity(cop, playerPed, -1, false), SetEntityInvincible
    i. CreateVehicle(polmav), SetVehicleEngineOn(true,true,false),
       FreezeEntityPosition, SetVehicleSearchlight(true, true), SetVehicleSiren(true)
    j. NetworkOverrideClockTime(17,0,0), SetWeatherTypeNowPersist('EXTRASUNNY'),
       SetWind(0.0), SetWindSpeed(0.0)
    k. CreateThread loop disabling world population (sekcja 3.2)
    l. CreateCam at W1, SetCamActive, RenderScriptCams(true, false, 0, true, true)
    m. DoScreenFadeIn(400) — splash zostawił czarny screen, intro odsłania
    n. SetCamActiveWithInterp W1→W2, Wait(2000)
    o. SetCamActiveWithInterp W2→W3, Wait(3000)
    p. TriggerEvent('lotusrp:intro:finished')
    q. (od tego momentu: skip-keys dezaktywowane, scena czeka na charselect confirm)
        ↓
[4] lotusrp_charselect AddEventHandler('lotusrp:intro:finished'):
    - SendNUIMessage('show') character select overlay (alpha fade-in)
    - Reuse exports.lotusrp_intro:GetSceneCamera() (W3)
    - On user hover/click slot: exports.lotusrp_intro:UpdatePreviewPedAppearance(skin, gender)
    - On confirm button: TriggerServerEvent('lotusrp:charselect:confirmed', selectedSlot)
        ↓
[5] Server validates confirm → TriggerClientEvent('lotusrp:charselect:confirmedAck'):
        ↓
[6] lotusrp_intro on confirmedAck:
    a. DoScreenFadeOut(600), wait until faded
    b. exports.lotusrp_intro:TeardownScene():
        - ClearPedTasks, DeleteEntity (player ped, cop, heli)
        - DestroyCam, RenderScriptCams(false, false, 0, true, true)
        - ClearWeatherTypePersist, NetworkClearClockTimeOverride
        - SetPlayerRoutingBucket(src, 0)
        - Restore real PlayerPedId(): SetEntityVisible(true), FreezeEntityPosition(false),
          SetEntityCollision(true)
        - World population loop terminated (flag flip)
    c. TriggerEvent('lotusrp:spawn:start', selectedSlot)
        ↓
[7] lotusrp_spawn (rework) — real spawn flow
```

**Brak prześwitów:** w `[3]a-l` cała scena setupuje się **na czarnym screenie** zostawionym przez splash. Dopiero `[3]m` `DoScreenFadeIn(400)` odsłania scenę z dronem już lecącym z W1. Charselect mountuje NUI overlay (alpha fade-in 200ms) gdy kamera już stoi na W3 — overlay pojawia się płynnie na żywej scenie, nie cuts.

## 6. Appearance swap logic (M↔F i same-gender)

Eksport `UpdatePreviewPedAppearance(skinData, gender)`:

```lua
local rate_limit_lastCall = 0  -- per-client guard

exports('UpdatePreviewPedAppearance', function(skinData, gender)
    local now = GetGameTimer()
    if now - rate_limit_lastCall < 200 then return false end
    rate_limit_lastCall = now

    local currentModel = GetEntityModel(previewPed)
    local targetModel = (gender == 1) and `mp_f_freemode_01` or `mp_m_freemode_01`

    if currentModel == targetModel then
        -- TA SAMA PŁEĆ → component swap, instant, ped siedzi dalej
        applyComponents(previewPed, skinData)
        applyHeadOverlay(previewPed, skinData)
        applyHeadBlend(previewPed, skinData)
        return true
    end

    -- M↔F swap → respawn z modelem docelowym
    -- Models są PRELOADED na startcie (sekcja 5 [3]c) → RequestModel = no-op

    -- Mikro NUI fade żeby zamaskować swap (150ms alpha 0→1→0)
    SendNUIMessage({ action = 'previewSwapMask', durationMs = 150 })

    -- Spawn nowego peda na DOKŁADNIE tych samych coords/heading
    local pos = Config.PlayerPed.coords
    local newPed = CreatePed(4, targetModel, pos.x, pos.y, pos.z - 1.0, Config.PlayerPed.heading, false, true)
    SetEntityInvincible(newPed, true)
    SetBlockingOfNonTemporaryEvents(newPed, true)
    SetPedCanRagdoll(newPed, false)
    applyComponents(newPed, skinData)
    applyHeadOverlay(newPed, skinData)
    applyHeadBlend(newPed, skinData)

    -- Anim na nowym
    Wait(50)  -- frame dla model setup
    ClearPedTasks(newPed)
    Wait(50)
    TaskStartScenarioInPlace(newPed, 'WORLD_HUMAN_SIT_LEDGE', 0, true)

    -- Cop musi przekierować aim na nowego peda
    ClearPedTasks(copPed)
    TaskAimGunAtEntity(copPed, newPed, -1, false)

    -- Dopiero teraz: usuń starego peda (po widocznym aktywowaniu nowego)
    Wait(100)
    if previewPed and DoesEntityExist(previewPed) then
        ClearPedTasks(previewPed)
        DeleteEntity(previewPed)
    end
    previewPed = newPed

    return true
end)
```

**Kluczowe niuanse:**

1. **Preload obu modeli na startcie** — `mp_m_freemode_01` + `mp_f_freemode_01` żeby `CreatePed` przy swapie był instant (<50ms)
2. **Same-gender swap = instant** — sam `SetPedComponentVariation` per slot, ped siedzi dalej, zero respawnu, kamera nie drgnie
3. **M↔F swap = respawn pod NUI fade-em** — gracz widzi 150ms delikatnego mignięcia (panel NUI alpha) zamiast widocznego swapa modelu
4. **Cop aim re-target** — `TaskAimGunAtEntity` musiał być przekierowany na nowego peda, inaczej celowałby w usunięty entity
5. **Rate limit 200ms** — gracz spamujący strzałki w slotach nie odpala 50 respawnów na sekundę
6. **Kolejność operacji** — najpierw spawn nowego, potem przekieruj cop aim, dopiero po `Wait(100)` delete starego — dzięki temu kamera nigdy nie widzi "pustego miejsca"

## 7. Skip mechanism

- KVP key `lotusrp_intro_seen` per-client
- **Pierwsze wejście:** Spacebar disabled, gracz musi obejrzeć całe 5s. Po `lotusrp:intro:finished` → `SetResourceKvpString('lotusrp_intro_seen', '1')`.
- **Kolejne wejścia:** w pętli kamery `IsControlJustPressed(0, 22)` (Spacebar). On press:
  - Kill segmenty interpolacji (set bool flag w stateu)
  - DoScreenFadeOut(400)
  - Teleport `cam3` na W3, SetCamActive
  - DoScreenFadeIn(400)
  - Fire `lotusrp:intro:finished` natychmiast
- Scena (ped/cop/heli) zostaje, charselect dostaje swój handoff bez zmian

## 8. Optymalizacja na 200 graczy

### 8.1 Non-networked entities

- **Wszystkie** `CreatePed` i `CreateVehicle` z `networked=false` (siódmy argument w `CreatePed(pedType, model, x, y, z, heading, networked, scriptHostPed)`)
- 200 graczy × 3 entity per scene = 600 lokalnych entity, ale **żadne** nie idzie przez network sync. Każdy klient widzi tylko swoje 3.

### 8.2 Routing bucket isolation

- `SetPlayerRoutingBucket(src, 1000 + src)` per-player
- Izoluje weather/time overrides, blip state, world events między klientami
- Reset do `0` (default bucket) w teardown przed przekazaniem do real spawn

### 8.3 World population disabled w obszarze sceny

CreateThread loop podczas trwania intro+charselect:
```lua
while sceneActive do
    SetPedDensityMultiplierThisFrame(0.0)
    SetVehicleDensityMultiplierThisFrame(0.0)
    SetRandomVehicleDensityMultiplierThisFrame(0.0)
    SetParkedVehicleDensityMultiplierThisFrame(0.0)
    SetScenarioPedDensityMultiplierThisFrame(0.0, 0.0)
    Wait(0)
end
```

Random NPC/auta nie psują kadru i nie zżerają budgetu peda na klientcie.

### 8.4 Pre-stream

`NewLoadSceneStartSphere(playerPedCoords, 60.0, 0)` przed `RenderScriptCams(true)`. Timeout 5s — po nim leci dalej nawet jeśli streaming nie skończył (graceful degradation).

### 8.5 Mission entity flag dla cleanup

`SetEntityAsMissionEntity(entity, true, true)` na każdym spawned entity. Gwarantuje że `DeleteEntity` faktycznie usunie ped/heli, a nie zostawi orphana w world poolu.

### 8.6 Anti-cheat / rate limiting (server-side)

- **Min-time gate na intro:finished** — server odrzuca client ACK przed `4500ms` po splash:finished (chyba że KVP `lotusrp_intro_seen` = "1", wtedy gate `100ms` na skip)
- **fetchCharacters max 1× per session** — powtórzenia logged + ignored
- **charselect:confirmed rate limit** — max 1 / 2000ms per player. Spamujący confirm dostają warning + flood counter
- **Flood detection** — >10 invalid eventów w 5s = kick z reasonem `lotusrp:antiflood`

### 8.7 Cleanup gwarantowany

- **Player confirms postać:** `TeardownScene()` wewnętrznie wywołane
- **Resource stop / restart:** `AddEventHandler('onResourceStop', GetCurrentResourceName(), function() TeardownScene() end)` jako safety net
- **Player drop:** server clears routing bucket `OnPlayerDropped` (`ResourceManager:OnDropped`); klient już nie istnieje, lokalne entity GC

## 9. Error handling / fallbacki

| Sytuacja | Fallback |
|---|---|
| Server fetch postaci timeout 3s | Klient używa `mp_m_freemode_01` z default componentami (drawable=0 wszędzie) |
| Nowy gracz, brak postaci w DB | Tak samo — `mp_m_freemode_01` default |
| Model heli `polmav` nie załaduje się w 5s | Skip heli (brak `CreateVehicle`), scena leci dalej z pedem + cop, log warning `[intro] polmav load failed, scene degraded` |
| Model peda gracza nie załaduje się | Fallback hard `mp_m_freemode_01` (zawsze-w-pamięci w GTA V) |
| `NewLoadSceneStartSphere` timeout 5s | Cutscena rusza i tak — gracz może zobaczyć 1-2s migotek tekstur, akceptowalne degraded UX |
| `lotusrp:splash:finished` event nie przyszedł w 15s od resource start | Watchdog logs warning, próbuje fallback `exports.lotusrp_splash:WaitForSplash()` |

## 10. Konfiguracja (`lotusrp_intro/config.lua`)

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
    -- TaskAimGunAtEntity(cop, playerPed, -1, false)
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
    lookAt = vector3(-171.7930, -1002.9616, 296.2059),  -- player ped
    segmentDurations = { 2000, 3000 },  -- W1→W2, W2→W3 (ms)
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
    invisible = true,
    frozen = true,
    invincible = true,
    noCollision = true,
}

Config.Skip = {
    kvpKey = 'lotusrp_intro_seen',
    skipKey = 22,  -- Spacebar (control 22)
    fastFadeMs = 400,
}

Config.Onboarding = {
    splashMinMs = 3500,         -- minimum czas splash przed intro
    introMinMs = 4500,          -- min czas intro przed charselect (anti-bypass)
    introMinMsWithSkip = 100,   -- gate dla skip case
}

Config.AntiFlood = {
    maxInvalidEventsPer5s = 10,
    confirmRateLimitMs = 2000,
}
```

## 11. Plan testów (do wykonania w fazie implementacji)

1. **Pierwsze wejście świeżego konta** — full 5s cutscenka, ped = default `mp_m_freemode_01`, charselect z opcjami "stwórz nową postać"
2. **Drugie wejście tego samego konta z 1 postacią** — skip available na Spacebar, ped = appearance slotu 1 od początku
3. **Switch slotów same-gender** — instant component swap, kamera nie drgnie, brak fade
4. **Switch slotów M→F i F→M** — 150ms NUI mask, ped respawn, anim wraca, cop aim się przekierowuje
5. **Skip podczas cutscenki** (drugie+ wejście) — fast fade, kamera teleport na W3, charselect mountuje normalnie
6. **Resource restart `lotusrp_intro` w trakcie cutscenki** — `onResourceStop` triggeruje TeardownScene, gracz spawnuje się normalnie bez orphanów
7. **200 graczy stress test** — wszyscy joinują w 30s windowie, każdy ma swoją scenę, brak desync, brak duplikatów, server CPU < 50%
8. **DB timeout (sztucznie 4s opóźnienie)** — fallback do default `mp_m_freemode_01`, brak crasha, scena leci
9. **Heli `polmav` nie załaduje się** (sztucznie unblockuj model) — scena bez heli, log warning, ped+cop działa
10. **Anti-cheat:** klient wysłał `intro:finished` po 200ms (bez KVP=seen) — server ignoruje, zmusza do czekania `introMinMs`

## 12. Out of scope (nie robimy w tej iteracji)

- Random scene rotation (jedna lokacja na razie, dźwig na -171, -1002, 296)
- Scene per zawód (police garage, mechanic shop) — przyszły roadmap
- Muzyka w tle — explicit out, gracz wybrał bez
- Custom mp4/webm intro tile — niepotrzebne, splash + cutscenka wystarczą
- Native R* mocap cutscenes — research wykluczył (różne powody, patrz research dok)
- Multi-character scena (2 player ped + cop + heli) — slot showcase to job na charselect, nie intro
- Inne pora dnia / pogoda dynamic — fixed 17:00 EXTRASUNNY

## 13. Otwarte ryzyka

| Ryzyko | Prawdopodobieństwo | Mitigation |
|---|---|---|
| `polmav` siren w routing buckecie 1000+src nie gra dźwięku | Średnie | Test podczas implementacji, fallback `SoundEffectAtCoord` jeśli engine sound nie wystarczy |
| `WORLD_HUMAN_SIT_LEDGE` nie rozpozna krawędzi dźwigu (custom prop) → ped siedzi w powietrzu | Średnie | Fallback `TaskPlayAnim` z anim dictem `amb@world_human_sit_ledge_drinking@male@smoking@idle_a`, position offset Z-0.05 |
| 60m pre-stream radius za mały dla wieżowców widocznych z W1 | Niskie | Easy bump do 100m jeśli QA ujawni migotki |
| `TaskAimGunAtEntity` co ped trzyma w ramionach broń luźno zamiast na celu | Niskie | Fallback `TaskAimGunAtCoord` z fixed targetem (pozycja peda gracza) |
| 200 klientów × `mp_m_freemode_01` + `mp_f_freemode_01` preload = pamięć VRAM | Bardzo niskie | Oba modele to streamed always-loaded w GTA V, RequestModel jest no-op |

## 14. Następne kroki

1. **User reviewuje ten spec** — flag wszystko co niejasne / niepoprawne
2. Po approvalu: invokuję `superpowers:writing-plans` → szczegółowy implementation plan z fazami, testami, risk gatami
3. Implementacja zgodnie z planem (TDD per skill `superpowers:test-driven-development`)
4. Code review + verification before completion przed merge do `main`
