# Spawn Animation Rework — Design Spec

**Date:** 2026-04-23
**Scope:** `lotusrp_spawn` resource — rework całej sekwencji intro między splashem a charselectem.
**Status:** Draft, pending user review.

---

## 1. Goal

Zastąpić obecną animację (orbit kamery wokół peda na Mt. Chiliad, zachód słońca, gracz stoi) nowym, filmowym intro w **LotusRP loft** — eleganckim apartamencie z widokiem na nocne Los Santos. Ta sama scena będzie potem używana przez `lotusrp_charselect` i przyszły `lotusrp_skincreator`, tworząc spójny onboarding end-to-end bez teleportów między lokacjami.

Nowa animacja musi:
- Dawać filmowy "LA noir" vibe
- Kończyć się kadrem, w którym postać stoi w prawej 2/3 ekranu, a lewa 1/3 to widok na miasto przez okno (tło pod panel UI charselect, który ma 390px szerokości)
- Nie pokazywać innych graczy w scenie (izolacja na 200+ graczy)
- Wyświetlać LotusRP branding (logo na TV prop w apartamencie)

## 2. Non-goals (out of scope dla tego speca)

- Charselect UI / logika — osobny sub-projekt
- Skin creator — osobny sub-projekt
- Identity creator, faction chooser — osobne sub-projekty
- Load screen — `lotusrp_loadingscreen` nie jest dotykany
- Splash screen — `lotusrp_splash` nie jest dotykany
- Zmiany w schemacie DB — spawn animation nie zapisuje niczego

## 3. Scene Definition

**Lokalizacja:** Eclipse Towers MP Penthouse (vanilla GTA V, ładowany przez IPL request).

