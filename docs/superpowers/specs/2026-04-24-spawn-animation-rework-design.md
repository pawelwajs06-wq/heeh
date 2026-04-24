# Spawn Animation Rework — Design Spec

**Date:** 2026-04-24
**Scope:** `lotusrp_splash`, `lotusrp_spawn`, `lotusrp_charselect`, `lotusrp_devtools` — rework całego onboarding pipeline'u między loading screen a wejściem do gameplayu.
**Status:** Draft, pending user review.
**Replaces:** poprzedni (2026-04-23) spec — usunięty z git, ale osiągnięcia z niego (routing bucket, watchdog, waypoint cam skeleton, IPL load path) są pod-dataset tego speca.

---

## 1. Goal

Dostarczyć płynną, zabezpieczoną przed cheaterami i zoptymalizowaną pod 200+ graczy sekwencję onboarding:

```
loading screen → splash "WITAJ NA LOTUSRP" → cinematic animacja
  (3 peds na leżakach w Vinewood Hills) → charselect (ten sam ped + kamera close-up)
  → gameplay
```

**Główne problemy które rozwiązujemy (vs obecny stan):**

1. **"Michael before splash"** (PNG1) — default FiveM spawnuje gracza jako Michaela widocznego przez ~1.5s zanim splash się pojawi.
2. **Ped gracza w cinematic nie jest widoczny** — obecnie gracz jest `invisible = true` przez całą scenę, user oczekuje że na środkowym leżaku leży ped z wyglądem jego postaci (hot-swap przy zmianie slota w charselect).
3. **Peds wiszą w powietrzu / Michael stoi na tarasie** (PNG3, PNG5) — scenariusz `PROP_HUMAN_SEAT_SUNLOUNGER` jest prop-seeking, nie rozpoznaje modeli leżaków w tej mapie.
4. **Brak szczelnego anti-cheat** — obecnie client-side eventy decydują o przejściach faz (cheater może skipnąć).
5. **Brak optymalizacji pod duży ruch** — mimo routing bucket jest nadmiar pre-stream calls, ładowane niepotrzebne modele stripperek, debug logs w runtime.
6. **Duplikacja dev komend** — `lotusrp_spawn/client.lua` zawiera debug commands które są duplikatami tych w `lotusrp_devtools`.

**Nowa animacja musi:**
- Być niewidoczna w przejściach (żaden flash/cut — loadingscreen→splash→scena→charselect płynnie)
- Pokazywać ped z wyglądem aktualnie wybranej postaci (lub default freemode gdy brak postaci) na środkowym leżaku, z 2 NPC (bikini freemode) na bocznych
- Być bezpieczna dla 200+ concurrent onboarding (isolation via routing bucket, server-authoritative state)
- Wytrzymać resource restarty mid-flow bez unikania zabezpieczeń i bez wieczornego "czarny ekran"

---

## 2. Non-goals (out of scope)

