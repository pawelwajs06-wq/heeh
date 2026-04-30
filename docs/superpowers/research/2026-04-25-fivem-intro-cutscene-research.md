# Research: Cut-scenki przy wejściu na serwer FiveM (loadingscreen → splash → cutscene → charselect)

**Data:** 2026-04-25
**Kontekst:** lotusrp posiada już `lotusrp_loadingscreen`, `lotusrp_splash` (WITAJ NA LOTUSRP) i `lotusrp_charselect`. Zasób `lotusrp_spawn` jest właśnie reworkowany (branch `feature/spawn-animation-rework-2026-04-24`). Celem jest wstawienie cinematicznej cut-scenki pomiędzy splashem a wyborem postaci.
**Status:** Research-only. Decyzje designerskie i plan implementacyjny powstają w kolejnym kroku.

---

## TL;DR

W FiveM **nie ma jednego dobrego sposobu** na zrobienie "cutscenki" — są trzy zupełnie różne rodziny rozwiązań, każda z innymi trade-offami:

| Podejście | Co to jest | Dla "WITAJ NA LOTUSRP" |
|---|---|---|
| **A. Native R\* mocap** (`REQUEST_CUTSCENE`) | Odpalanie gotowych cutscenek z plików GTA V | ❌ Słabe — niemodyfikowalne, problemy z renderem ścian, hacky podmiana pedów |
| **B. Custom camera waypoints** | Własne kamery skryptowe + interpolacja po świecie gry | ✅ **Najlepsze** — pełna kontrola, używają tego wszystkie znane RP serwery |
| **C. NUI HTML5 video** | Pre-renderowany mp4/webm wyświetlany w warstwie NUI | 🟡 Świetne jako **dodatek** (intro tile / outro logo), słabe samodzielnie |

**Branżowy standard dla "premium" charselect w 2025/2026:** B + C w hybrydzie — wideo NUI jako "title card" + custom camera flythrough po locacji ze spawnowanymi pedami w tle (PC-Multicharacter, Quasar Multicharacter 2.0, wais-multicharacter, byz-multicharacter).

Twój istniejący `lotusrp_spawn` (zanim go usunąłeś) już szedł tą drogą — waypointy kamery, lounger, NPC presets. Cutscenka "WITAJ" to w zasadzie ta sama technologia co spawn flow, tylko grane raz, zaraz po splashu, i z innym kontentem.

---

## A. Native R* mocap cutscenes — DLACZEGO TO ŚLEPA ULICZKA