Konkretny IPL do potwierdzenia w trakcie implementacji — kandydaci: `apa_v_mp_h_01_a` (Modern 1), `apa_v_mp_h_08_a` (Eclipse #1), `apa_v_mp_h_09_a` (Eclipse #2). Decyzja po walk-through w grze — który ma najlepszy widok na miasto i przestrzeń na choreografię kamery.

**World state podczas sceny:**
- Godzina: **22:00** (noc z neonami)
- Pogoda: **CLEAR** lub **FOGGY** (do przetestowania w trakcie, co daje lepszy atmospheric look bez utrudniania widoczności miasta)
- Override przez `NetworkOverrideClockTime` + `SetWeatherTypeNowPersist` — tylko dla graczy w routing bucket sceny (dla graczy w świecie gameplayu pogoda pozostaje normalna)

**Props w scenie:**
- Wszystkie meble apartamentu pochodzą z istniejącego IPL (brak spawnowania mebli)
- Dodajemy: **1× TV prop** (model `prop_tv_flat_01` lub podobny flat-screen) umieszczony na bocznej ścianie lofta, w polu widzenia kamery w końcowym kadrze, ale **nie zasłaniający postaci ani obszaru lewego panelu UI**
- TV prop renderuje `lotusrp_shared` / `lotusrp_splash` logo przez `DuiBrowser` (szczegóły w sekcji 6)

**Postać gracza (player ped):**
- Stoi przy oknie, **twarzą do okna / tyłem do kamery**, z lekkim przekrzywieniem sylwetki
- Scenariusz animacji: `WORLD_HUMAN_SMOKING` lub `WORLD_HUMAN_TOURIST_MAP_ROOF` — do potwierdzenia przy implementacji, szukamy spokojnej stojącej pozy
- Pozycjonowanie: X szesnastka w prawej 2/3 ekranu po zakończeniu animacji kamery
- Frozen + invincible + no-collision podczas całej sceny

## 4. Camera Choreography

**Total duration:** **7000 ms** (konfigurowalne w `config.lua`)

**Fazy (timing przybliżony, konfigurowalny):**

| Faza | Czas (ms) | Pozycja kamery | Efekt |
|---|---|---|---|
| **Intro wide** | 0 – 1500 | Daleko, wysoko nad Downtown LS (Z~200), szeroki shot na skyline, kamera w powolnym orbicie | Panorama neonowego miasta, mgła, ustalenie skali |
| **Approach** | 1500 – 3500 | Kamera leci w kierunku apartamentu Eclipse Towers, zbliża się do okna | Dolly-in, szybkość łagodnie opada |
| **Enter loft** | 3500 – 4500 | Kamera "wlatuje przez okno" — przecina płaszczyznę okna, jest już wewnątrz lofta | Krótki, szybki przelot |
| **Orbit** | 4500 – 6000 | Kamera wolno okrąża wnętrze, mija TV z logo (glow, krótka chwila focus) | TV z logo LotusRP przebłyskuje w kadrze |
| **Settle** | 6000 – 7000 | Kamera zatrzymuje się w końcowym kadrze: 3/4 z ukosa, postać w prawej 2/3 ekranu, okno z LS w lewej 1/3 | Landing shot |
| **Handoff** | 7000+ | Kamera pozostaje w tej pozycji — `lotusrp_charselect` przejmuje ją przez `HandOffCamera()` | Hand-off do charselect |

**Cinematic bars** (czarne paski góra/dół, obecne w `lotusrp_spawn/html/`) widoczne przez fazy Intro→Orbit, znikają w fazie Settle żeby odsłonić pełny kadr pod UI.

**Implementacja techniczna:**
- Waypointy kamery jako tablica w `config.lua` (każdy waypoint: coords, rotation, fov, duration, easing)
- W `client.lua` CreateThread iteruje po waypointach i `SetCamActiveWithInterp` między kolejnymi
- Easing: default `1, 1` (cubic in-out), konfigurowalne per waypoint

## 5. Per-player Isolation

**Problem:** Przy 200 graczach, bez izolacji, każdy gracz widziałby innych graczy stojących w swoich apartamentach, kamery latające, TV props wszystkich. Wizualny chaos i leak inputu.

**Rozwiązanie:** **Routing buckets** — feature FiveM wbudowany w engine. Każdy gracz jest przypisany do unikalnego bucket ID, widzi tylko entities w swoim bucket.

**Architektura:**

- **Server-side** (`lotusrp_spawn/server.lua` — NOWY plik):
  ```
  Na playerConnecting / playerJoining:
    bucket = playerServerId + 1000    -- unique per player, safe range
    SetPlayerRoutingBucket(source, bucket)
    SetRoutingBucketPopulationEnabled(bucket, false)    -- wyłącz NPC population w scenie
    SetRoutingBucketEntityLockdownMode(bucket, 'relaxed')
  Na evencie 'lotusrp:spawn:complete' (emitowanym gdy gracz kończy flow onboardingu):
    SetPlayerRoutingBucket(source, 0)    -- powrót do wspólnego świata gameplayu
  Na playerDropped:
    -- bucket auto-freed przez FiveM
  ```

- **Client-side:** nie trzeba nic specjalnego — routing bucket jest na playerze, wszystkie CreatePed / CreateObject / IPL loadowane przez klienta automatycznie są w jego bucket.

**Charselect / skin creator współdzielą bucket** — gracz pozostaje w swoim bucket od spawn intro, przez charselect, identity, faction chooser, skin creator, aż do momentu "wejścia do gry" — wtedy dopiero bucket → 0.

**Event `lotusrp:spawn:complete`** emitowany będzie przez `lotusrp_charselect` (albo skin creator, w zależności od tego czy gracz wybiera istniejącą postać czy tworzy nową) w momencie faktycznego wejścia do gameplayu.

## 6. TV Logo (DUI Screen)

**Prop:** `prop_tv_flat_01` (lub podobny; model do potwierdzenia w runtime)

**Umieszczenie:** Na bocznej ścianie lofta — wybór dokładnej pozycji w `config.lua` jako `vector3 + heading`. Widoczny dla kamery w fazie **Orbit** (4500–6000 ms), kadrowany tak, żeby w fazie **Settle** nie znajdował się w lewej 1/3 ekranu (nie kolidował z UI).

**Renderowanie logo:**
- Asset: istniejący `lotusrp_splash/html/assets/logo.gif` (z glow effect) lub `lotusrp_charselect/html/assets/logo.svg`
- Mechanizm: `CreateRuntimeTxd` + `CreateDuiBrowser` + `CreateRuntimeTextureFromDuiHandle` → podmiana tekstury ekranu TV prop
- Plik HTML renderowany przez DUI: mały `html/tv.html` w `lotusrp_spawn/`, wyświetlający logo na czarnym tle z subtelnym glow (red `drop-shadow` jak w splashu)
- Animacja logo: lekkie pulsowanie red glow (CSS keyframes), takie same jak w `lotusrp_splash/html/index.html`

**Cleanup:** DUI browser i tekstura są zwalniane przy `endSpawnSequence()` albo `onResourceStop`.

## 7. Integration Points

**Eventy (istniejące, zachowujemy):**
- `lotusrp:splash:finished` — spawn nasłuchuje, startuje sekwencję
- `lotusrp:spawn:cameraReady` — emitowany gdy kamera startuje (dotychczas nieużywany, zostawiamy dla przyszłych integracji)
- `lotusrp:spawn:introFinished` — emitowany gdy animacja kamery się kończy (faza Settle)
- `lotusrp:spawn:ready` — emitowany gdy spawn jest gotowy oddać kontrolę (charselect na to czeka)
- `lotusrp:spawn:ended` — emitowany gdy `endSpawnSequence()` kończy scenę

**Eventy (NOWE):**
- `lotusrp:spawn:complete` — emitowany **externally** przez resource który kończy cały onboarding flow (charselect po wybraniu postaci lub skin creator po zapisaniu nowej). Server reaguje na to zdjęciem routing bucket.

**Exports (istniejące, zachowujemy):**
- `HandOffCamera()`, `GetCinematicCamera()`, `GetPreviewPed()`, `IsSpawnReady()`, `WaitForSpawn()`, `UpdatePreviewPedAppearance()` — używane przez charselect, nic nie zmieniamy

**Zależności (fxmanifest.lua):**
- `lotusrp_shared` (istniejąca) — design tokens (gdy w końcu podpięte globalnie)
- `lotusrp_splash` (istniejąca) — czekamy na jego event kończący

## 8. Config Surface

Nowy `lotusrp_spawn/config.lua` wystawia (aktualne pola + nowe):

```lua
Config.Scene = {
    ipl = 'apa_v_mp_h_01_a',               -- do potwierdzenia, lista 3 kandydatów
    apartmentOrigin = vector3(-774.0, 341.17, 212.39),   -- wewnątrz lofta
    apartmentHeading = 0.0,
}

Config.WorldState = {
    time = { h = 22, m = 0, s = 0 },
    weather = 'CLEAR',                      -- albo 'FOGGY'
}

Config.CameraWaypoints = {
    -- tablica 5 waypointów, każdy: coords, rot, fov, duration, easing
    {coords = vector3(...), rot = vector3(...), fov = 50.0, duration = 1500, easing = 'inOutCubic'},
    -- ... 4 more
}

Config.PreviewPed = {
    coords = vector3(...),                  -- przy oknie
    heading = ...,                          -- tyłem do kamery
    scenario = 'WORLD_HUMAN_SMOKING',      -- do potwierdzenia
    defaultModel = 'mp_m_freemode_01',
}

Config.Tv = {
    model = 'prop_tv_flat_01',
    coords = vector3(...),
    heading = ...,
    logoUrl = 'nui://lotusrp_spawn/html/tv.html',
}

Config.Cinematic = {
    barHeightPercent = 8,
    fadeInMs = 800,
    fadeOutMs = 500,
    removeAtPhase = 'settle',               -- paski znikają w fazie settle
}

Config.Player = {                           -- bez zmian z obecnej wersji
    invisible = true, noCollision = true,
    invincible = true, frozen = true,
}

Config.RoutingBucket = {
    offset = 1000,                          -- bucket = playerId + offset
    disableWorldPopulation = true,
}

Config.Debug = true
```

## 9. File Structure Changes

```
lotusrp_spawn/
├── fxmanifest.lua              [modified: add server_script, html/tv.html]
├── config.lua                  [modified: replaced with new Config structure from §8]
├── client.lua                  [modified: IPL load, waypoint cam system, TV prop + DUI, pose change]
├── server.lua                  [NEW: routing bucket management]
└── html/
    ├── index.html              [unchanged: cinematic bars]
    ├── script.js               [unchanged]
    ├── style.css               [unchanged]
    └── tv.html                 [NEW: DUI content for TV prop logo]
```

## 10. Error Handling

- **IPL load fail:** jeśli `RequestIpl` nie załaduje się w 5s → fallback do obecnej Mt. Chiliad lokalizacji (żeby nie zatrzymać flow gracza). Log error przez `debug()`.
- **Model load fail (player ped / TV prop):** retry 3× po 200ms, potem fallback do bez-prop (TV po prostu nie spawn) lub poprzedniej pozy peda.
- **DUI fail:** TV pokazuje czarny ekran zamiast logo, reszta sceny działa.
- **Routing bucket already taken:** nie powinno się zdarzyć (offset based on serverId), ale jeśli `SetPlayerRoutingBucket` zwróci fail → log + fallback do bucket 0 (gracz zobaczy innych, degraded experience, ale nie crash).
- **Client disconnect w trakcie sekwencji:** `onResourceStop` + `playerDropped` → cleanup wszystkich spawned entities (TV prop, preview ped, cam), destroy DUI.

## 11. Testing

**Ręczne w grze:**
1. Clean join na serwer → obserwuj pełny flow splash → spawn animation → charselect hand-off
2. `/lotusrp_spawn_test` — restart animacji w locie
3. `/lotusrp_spawn_status` — sprawdzenie stanu (istniejący command, dodamy routing bucket info do debug output)
4. 2 graczy jednocześnie na serwerze — potwierdzenie że nie widzą się nawzajem w scenie (routing buckets działają)

**Konkretne scenariusze:**
- Gracz A joinuje pierwszy → widzi lofta pusty + swojego peda przy oknie
- Gracz B joinuje 2 sekundy później → widzi własnego peda przy oknie, NIE widzi Gracza A
- Gracz A kończy flow (wybiera postać w charselect) → routing bucket reset do 0 → widzi Gracza B (jeśli B już w świecie)
- Restart resource `lotusrp_spawn` podczas sceny → cleanup działa, nie zostają orphan entities

**Performance:**
- Animacja nie może dropnąć FPS poniżej 30 (target: 60) — głównie test IPL load time i DUI rendering
- Load time od splash finished do kamera ready < 2s

## 12. Performance & Optimization

**Sieć (kluczowe przy 200 graczach):**
- Routing buckets *izolują broadcast* — preview ped, TV prop, kamera gracza A nie są replikowane do 199 pozostałych graczy. Zero cross-player network cost sceny onboardingowej.
- IPL load jest **client-local** (każdy klient ładuje sam przez `RequestIpl`) — serwer nie rozgłasza.
- `SetRoutingBucketPopulationEnabled(bucket, false)` wyłącza NPC population w każdym onboarding bucket → oszczędzamy ~50 peds × 200 graczy = ~10 000 entities *nie* spawnowanych w scenach

**Per-frame budget (target: 60 FPS, czyli 16.67 ms na klatkę):**
- Camera waypoint loop: `SetCamCoord` + `PointCamAtCoord` co klatkę → ~0.1 ms
- DUI browser z logo (statyczny CSS glow): ~0.05 ms
- Preview ped (scenariusz, nie AI): 0 per-frame cost
- IPL load (jednorazowo przy connect): 500–1500 ms, async przez `RequestIpl` + poll `IsIplActive`
- **Szacowany per-frame narzut sceny: < 1 ms** — bezpieczny margines

**Thread intervals:**
- Kamera (animacja interpolacji): `Wait(0)` — wymagane dla smooth, thread kończy po fazie Settle
- Input disable loop: `Wait(0)` tylko podczas animacji, po `endSpawnSequence()` thread kończy
- Server-side position watchdog (§13): `Wait(5000)` — tanio
- **Żaden thread nie działa w tle po zakończeniu sceny** — graczy którzy już są w gameplayu (bucket 0) nie obciąża

**Cleanup (explicitly required):**
- `DeleteEntity` na preview ped i TV prop przy `endSpawnSequence`
- `DestroyDui` + `RemoveRuntimeTexture` dla DUI (browsers przeciekają pamięć jeśli się je zostawi)
- `DestroyCam` na cinematic camera (handoff do charselect zarządza osobno)
- Server decrement counter dla IPL loaderów — unload IPL dopiero gdy zero graczy w scenie
- `onResourceStop` + `playerDropped` — full per-player cleanup

**Assets:**
- `logo.png` używany przez DUI — preload przy starcie zasobu, nie per-spawn
- Brak dodatkowych ytd / ydr / ymap do streamu → zero load-time penalty na join

---

## 13. Security & Anti-Cheat

**Zasada: server authority, client zero trust.**

**Routing bucket — tylko server:**
- Klient **nie ma API** do samodzielnej zmiany własnego routing bucket w FiveM — to natywnie tylko server-side
- Wszystkie `SetPlayerRoutingBucket` calls są w `lotusrp_spawn/server.lua`, nigdy w client.lua

**Event `lotusrp:spawn:complete` (zdjęcie izolacji) — tylko server-to-server:**
- To krytyczny event: zdejmuje gracza z izolowanego bucket do wspólnego świata. Cheater który zdoła go wyemitować za wcześnie mógłby się teleportować przed zalogowaniem.
- **Implementacja: używamy `exports`, nie `net events`.** Exports są niemoźliwe do wywołania przez klienta. Tylko inny server script (np. `lotusrp_charselect/server.lua`) może zawołać `exports.lotusrp_spawn:MarkPlayerOnboardingComplete(src)`.
- Jeśli z jakiegoś powodu musimy zostawić net event: handler po stronie servera **ignoruje `source` i nigdy nie ufa żądaniom z klienta**, tylko wewnętrznym wywołaniom.

**Anti-teleport watchdog (server-side, opcjonalny ale zalecany):**
- Thread na serwerze co 5 sekund dla każdego gracza w onboardingu:
  - `GetEntityCoords(GetPlayerPed(src))`
  - jeśli dystans od `Config.Scene.apartmentOrigin` > 50 m → `SetEntityCoords` z powrotem + log
- Wykryje cheaterów, którzy client-side injectują teleport podczas animacji (co w przeciwnym razie otwiera exploit: gracz z bucketem 0 już w świecie, ale logika serwerowa uważa go za "w onboardingu")

**Freeze / invincible bez luzów:**
- `FreezeEntityPosition(ped, true)`, `SetEntityInvincible(ped, true)`, `SetEntityCollision(ped, false)` — client-side calls
- Cheater może te flagi cofnąć przez injection, ale: będąc w routing bucket, nie może nikogo zranić (inni są w innych bucketach) i nie może wejść w normalny świat (bo bucket != 0)
- Dla pełnej ochrony: server-side watchdog §13 wykrywa anomalie pozycji

**Event spoofing — walidacja source + state:**
- Każdy net event w `lotusrp:*` mający wpływ na state walidowany pod kątem:
  - czy `source` jest faktycznie w stage który ten event przewiduje (state machine per gracz trzymany server-side)
  - rate limit: 1 request / 500 ms per gracz dla critical events (reject + log)
- Wzór już działa w `lotusrp_charselect/server.lua` — weryfikacja ownership po `license + citizenid` przed `qbx_core:Login`. Rozszerzyć na nowe eventy.

**NUI callbacks:**
- `lotusrp_spawn` samoistnie NIE ma NUI callbacks modyfikujących stan (tylko cinematic bars show/hide, czysto wizualne)
- Inne resource'y (charselect, skin creator) mają swoje callbacki — spec każdego z tych sub-projektów oddzielnie adresuje walidację

**Logowanie i telemetry:**
- Każdy odrzucony event/anomalia: `debug()` + identyfikator gracza
- Opcjonalnie: webhook do admin Discorda przez istniejący alerting resource (jeśli jest) — spoza scope tego sub-projektu, do rozważenia przy implementacji

**Co NIE jest bronione (świadomie):**
- Gracz może zminimalizować grę / ESC podczas animacji → kosmetyczne, brak wpływu na server state
- Gracz może nie zobaczyć TV z logo przez GPU issue → kosmetyczne
- Client-side cheat wyłączający czarne cinematic bars → kosmetyczne

**Deployment hardening:**
- **OneSync infinity enabled** — wymagane dla wydajnego routing bucket + 200 graczy
- `sv_enforceGameBuild` ≥ 2699 (nowsze APIs routing bucket, stabilne)
- Load test: symulować 50+ jednoczesnych connectów (bot clients lub load testing tool), zweryfikować że routing bucket assignment działa bez race conditions
- **Convar `sv_scriptHookAllowed false`** (powinien być i tak domyślnie) — uniemożliwia menu trainers typu Lambda

---

## 14. Open Questions / Decisions Deferred to Implementation

- **Dokładny IPL** apartamentu — test 2–3 kandydatów i wybór tego z najlepszym widokiem/przestrzenią
- **Dokładna animacja/scenariusz** dla postaci (SMOKING vs TOURIST_MAP vs inne) — test w grze, wybór który wygląda najlepiej w kadrze
- **Pogoda** (CLEAR vs FOGGY) — test A/B który daje bardziej filmowy look
- **Exact TV prop model** — test kilku flat-screen prop'ów w FiveM native DB

Te decyzje są wizualne/estetyczne i najlepiej rozstrzygnąć w edytorze / w grze, nie w dokumencie.

---

## 15. Success Criteria

Sub-projekt jest **done** gdy:
- [ ] Nowy gracz joinujący serwer widzi: splash → czarny → animacja kamery (7s) w apartamencie Eclipse Towers → kończy się w kadrze z postacią w prawej 2/3 + widokiem LS w lewej 1/3 + TV z logo w tle
- [ ] 2+ graczy testujących jednocześnie potwierdza że się nie widzą
- [ ] `lotusrp_charselect` przejmuje kamerę przez istniejący `HandOffCamera()` bez cięć wizualnych
- [ ] Debug commands (`/lotusrp_spawn_test`, `/lotusrp_spawn_status`) działają
- [ ] Brak orphan entities po `/stop lotusrp_spawn` albo disconnect
- [ ] 60 FPS stabilne przez całą animację (na standardowym sprzęcie)

---