- **Identity creator** (etap 4) — osobny sub-projekt; integracja: charselect emituje `lotusrp:identity:open` gdy user tworzy nową postać, identity emituje event powrotu po zakończeniu
- **Skin creator** — osobny sub-projekt
- **Loading screen UI** (`lotusrp_loadingscreen`) — nie zmieniamy poza dodaniem *manual shutdown handshake* (patrz §4)
- **Gameplay spawn** — po charselect gracz jest teleportowany do coord gameplay (poza spec'iem, polega na qbx_core)
- **Zmiany DB schematu** — spawn nie zapisuje stanu
- **Queue gdy serwer pełny** — slot limit to osobna warstwa

---

## 3. Scene Definition

**Lokalizacja:** Vinewood Hills, modernistyczna willa z tarasem na dachu (coords okolice `(-1031, 656, 156)` — ustalone przez użytkownika w `kordy.txt`).

**Nie jest to willa Michaela.** Wcześniejszy commit `832a331` pivotował na Michaela, ale `de379f5` wycofał to — aktualne coords są Vinewood Hills rooftop terrace. Na mapie vanilla w tym miejscu SĄ leżaki (widoczne w PNG4).

**World state podczas sceny:**
- Godzina: **22:00** (`NetworkOverrideClockTime` + `SetClockTime` + `PauseClock` żeby MP sync nie zepsuł)
- Pogoda: **CLEAR** (neon sky, brak mgły zasłaniającej widok)
- Override w tylko w routing bucket gracza — nie wpływa na gameplay

**Brak IPL.** Vinewood Hills nie wymaga IPL requestu (zawsze-załadowany fragment mapy). `Config.Scene.ipl = nil`, kod IPL upraszczamy do no-op.

**Peds w scenie:**

| Rola | Model | Coord (X, Y, Z) | Heading |
|---|---|---|---|
| Actor ped (środkowy leżak — reprezentuje gracza) | `mp_m_freemode_01` lub model wybranej postaci | `-1031.35, 656.00, 156.44` | 196.99 |
| NPC lewy (bikini freemode) | `mp_f_freemode_01` | `-1032.64, 655.85, 156.44` | 208.30 |
| NPC prawy (bikini freemode) | `mp_f_freemode_01` | `-1030.07, 655.75, 156.44` | 179.13 |

**Uwagi:**
- Real player ped (gracz) jest **niewidoczny**, zamrożony, bez kolizji, w safe off-map spot. Nigdy nie uczestniczy w scenie wizualnie.
- Actor ped używa wyglądu aktualnie wybranej postaci (hot-swap gdy user klika slot w charselect). Jeśli gracz nie ma żadnej postaci (pierwsze logowanie) — default freemode male.
- NPC używają `mp_f_freemode_01` (zawsze w pamięci, zero load time) zamiast obecnych `s_f_y_stripper_01/02` (streamowane, lag przy masowym loginie). Wyglądy: bikini components z 2-3 presetami losowanymi per-spawn.

**Scenariusze i attach (fix dla "peds lewitują"):**

Zamiast prop-seeking `PROP_HUMAN_SEAT_SUNLOUNGER` używamy **explicit prop lookup + ped attach**:

```lua
Config.Loungers = {
    model = 0,              -- hash leżaka w tej mapie; wypełniony po /lotus_lounger
    attachOffset = vector3(0.0, 0.0, 0.3),
    attachRotation = 0.0,
    searchRadius = 2.5,
    streamRetryMs = 500,
}

-- Dla każdego peda (actor + 2 NPC):
1. GetClosestObjectOfType(coord, Config.Loungers.searchRadius, Config.Loungers.model, false, false, false)
   → prop handle (istniejący leżak z mapy)
2. Jeśli prop found:
     AttachEntityToEntity(ped, prop, 0, offset.x, offset.y, offset.z,
                          0, 0, attachRotation, false, false, false, false, 2, true)
     TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_SUNBATHE_BACK', 0, true)
3. Jeśli prop not found (streaming race):
     Wait streamRetryMs, retry raz
     Jeśli wciąż nie → log warn, scenariusz bez attach (acceptable degraded visual)
```

`WORLD_HUMAN_SUNBATHE_BACK` jest **non-prop-seeking** — animuje peda w miejscu gdzie go postawisz (albo attachniesz), bez szukania zewnętrznego propa.

**Identyfikacja modelu leżaka:**
Po implementacji user odpala `/lotus_lounger` w `lotusrp_devtools` (ray trace z gameplay cam → model hash obiektu pod celownikiem), wstawia hash do `Config.Loungers.model`, restart resource.

**Peds config flags (wszystkie 3):**
```lua
SetEntityInvincible(ped, true)
SetBlockingOfNonTemporaryEvents(ped, true)
SetPedCanRagdoll(ped, false)
SetPedFleeAttributes(ped, 0, false)
SetPedConfigFlag(ped, 32, true)
SetEntityAsMissionEntity(ped, true, true)
FreezeEntityPosition(ped, true)  -- po attach, nieruchomy
```

---

## 4. Flow Architecture

### 4.1 Resource boundaries

| Resource | Odpowiedzialność |
|---|---|
| `lotusrp_loadingscreen` | Loading UI (FiveM loadscreen NUI). Bez zmian funkcjonalnych. Nowy: handshake kończący LS dopiero gdy splash jest gotowy (zamiast auto-shutdown). |
| `lotusrp_splash` | Blackout guard (od pierwszego client frame) + "WITAJ NA LOTUSRP" overlay |
| `lotusrp_spawn` | Scena tarasowa (actor ped + 2 NPC + 3 leżaki attach) + cinematic camera + world state + server state machine |
| `lotusrp_charselect` | UI + kamera close-up NA TEJ SAMEJ SCENIE + hot-swap wyglądu actor peda |
| `lotusrp_devtools` | Wszystkie dev/debug komendy (centralized) |
| `lotusrp_identity` (etap 4) | Kreator postaci — poza scope, integracja przez event |

### 4.2 Pełen flow (happy path)

| # | Moment | Resource | Akcja |
|---|---|---|---|
| 1 | `playerJoining` (server) | `lotusrp_spawn/server.lua` | `SetPlayerRoutingBucket(src, src+1000)`, `onboardState[src] = CONNECTING` |
| 2 | Client first frame (`onClientResourceStart` dla `lotusrp_splash`) | `lotusrp_splash/client.lua` | **NATYCHMIAST** `DoScreenFadeOut(0)`, ukrycie HUD, player teleport do off-map safe spot + `SetEntityVisible(false)` + `FreezeEntityPosition(true)`. Musi być pierwszą rzeczą w client. |
| 3 | Loading screen działa | `lotusrp_loadingscreen` | Assety się ładują. |
| 4 | Session started + deferrals ready | `lotusrp_splash` | Wysyła `TriggerServerEvent('lotusrp:onboard:loadingDone')` |
| 5 | Server → client: show splash | `lotusrp_spawn/server.lua` | `onboardState[src] = SPLASH`, `TriggerClientEvent('lotusrp:onboard:showSplash', src)` |
| 6 | Client pokazuje splash | `lotusrp_splash/client.lua` | `killLoadingScreen()`, `SendNUIMessage({action='show'})` (blackout wciąż aktywny, splash na top) |
| 7 | Splash hold (~4s configurable) | `lotusrp_splash` | Logo + text animacje, bez zmian w NUI |
| 8 | Splash fade out | `lotusrp_splash` | NUI hide, blackout wciąż aktywny, `TriggerServerEvent('lotusrp:onboard:splashDone')` |
| 9 | Server → client: start scene (po min dwell time) | `lotusrp_spawn/server.lua` | Gate: czeka do `phaseStartTime + SPLASH_MIN_MS`, potem `onboardState[src] = SCENE`, `TriggerClientEvent('lotusrp:onboard:startScene', src)` |
| 10 | Scene setup (za blackoutem) | `lotusrp_spawn/client.lua` | Pre-stream 60m, world state (22:00 clear), spawn 3 leżaki lookups, spawn actor ped + 2 NPC, attach, scenariusze, cinematic bars show |
| 11 | Fade in → cinematic (7.2s) | `lotusrp_spawn` | `DoScreenFadeIn(800)` + kamera `intro_wide → approach → enter → settle` |
| 12 | Intro finished | `lotusrp_spawn` | `TriggerServerEvent('lotusrp:onboard:sceneDone')`, emit client event `lotusrp:spawn:ready` |
| 13 | Server → client: open charselect (po min dwell time) | `lotusrp_spawn/server.lua` | Gate: czeka do `phaseStartTime + SCENE_MIN_MS`, potem `onboardState[src] = CHARSELECT`, `TriggerClientEvent('lotusrp:onboard:openCharselect', src)` |
| 14 | Charselect takes over | `lotusrp_charselect/client.lua` | `HandOffCamera` → interpolacja ze "settle" do close-up na actor pedzie (ten sam ped, ten sam leżak), cinematic bars hide, UI slide-in |
| 15 | User klika slot | `lotusrp_charselect` → `lotusrp_spawn` | `exports.lotusrp_spawn:UpdatePreviewPedAppearance(skin, gender)` → hot-swap wyglądu actor peda |
| 16 | User klika "PRZEJDŹ DALEJ" | `lotusrp_charselect/server.lua` | Walidacja `citizenid` ownership przez qbx_core, jeśli OK: `TriggerServerEvent('lotusrp:onboard:characterSelected', citizenid)` |
| 17 | Server: complete onboarding | `lotusrp_spawn/server.lua` | `onboardState[src] = SPAWNED`, `MarkPlayerOnboardingComplete(src)` → bucket = 0, emit client event do teleportu na gameplay spawn |
| 18 | Cleanup | `lotusrp_spawn/client.lua` | `endV2SpawnSequence` — destroy actor ped, NPC, detach attach, clear world state, unfreeze player, revisible |

**Kluczowa właściwość:** od punktu 2 do punktu 11 ekran jest **czarny** (blackout + splash overlay + cinematic bars). Fade in dopiero na już-gotową scenę. Nigdy nie widać "zanim coś się wczyta".

### 4.3 Integration events

**Client → server (wszystkie z walidacją state):**
- `lotusrp:onboard:loadingDone`
- `lotusrp:onboard:splashDone`
- `lotusrp:onboard:sceneDone`
- `lotusrp:onboard:characterSelected` (payload: `citizenid`)

**Server → client:**
- `lotusrp:onboard:showSplash`
- `lotusrp:onboard:startScene`
- `lotusrp:onboard:openCharselect`
- `lotusrp:onboard:spawnComplete` (teleport do gameplay)

**Client-local eventy (zachowujemy, używane przez charselect):**
- `lotusrp:splash:finished`
- `lotusrp:spawn:ready`
- `lotusrp:spawn:introFinished`
- `lotusrp:spawn:ended`

**Exports (zachowujemy + nowe):**

`lotusrp_spawn`:
- `IsSpawnReady()`, `WaitForSpawn()`, `IsIntroFinished()`, `WaitForIntro()` — bez zmian
- `EndSpawnSequence()` — wołany przez charselect po "complete"
- `GetCinematicCamera()`, `HandOffCamera()`, `HideCinematicBars()` — charselect używa
- `UpdatePreviewPedAppearance(skin, gender)` — hot-swap wyglądu actor peda
- `GetPreviewPed()` — zwraca handle actor peda (dla charselect debug)
- `GetFocusPoint()` — zwraca `Config.Scene.apartmentOrigin`
- **NOWE** `DebugStartScene()`, `DebugEndScene()`, `DebugSaveCinematicCam()`, `DebugTeleportToScene()` — thin wrappers dla devtools

`lotusrp_spawn/server.lua`:
- `MarkPlayerOnboardingComplete(src)` — bez zmian
- `IsPlayerInOnboarding(src)` — bez zmian

---

## 5. Camera Choreography

**Total duration:** **7200 ms** (konfigurowalne w `config.lua`)

**Waypoints (z poprawionym pitch dla widoku na leżaki):**

| Faza | Dur (ms) | coords | rot (pitch, roll, yaw) | FOV | Intent |
|---|---|---|---|---|---|
| `intro_wide` | 1800 | `(-1106.35, 555.08, 205.0)` | `(-35.0, 0.0, 321.08)` | 55 | Wysoko nad willą, wide panorama, taras w dolnej 1/3 |
| `approach` | 2200 | `(-1061.32, 606.16, 180.0)` | `(-28.0, 0.0, 325.72)` | 48 | Dolly-in, kamera schodzi |
| `enter` | 2000 | `(-1031.47, 627.43, 165.0)` | `(-20.0, 0.0, 357.93)` | 44 | Nad samym tarasem, 3/4 view |
| `settle` | 1200 | `(-1030.84, 654.80, 159.5)` | `(-18.0, 0.0, 10.0)` | 36 | Close-up actor peda, boczne NPC symetrycznie |

**Kluczowe zmiany vs obecny config:**
- Z kamery w każdym waypointie podniesione o 10-15m
- `rot.x` (pitch) zaostrzony z `-2° do -25°` na `-18° do -35°` (patrzenie w dół na leżaki)
- FOV settle 38 → 36 (lekki tele-look)

**Easing:** `1, 1` (cubic in-out) dla wszystkich fazem — filmowa płynność.

**Cinematic bars:** height 8%, fade-in 800ms, fade-out 600ms. `removeAtPhase = 'settle'` — paski znikają w ostatniej fazie żeby user miał pełne tło pod UI charselect.

**Charselect camera handoff:**
Po `settle` kamera interpoluje ze starej pozycji do close-up actor peda. Nowy `Config.Studio` w `lotusrp_charselect/config.lua`:

```lua
Config.Studio = {
    pedCoords = vector3(-1031.35, 656.00, 156.44),  -- actor ped (środkowy leżak)
    pedHeading = 196.99,
    camDistance = 2.8,
    camHeight = 0.8,              -- kamera patrzy lekko z góry (ped leży)
    camLookHeightOffset = -0.1,   -- cel = głowa peda, nieco nad podłożem
    camFov = 36.0,
    transitionMs = 1500,
    zoom = { min = 2.0, max = 4.5, step = 0.3 },  -- węższy zakres niż old studio
}
```

Poprzedni `Config.Studio.pedCoords = (501, 5605, 797)` (Zancudo studio) usuwamy — nie używamy już osobnego studia, charselect korzysta ze sceny tarasowej.

**Fine-tuning:** po implementacji waypoints można dostroić przez `/lotus_scene_cam` (devtools) — kamera jest aktywna podczas sekwencji, komenda loguje current coord/rot/fov do konsoli.

---

## 6. Anti-cheat & Izolacja

### 6.1 Routing bucket per player

**Bez zmian vs obecny kod.** Bucket = `playerId + 1000`, population disabled, entity lockdown `relaxed`. Cleanup na bucket = 0 dopiero na `MarkPlayerOnboardingComplete`.

### 6.2 Server-authoritative state machine (SOFT)

Server utrzymuje `onboardState[src]`:

```
CONNECTING → LOADING → SPLASH → SCENE → CHARSELECT → SPAWNED
```

Wszystkie transitions emitowane są przez server do klienta. Client nie może skipnąć fazy — wysyła tylko *ACK* że zakończył swój etap, server decyduje kiedy przechodzić dalej.

**Walidacja eventów (soft, bez kick):**
```lua
RegisterNetEvent('lotusrp:onboard:splashDone', function()
    local src = source
    if onboardState[src] ~= 'SPLASH' then
        -- out-of-order event (może duplicate po lag) → ignore + log
        flood_counter[src] = (flood_counter[src] or 0) + 1
        return
    end
    -- ...
end)
```

**Hard action** (kick) tylko przy flood: `>10 invalid events w 5s`.

### 6.3 Min dwell time — server-side gate (nie kick)

```lua
SPLASH_MIN_MS = 3500
SCENE_MIN_MS  = 6500
```

Server nie przechodzi do następnej fazy przed minimum — jeśli ACK przyjdzie wcześniej, **ignorujemy, czekamy**. Żadnych kicków za "za szybko".

### 6.4 Character ownership check (HARD)

Przy `characterSelected`:
```lua
-- w lotusrp_charselect/server.lua
local char = qbx_core.GetPlayerByCitizenId(citizenid)
local playerLicense = GetPlayerIdentifierByType(src, 'license')
if char.PlayerData.license ~= playerLicense then
    DropPlayer(src, 'Anti-cheat: invalid character ownership')
    return
end
```

To jest 100% deterministyczny check — zero false positives.

### 6.5 Anti-teleport watchdog (bez zmian)

Obecny watchdog (5s interval, 50m max drift, tylko distance check) — zostawiamy. **Nie dodajemy** health/weapon checks (konflikt z innymi resource'ami).

### 6.6 Client-side protections (bez zmian)

`DisableAllControlActions(0/1/2)`, `SetPlayerInvincible(true)`, `FreezeEntityPosition(true)` — już są w obecnym kodzie. Zostawiamy.

---

## 7. Performance / Optymalizacja pod 200+ graczy

### 7.1 Zero IPL

`Config.Scene.ipl = nil`. Usuwamy gałąź `LoadMpDlcMaps` / `RequestIpl` / prop sets. Oszczędność ~50-80MB per player + 500ms load time.

### 7.2 Single pre-stream

Dziś `streamSceneArea` wywołane 2x. Redukujemy do **1x** w `startV2SpawnSequence`, radius 60m (mniejszy niż obecne 75/100m).

### 7.3 Model caching

Modele w scenie: `mp_m_freemode_01`, `mp_f_freemode_01` — zawsze w pamięci (zero load). Wycinamy `s_f_y_stripper_01/02` ze `spec'u`.

Custom models (jeśli identity-creator doda) — `loadModelAsync` z timeout 5s + fallback do freemode.

### 7.4 Actor ped: create-once, appearance-swap-many

- Jeśli gender się nie zmienia → `SetPedComponentVariation` / `illenium-appearance:setPedAppearance` (tani, ped żyje)
- Jeśli gender zmiana → `DeleteEntity` + `CreatePed` + `TaskStartScenarioInPlace` (droższy, ~100ms)

Ten pattern już istnieje w `UpdatePreviewPedAppearance` — zostawiamy.

### 7.5 Server event flow

200× `playerJoining` = 200× `SetPlayerRoutingBucket` ≈ 20ms total. Non-blocking. 200× DB queries na `characterSelected` — kolejkują się na oxmysql pool (default 10), max delay ~2-3s w peak.

Nie dodajemy custom throttling — polegamy na FiveM event queue + oxmysql pool.

### 7.6 Resource restart recovery

**Server:** `onResourceStart` rebuilduje `playerInOnboarding` z routing bucket (już jest w obecnym kodzie).

**Client (NOWE):** `onClientResourceStart` detektuje `GetPlayerRoutingBucket > 1000` + `not sceneActive` → rebuild sceny za blackout'em:
```lua
if currentBucket > 1000 and not sceneActive then
    DoScreenFadeOut(0)
    startV2SpawnSequence()
    DoScreenFadeIn(800)
end
```

**Server state rebuild:** konserwatywny — jeśli gracz był `SCENE`/`CHARSELECT`, ustawiamy na `SCENE` (przechodzi przez scenę ponownie, safer niż zgadywanie).

### 7.7 Debug off production

`Config.Debug = false` przed production. Obecnie `true` × 200 graczy × ~20 print statements = 4000 linii log per onboarding wave.

Opcjonalnie `Config.ProfileScene = false` — gdy true, mierzy czas fazy (dev only).

### 7.8 TV prop disabled

`Config.Tv = nil` (już jest). Zero DUI browsers. Oszczędność ~20MB × 200 = 4GB RAM.

### 7.9 Watchdog cost

200 iteracji per 5s = 40 ops/s. Trivial, bez zmian.

---

## 8. Error Handling & Edge Cases

### 8.1 Player disconnects mid-scene
Server `playerDropped` → `playerInOnboarding[src] = nil`, `onboardState[src] = nil`. FiveM GC'uje entities w bucket.

### 8.2 Resource restart mid-scene
Server rebuilds tracking. Client rebuilds scene za blackoutem (§7.6). State konserwatywnie rewinduje do SCENE.

### 8.3 Charselect DB timeout
Server-side timeout 10s na query. Jeśli DB fail → emit `lotusrp:charselect:error` z komunikatem. Client pokazuje modal, komenda `/retry` po 3 failach.

### 8.4 Model load timeout
`loadModelAsync` timeout 5s → fallback do `mp_m_freemode_01`/`mp_f_freemode_01`. Log warn. Scena nie zawiesza się.

### 8.5 illenium-appearance missing
`pcall` wrap istnieje. Fallback do `dressPedDefault`. Log warn jednorazowy.

### 8.6 Client crash mid-scene
FiveM `playerDropped` po ~30s timeout → 8.1. Po rejoin nowy bucket, nowa scena.

### 8.7 Cheater StopResource client-side
Server state gates blokują postęp. Cheater utknięty w buckecie (widzi static scene/nic). Acceptable — nie omija systemu, tylko psuje sobie UX.

### 8.8 Identity creator niedostępny (etap 4 nie zrobiony)
`lotusrp_charselect` sprawdza `GetResourceState('lotusrp_identity')`. Jeśli != `started` → modal `errors.identityNotReady`, user wraca do charselect (może wybrać istniejącą postać).

### 8.9 Pierwsze logowanie (brak postaci w DB)
Puste sloty z "STWÓRZ NOWĄ". Actor ped ma default freemode male skin. Klik "STWÓRZ" → flow do identity (8.8).

### 8.10 Lounger prop not found (streaming race)
`GetClosestObjectOfType` → 0 po pierwszej próbie. Retry raz po `streamRetryMs` (500ms). Jeśli wciąż fail → ped bez attach, scenariusz w miejscu (acceptable degraded visual), log warn.

### 8.11 Stale state (admin manipulacja bucketu)
Watchdog detektuje mismatch (bucket=0 ale scene active) → force `endV2SpawnSequence`.

### 8.12 Server start race
Gracz łączy się zanim resources wystartują. FiveM queue'uje `playerJoining`. Akceptujemy krótki moment default Michaela w pierwszych 2s po server start (nieproduktywny window).

**Non-goals w error handling:**
- Brak "pause/resume" animacji
- Brak queue >200 graczy (slot limit = osobna warstwa)
- Brak "join w połowie cinematic" (każdy startuje od zera)

---

## 9. Dev Commands Policy

**Centralizacja w `lotusrp_devtools`.** `lotusrp_spawn` nie ma własnych debug komend ani duplikatów.

### 9.1 Usuwamy z `lotusrp_spawn/client.lua`:
- `/lotusrp_spawn_v2_save_pos` (duplikat `/lotus_pos`)
- `/lotusrp_spawn_v2_save_gameplaycam` (duplikat `/lotus_cam`)
- `/lotusrp_spawn_v2_identify_interior` (duplikat `/lotus_int`)
- `/lotusrp_spawn_v2_save_cam` (przez export → devtools)
- `/lotusrp_spawn_v2_tp_to_origin` (przez export → devtools)
- `/lotusrp_spawn_v2_scene_test` (przez export → devtools)
- `/lotusrp_spawn_v2_scene_cleanup` (przez export → devtools)

### 9.2 Zostaje w `lotusrp_spawn/client.lua`:
- `/lotusrp_spawn_test` — toggle sekwencji (core)
- `/lotusrp_spawn_end` — end sekwencji (core)
- `/lotusrp_spawn_status` — status runtime (core/admin)

### 9.3 Nowe exports w `lotusrp_spawn` (dla devtools):
```lua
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

### 9.4 Dodajemy do `lotusrp_devtools/client.lua`:

**`/lotus_lounger`** — ray trace z gameplay cam → model hash obiektu pod celownikiem (StartShapeTestRayCamDir + GetEntityModel na hit). Używany do identyfikacji modelu leżaka dla `Config.Loungers.model`.

**`/lotus_scene_start`** — `exports.lotusrp_spawn:DebugStartScene()` (gdy dev chce toggle sceny bez pełnego flow)

**`/lotus_scene_end`** — `exports.lotusrp_spawn:DebugEndScene()`

**`/lotus_scene_cam`** — `exports.lotusrp_spawn:DebugSaveCinematicCam()` + print wyniku (harvest waypoint z aktywnej kamery script)

**`/lotus_scene_tp`** — `exports.lotusrp_spawn:DebugTeleportToScene()` (instant teleport do sceny)

### 9.5 Bez zmian w devtools:
`/lotus_pos`, `/lotus_cam`, `/lotus_int`, `/lotus_scan` — już działają, zostawiamy.

**Production config:** `lotusrp_devtools` w `[lotusrp]/server.cfg` można `ensure` tylko na dev server; na production pomijamy.

---

## 10. Config Surface

### 10.1 `lotusrp_spawn/config.lua`

```lua
Config.Debug = false  -- production default
Config.ProfileScene = false  -- dev-only timing

Config.RoutingBucket = {
    offset = 1000,
    disableWorldPopulation = true,
}

Config.Player = {
    invisible = true,
    noCollision = true,
    invincible = true,
    frozen = true,
    offMapCoords = vector3(0.0, 0.0, -500.0),  -- NEW: safe spot pod mapą
}

Config.Scene = {
    ipl = nil,                    -- Vinewood Hills nie wymaga IPL
    interiorPropSets = nil,
    apartmentOrigin = vector3(-1031.35, 656.00, 156.44),
    apartmentHeading = 196.99,
    preStreamRadius = 60.0,
    preStreamTimeoutMs = 5000,
}

Config.WorldState = {
    timeH = 22, timeM = 0,
    weather = 'CLEAR',
}

Config.Loungers = {
    model = 0,                    -- set po /lotus_lounger
    attachOffset = vector3(0.0, 0.0, 0.3),
    attachRotation = 0.0,
    searchRadius = 2.5,
    streamRetryMs = 500,
}

Config.LoftPed = {               -- actor ped (środkowy leżak)
    coords = vector3(-1031.35, 656.00, 156.44),
    heading = 196.99,
    scenario = 'WORLD_HUMAN_SUNBATHE_BACK',
    defaultModel = 'mp_m_freemode_01',
}

Config.ExtraPeds = {
    {
        name = 'lewy_lezak',
        model = 'mp_f_freemode_01',
        coords = vector3(-1032.64, 655.85, 156.44),
        heading = 208.30,
        scenario = 'WORLD_HUMAN_SUNBATHE_BACK',
        preset = 'bikini_1',     -- preset wyglądu (patrz §11)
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

Config.CameraWaypoints = {
    { phase='intro_wide', coords=vector3(-1106.35, 555.08, 205.0),
      rot=vector3(-35.0, 0.0, 321.08), fov=55, duration=1800, easing_in=1, easing_out=1 },
    { phase='approach',   coords=vector3(-1061.32, 606.16, 180.0),
      rot=vector3(-28.0, 0.0, 325.72), fov=48, duration=2200, easing_in=1, easing_out=1 },
    { phase='enter',      coords=vector3(-1031.47, 627.43, 165.0),
      rot=vector3(-20.0, 0.0, 357.93), fov=44, duration=2000, easing_in=1, easing_out=1 },
    { phase='settle',     coords=vector3(-1030.84, 654.80, 159.5),
      rot=vector3(-18.0, 0.0, 10.0),   fov=36, duration=1200, easing_in=1, easing_out=1 },
}

Config.Tv = nil  -- wyłączone dla tej sceny

Config.CinematicV2 = {
    barHeightPercent = 8,
    fadeInMs = 800,
    fadeOutMs = 600,
    removeAtPhase = 'settle',
}

Config.OnboardingTimings = {     -- NEW: server-side min dwell
    splashMinMs = 3500,
    sceneMinMs = 6500,
}

Config.OnboardingFlood = {       -- NEW: flood detection
    maxInvalidEventsPer5s = 10,
}
```

### 10.2 `lotusrp_charselect/config.lua`

```lua
-- Config.Studio zmieniony: już nie Zancudo, tylko scena tarasowa
Config.Studio = {
    pedCoords = vector3(-1031.35, 656.00, 156.44),
    pedHeading = 196.99,
    camDistance = 2.8,
    camHeight = 0.8,
    camBackAngleOffset = 0.0,
    camSideOffset = 1.2,
    camLookHeightOffset = -0.1,
    camFov = 36.0,
    transitionMs = 1500,
    zoom = { min = 2.0, max = 4.5, step = 0.3 },
}
```

### 10.3 `lotusrp_splash/config.lua`
Bez zmian wartości, ale dodajemy interpretację `onClientResourceStart` blackout guard (implementation-level, nie config).

---

## 11. Appearance Presets (Bikini NPC)

Dla 2 NPC na bocznych leżakach — 2 presety wyglądu bikini (`mp_f_freemode_01` components). Wartości estimate — fine-tune w grze:

```lua
Config.AppearancePresets = {
    bikini_1 = {
        components = {
            [0]  = {drawable=0,  texture=0},   -- face
            [2]  = {drawable=15, texture=0},   -- hair (long)
            [3]  = {drawable=15, texture=0},   -- torso (naked torso)
            [4]  = {drawable=15, texture=0},   -- legs (naked)
            [6]  = {drawable=35, texture=0},   -- shoes (sandals)
            [8]  = {drawable=15, texture=0},   -- undershirt (bikini top)
            [11] = {drawable=15, texture=0},   -- torso2 (bikini bra)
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
```

Loader function w `lotusrp_spawn/client.lua`: `applyAppearancePreset(ped, presetName)`.

---

## 12. File Structure Changes

```
lotusrp_splash/
├── client.lua                  [modified: onClientResourceStart blackout guard FIRST thing]
├── config.lua                  [unchanged values]
└── html/                       [unchanged]

lotusrp_spawn/
├── fxmanifest.lua              [unchanged — server_script + html bars już jest]
├── config.lua                  [MAJOR REWRITE per §10.1 — nowe: Loungers, OnboardingTimings, OnboardingFlood, AppearancePresets, ExtraPeds z presetami]
├── client.lua                  [MAJOR REWRITE:
│                                - usunięte dev komendy (§9.1)
│                                - nowe exports (§9.3)
│                                - scene flow rewritten per §4.2 (server-controlled)
│                                - peds: attach pattern per §2
│                                - IPL code removed (no-op)
│                                - onClientResourceStart recovery per §7.6
│                                - debug off (§7.7)]
├── server.lua                  [MAJOR ADDITIONS:
│                                - onboardState machine per §6.2
│                                - server-triggered client events per §4.2
│                                - min dwell gate per §6.3
│                                - flood detection per §6.2]
└── html/                       [unchanged — cinematic bars]

lotusrp_charselect/
├── fxmanifest.lua              [unchanged]
├── config.lua                  [Config.Studio rewritten per §10.2]
├── client.lua                  [modified:
│                                - interpolacja kamery z 'settle' na nowe coords (actor ped)
│                                - UpdatePreviewPedAppearance wywoływane per slot click (już jest)]
├── server.lua                  [NEW OR MODIFIED:
│                                - character ownership check per §6.4
│                                - triggers lotusrp:onboard:characterSelected]
└── html/                       [unchanged]

lotusrp_devtools/
├── fxmanifest.lua              [unchanged — same client_script]
└── client.lua                  [ADDITIONS per §9.4:
                                 /lotus_lounger (ray trace)
                                 /lotus_scene_start, _end, _cam, _tp (via exports)]
```

**Resource count:** bez zmian (5 resources). Żadnego nowego resource'u.

---

## 13. Testing Plan

### 13.1 Manual (in-game, single player)

1. Start serwer, uruchom `lotusrp_devtools` (dev mode)
2. Odpal `/lotus_lounger` nad jednym z leżaków → capture hash → wstaw do `Config.Loungers.model`, restart `lotusrp_spawn`
3. `/connect` fresh → od loadingscreen do charselect, obserwuj:
   - [ ] Żaden flash Michaela przed splashem
   - [ ] Splash "WITAJ NA LOTUSRP" się pojawia po ~1.5s loading
   - [ ] Blackout płynnie przechodzi do fade-in na cinematic
   - [ ] Kamera leci od wide → approach → enter → settle z widocznymi 3 leżakami
   - [ ] Actor ped (środkowy) + 2 NPC (boczne) leżą NA leżakach, nie w powietrzu
   - [ ] Po 7s charselect UI wysuwa się z prawej, kamera zbliża do actor peda
   - [ ] Klik na slot → actor ped zmienia wygląd (przy zmianie gender — reload model)
   - [ ] "PRZEJDŹ DALEJ" → teleport do gameplay, bucket = 0

### 13.2 Multi-client stress (manual, 5+ klientów z devserver)

1. 5 graczy łączy się jednocześnie
2. Każdy widzi tylko swoją scenę (zero innych graczy w kadrze)
3. Każdy przechodzi przez flow niezależnie
4. Server log: zero "invalid state" warningów na happy path

### 13.3 Anti-cheat test (manual, cheat-simulation)

1. Client `TriggerServerEvent('lotusrp:onboard:splashDone')` w stanie `LOADING`
   - Expected: ignored, log w server console, gracz nie przechodzi dalej
2. Client spamowanie `splashDone` × 15 razy w 5s
   - Expected: kick `flood detected`
3. Client `TriggerServerEvent('lotusrp:onboard:characterSelected', fake_citizenid)`
   - Expected: `DropPlayer` po ownership check
4. Client `SetEntityCoords` na 500m od origin podczas sceny
   - Expected: watchdog resetuje po 5s

### 13.4 Resource restart test

1. Gracz w fazie `SCENE`
2. Admin `restart lotusrp_spawn`
3. Expected: blackout + scene rebuild, gracz przechodzi przez scenę ponownie, nie zostaje w "czarnym ekranie"

### 13.5 Edge cases

- Reject DB (wyłącz oxmysql) → charselect error modal
- Brak identity resource → modal `identityNotReady`, user wraca do charselect
- Pierwsze logowanie (0 postaci) → puste sloty, actor ped default freemode

### 13.6 Performance sanity

- `Config.Debug = false` → `console log < 100 linii` na full flow jednego gracza
- `txAdmin` resource monitor → `lotusrp_spawn` < 1ms/frame przy 5 graczach
- FiveM `profiler` (F8) → brak stutterów > 30ms w `onClientResourceStart`

---

## 14. Open Questions (do rozstrzygnięcia w implementacji)

1. **Exact lounger model hash** — do ustalenia po odpaleniu `/lotus_lounger` w grze
2. **`attachOffset.z`** — fine-tune 0.2-0.5m, żeby ped wizualnie leżał na leżaku bez przebijania/lewitacji
3. **Bikini presety component IDs** — estimate w §11, dostroić w grze
4. **Camera waypoints pitch** — estimate w §5, dostroić przez `/lotus_scene_cam`
5. **Charselect server-side** — nie widziałem pełnego kodu `lotusrp_charselect/server.lua`, zakładam że istnieje w obecnym kształcie i rozszerzam o ownership check

Wszystkie powyższe to **implementation-level tuning**, nie design-level decisions. Spec jest kompletny pod kątem architektury.

---

## 15. Summary — co dostarczymy

- **Płynny onboarding** loadingscreen → splash → scena → charselect bez żadnego flasha/cutu
- **Actor ped na środkowym leżaku** z wyglądem wybranej postaci, hot-swap przy zmianie slota
- **2 NPC bikini freemode** na bocznych leżakach, attach pattern (nie lewitują)
- **Cinematic kamera 7.2s** z poprawionym pitch pokazującym leżaki w kadrze
- **Server-authoritative state machine** (soft, bez false-positive kicków)
- **Character ownership check** na `characterSelected`
- **Per-player routing bucket isolation** (200+ graczy bez visual cross-contamination)
- **Resource restart recovery** (client + server)
- **Centralized dev commands w `lotusrp_devtools`**, `lotusrp_spawn` bez duplikatów
- **Zero IPL, zero TV prop, minimal pre-stream** — zoptymalizowany footprint