### API
Z [`fivem-lua-sdk/cutscene.lua`](https://github.com/TanKode/fivem-lua-sdk/blob/master/client/native/cutscene.lua):

```
RequestCutscene(name, p1)
HasThisCutsceneLoaded(name) → bool
StartCutscene(flags) / StartCutsceneAtCoords(x,y,z,p3)
SetCutsceneOrigin(x,y,z,p3,p4)
RegisterEntityForCutscene(ped, entName, p2, modelHash, p4)
SetCutscenePedComponentVariation(entName, ...)
GetCutsceneTime() / GetCutsceneTotalDuration()
StopCutscene(p0) / StopCutsceneImmediately()
```

Cały arsenał wygląda potężnie, ale w praktyce to API do odpalania **gotowych** scen Rockstara (np. `mp_intro_concat`, intro misji), nie do tworzenia własnych.

### Realne problemy (źródło: [forum.cfx.re – Cutscenes Questions & Discussions](https://forum.cfx.re/t/cutscenes-questions-discussions/1161797))

1. **Renderowanie środowiska psuje się.** Cytat z wątku: *"the walls and stuff are invisible? – I can only see peds and vehicles"*. Wymaga ręcznego loadowania IPL pod scenę i teleportacji.
2. **Podmiana pedów jest hackiem.** `RegisterEntityForCutscene` ze slotami `MP_1`, `MP_2`… działa nieprzewidywalnie. `mp_intro_concat` (klasyczne intro samolotem do GTA Online) **opiera się próbom podmiany peda**.
3. **Brak własnej animacji.** Możesz odpalić scenę X albo scenę Y — ale nie zrobisz "WITAJ NA LOTUSRP" tym natywem, bo takiej sceny w plikach gry nie ma.
4. **Verdict z wątku [HELP] Cutscene List](https://forum.cfx.re/t/question-can-you-use-cut-scenes/92501):** *"Only cutscenes without any peds in it appear to function properly"*.

### Kiedy to ma sens
Tylko jeśli chcesz **odpalić istniejącą cutscenkę z misji GTA V** w jakimś evencie RP (np. heist throwback). Do "intro na serwer" — **nie**.

### Powiązane resourcy testowe
- [`mth-cutscenes`](https://github.com/Mathu-lmn/mth-cutscenes) — devtool z komendą `/cutscenes` do testowania scen R*
- [Doublox/CutScene](https://github.com/Doublox/CutScene) — przykład odpalania natywnych

---

## B. Custom camera waypoints — STANDARD DLA RP

### Wzorzec (universal, nie zależy od frameworku)

```lua
-- 1. Pre-stream lokacji (kluczowe — bez tego renderowanie ścian jest losowe)
NewLoadSceneStartSphere(targetX, targetY, targetZ, 1000.0, 0)
while not IsNewLoadSceneLoaded() do Wait(0) end

-- 2. Schowaj/zamroź gracza, fade out
DoScreenFadeOut(100)
while not IsScreenFadedOut() do Wait(0) end
SetEntityVisible(PlayerPedId(), false, false)
FreezeEntityPosition(PlayerPedId(), true)
SetEntityCoords(PlayerPedId(), targetX, targetY, targetZ - 200.0)  -- pod mapę

-- 3. Stwórz kamery startową i końcową, aktywuj startową
local startCam = CreateCam("DEFAULT_SCRIPTED_CAMERA", true)
SetCamCoord(startCam, sx, sy, sz)
PointCamAtCoord(startCam, lx, ly, lz)
SetCamFov(startCam, 50.0)

local endCam = CreateCam("DEFAULT_SCRIPTED_CAMERA", true)
SetCamCoord(endCam, ex, ey, ez)
PointCamAtCoord(endCam, lx, ly, lz)
SetCamFov(endCam, 50.0)

RenderScriptCams(true, false, 0, true, true)
SetCamActive(startCam, true)
DoScreenFadeIn(800)

-- 4. Interpolacja między waypointami
SetCamActiveWithInterp(endCam, startCam, durationMs, 1, 1)
Wait(durationMs)

-- 5. (powtarzaj kroki 3-4 dla kolejnych segmentów)

-- 6. Wyjście — fade out → kill cams → fade in
DoScreenFadeOut(400)
while not IsScreenFadedOut() do Wait(0) end
RenderScriptCams(false, false, 0, true, true)
DestroyCam(startCam, false)
DestroyCam(endCam, false)
-- → tu odpalasz NUI charselectu lub spawn
```

### Co to daje

- **Pełna kontrola twórcza** — własne miejsce, własna pora dnia, własne NPC, własne propsy
- **Silnik gry, nie wideo** — tańsze niż mp4 hostowane w paczce, brak problemu rozdzielczości / monitora gracza
- **Dynamizm** — możesz losować scenę, robić scene-per-job, zmieniać pogodę/czas
- **Integracja z resztą gry** — NPCs używają normalnych anims/scenarios, możesz dorzucać DUI (ekrany, plakaty)

### Co już masz w `lotusrp_spawn` (przed wipe)

Z commitów wynika że dokładnie tym szedłeś:
- `feat(spawn): add lounger lookup+attach and preset helpers`
- `feat(spawn): rooftop terrace scene with 3 loungers + 2 NPCs`
- `feat(spawn): replace cinematic orbit with v2 waypoint sequence`
- `config(spawn): camera waypoints with corrected pitch for lounger view`

Czyli infrastruktura camera-waypoint istnieje. Cutscenka "WITAJ" to w zasadzie **pierwsza scena tej samej maszyny** z innym kontentem (np. flyover panoramy LS) plus brand title card.

### Reference implementations

- [`Mathu-lmn/mth-cinematic`](https://github.com/Mathu-lmn/mth-cinematic) — najprostszy free standalone, dokładnie ten wzorzec, ~150 linii. Config to lista obiektów `{startPos, startLookAt, endPos, endLookAt, duration, text, time}`. Triggerowane eventem `mth-cinematic:start`.
- [`Kiminaze/cinematiccam`](https://github.com/Kiminaze/cinematiccam) — debug/scrubbing tool, pomocny przy autoringu waypointów.
- [`SamShanks1/fivem-scenes`](https://github.com/SamShanks1/fivem-scenes) — standalone scene creation (NPC + props + camera w jednym).
- **PC-Multicharacter** ([forum thread](https://forum.cfx.re/t/pc-multicharacter-cinematic-multicharacter-qb-qbox-esx/5338965)) — komercyjny, 18+ scen, "Dynamic Camera Movements: orbit, tracking, dolly, crane, portrait shots", scena per zawód.
- [Quasar Multicharacter 2.0](https://www.quasar-store.com/blog/quasar-multicharacter-20-the-next-generation-character-system-for-fivem) — "2D NUI engine that perfectly aligns scenes with world coordinates".

### Camera natives — minimum potrzebny zestaw

| Native | Po co |
|---|---|
| `CreateCam("DEFAULT_SCRIPTED_CAMERA", active)` | nowa kamera |
| `SetCamCoord(cam, x, y, z)` | pozycja |
| `SetCamRot(cam, pitch, roll, yaw, order)` lub `PointCamAtCoord(cam, x, y, z)` | gdzie patrzy |
| `SetCamFov(cam, fov)` | szerokość |
| `RenderScriptCams(render, ease, easeMs, p3, p4)` | przełącz render gameplay ↔ skryptowy |
| `SetCamActive(cam, true)` | aktywuj |
| `SetCamActiveWithInterp(toCam, fromCam, ms, easeLoc, easeRot)` | smooth transition (KLUCZOWE) |
| `DestroyCam(cam, false)` | sprzątanie |
| `NewLoadSceneStartSphere / Stop / IsLoaded` | streaming |

### Pułapki (z [HELP] Creating a Custom Camera View](https://forum.cfx.re/t/help-creating-a-custom-camera-view-in-fivem/5176858) i innych)

- **`NewLoadSceneStart` przed pokazaniem kamery.** Bez tego pierwsze 2-3 sekundy mają migoczące tekstury / brakujące ściany.
- **Schowaj peda gracza pod mapę i `SetEntityVisible(false)`.** Inaczej w kadrze może się pojawić jego ciało.
- **`FreezeEntityPosition + SetEntityInvincible`.** NPC z innych skryptów nie mogą zabić gracza w trakcie cutscenki.
- **`DisableAllControlActions(0..2)` w pętli `Wait(0)`.** Inaczej WSAD/Esc psują kamerę.
- **Easing w `SetCamActiveWithInterp` nie jest cubic-bezier.** To liniowo + lekkie ease-in/out. Jeśli chcesz "filmowe" ruchy, łańcuchuj kilka krótszych segmentów albo używaj `SetCamSplineNodes`.
- **`RenderScriptCams(false, ease, easeMs, ...)`** przy wyjściu — ease robi smooth powrót do gameplay-cam, **ale** jeśli zaraz potem charselect ma swoją kamerę, lepiej zrobić ten powrót z `ease=false` żeby nie było szarpnięcia.

---

## C. NUI HTML5 video — JAKO DODATEK

### Co to robi

Pełnoekranowy `<video autoplay muted>` w warstwie NUI, na czarnym tle, na czas trwania klipu. Po zakończeniu NUI wysyła event do Lua, Lua chowa NUI i odpala dalszy flow.

### Plusy

- **Pixel-perfect** — to co widzisz w After Effects, to widzi gracz
- **Łatwy authoring** — robisz w premiere/AE, eksportujesz mp4/webm, wrzucasz do paczki
- **Brak zależności od stanu gry** — nie musisz streamować lokacji, nie zależy od FPS, czasu pogody itd.
- **Natural fit z istniejącym `lotusrp_splash`** — to już jest NUI, dodanie wideo to mała iteracja

### Minusy

- **Waga paczki.** 30s klipu w 1080p webm to ~10-30 MB; mp4 bywa większe. To **przed** charselectem czyli każdy gracz ssie to przy joinie.
- **Subiektywna "tandeta"** — jeśli wideo ma niski bitrate, na 4K monitorze widać kompresję; renderowanie kamery in-game nie ma tego problemu.
- **Brak game-state coherence** — gracz w wideo nie ma tej postaci co w grze, nie ma dynamicznych ekranów (ile osób online, czas IRL itd.)
- **Audio zwykle muted.** Browser autoplay policy w CEF czasem blokuje dźwięk; trzeba `muted` + manual unmute eventem.

### Reference

- [`Pectus1/mp4_loadingscreen`](https://github.com/Pectus1/mp4_loadingscreen) — najmniejszy przykład, mp4 jako loadingScreen
- [`Nevylish/FiveM-Loadingscreen`](https://github.com/Nevylish/FiveM-Loadingscreen) — bardziej rozbudowany, YouTube backgroud
- [`gabjeksuper/Advanced-FiveM-Loadingscreen-iDev-Studio`](https://github.com/gabjeksuper/Advanced-FiveM-Loadingscreen-iDev-Studio) — komercyjna, native video bg z 0.00ms impactem
- [Free Video Player NUI](https://forum.cfx.re/t/free-video-player-nui-standalone/5131244) — standalone, exportowy, do triggerowania z innych skryptów

### Najczęstszy use case

Hybryda: 2-4s mp4 z logiem/title cardem **na początku** lub **na końcu** kamerowej cutscenki, jako "pieczęć". Przykład:
- `0.0–2.0s` — czarne, NUI fade-in logo "LOTUSRP"
- `2.0–10.0s` — kamera flyover panoramy LS (silnik)
- `10.0–11.0s` — fade do białego, NUI title "WYBIERZ POSTAĆ"
- `11.0s+` — charselect

---

## D. Lifecycle / kolejność na join

To jest **najtrudniejszy** kawałek całości. Niewłaściwa kolejność = czarny ekran, "Awaiting scripts", widoczne ciało gracza w środku ujęcia, lub po prostu pominięcie cutscenki.

### Łańcuch eventów na join (FiveM, kolejność rzeczywista)

```
[1] playerConnecting (server)              ← deferrals, handover data
        ↓
[2] loadingScreen NUI (klient)              ← Twój lotusrp_loadingscreen
        ↓ (po przejściu sesji)
[3] NetworkIsSessionStarted() == true      ← od tego momentu można odpalać natywy świata
        ↓
[4] ShutdownLoadingScreenNui()              ← Twój lotusrp_splash to robi
        ↓
[5] spawnmanager → spawnPlayer()            ← albo wyłączasz spawnmanager i robisz po swojemu
        ↓
[6] playerSpawned event                     ← ped istnieje, ale nie znaczy że jest w docelowej postaci
```

Źródła: [playerConnecting](https://docs.fivem.net/docs/scripting-reference/events/list/playerConnecting/), [playerSpawned](https://docs.fivem.net/docs/resources/spawnmanager/events/playerSpawned/), [Loading screens](https://docs.fivem.net/docs/scripting-manual/nui-development/loading-screens/), [spawnmanager](https://docs.fivem.net/docs/resources/spawnmanager/).

### Rekomendowane miejsce na cutscenkę

**Pomiędzy [4] a [5/6]** — czyli po splashu, ale **przed** spawnPlayerem. To wymaga:

1. `lotusrp_loadingscreen/fxmanifest.lua` ma `loadscreen_manual_shutdown 'yes'`
2. `lotusrp_splash` po swojej animacji woła `ShutdownLoadingScreenNui()` (już to robi w `client.lua:14-28`)
3. **`spawnmanager:setAutoSpawn(false)`** — wyłączasz auto-spawn
4. Po `lotusrp:splash:finished` odpalasz cut-scenkę (`lotusrp_intro` lub rozszerzenie istniejącego `lotusrp_spawn`)
5. Po cutscence wołasz `exports.spawnmanager:spawnPlayer(...)` lub odpalasz `lotusrp_charselect`

### Kluczowy gating

```lua
-- Czekaj aż sesja faktycznie wstała PRZED jakimikolwiek operacjami na świecie
while not NetworkIsSessionStarted() do Wait(50) end
```

To pojawia się we **wszystkich** stabilnych intro-flowach. Bez tego NewLoadSceneStart bywa no-opem.

### Co już dobrze masz w stacku

`lotusrp_splash/client.lua`:
- ✅ `ShutdownLoadingScreenNui()` (linia 14)
- ✅ Retry pętla na shutdown (linia 17-27)
- ✅ `FreezeEntityPosition + SetEntityInvincible` na czas splashu (linia 53-57)
- ✅ Wystawia event `lotusrp:splash:finished` i export `WaitForSplash` — **idealne** miejsce do podpięcia cutscenki

### Co trzeba zmienić w stacku

- `lotusrp_charselect` ma dependency `'lotusrp_spawn'` w fxmanifest.lua (linia 11) — to się rozjedzie po reworku spawnu. Cutscenkowy resource powinien stać między splashem a charselectem, nie zależeć od spawnu.
- Zaproponowane rozwiązanie: nowy resource `lotusrp_intro` (lub `lotusrp_cutscene`) dependency: `lotusrp_splash`. `lotusrp_charselect` zmienia dependency z `lotusrp_spawn` na `lotusrp_intro`.

---

## E. Branżowy survey — co robi NoPixel/Eclipse/GTA World

Otwartych źródeł brak (servery zamknięte, kod nie publikowany). Z obserwacji streamów i z forum.cfx.re:

- **NoPixel** — krótki branded title card (NUI/wideo), potem statyczna kamera na charselect z lekkim breathing-effect (slight orbit). **Bez** filmowej cutscenki przed wyborem. Charselect dominuje.
- **Eclipse RP** — cutscenka pomijalna spacją, kamera flyover Vinewood Hills, branded logo overlay. Hybryda B+C.
- **GTA World** — minimalistyczny, plain charselect, brak intro cutscenki. Stawia na lore-text.
- **Mid-tier komercyjne (Quasar, PC-Multicharacter, wais, byz, uniqers)** — wszystkie idą **B + C**: title card NUI + kamera flythrough + scena per zawód lub random scene per login.

### Wniosek

W "premium tier" 2025/2026 standardem jest:

1. Loadscreen z muzyką + paskiem postępu (już masz w lotusrp_loadingscreen)
2. **Krótki NUI title card** — 1.5–3s, czarne tło, logo + "WITAJ" (już masz w lotusrp_splash)
3. **Custom camera flyover** — 8–15s, in-engine, locacja z brandowymi NPC/propsami (do zrobienia)
4. **Skip key** — Spacja/Enter pomija cutscenkę po 1. obejrzeniu (zapis w KVP po stronie klienta)
5. Charselect

---

## Rekomendacja dla lotusrp

**Zbuduj `lotusrp_intro` — custom camera waypoint cutscenkę** (podejście B), z opcjonalnym title-card w NUI (mini element C, ale prawdopodobnie wystarczy `lotusrp_splash` co już masz).

### Dlaczego nie A
Native R* cutscenki nie pozwalają na własny brand. Koniec dyskusji.

### Dlaczego nie samo C
Wideo mp4 jako jedyna cutscenka to "tani look" i waga paczki. Wszystkie premium MultiChary w 2025/2026 idą w stronę in-engine, bo:
- Można randomizować scenę
- Można zmieniać scenę per zawód (kiedyś w przyszłości — gracz-policjant ląduje w komendzie, mechanik w garażu)
- Streamerzy widzą realną grę, nie filmik

### Dlaczego B z istniejącej infrastruktury
`lotusrp_spawn` (przed reworkiem) **już** ma waypointy kamery, lounger lookup, ped attach, AppearancePresets, OnboardingTimings. Cutscenka "WITAJ" to **nowa pierwsza scena tej samej maszyny**:
- Lokacja: panorama Los Santos albo skyline Vinewood (do wyboru przez Ciebie)
- 8-12 sekund, 2-3 waypointy
- Brand text overlay (NUI lub draw text natively)
- Przycisk Skip po 1. obejrzeniu (cookie/KVP `lotusrp_intro_seen`)
- Przejście do charselectu fade-out → charselect mountuje swoją kamerę

### Architektura przepływu po implementacji

```
loadingScreen (lotusrp_loadingscreen)
    ↓ ShutdownLoadingScreenNui (z lotusrp_splash)
NUI title "WITAJ NA LOTUSRP" (lotusrp_splash)
    ↓ event: lotusrp:splash:finished
camera flyover panoramy LS (lotusrp_intro)        ← NOWE
    ↓ event: lotusrp:intro:finished
NUI charselect z 3D preview (lotusrp_charselect)
    ↓
spawn po wybraniu postaci (lotusrp_spawn rework)
```

---

## Otwarte pytania (do ustalenia w fazie design / brainstorm)

Te pytania nie są częścią researchu — są punktami startowymi do następnego kroku:

1. **Lokacja sceny** — panorama Vinewood Hills, Vespucci Beach, downtown skyline, Maze Bank rooftop, konkretne miejsce z lore lotusrp?
2. **Długość** — 8s (standard), 12s (rozbudowane), 15s+ (filmowe)?
3. **Obecność NPC/aktorów** — sama panorama czy z brandowanymi pedami?
4. **Branded text overlay** — w NUI (wsparcie polskich znaków out-of-the-box, animowane) czy native `BeginTextCommandDisplayText` (mniej elastyczne)?
5. **Title card** — wystarczy obecny splash (`WITAJ NA / LOTUSRP`) jako "warstwa 0", czy chcesz dedykowany film mp4 z animowanym logo na początku/końcu?
6. **Skip** — od kiedy (od razu / po 1× obejrzeniu / nigdy)?
7. **Random scene rotation** — jedna scena czy losowanie z puli przy każdym joinie?
8. **Muzyka** — własny track w NUI (Audio API) czy native `TriggerMusicEvent` (np. `FM_INTRO`)?
9. **Pora dnia / pogoda** — wymuszać konkretny preset (zachód słońca, deszcz na Maze Bank), czy zostawić serwerowe?
10. **Szyna integracji** — osobny resource `lotusrp_intro` czy rozszerzenie reworkowanego `lotusrp_spawn`?

---

## Źródła

### Dokumentacja oficjalna
- [Loading screens — Cfx.re Docs](https://docs.fivem.net/docs/scripting-manual/nui-development/loading-screens/)
- [User interfaces with NUI — Cfx.re Docs](https://docs.fivem.net/docs/scripting-manual/nui-development/)
- [spawnmanager — Cfx.re Docs](https://docs.fivem.net/docs/resources/spawnmanager/)
- [playerSpawned event](https://docs.fivem.net/docs/resources/spawnmanager/events/playerSpawned/)
- [playerConnecting event](https://docs.fivem.net/docs/scripting-reference/events/list/playerConnecting/)
- [NetworkIsSessionStarted native](https://docs.fivem.net/natives/?_0x9DE624D2FC4B603F=)

### Native references
- [TanKode/fivem-lua-sdk — cutscene.lua](https://github.com/TanKode/fivem-lua-sdk/blob/master/client/native/cutscene.lua)
- [TanKode/fivem-lua-sdk — cam.lua](https://github.com/TanKode/fivem-lua-sdk/blob/master/client/native/cam.lua)
- [TanKode/fivem-lua-sdk — streaming.lua](https://github.com/TanKode/fivem-lua-sdk/blob/master/client/native/streaming.lua)
- [CreateCam native](https://docs.fivem.net/natives/?_0xC3981DCE61D9E13F=)

### Reference implementations
- [Mathu-lmn/mth-cinematic](https://github.com/Mathu-lmn/mth-cinematic) — free standalone intro cinematic
- [Mathu-lmn/mth-cutscenes](https://github.com/Mathu-lmn/mth-cutscenes) — devtool do testowania scen R*
- [Kiminaze/cinematiccam](https://github.com/Kiminaze/cinematiccam) — tool do autoringu kamer
- [SamShanks1/fivem-scenes](https://github.com/SamShanks1/fivem-scenes) — standalone scene creation
- [Cu-chi/cuchi_cameraEditor](https://github.com/Cu-chi/cuchi_cameraEditor) — camera editor tool
- [Doublox/CutScene](https://github.com/Doublox/CutScene) — przykład natywnych

### Loading screen / video reference
- [Pectus1/mp4_loadingscreen](https://github.com/Pectus1/mp4_loadingscreen)
- [Nevylish/FiveM-Loadingscreen](https://github.com/Nevylish/FiveM-Loadingscreen)
- [gabjeksuper/Advanced-FiveM-Loadingscreen-iDev-Studio](https://github.com/gabjeksuper/Advanced-FiveM-Loadingscreen-iDev-Studio)
- [Free Video Player NUI Standalone](https://forum.cfx.re/t/free-video-player-nui-standalone/5131244)

### Fora i dyskusje
- [Cutscenes Questions & Discussions](https://forum.cfx.re/t/cutscenes-questions-discussions/1161797)
- [[question] can you use cut scenes?](https://forum.cfx.re/t/question-can-you-use-cut-scenes/92501)
- [Release: FREE CutScene Example](https://forum.cfx.re/t/release-free-cutscene-exemple-anim-your-roleplay-scene-intro/2782056)
- [PC-Multicharacter Cinematic Multicharacter](https://forum.cfx.re/t/pc-multicharacter-cinematic-multicharacter-qb-qbox-esx/5338965)
- [HELP — Creating a Custom Camera View in FiveM](https://forum.cfx.re/t/help-creating-a-custom-camera-view-in-fivem/5176858)
- [Loadscreen manual shutdown thread](https://forum.cfx.re/t/loadscreen-manual-shutdown/4939601)
- [Cinematic Cam (Kiminaze)](https://forum.cfx.re/t/cinematic-cam-camera-for-flying-around-and-attaching-to-entities/194753)
- [HELP — DoScreenFadeOut/In](https://forum.cfx.re/t/help-doscreenfadeout-doscreenfadein/4792780)

### Komercyjne (do referencji designerskiej, nie kupowania)
- [Quasar Multicharacter 2.0](https://www.quasar-store.com/blog/quasar-multicharacter-20-the-next-generation-character-system-for-fivem)
- [PC-Multicharacter](https://forum.cfx.re/t/pc-multicharacter-cinematic-multicharacter-qb-qbox-esx/5338965)
- [Wais Multicharacter](https://vertexmods.com/shop/wais-multicharacter)
