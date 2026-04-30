# Skin Creator Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Wymienić martwe `skinchanger:*` calls na pełen, działający kreator wyglądu zintegrowany z `illenium-appearance`. UI w stylu LotusRP (czerwona paleta, glass effect), 2 taby (Wygląd / Ubiór), vanilla-only icony w v1.

**Architecture:** NUI panel po lewej z akordeonem kategorii → Lua client (`skin.lua`) jako proxy → `exports['illenium-appearance']` robi GTA natywy + zapis do `playerskins`. Live preview na pedzie. Routing bucket isolation utrzymany aż do wyboru spawnu.

**Tech Stack:** Lua 5.4 (qbx_core / ox_lib / oxmysql), HTML/CSS/JS w NUI (CEF), `illenium-appearance` jako appearance backend.

**Spec reference:** `docs/superpowers/specs/2026-04-29-skin-creator-design.md`

**Testing approach:** FiveM nie ma runnera unit-testów dla resourców. Każde zadanie ma "smoke test in-game" (konkretne kliknięcia + oczekiwany rezultat w konsoli/UI). Końcowa lista scenariuszy QA jest osobnym zadaniem.

---

## Task 1: Update `lotus-skin/fxmanifest.lua` for new file layout

**Files:**
- Modify: `lotus-skin/fxmanifest.lua`

- [ ] **Step 1: Replace fxmanifest contents**

```lua
fx_version 'cerulean'
game 'gta5'

lua54                     'yes'
use_experimental_fxv2_oal 'yes'

author      'LotusRP'
description 'LotusRP Skin & Identity System'
version     '2.0.0'

dependencies {
    'qbx_core',
    'oxmysql',
    'ox_lib',
    'ox_inventory',
}
-- illenium-appearance: optional dep (skin creator hard-requires it at runtime,
-- but resource itself starts without). Server admin must install.

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
    'shared/init.lua',
}

client_scripts {
    'data/categories.lua',
    'client/camera.lua',
    'client/skin.lua',
    'client/main.lua',
    'client/tattoos.lua',
    'client/wardrobe.lua',
    'client/tattooList.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/app.js',
    'html/img/**/*.png',
    'html/img/**/*.svg',
    'data/*.lua',
    'locales/*.json',
}
```

- [ ] **Step 2: Smoke test resource still starts**

W konsoli serwera: `restart lotus-skin`. Oczekiwane:
```
[lotus-skin] resource starting — running migrations…
[lotus-skin] DB columns verified
```
Bez błędów `Couldn't find resource`. (Pliki `data/categories.lua`, `client/skin.lua`, `client/camera.lua` jeszcze nie istnieją — fxmanifest deklaruje je z wyprzedzeniem; FiveM zwróci ostrzeżenie ale resource wystartuje. Jeśli zwraca twardy error, twórz puste pliki tymczasowo.)

- [ ] **Step 3: Commit**

```bash
git add lotus-skin/fxmanifest.lua
git commit -m "chore(lotus-skin): fxmanifest layout for skin creator v1"
```

---

## Task 2: DB migration — add `players.skin_finalized_at`

**Files:**
- Modify: `lotus-skin/server/main.lua`

- [ ] **Step 1: Add ensureColumn call to onResourceStart block**

W `lotus-skin/server/main.lua` w bloku `onResourceStart`, po istniejących `ensureColumn('players', 'role_locked', ...)` linii, dodaj:

```lua
ensureColumn('players', 'skin_finalized_at',
    '`skin_finalized_at` INT UNSIGNED NULL DEFAULT NULL')
```

Przed `ensureIndex(...)` linią. Pełen kontekst po edycji:

```lua
ensureColumn('players',  'role',        "`role`        VARCHAR(16) NULL DEFAULT NULL")
ensureColumn('players',  'role_set_at', '`role_set_at` INT UNSIGNED NULL DEFAULT NULL')
ensureColumn('players',  'role_locked', '`role_locked` TINYINT(1) NOT NULL DEFAULT 0')
ensureColumn('players',  'skin_finalized_at',
    '`skin_finalized_at` INT UNSIGNED NULL DEFAULT NULL')
ensureIndex ('players',  'idx_players_role', '`role`')
```

- [ ] **Step 2: Restart resource and verify migration ran**

Konsola serwera: `ensure lotus-skin`. Oczekiwane:
```
[lotus-skin] resource starting — running migrations…
[lotus-skin] migration: added players.skin_finalized_at
[lotus-skin] DB columns verified
```

Lub jeśli kolumna już istnieje: bez linii "migration: added", tylko "DB columns verified".

- [ ] **Step 3: Verify column in DB**

W bazie:
```sql
SHOW COLUMNS FROM players LIKE 'skin_finalized_at';
```
Powinno zwrócić wiersz z typem `int(10) unsigned`.

- [ ] **Step 4: Commit**

```bash
git add lotus-skin/server/main.lua
git commit -m "feat(lotus-skin): migration for players.skin_finalized_at column"
```

---

## Task 3: Charselect — `needsSkin` detection + `resumeSkinFlow` event

**Files:**
- Modify: `lotusrp_charselect/server.lua` (selectCharacter callback)
- Modify: `lotusrp_charselect/client.lua` (selectCharacter NUI callback)

- [ ] **Step 1: Modify selectCharacter callback in server.lua**

Znajdź blok który czyta `charinfo` (między linią ~133 a 138 w obecnym pliku). Zastąp:

```lua
-- Check if identity flow needs to run first
local row = MySQL.single.await(
    'SELECT charinfo FROM players WHERE citizenid = ?',
    { citizenid }
)
local charinfo = row and (type(row.charinfo) == 'string' and json.decode(row.charinfo) or row.charinfo) or {}
local needsIdentity = not charinfo.firstname or #charinfo.firstname == 0
```

na:

```lua
-- Check what's already done for this character
local row = MySQL.single.await(
    'SELECT charinfo, skin_finalized_at FROM players WHERE citizenid = ?',
    { citizenid }
)
local charinfo = row and (type(row.charinfo) == 'string' and json.decode(row.charinfo) or row.charinfo) or {}
local needsIdentity = not charinfo.firstname or #charinfo.firstname == 0
local needsSkin     = not needsIdentity and (row == nil or row.skin_finalized_at == nil)
```

- [ ] **Step 2: Add needsSkin branch after needsIdentity branch**

Po istniejącym `if needsIdentity then ... return true, 'needs_identity' end`, przed `-- Normal login`:

```lua
if needsSkin then
    debug('Existing character needs skin flow: ' .. citizenid)
    local ok, loaded = pcall(exports.qbx_core.Login, exports.qbx_core, src, citizenid)
    if not ok or not loaded then
        print(('[lotusrp_charselect] Login (needs_skin path) failed src=%s cid=%s ok=%s loaded=%s')
            :format(src, citizenid, tostring(ok), tostring(loaded)))
        lib.logger(src, 'lotusrp_charselect_login_fail', citizenid, tostring(loaded))
        return false, 'login_error'
    end
    TriggerClientEvent('lotusrp:client:resumeSkinFlow', src)
    return true, 'needs_skin'
end
```

- [ ] **Step 3: Update client.lua selectCharacter callback to handle needs_skin**

W `lotusrp_charselect/client.lua` znajdź:

```lua
if reason == 'needs_identity' then
    closeUI()
    cb({ ok = true })
    return
end
```

Zastąp na:

```lua
if reason == 'needs_identity' or reason == 'needs_skin' then
    closeUI()
    cb({ ok = true })
    return
end
```

- [ ] **Step 4: Smoke test — disconnect mid-creator**

Manualnie:
1. Stwórz nową postać, przejdź role → identity → charcustom (skin creator jeszcze nie działa, więc się zatrzyma).
2. F8 → `disconnect`.
3. Reconnect → charselect powinien pokazać slot z imieniem.
4. Klik "Przejdź dalej" — w konsoli: `[lotusrp_charselect] Existing character needs skin flow: XYZ`.

(Pełny test po zaimplementowaniu skin.lua w Task 6.)

- [ ] **Step 5: Commit**

```bash
git add lotusrp_charselect/server.lua lotusrp_charselect/client.lua
git commit -m "feat(charselect): detect needs_skin via skin_finalized_at + resumeSkinFlow event"
```

---

## Task 4: Create `lotus-skin/data/categories.lua`

**Files:**
- Create: `lotus-skin/data/categories.lua`

- [ ] **Step 1: Create the data file**

```lua
-- =====================================================================
-- lotus-skin / data/categories.lua
-- Pure data: definicja 2 tabów × kategorii kreatora + mapowanie na
-- illenium-appearance API. Globalna, dostępna client- i server-side.
-- =====================================================================

LotusSkinCategories = {
    appearance = {  -- Tab 1: WYGLĄD POSTACI
        {
            id        = 'headShape',
            label     = 'Twarz bazowa',
            icon      = 'fa-user',
            uxType    = 'arrows_thumb',
            illenium  = 'headBlend.shapeFirst',
            count     = 21,                       -- 0..20 freemode parents per gender
            iconPath  = 'img/face/{gender}_{value}.png',
        },
        {
            id        = 'faceFeatures',
            label     = 'Twarz (rysy)',
            icon      = 'fa-pencil',
            uxType    = 'sub_sliders',
            subgroups = {
                { label = 'Nos',                indices = { 0, 1, 2, 3, 4, 5 } },
                { label = 'Brwi (kształt)',     indices = { 6, 7 } },
                { label = 'Policzki',           indices = { 8, 9, 10 } },
                { label = 'Usta i oczy',        indices = { 11, 12 } },
                { label = 'Szczęka i podbródek',indices = { 13, 14, 15, 16, 17, 18, 19 } },
            },
            illenium  = 'faceFeatures',
        },
        { id = 'skin',         label = 'Skóra (cera)',  icon = 'fa-droplet',
          uxType = 'arrows_opacity', illenium = 'headOverlays.complexion' },
        { id = 'moles',        label = 'Pieprzyki',     icon = 'fa-dot-circle',
          uxType = 'arrows_opacity', illenium = 'headOverlays.moleAndFreckles' },
        { id = 'ageing',       label = 'Zmarszczki',    icon = 'fa-clock',
          uxType = 'arrows_opacity', illenium = 'headOverlays.ageing' },
        { id = 'sunDamage',    label = 'Opalenizna',    icon = 'fa-sun',
          uxType = 'arrows_opacity', illenium = 'headOverlays.sunDamage' },

        { id = 'hairStyle',    label = 'Włosy — fryzura', icon = 'fa-cut',
          uxType = 'arrows_thumb', illenium = 'hair.style',
          iconPath = 'img/hair/{gender}_{value}.png' },
        { id = 'hairColor',    label = 'Włosy — kolor podst.', icon = 'fa-palette',
          uxType = 'color_grid', illenium = 'hair.color', palette = 'hair' },
        { id = 'hairHighlight',label = 'Włosy — pasemka', icon = 'fa-palette',
          uxType = 'color_grid', illenium = 'hair.highlight', palette = 'hair' },

        { id = 'eyebrows',     label = 'Brwi — kształt',  icon = 'fa-eye',
          uxType = 'arrows_opacity', illenium = 'headOverlays.eyebrows.style' },
        { id = 'eyebrowsColor',label = 'Brwi — kolor',    icon = 'fa-palette',
          uxType = 'color_grid', illenium = 'headOverlays.eyebrows.color', palette = 'hair' },

        { id = 'beard',        label = 'Zarost',          icon = 'fa-mustache',
          uxType = 'arrows_opacity', illenium = 'headOverlays.beard.style',
          gender = 'male' },
        { id = 'beardColor',   label = 'Zarost — kolor',  icon = 'fa-palette',
          uxType = 'color_grid', illenium = 'headOverlays.beard.color', palette = 'hair',
          gender = 'male' },

        { id = 'eyeColor',     label = 'Oczy — kolor',    icon = 'fa-eye',
          uxType = 'color_grid', illenium = 'eyeColor', palette = 'eye' },

        { id = 'makeup',       label = 'Makijaż',         icon = 'fa-palette',
          uxType = 'arrows_opacity_color', illenium = 'headOverlays.makeup',
          palette = 'makeup', gender = 'female' },
        { id = 'blush',        label = 'Róż',             icon = 'fa-palette',
          uxType = 'arrows_opacity_color', illenium = 'headOverlays.blush',
          palette = 'makeup', gender = 'female' },
        { id = 'lipstick',     label = 'Szminka',         icon = 'fa-palette',
          uxType = 'arrows_color', illenium = 'headOverlays.lipstick',
          palette = 'makeup', gender = 'female' },
    },

    clothing = {  -- Tab 2: UBIÓR
        { id = 'mask',     label = 'Maska',          icon = 'fa-masks-theater',
          uxType = 'arrows_drawable_texture', kind = 'component', slot = 1 },
        { id = 'hat',      label = 'Czapka',         icon = 'fa-hat-cowboy',
          uxType = 'arrows_drawable_texture', kind = 'prop',      slot = 0 },
        { id = 'glasses',  label = 'Okulary',        icon = 'fa-glasses',
          uxType = 'arrows_drawable_texture', kind = 'prop',      slot = 1 },
        { id = 'ears',     label = 'Kolczyki',       icon = 'fa-circle',
          uxType = 'arrows_drawable_texture', kind = 'prop',      slot = 2 },
        { id = 'chains',   label = 'Łańcuchy',       icon = 'fa-link',
          uxType = 'arrows_drawable_texture', kind = 'component', slot = 7 },
        { id = 'tshirt',   label = 'T-shirt',        icon = 'fa-shirt',
          uxType = 'arrows_drawable_texture', kind = 'component', slot = 8 },
        { id = 'jacket',   label = 'Marynarka',      icon = 'fa-vest',
          uxType = 'arrows_drawable_texture', kind = 'component', slot = 11 },
        { id = 'vest',     label = 'Kamizelka',      icon = 'fa-shield',
          uxType = 'arrows_drawable_texture', kind = 'component', slot = 9 },
        { id = 'pants',    label = 'Spodnie',        icon = 'fa-person',
          uxType = 'arrows_drawable_texture', kind = 'component', slot = 4 },
        { id = 'shoes',    label = 'Buty',           icon = 'fa-shoe-prints',
          uxType = 'arrows_drawable_texture', kind = 'component', slot = 6 },
        { id = 'bag',      label = 'Plecak',         icon = 'fa-bag-shopping',
          uxType = 'arrows_drawable_texture', kind = 'component', slot = 5 },
        { id = 'watch',    label = 'Zegarek',        icon = 'fa-clock',
          uxType = 'arrows_drawable_texture', kind = 'prop',      slot = 6 },
        { id = 'bracelet', label = 'Bransoletka',    icon = 'fa-circle-o',
          uxType = 'arrows_drawable_texture', kind = 'prop',      slot = 7 },
    },

    -- Toggle row pod tabami (always-visible)
    toggle = {
        { slot = 'helmet',  icon = 'fa-hat-cowboy',     kind = 'prop',      ref = 0 },
        { slot = 'glasses', icon = 'fa-glasses',        kind = 'prop',      ref = 1 },
        { slot = 'mask',    icon = 'fa-masks-theater',  kind = 'component', ref = 1 },
        { slot = 'top',     icon = 'fa-shirt',          kind = 'component', ref = 11 },
        { slot = 'pants',   icon = 'fa-person',         kind = 'component', ref = 4 },
        { slot = 'shoes',   icon = 'fa-shoe-prints',    kind = 'component', ref = 6 },
    },
}
```

- [ ] **Step 2: Smoke test — table loads without syntax errors**

`restart lotus-skin`. W konsoli sprawdź brak `unexpected symbol` / `'end' expected`. Można też wpisać po stronie clienta w `client/main.lua` (tymczasowo): `print('categories OK', #LotusSkinCategories.appearance)` — powinno wypisać `categories OK 17`.

- [ ] **Step 3: Commit**

```bash
git add lotus-skin/data/categories.lua
git commit -m "feat(lotus-skin): add categories data table mapping UI to illenium API"
```

---

## Task 5: Create `lotus-skin/client/camera.lua`

**Files:**
- Create: `lotus-skin/client/camera.lua`

- [ ] **Step 1: Create camera module**

```lua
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
local targetCtl  = nil  -- promise do `await` na zniszczenie kamery (rzadko używane)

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
```

- [ ] **Step 2: Smoke test — camera creates and destroys without crashing**

Tymczasowy test command (wstaw na końcu pliku, usuń po teście):

```lua
RegisterCommand('lotus_skin_camtest', function()
    if not LotusSkinCamera then print('camera module not loaded') return end
    local active = (cam ~= nil)
    if active then LotusSkinCamera.Destroy() else LotusSkinCamera.Create() end
end, false)
```

In-game: `/lotus_skin_camtest` — kamera podchodzi do peda. Drugi raz — wraca do normalnej. Brak crash, brak czarnego ekranu.

- [ ] **Step 3: Commit (po usunięciu test command)**

```bash
git add lotus-skin/client/camera.lua
git commit -m "feat(lotus-skin): client camera module (orbit/vertical/zoom)"
```

---

## Task 6: Create `lotus-skin/client/skin.lua`

**Files:**
- Create: `lotus-skin/client/skin.lua`

- [ ] **Step 1: Create skin creator module**

```lua
-- =====================================================================
-- lotus-skin / client/skin.lua
-- Główna logika kreatora postaci. Proxy do illenium-appearance.
-- Otwiera NUI, słucha NUI fetchy, wszystkie zmiany robi przez illenium.
-- =====================================================================

local active = false
local p      = nil  -- promise żeby OpenSkinCreator() blokowało aż do save

local function debug(msg)
    if Config.Debug then print('[lotus-skin:skin] ' .. tostring(msg)) end
end

local function illeniumAvailable()
    return GetResourceState('illenium-appearance') == 'started'
end

local function getCurrentAppearance()
    return exports['illenium-appearance']:getPedAppearance(cache.ped)
end

local function applyPartial(partial)
    local current = getCurrentAppearance()
    -- Płytki merge na top-level — illenium akceptuje partial overrides
    for k, v in pairs(partial) do current[k] = v end
    exports['illenium-appearance']:setPedAppearance(cache.ped, current)
end

-- Helper: budowa initial payload dla NUI
local function buildInitialPayload(gender)
    local current = getCurrentAppearance()

    -- Ładujemy palety kolorów RAZ (GTA natywy)
    local hairColors, makeupColors, eyeColors = {}, {}, {}
    for i = 0, GetNumHairColors() - 1 do
        local r, g, b = GetPedHairRgbColor(i)
        hairColors[i + 1] = { r, g, b }
    end
    for i = 0, GetNumMakeupColors() - 1 do
        local r, g, b = GetPedMakeupRgbColor(i)
        makeupColors[i + 1] = { r, g, b }
    end
    for i = 0, 31 do
        eyeColors[i + 1] = i  -- eye colors są indeksami, nie RGB w GTA
    end

    return {
        gender       = gender,
        currentState = current,
        palettes     = {
            hair   = hairColors,
            makeup = makeupColors,
            eye    = eyeColors,
        },
        -- variantCounts policzymy lazy gdy NUI poprosi (per kategoria)
    }
end

local function OpenSkinCreator(gender)
    if active then return false end
    if not illeniumAvailable() then
        lib.notify({ type = 'error', description = 'Brak illenium-appearance — skontaktuj się z adminem.' })
        return false
    end

    -- Ped model based on gender
    local model = (gender == 'female') and `mp_f_freemode_01` or `mp_m_freemode_01`
    if GetEntityModel(cache.ped) ~= model then
        lib.requestModel(model)
        SetPlayerModel(PlayerId(), model)
        SetModelAsNoLongerNeeded(model)
    end

    active = true
    p      = promise.new()
    LocalPlayer.state:set('inSkinCreator', true, true)

    LotusSkinCamera.Create()
    SendNUIMessage({
        action  = 'ShowSkinCreator',
        state   = true,
        payload = buildInitialPayload(gender),
    })
    SetNuiFocus(true, true)

    return Citizen.Await(p)
end
exports('OpenSkinCreator', OpenSkinCreator)

-- =====================================================================
-- NUI callbacks — proxied to illenium
-- =====================================================================

RegisterNUICallback('setHeadShape', function(data, cb)
    local shape = math.max(0, math.min(45, math.floor(tonumber(data.shape) or 0)))
    local cur = getCurrentAppearance()
    cur.headBlend = cur.headBlend or {}
    cur.headBlend.shapeFirst  = shape
    cur.headBlend.shapeSecond = shape
    cur.headBlend.shapeMix    = 0.5
    cur.headBlend.skinFirst   = shape
    cur.headBlend.skinSecond  = shape
    cur.headBlend.skinMix     = 0.5
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setFaceFeature', function(data, cb)
    local idx = math.floor(tonumber(data.index) or -1)
    local val = tonumber(data.value)
    if idx < 0 or idx > 19 or not val then cb({ ok = false }) return end
    val = math.max(-1.0, math.min(1.0, val))
    local cur = getCurrentAppearance()
    cur.faceFeatures = cur.faceFeatures or {}
    cur.faceFeatures[idx + 1] = val   -- Lua 1-indexed; illenium może być 0/1
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setHeadOverlay', function(data, cb)
    -- data.type ∈ {'complexion','moleAndFreckles','ageing','sunDamage','eyebrows','beard','makeup','blush','lipstick'}
    local cur = getCurrentAppearance()
    cur.headOverlays = cur.headOverlays or {}
    cur.headOverlays[data.type] = cur.headOverlays[data.type] or {}
    if data.style   ~= nil then cur.headOverlays[data.type].style   = math.floor(data.style)   end
    if data.opacity ~= nil then cur.headOverlays[data.type].opacity = math.max(0, math.min(1, tonumber(data.opacity) or 0)) end
    if data.color   ~= nil then cur.headOverlays[data.type].color   = math.floor(data.color)   end
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setHair', function(data, cb)
    local cur = getCurrentAppearance()
    cur.hair = cur.hair or {}
    if data.style     ~= nil then cur.hair.style     = math.floor(data.style)     end
    if data.color     ~= nil then cur.hair.color     = math.floor(data.color)     end
    if data.highlight ~= nil then cur.hair.highlight = math.floor(data.highlight) end
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setEyeColor', function(data, cb)
    local color = math.max(0, math.min(31, math.floor(tonumber(data.color) or 0)))
    local cur = getCurrentAppearance()
    cur.eyeColor = color
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setComponent', function(data, cb)
    local slot     = math.floor(tonumber(data.slot)     or -1)
    local drawable = math.floor(tonumber(data.drawable) or 0)
    local texture  = math.floor(tonumber(data.texture)  or 0)
    if slot < 0 or slot > 11 then cb({ ok = false }) return end
    local cur = getCurrentAppearance()
    cur.components = cur.components or {}
    cur.components[tostring(slot)] = { drawable, texture }
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('setProp', function(data, cb)
    local propId   = math.floor(tonumber(data.propId)   or -1)
    local drawable = math.floor(tonumber(data.drawable) or -1)
    local texture  = math.floor(tonumber(data.texture)  or 0)
    if propId < 0 or propId > 7 then cb({ ok = false }) return end
    local cur = getCurrentAppearance()
    cur.props = cur.props or {}
    cur.props[tostring(propId)] = { drawable, texture }
    exports['illenium-appearance']:setPedAppearance(cache.ped, cur)
    cb({ ok = true })
end)

RegisterNUICallback('toggleSlot', function(data, cb)
    -- Ukrywanie: drawable na 0 (komponent) lub -1 (prop). Stan trzymamy w NUI.
    -- Server dostaje już zmienioną wartość przez setComponent/setProp z NUI.
    cb({ ok = true })
end)

RegisterNUICallback('cameraOrbit',    function(data, cb) LotusSkinCamera.Orbit(data.direction)    cb({ ok = true }) end)
RegisterNUICallback('cameraVertical', function(data, cb) LotusSkinCamera.Vertical(data.direction) cb({ ok = true }) end)
RegisterNUICallback('cameraZoom',     function(data, cb) LotusSkinCamera.Zoom(tonumber(data.direction) or 1) cb({ ok = true }) end)

RegisterNUICallback('saveSkin', function(data, cb)
    if not active then cb({ ok = false }) return end
    local ok = pcall(function()
        exports['illenium-appearance']:savePlayerAppearance()
    end)
    if not ok then
        SendNUIMessage({ action = 'SkinSaveResult', ok = false, message = 'Zapis nie powiódł się.' })
        cb({ ok = false })
        return
    end
    -- Powiadom server (audyt + skin_finalized_at)
    TriggerServerEvent('lotusrp:server:skinFinalized')

    SendNUIMessage({ action = 'SkinSaveResult', ok = true })
    SendNUIMessage({ action = 'HideSkinCreator' })
    SetNuiFocus(false, false)
    LotusSkinCamera.Destroy()
    LocalPlayer.state:set('inSkinCreator', false, true)
    active = false
    if p and p.state == 'pending' then p:resolve(true) end
    cb({ ok = true })
end)

-- =====================================================================
-- Resume from disconnect — server fires lotusrp:client:resumeSkinFlow
-- =====================================================================
RegisterNetEvent('lotusrp:client:resumeSkinFlow', function()
    if GetInvokingResource() then return end
    debug('resumeSkinFlow received')

    -- Czytamy gender z PlayerData (qbx_core)
    local pd = exports.qbx_core:GetPlayerData()
    local gender = (pd and pd.charinfo and pd.charinfo.gender == 1) and 'female' or 'male'

    OpenSkinCreator(gender)

    -- Po save: spawn select (taki sam pattern jak w main.lua identityFlow)
    local locations = lib.callback.await('lotusrp:server:getSpawnLocations', false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = true, locations = locations })
    SetNuiFocus(true, true)
end)
```

- [ ] **Step 2: Smoke test — module loads, illenium check works**

Tymczasowy command (na końcu pliku, do usunięcia):
```lua
RegisterCommand('lotus_skin_test_open', function()
    OpenSkinCreator('male')
end, false)
```

In-game: `/lotus_skin_test_open`. Oczekiwane:
- Jeśli illenium uruchomione: kamera podchodzi do peda, w F8 NUI dev tools widać `[lotus-skin NUI] msg: ShowSkinCreator`. UI jeszcze brzydki bo HTML/CSS niezrobiony.
- Jeśli illenium nie zainstalowane: notify "Brak illenium-appearance".

- [ ] **Step 3: Commit (po usunięciu test command)**

```bash
git add lotus-skin/client/skin.lua
git commit -m "feat(lotus-skin): client skin creator module (illenium proxy)"
```

---

## Task 7: Refactor `lotus-skin/client/main.lua` — remove skinchanger, delegate to skin.lua

**Files:**
- Modify: `lotus-skin/client/main.lua`

- [ ] **Step 1: Remove `skinchanger:*` event triggers from OpenSkinMenu**

W obecnym `OpenSkinMenu` (linia ~75-160) usuń całe bloki:
- `if isTattoo then TriggerEvent('skinchanger:getSkin', ...) ... else TriggerEvent('skinchanger:getData', ...) end`
- `RegisterNUICallback('ChangeSkin', ...)` (linia ~167)
- `RegisterNUICallback('Camera', ...)` (linia ~174)
- `RegisterNUICallback('ZoomCamera', ...)` (linia ~197)
- `RegisterNUICallback('CloseUI', ...)` (linia ~208)
- `RegisterNUICallback('ToggleSkin', ...)` (linia ~234)

Zostaw tylko handler `lotusrp:client:startIdentityFlow` i identity flow (role/identity/charcustom/spawn select), bo to jeszcze działa.

- [ ] **Step 2: Replace `ConfirmCharacterCustom` callback to delegate to skin.lua**

Znajdź (~linia 303):
```lua
RegisterNUICallback('ConfirmCharacterCustom', function(data, cb)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'ShowCharacterCustom', state = false })
    cb({ ok = true })

    Wait(300)
    -- Blocking: waits for player to save skin
    OpenSkinMenu()

    -- After skin menu closes, show spawn select
    local locations = lib.callback.await('lotusrp:server:getSpawnLocations', false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = true, locations = locations })
    SetNuiFocus(true, true)
end)
```

Zastąp na:
```lua
RegisterNUICallback('ConfirmCharacterCustom', function(data, cb)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'ShowCharacterCustom', state = false })
    cb({ ok = true })

    Wait(300)

    -- Skin creator (blokujące, zwraca true gdy gracz kliknął "Zatwierdź postać")
    local pd     = exports.qbx_core:GetPlayerData()
    local gender = (pd and pd.charinfo and pd.charinfo.gender == 1) and 'female' or 'male'
    OpenSkinCreator(gender)

    -- Po save skinu — spawn select
    local locations = lib.callback.await('lotusrp:server:getSpawnLocations', false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = true, locations = locations })
    SetNuiFocus(true, true)
end)
```

- [ ] **Step 3: Remove obsolete `OpenSkinMenu`, `_closeSkinMenu`, related globals**

Usuń:
- `function OpenSkinMenu(restrict, name, isTattoo) ... end` (cały blok)
- `local function _closeSkinMenu(saved) ... end`
- `local cam`, `local plyCoords`, `local inMenu`, `local lastSkin`, `local p`, `local _components`
- `function CreateSkinCam()`, `function DeleteSkinCam()`, `function SkinAnimation()`
- `local toggleData = ...`, `local toggledData = {}`
- `exports('OpenSkinMenu', OpenSkinMenu)`
- watchdog thread `CreateThread(function() while true do Wait(5000) ...`

(Większość tego była w stylu `skinchanger:*` integration. `OpenSkinMenu` zastępuje `OpenSkinCreator`.)

- [ ] **Step 4: Verify file still parses + identity flow nadal działa**

`restart lotus-skin`. Manualnie zacznij flow tworzenia postaci. Role select → identity → charcustom → klik DALEJ. Oczekiwane:
- W konsoli serwera: `[lotusrp_charselect:server] New character needs identity flow: ...`
- W konsoli klienta (F8): `[lotus-skin] startIdentityFlow received` (z poprzednich zadań)
- Po charcustom DALEJ: NIE ma już SkinMenu przez skinchanger, ale **kreator NUI jeszcze brzydki** (HTML/CSS niezrobione w Task 8/9). Przynajmniej nie crash.

- [ ] **Step 5: Commit**

```bash
git add lotus-skin/client/main.lua
git commit -m "refactor(lotus-skin): remove skinchanger, delegate to skin.lua"
```

---

## Task 8: Restructure `lotus-skin/html/index.html`

**Files:**
- Modify: `lotus-skin/html/index.html`

- [ ] **Step 1: Replace `#skin-root` block with new `#screen-skin`**

Znajdź obecny blok od `<div id="skin-root">` aż do jego zamknięcia `</div>` (przed `<script src="app.js">`). Zastąp na:

```html
<!-- ════════════════════════════════════════════
     SCREEN: SKIN CREATOR
═════════════════════════════════════════════ -->
<div class="ls-screen" id="screen-skin">
  <div class="skin-panel">

    <!-- Header z logo -->
    <div class="skin-header">
      <div class="skin-header__title">Tworzenie postaci</div>
    </div>

    <!-- Top tabs: WYGLĄD / UBIÓR -->
    <div class="skin-tabs">
      <button class="skin-tab is-active" data-tab="appearance">WYGLĄD POSTACI</button>
      <button class="skin-tab" data-tab="clothing">UBIÓR</button>
    </div>

    <!-- Scroll area: kategorie + active panel -->
    <div class="skin-scroll" id="skin-scroll">
      <!-- Wstrzykiwane przez app.js -->
    </div>

    <!-- Toggle row (always-visible) -->
    <div class="skin-toggle-row" id="skin-toggle-row">
      <!-- Wstrzykiwane przez app.js -->
    </div>

    <!-- Save button -->
    <button class="skin-save-btn" id="skin-save-btn">
      <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2.5">
        <path d="M20 6L9 17l-5-5" stroke-linecap="round" stroke-linejoin="round"/>
      </svg>
      ZATWIERDŹ POSTAĆ
    </button>
  </div>

  <!-- Hint controls (off-panel, prawa krawędź) -->
  <div class="skin-hint">
    <div class="hint-item">
      <span class="hint-key">LPM</span>
      <span class="hint-label">Obracanie</span>
    </div>
    <div class="hint-item">
      <span class="hint-key">PPM</span>
      <span class="hint-label">Wysokość kamery</span>
    </div>
    <div class="hint-item">
      <span class="hint-key">SCROLL</span>
      <span class="hint-label">Przybliżenie</span>
    </div>
  </div>
</div>
```

- [ ] **Step 2: Smoke test — HTML parses bez błędów**

`restart lotus-skin`. Otwórz NUI dev tools (F8 → `nui_devTools`). Brak błędów parsowania w Console. Inspect element → struktura `#screen-skin` widoczna w DOM.

- [ ] **Step 3: Commit**

```bash
git add lotus-skin/html/index.html
git commit -m "feat(lotus-skin): HTML scaffold for skin creator panel"
```

---

## Task 9: Update `lotus-skin/html/style.css`

**Files:**
- Modify: `lotus-skin/html/style.css`

- [ ] **Step 1: Add skin creator styles to existing CSS**

Doklej do końca pliku `style.css`:

```css
/* =====================================================================
   SKIN CREATOR — panel + tabs + accordion + sliders + color grid
   ===================================================================== */

#screen-skin .skin-panel {
    width: 440px;
    height: 100vh;
    padding: 1.5rem 1.25rem;
    background: var(--bg-panel);
    border-right: 1px solid var(--red-border);
    backdrop-filter: blur(18px);
    display: flex; flex-direction: column;
    overflow: hidden;
    animation: slideInLeft 0.4s var(--ease) both;
}

#screen-skin .skin-panel { position: absolute; left: 0; top: 0; }

.skin-header {
    text-align: center;
    margin-bottom: 1rem;
}
.skin-header__title {
    font-size: 1.1rem;
    font-weight: 800;
    letter-spacing: 1.5px;
    color: var(--text);
    text-transform: uppercase;
}

/* Top tabs */
.skin-tabs {
    display: flex;
    background: var(--surface);
    border-radius: 10px;
    padding: 4px;
    margin-bottom: 1rem;
}
.skin-tab {
    flex: 1;
    padding: 0.7rem 0.5rem;
    border: none;
    background: transparent;
    color: var(--text-muted);
    font-family: var(--font);
    font-size: 0.78rem;
    font-weight: 800;
    letter-spacing: 1.5px;
    border-radius: 7px;
    cursor: pointer;
    transition: background 0.2s, color 0.2s;
}
.skin-tab.is-active {
    background: var(--red);
    color: #fff;
    box-shadow: 0 2px 10px var(--red-glow);
}
.skin-tab:hover:not(.is-active) {
    color: var(--text);
}

/* Scroll area */
.skin-scroll {
    flex: 1;
    overflow-y: auto;
    overflow-x: hidden;
    padding-right: 0.5rem;
    margin-right: -0.5rem;
}
.skin-scroll::-webkit-scrollbar      { width: 4px; }
.skin-scroll::-webkit-scrollbar-thumb{ background: var(--red-border); border-radius: 2px; }

/* Category row */
.skin-cat {
    display: flex; align-items: center; gap: 0.6rem;
    padding: 0.7rem 0.85rem;
    background: var(--surface);
    border: 1px solid rgba(255,255,255,0.06);
    border-radius: 8px;
    margin-bottom: 0.5rem;
    cursor: pointer;
    transition: border-color 0.2s, background 0.2s;
}
.skin-cat:hover { border-color: rgba(255,64,88,0.3); }
.skin-cat.is-active {
    border-color: var(--red);
    background: rgba(255,64,88,0.08);
}
.skin-cat__chevron { width: 12px; height: 12px; color: var(--text-muted); transition: transform 0.2s; }
.skin-cat.is-active .skin-cat__chevron { transform: rotate(90deg); }
.skin-cat__icon { width: 22px; height: 22px; color: var(--red); flex-shrink: 0; }
.skin-cat__label {
    flex: 1;
    font-size: 0.85rem;
    font-weight: 700;
    color: var(--text);
}

/* Active category content */
.skin-cat-content {
    padding: 0.75rem 1rem 1rem;
    background: rgba(8,4,6,0.55);
    border: 1px solid var(--red-border);
    border-top: none;
    border-radius: 0 0 8px 8px;
    margin-top: -0.5rem;
    margin-bottom: 0.75rem;
}

/* Slider control */
.skin-slider-row {
    display: flex; flex-direction: column; gap: 0.3rem;
    margin-bottom: 0.7rem;
}
.skin-slider-row__label {
    font-size: 0.72rem;
    font-weight: 700;
    color: var(--text-sub);
    text-transform: uppercase;
    letter-spacing: 1px;
    display: flex; justify-content: space-between;
}
.skin-slider-row__val { color: var(--red); }
.skin-slider-row__sub-title {
    font-size: 0.7rem;
    font-weight: 800;
    letter-spacing: 1.5px;
    color: var(--red);
    text-transform: uppercase;
    margin: 0.6rem 0 0.4rem;
}

/* Arrows + thumbnail */
.skin-arrows {
    display: flex; align-items: center; gap: 0.6rem;
    margin: 0.5rem 0;
}
.skin-arrows__btn {
    width: 32px; height: 32px;
    border: none; border-radius: 7px;
    background: var(--red); color: #fff;
    font-size: 1.05rem; font-weight: 800;
    cursor: pointer;
    transition: filter 0.18s;
}
.skin-arrows__btn:hover { filter: brightness(1.1); }
.skin-arrows__thumb {
    flex: 1;
    aspect-ratio: 1 / 1;
    max-height: 88px;
    background: rgba(0,0,0,0.6) center / contain no-repeat;
    border: 1px solid var(--red-border);
    border-radius: 8px;
    display: flex; align-items: center; justify-content: center;
    font-weight: 800;
    font-size: 0.95rem;
    color: var(--text-sub);
}
.skin-arrows__counter {
    font-size: 0.75rem;
    color: var(--text-muted);
    text-align: center;
    margin-top: 0.3rem;
}

/* Color grid */
.skin-color-grid {
    display: grid;
    grid-template-columns: repeat(8, 1fr);
    gap: 4px;
    margin: 0.5rem 0;
}
.skin-color-swatch {
    aspect-ratio: 1 / 1;
    border-radius: 5px;
    cursor: pointer;
    border: 2px solid transparent;
    transition: transform 0.12s;
}
.skin-color-swatch:hover { transform: scale(1.12); }
.skin-color-swatch.is-active {
    border-color: var(--red);
    box-shadow: 0 0 8px var(--red-glow);
}

/* Opacity bar */
.skin-opacity {
    margin: 0.5rem 0;
}

/* Toggle row */
.skin-toggle-row {
    display: flex; gap: 0.4rem;
    padding: 0.6rem 0;
    border-top: 1px solid var(--red-border);
}
.skin-toggle {
    flex: 1;
    aspect-ratio: 1 / 1;
    background: var(--surface);
    border: 1.5px solid rgba(255,255,255,0.08);
    border-radius: 7px;
    display: flex; align-items: center; justify-content: center;
    cursor: pointer;
    color: var(--text-sub);
    transition: border-color 0.2s, background 0.2s;
}
.skin-toggle:hover { border-color: rgba(255,64,88,0.4); }
.skin-toggle.is-hidden {
    background: rgba(255,64,88,0.16);
    border-color: var(--red);
    color: var(--red);
}
.skin-toggle.is-hidden::after {
    content: '/';
    position: absolute;
    transform: rotate(45deg);
    font-weight: 800;
    color: var(--red);
}

/* Save button */
.skin-save-btn {
    width: 100%; height: 50px;
    border: none; border-radius: 10px;
    background: var(--green); color: #051a0c;
    font-family: var(--font);
    font-weight: 900; font-size: 0.9rem;
    letter-spacing: 1.6px;
    text-transform: uppercase;
    cursor: pointer;
    display: flex; align-items: center; justify-content: center; gap: 0.5rem;
    box-shadow: 0 4px 22px rgba(62,245,138,0.3);
    transition: transform 0.18s, filter 0.18s;
    margin-top: 0.6rem;
}
.skin-save-btn:hover { transform: translateY(-2px); filter: brightness(1.08); }
.skin-save-btn:active { transform: translateY(0); }

/* Hint controls — off-panel right */
.skin-hint {
    position: absolute;
    right: 1.5rem; top: 50%;
    transform: translateY(-50%);
    display: flex; flex-direction: column;
    gap: 0.7rem;
}
.hint-item {
    display: flex; align-items: center; gap: 0.65rem;
    background: rgba(8,4,6,0.78);
    border: 1px solid var(--red-border);
    padding: 0.6rem 0.85rem;
    border-radius: 8px;
    backdrop-filter: blur(8px);
}
.hint-key {
    font-size: 0.7rem; font-weight: 800;
    background: var(--red); color: #fff;
    padding: 0.2rem 0.55rem;
    border-radius: 5px;
    letter-spacing: 1.2px;
}
.hint-label { font-size: 0.78rem; color: var(--text-sub); }
```

- [ ] **Step 2: Smoke test — visual sanity check**

`restart lotus-skin`. Otwórz preview pliku w przeglądarce (lokalnie, file://) — `lotus-skin/html/index.html`. Powinien się załadować bez konsoli błędów. Albo lepiej: w grze odpal `OpenSkinCreator` (przez tymczasowy command z Task 6) i zobacz czy panel się pojawia (jeszcze pusty bo JS nie wstrzykuje content w Task 10).

- [ ] **Step 3: Commit**

```bash
git add lotus-skin/html/style.css
git commit -m "feat(lotus-skin): CSS for skin creator panel"
```

---

## Task 10: Update `lotus-skin/html/app.js` — skin creator UI logic

**Files:**
- Modify: `lotus-skin/html/app.js`

- [ ] **Step 1: Add skin creator section to app.js**

Doklej do app.js na końcu IIFE (przed zamknięciem `})()`), ale przed `if (!isInGame)` preview:

```javascript
    /* ============================================================
       SKIN CREATOR — UI logic
       ============================================================ */

    const skinState = {
        gender: 'male',
        currentState: null,
        palettes: { hair: [], makeup: [], eye: [] },
        activeTab: 'appearance',
        activeCat: null,    // id rozwiniętej kategorii
        toggled: {},        // slot → previousValue (do unhide)
    };

    // Categories: kopia struktury z Lua (lustrzana, hardkoded żeby nie ciągnąć z fetcha).
    // UWAGA: jeśli zmienisz lotus-skin/data/categories.lua, zsynchronizuj tutaj.
    const SKIN_CATEGORIES = {
        appearance: [
            { id: 'headShape',     label: 'Twarz bazowa',           icon: '👤', uxType: 'arrows_thumb',          count: 21, iconKey: 'face' },
            { id: 'faceFeatures',  label: 'Twarz (rysy)',           icon: '✏️', uxType: 'sub_sliders',           subgroups: [
                { label: 'Nos',                  indices: [0,1,2,3,4,5] },
                { label: 'Brwi (kształt)',       indices: [6,7] },
                { label: 'Policzki',             indices: [8,9,10] },
                { label: 'Usta i oczy',          indices: [11,12] },
                { label: 'Szczęka i podbródek',  indices: [13,14,15,16,17,18,19] },
            ]},
            { id: 'skin',          label: 'Skóra (cera)',           icon: '💧', uxType: 'arrows_opacity',        overlay: 'complexion' },
            { id: 'moles',         label: 'Pieprzyki',              icon: '⚫', uxType: 'arrows_opacity',        overlay: 'moleAndFreckles' },
            { id: 'ageing',        label: 'Zmarszczki',             icon: '🕓', uxType: 'arrows_opacity',        overlay: 'ageing' },
            { id: 'sunDamage',     label: 'Opalenizna',             icon: '☀️', uxType: 'arrows_opacity',        overlay: 'sunDamage' },
            { id: 'hairStyle',     label: 'Włosy — fryzura',        icon: '✂️', uxType: 'arrows_thumb',          count: 73, iconKey: 'hair', hairField: 'style' },
            { id: 'hairColor',     label: 'Włosy — kolor podst.',   icon: '🎨', uxType: 'color_grid', palette: 'hair', hairField: 'color' },
            { id: 'hairHighlight', label: 'Włosy — pasemka',        icon: '🎨', uxType: 'color_grid', palette: 'hair', hairField: 'highlight' },
            { id: 'eyebrows',      label: 'Brwi — kształt',         icon: '👁️', uxType: 'arrows_opacity',        overlay: 'eyebrows' },
            { id: 'eyebrowsColor', label: 'Brwi — kolor',           icon: '🎨', uxType: 'color_grid', palette: 'hair', overlayColor: 'eyebrows' },
            { id: 'beard',         label: 'Zarost',                 icon: '🧔', uxType: 'arrows_opacity',        overlay: 'beard', genderOnly: 'male' },
            { id: 'beardColor',    label: 'Zarost — kolor',         icon: '🎨', uxType: 'color_grid', palette: 'hair', overlayColor: 'beard', genderOnly: 'male' },
            { id: 'eyeColor',      label: 'Oczy — kolor',           icon: '👁️', uxType: 'color_grid', palette: 'eye', eyeColor: true },
            { id: 'makeup',        label: 'Makijaż',                icon: '💄', uxType: 'arrows_opacity_color', overlay: 'makeup',   palette: 'makeup', genderOnly: 'female' },
            { id: 'blush',         label: 'Róż',                    icon: '💄', uxType: 'arrows_opacity_color', overlay: 'blush',    palette: 'makeup', genderOnly: 'female' },
            { id: 'lipstick',      label: 'Szminka',                icon: '💋', uxType: 'arrows_color',         overlay: 'lipstick', palette: 'makeup', genderOnly: 'female' },
        ],
        clothing: [
            { id: 'mask',     label: 'Maska',       icon: '😷', uxType: 'arrows_drawable_texture', kind: 'component', slot: 1 },
            { id: 'hat',      label: 'Czapka',      icon: '🎩', uxType: 'arrows_drawable_texture', kind: 'prop',      slot: 0 },
            { id: 'glasses',  label: 'Okulary',     icon: '🕶️', uxType: 'arrows_drawable_texture', kind: 'prop',      slot: 1 },
            { id: 'ears',     label: 'Kolczyki',    icon: '⭕', uxType: 'arrows_drawable_texture', kind: 'prop',      slot: 2 },
            { id: 'chains',   label: 'Łańcuchy',    icon: '🔗', uxType: 'arrows_drawable_texture', kind: 'component', slot: 7 },
            { id: 'tshirt',   label: 'T-shirt',     icon: '👕', uxType: 'arrows_drawable_texture', kind: 'component', slot: 8 },
            { id: 'jacket',   label: 'Marynarka',   icon: '🧥', uxType: 'arrows_drawable_texture', kind: 'component', slot: 11 },
            { id: 'vest',     label: 'Kamizelka',   icon: '🦺', uxType: 'arrows_drawable_texture', kind: 'component', slot: 9 },
            { id: 'pants',    label: 'Spodnie',     icon: '👖', uxType: 'arrows_drawable_texture', kind: 'component', slot: 4 },
            { id: 'shoes',    label: 'Buty',        icon: '👟', uxType: 'arrows_drawable_texture', kind: 'component', slot: 6 },
            { id: 'bag',      label: 'Plecak',      icon: '🎒', uxType: 'arrows_drawable_texture', kind: 'component', slot: 5 },
            { id: 'watch',    label: 'Zegarek',     icon: '⌚', uxType: 'arrows_drawable_texture', kind: 'prop',      slot: 6 },
            { id: 'bracelet', label: 'Bransoletka', icon: '💍', uxType: 'arrows_drawable_texture', kind: 'prop',      slot: 7 },
        ],
    };

    const TOGGLE_ROW = [
        { slot: 'helmet',  icon: '🪖', kind: 'prop',      ref: 0 },
        { slot: 'glasses', icon: '🕶️', kind: 'prop',      ref: 1 },
        { slot: 'mask',    icon: '😷', kind: 'component', ref: 1 },
        { slot: 'top',     icon: '👕', kind: 'component', ref: 11 },
        { slot: 'pants',   icon: '👖', kind: 'component', ref: 4 },
        { slot: 'shoes',   icon: '👟', kind: 'component', ref: 6 },
    ];

    function showSkinCreator(payload) {
        skinState.gender       = payload.gender || 'male';
        skinState.currentState = payload.currentState || {};
        skinState.palettes     = payload.palettes || skinState.palettes;
        skinState.activeTab    = 'appearance';
        skinState.activeCat    = null;
        skinState.toggled      = {};

        document.querySelectorAll('.ls-screen').forEach(s => s.classList.remove('is-active'));
        const root = document.getElementById('screen-skin');
        if (root) root.classList.add('is-active');

        bindSkinUI();
        renderTab();
        renderToggleRow();
    }

    function hideSkinCreator() {
        const root = document.getElementById('screen-skin');
        if (root) root.classList.remove('is-active');
    }

    function bindSkinUI() {
        document.querySelectorAll('#screen-skin .skin-tab').forEach(btn => {
            btn.onclick = () => {
                document.querySelectorAll('#screen-skin .skin-tab').forEach(b => b.classList.remove('is-active'));
                btn.classList.add('is-active');
                skinState.activeTab = btn.dataset.tab;
                skinState.activeCat = null;
                renderTab();
            };
        });
        const saveBtn = document.getElementById('skin-save-btn');
        if (saveBtn) saveBtn.onclick = () => nui('saveSkin', {});
    }

    function renderTab() {
        const scroll = document.getElementById('skin-scroll');
        if (!scroll) return;
        scroll.innerHTML = '';
        const cats = SKIN_CATEGORIES[skinState.activeTab] || [];
        cats.forEach(cat => {
            if (cat.genderOnly && cat.genderOnly !== skinState.gender) return;
            const row = document.createElement('div');
            row.className = 'skin-cat' + (skinState.activeCat === cat.id ? ' is-active' : '');
            row.innerHTML = `
                <span class="skin-cat__chevron">▶</span>
                <span class="skin-cat__icon">${cat.icon}</span>
                <span class="skin-cat__label">${cat.label}</span>
            `;
            row.onclick = () => {
                skinState.activeCat = (skinState.activeCat === cat.id) ? null : cat.id;
                renderTab();
            };
            scroll.appendChild(row);
            if (skinState.activeCat === cat.id) {
                const content = document.createElement('div');
                content.className = 'skin-cat-content';
                renderCategoryContent(cat, content);
                scroll.appendChild(content);
            }
        });
    }

    function renderCategoryContent(cat, container) {
        if (cat.uxType === 'sub_sliders') {
            cat.subgroups.forEach(sg => {
                const title = document.createElement('div');
                title.className = 'skin-slider-row__sub-title';
                title.textContent = sg.label;
                container.appendChild(title);
                sg.indices.forEach(idx => container.appendChild(buildSlider(idx)));
            });
        }
        else if (cat.uxType === 'arrows_thumb' || cat.uxType === 'arrows_drawable_texture' ||
                 cat.uxType === 'arrows_opacity' || cat.uxType === 'arrows_opacity_color' ||
                 cat.uxType === 'arrows_color') {
            container.appendChild(buildArrows(cat));
        }
        else if (cat.uxType === 'color_grid') {
            container.appendChild(buildColorGrid(cat));
        }
    }

    function buildSlider(idx) {
        const wrap = document.createElement('div');
        wrap.className = 'skin-slider-row';
        const cur = (skinState.currentState.faceFeatures || [])[idx + 1] || 0;
        wrap.innerHTML = `
            <label class="skin-slider-row__label">
                <span>Cecha #${idx}</span>
                <span class="skin-slider-row__val">${cur.toFixed(2)}</span>
            </label>
            <input class="ls-slider" type="range" min="-1" max="1" step="0.01" value="${cur}">
        `;
        const input = wrap.querySelector('input');
        const valEl = wrap.querySelector('.skin-slider-row__val');
        let timer = null;
        input.addEventListener('input', () => {
            valEl.textContent = parseFloat(input.value).toFixed(2);
            if (timer) clearTimeout(timer);
            timer = setTimeout(() => nui('setFaceFeature', { index: idx, value: parseFloat(input.value) }), 100);
        });
        return wrap;
    }

    function buildArrows(cat) {
        const wrap = document.createElement('div');
        wrap.className = 'skin-arrows-block';
        const cur = getCategoryCurrent(cat);
        wrap.innerHTML = `
            <div class="skin-arrows">
                <button class="skin-arrows__btn" data-dir="-1">−</button>
                <div class="skin-arrows__thumb">${cur}</div>
                <button class="skin-arrows__btn" data-dir="+1">+</button>
            </div>
            <div class="skin-arrows__counter">Wariant ${cur}</div>
        `;
        wrap.querySelectorAll('.skin-arrows__btn').forEach(btn => {
            btn.onclick = () => {
                const dir = parseInt(btn.dataset.dir, 10);
                handleArrowChange(cat, dir);
                renderTab();
            };
        });
        return wrap;
    }

    function getCategoryCurrent(cat) {
        const s = skinState.currentState;
        if (cat.id === 'headShape') return s.headBlend?.shapeFirst ?? 0;
        if (cat.overlay)            return s.headOverlays?.[cat.overlay]?.style ?? 0;
        if (cat.hairField)          return s.hair?.[cat.hairField] ?? 0;
        if (cat.kind === 'component') return s.components?.[String(cat.slot)]?.[0] ?? 0;
        if (cat.kind === 'prop')      return s.props?.[String(cat.slot)]?.[0] ?? -1;
        return 0;
    }

    function handleArrowChange(cat, dir) {
        let cur = getCategoryCurrent(cat);
        cur = (cur || 0) + dir;
        if (cur < (cat.kind === 'prop' ? -1 : 0)) cur = (cat.count || 0) - 1;
        // Brak top-bound bez variantCounts; zostawiamy luz, server clampuje.
        if (cat.id === 'headShape')   nui('setHeadShape', { shape: cur });
        else if (cat.overlay)         nui('setHeadOverlay', { type: cat.overlay, style: cur });
        else if (cat.hairField)       nui('setHair', { [cat.hairField]: cur });
        else if (cat.kind === 'component') nui('setComponent', { slot: cat.slot, drawable: cur, texture: 0 });
        else if (cat.kind === 'prop')      nui('setProp',      { propId: cat.slot, drawable: cur, texture: 0 });
        // Update local state for re-render
        applyLocalChange(cat, cur);
    }

    function applyLocalChange(cat, val) {
        const s = skinState.currentState;
        if (cat.id === 'headShape') { s.headBlend = s.headBlend || {}; s.headBlend.shapeFirst = val; }
        else if (cat.overlay)       { s.headOverlays = s.headOverlays || {}; s.headOverlays[cat.overlay] = s.headOverlays[cat.overlay] || {}; s.headOverlays[cat.overlay].style = val; }
        else if (cat.hairField)     { s.hair = s.hair || {}; s.hair[cat.hairField] = val; }
        else if (cat.kind === 'component') { s.components = s.components || {}; s.components[String(cat.slot)] = [val, 0]; }
        else if (cat.kind === 'prop')      { s.props = s.props || {}; s.props[String(cat.slot)] = [val, 0]; }
    }

    function buildColorGrid(cat) {
        const wrap = document.createElement('div');
        const palette = skinState.palettes[cat.palette] || [];
        const cur = (cat.eyeColor)
            ? (skinState.currentState.eyeColor ?? 0)
            : (cat.overlayColor)
                ? (skinState.currentState.headOverlays?.[cat.overlayColor]?.color ?? 0)
                : (cat.hairField)
                    ? (skinState.currentState.hair?.[cat.hairField] ?? 0)
                    : 0;
        const grid = document.createElement('div');
        grid.className = 'skin-color-grid';
        palette.forEach((rgb, i) => {
            const sw = document.createElement('div');
            sw.className = 'skin-color-swatch' + (i === cur ? ' is-active' : '');
            const colorRgb = Array.isArray(rgb) ? rgb : [80, 80, 80];
            sw.style.background = `rgb(${colorRgb[0]}, ${colorRgb[1]}, ${colorRgb[2]})`;
            sw.onclick = () => {
                if (cat.eyeColor) nui('setEyeColor', { color: i });
                else if (cat.overlayColor) nui('setHeadOverlay', { type: cat.overlayColor, color: i });
                else if (cat.hairField)    nui('setHair', { [cat.hairField]: i });
                renderTab();
            };
            grid.appendChild(sw);
        });
        wrap.appendChild(grid);
        return wrap;
    }

    function renderToggleRow() {
        const row = document.getElementById('skin-toggle-row');
        if (!row) return;
        row.innerHTML = '';
        TOGGLE_ROW.forEach(t => {
            const btn = document.createElement('div');
            btn.className = 'skin-toggle' + (skinState.toggled[t.slot] ? ' is-hidden' : '');
            btn.textContent = t.icon;
            btn.onclick = () => {
                if (skinState.toggled[t.slot]) {
                    // Unhide
                    if (t.kind === 'component') nui('setComponent', { slot: t.ref, drawable: skinState.toggled[t.slot], texture: 0 });
                    if (t.kind === 'prop')      nui('setProp',      { propId: t.ref, drawable: skinState.toggled[t.slot], texture: 0 });
                    skinState.toggled[t.slot] = null;
                } else {
                    // Hide
                    const cur = (t.kind === 'component')
                        ? (skinState.currentState.components?.[String(t.ref)]?.[0] ?? 0)
                        : (skinState.currentState.props?.[String(t.ref)]?.[0] ?? -1);
                    skinState.toggled[t.slot] = cur;
                    if (t.kind === 'component') nui('setComponent', { slot: t.ref, drawable: 0, texture: 0 });
                    if (t.kind === 'prop')      nui('setProp',      { propId: t.ref, drawable: -1, texture: 0 });
                }
                renderToggleRow();
            };
            row.appendChild(btn);
        });
    }

    /* ============================================================
       Camera mouse drag → fetches
       ============================================================ */
    let dragLeft  = false;
    let dragRight = false;
    let lastY     = 0;

    function isSkinOpen() {
        const r = document.getElementById('screen-skin');
        return r && r.classList.contains('is-active');
    }

    window.addEventListener('mousedown', (e) => {
        if (!isSkinOpen()) return;
        if (e.target.closest('.skin-panel, .skin-hint')) return;
        if (e.button === 0) dragLeft = true;
        if (e.button === 2) { dragRight = true; lastY = e.clientY; }
    });
    window.addEventListener('mouseup', (e) => {
        if (e.button === 0) dragLeft = false;
        if (e.button === 2) dragRight = false;
    });
    window.addEventListener('mousemove', (e) => {
        if (!isSkinOpen()) return;
        if (dragLeft && Math.abs(e.movementX) >= 2) {
            nui('cameraOrbit', { direction: e.movementX > 0 ? 'right' : 'left' });
        }
        if (dragRight) {
            const dy = e.clientY - lastY;
            if (Math.abs(dy) >= 4) {
                nui('cameraVertical', { direction: dy < 0 ? 'up' : 'down' });
                lastY = e.clientY;
            }
        }
    });
    window.addEventListener('wheel', (e) => {
        if (!isSkinOpen()) return;
        if (e.target.closest('.skin-panel')) return;  // allow scroll inside panel
        nui('cameraZoom', { direction: e.deltaY > 0 ? 1 : -1 });
    }, { passive: true });
    window.addEventListener('contextmenu', (e) => { if (isSkinOpen()) e.preventDefault(); });

    /* ============================================================
       Hook into NUI message router
       ============================================================ */
```

- [ ] **Step 2: Extend the existing `window.addEventListener('message', ...)` switch with skin actions**

W obecnym `switch (d.action)` (gdzie są case'y `ShowRoleSelect`, `ShowIdentityCreate` itd.) dodaj:

```javascript
case 'ShowSkinCreator':
    if (d.state) showSkinCreator(d.payload || {});
    else hideSkinCreator();
    break;

case 'HideSkinCreator':
    hideSkinCreator();
    break;

case 'SkinSaveResult':
    if (!d.ok) {
        showError(d.message || 'Błąd zapisu skina.');
    }
    break;
```

- [ ] **Step 3: Remove ESC handler — make it no-op**

W app.js znajdź:
```javascript
window.addEventListener('keyup', (e) => {
    if (!isSkinOpen()) return;
    if (e.key === 'Escape') window.showSaveDialog();
});
```

Zastąp na:
```javascript
// ESC: no-op podczas kreatora — gracz musi kliknąć "Zatwierdź postać".
window.addEventListener('keydown', (e) => {
    if (isSkinOpen() && e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
    }
});
```

(Stary handler `keyup` z `showSaveDialog` jest też do usunięcia w starym `#skin-root`. Ten z Task 8 już nie istnieje w HTML.)

- [ ] **Step 4: Smoke test — full flow**

Restart serwera, dołącz, stwórz nową postać:
- Role select działa → identity → charcustom → DALEJ.
- Skin creator otwiera się, panel po lewej, kategorie listowane.
- Klik "Twarz bazowa" → expand. Klik strzałek → ped zmienia twarz na żywo.
- Klik "WYGLĄD POSTACI / UBIÓR" → przełączenie tabów.
- Klik "Włosy — kolor" → grid kolorów. Klik swatch → włosy zmieniają kolor.
- LMB drag → ped się obraca. RMB drag → kamera góra/dół. Scroll → zoom.
- ESC → nic się nie dzieje (no-op).
- Klik "ZATWIERDŹ POSTAĆ" → spawn select pojawia się.

W konsoli klienta (F8): `[lotus-skin NUI] msg: ShowSkinCreator`. W konsoli serwera: `[lotus-skin] saveRole/saveIdentity` (z poprzednich kroków flow), oraz nowy `[lotus-skin] skinFinalized` po Task 11.

- [ ] **Step 5: Commit**

```bash
git add lotus-skin/html/app.js
git commit -m "feat(lotus-skin): JS UI logic for skin creator panel"
```

---

## Task 11: Server `skinFinalized` event + audit logger

**Files:**
- Modify: `lotus-skin/server/main.lua`

- [ ] **Step 1: Add the event handler**

Doklej do `lotus-skin/server/main.lua` (najlepiej po istniejących callbackach, przed komentarzem o `QBCore:Server:OnPlayerLoaded`):

```lua
-- =====================================================================
-- Skin finalized — gracz kliknął "Zatwierdź postać" w kreatorze.
-- Ustawia marker `skin_finalized_at` żeby przy reconnect nie odpalić
-- skin step ponownie. Audyt przez lib.logger.
-- =====================================================================
RegisterNetEvent('lotusrp:server:skinFinalized', function()
    local src = source
    if not checkCooldown(src, 'skinFinalize', 1000) then return end

    local player = getPlayer(src)
    if not player then return end

    local cid = player.PlayerData.citizenid
    local now = os.time()

    MySQL.update.await(
        'UPDATE players SET skin_finalized_at = ? WHERE citizenid = ?',
        { now, cid }
    )

    lib.logger(src, 'lotusrp_skin_finalized', 'skin creator completed', 'cid:' .. cid)
    print(('[lotus-skin] skinFinalized src=%s cid=%s'):format(src, cid))
end)
```

- [ ] **Step 2: Smoke test — flow ends with skin_finalized_at set**

Po pełnym flow (utwórz postać, kliknij "Zatwierdź postać"):

```sql
SELECT citizenid, charinfo->>'$.firstname', skin_finalized_at FROM players WHERE citizenid = 'TWÓJ_CID';
```

`skin_finalized_at` powinien mieć Unix timestamp ~teraz. Konsola serwera: `[lotus-skin] skinFinalized src=... cid=...`.

- [ ] **Step 3: Smoke test — disconnect-resume**

1. Zacznij flow nowej postaci, dojdź do skin creatora ale go nie zapisz — disconnect (F8: `disconnect`).
2. Reconnect.
3. Charselect → "Przejdź dalej" na slot z imieniem.
4. Konsola: `[lotusrp_charselect:server] Existing character needs skin flow`.
5. Skin creator powinien się otworzyć od razu (skipping role/identity/charcustom).
6. Zapisz — flow kończy spawn select.

- [ ] **Step 4: Commit**

```bash
git add lotus-skin/server/main.lua
git commit -m "feat(lotus-skin): server skinFinalized event + audit"
```

---

## Task 12: Locale keys for skin creator

**Files:**
- Modify: `lotus-skin/locales/pl.json`
- Modify: `lotus-skin/locales/en.json`

- [ ] **Step 1: Add skin keys to pl.json**

Doklej do `pl.json` (przed zamykającym `}`, dopilnuj przecinka po poprzednim bloku):

```json
,
    "skin": {
        "title":          "Tworzenie postaci",
        "save":           "ZATWIERDŹ POSTAĆ",
        "tab_appearance": "WYGLĄD POSTACI",
        "tab_clothing":   "UBIÓR",
        "no_illenium":    "Brak illenium-appearance — skontaktuj się z adminem.",
        "save_failed":    "Zapis nie powiódł się. Spróbuj ponownie.",
        "saved_ok":       "Postać zapisana pomyślnie."
    }
```

- [ ] **Step 2: Add same keys to en.json**

```json
,
    "skin": {
        "title":          "Character creation",
        "save":           "CONFIRM CHARACTER",
        "tab_appearance": "APPEARANCE",
        "tab_clothing":   "CLOTHING",
        "no_illenium":    "illenium-appearance not found — contact admin.",
        "save_failed":    "Save failed. Try again.",
        "saved_ok":       "Character saved successfully."
    }
```

- [ ] **Step 3: Verify JSON parses**

```bash
node -e "JSON.parse(require('fs').readFileSync('lotus-skin/locales/pl.json', 'utf8')); JSON.parse(require('fs').readFileSync('lotus-skin/locales/en.json', 'utf8')); console.log('JSON OK');"
```

Oczekiwane: `JSON OK`.

- [ ] **Step 4: Commit**

```bash
git add lotus-skin/locales/pl.json lotus-skin/locales/en.json
git commit -m "feat(lotus-skin): locale keys for skin creator UI"
```

---

## Task 13: Setup README — icon pack instructions

**Files:**
- Create: `lotus-skin/README.md`

- [ ] **Step 1: Create README**

```markdown
# lotus-skin

LotusRP skin & identity system. Builds the post-charselect onboarding
flow (role select → identity → character customization → skin creator → spawn select).

## Dependencies

- qbx_core (>= 1.23.0)
- ox_lib (>= 3.20.0)
- oxmysql
- ox_inventory
- **illenium-appearance** (runtime — skin creator hard-requires it)

## First-time setup — icon pack

The skin creator UI uses thumbnails for vanilla GTA V clothing/face/hair
variants. These come from `illenium-appearance`'s shipped icon pack
(MIT licensed). Copy them into our `html/img/` once after install:

```bash
# From your server's resources directory:
cp -r [free_resources]/illenium-appearance/web/assets/clothes-icons   lotus-skin/html/img/clothing
cp -r [free_resources]/illenium-appearance/web/assets/hair-icons      lotus-skin/html/img/hair
cp -r [free_resources]/illenium-appearance/web/assets/eyebrows-icons  lotus-skin/html/img/eyebrows
cp -r [free_resources]/illenium-appearance/web/assets/beard-icons     lotus-skin/html/img/beard
cp -r [free_resources]/illenium-appearance/web/assets/face-icons      lotus-skin/html/img/face
```

For **custom mod-clothing** thumbnails (not vanilla): planned for v2.
Will use a separate photo-tool resource (`lotus-skin-photos`) that
spawns a hidden ped, iterates all variants, and screenshots each via
NUI canvas with chroma-keyed transparent background. Until then, custom
mod variants show a numeric tile (`Wariant 42`) and rely on live preview
on the player ped.

## Database

Migrations run automatically on resource start (`onResourceStart` in
`server/main.lua` uses `INFORMATION_SCHEMA` to safely add columns):

- `players.tattoos` (LONGTEXT)
- `players.role` + `players.role_set_at` + `players.role_locked`
- `players.skin_finalized_at` (UNIX timestamp marker)
- `wardrobe.citizenid`

## Architecture

See `docs/superpowers/specs/2026-04-29-skin-creator-design.md`.
```

- [ ] **Step 2: Commit**

```bash
git add lotus-skin/README.md
git commit -m "docs(lotus-skin): setup README with icon pack instructions"
```

---

## Task 14: Manual QA checklist

**Files:**
- Create: `docs/superpowers/qa/2026-04-29-skin-creator-qa-checklist.md`

- [ ] **Step 1: Create QA checklist**

```markdown
# Skin Creator — Manual QA Checklist

**Spec:** `docs/superpowers/specs/2026-04-29-skin-creator-design.md`
**Date:** 2026-04-29

Run each scenario fresh (clean character, deleted from DB if needed).
Mark ✅ pass / ❌ fail / ⚠️ partial.

## Scenario 1 — Happy path: full flow new male character
- [ ] Splash → intro cutscene → charselect (0 chars) → "Stwórz nową"
- [ ] Role select pojawia się, klik "PRZESTĘPCA" → "WYBIERZ ŚCIEŻKĘ"
- [ ] Identity form: imię, nazwisko, data, płeć M → DALEJ
- [ ] Charcustom: wzrost 175, waga 70 → DALEJ
- [ ] Skin creator otwiera się — panel po lewej, ped widoczny po prawej
- [ ] Tab "WYGLĄD POSTACI" aktywny domyślnie
- [ ] Klik "Twarz bazowa" → akordeon expand, ←/→ przewija 21 wariantów
- [ ] Strzałka prawa: ped zmienia twarz na żywo
- [ ] Klik "Włosy — fryzura" → ped zmienia fryzurę
- [ ] Klik "Włosy — kolor podst." → grid 64 kolorów, klik swatch → włosy zmieniają kolor
- [ ] Klik tab "UBIÓR" → lista ubrań
- [ ] "T-shirt" → strzałki przełączają komponenty
- [ ] Toggle row: klik 🪖 → czapka znika z peda. Drugi klik → wraca.
- [ ] LMB drag → ped się obraca
- [ ] RMB drag góra/dół → kamera idzie wyżej/niżej
- [ ] Scroll w górę → zoom in. Scroll w dół → zoom out.
- [ ] ESC → nic się nie dzieje
- [ ] Klik "ZATWIERDŹ POSTAĆ" → panel znika, spawn select pojawia się
- [ ] Wybierz lokalizację, klik "WEJDŹ DO GRY" → ped spawna na świecie z innymi graczami (bucket=0)

## Scenario 2 — Female character, gender-conditional categories
- [ ] Identity form: płeć K → kontynuuj
- [ ] Skin creator → tab WYGLĄD POSTACI
- [ ] Kategorie "Zarost" i "Zarost — kolor" **NIE** widoczne (M only)
- [ ] Kategorie "Makijaż", "Róż", "Szminka" widoczne (K only)
- [ ] Ped używa modelu `mp_f_freemode_01`

## Scenario 3 — Disconnect mid-creator
- [ ] Stwórz nową postać, dojdź do skin creatora
- [ ] W trakcie kreatora: F8 → `disconnect`
- [ ] Reconnect → charselect → slot z imieniem widoczny
- [ ] Klik "Przejdź dalej" → konsola: `[lotusrp_charselect:server] Existing character needs skin flow: XXX`
- [ ] Skin creator otwiera się BEZ przechodzenia przez role/identity/charcustom
- [ ] Po zapisie — spawn select → wszystko OK

## Scenario 4 — illenium-appearance not started
- [ ] `stop illenium-appearance`
- [ ] Próba otwarcia kreatora (przez identity flow lub /lotus_skin_test_open)
- [ ] Notify w prawym górnym rogu: "Brak illenium-appearance"
- [ ] Kreator NIE otwiera się
- [ ] `start illenium-appearance` → ponowna próba → otwiera się

## Scenario 5 — Routing bucket isolation
- [ ] Mając 2 testowych graczy: oboje rozpoczynają tworzenie postaci
- [ ] W trakcie skin creatora gracz A nie widzi peda gracza B na podglądzie
- [ ] Po obu zatwierdzeniach + spawn select → obaj widzą się w świecie

## Scenario 6 — Save failure (DB unreachable simulation)
- [ ] Symuluj DB error: `stop oxmysql` w trakcie save
- [ ] Klik "Zatwierdź postać"
- [ ] Toast w NUI: "Błąd zapisu skina"
- [ ] Save button znów aktywny — można ponowić po `start oxmysql`

## Scenario 7 — MaxCharacters cap
- [ ] Mając 2 postaci na koncie, klik "Stwórz nową"
- [ ] Notify: "Osiągnięto limit postaci (2)"
- [ ] Lista nie zmienia się

## Scenario 8 — ESC + spam protection
- [ ] W trakcie kreatora: spam ESC ~20× → nic się nie dzieje
- [ ] Spam strzałek na "Twarz bazowa" 30×/s → server rate-limit, brak crash, ped synchronicznie aktualizowany ostatnim wariantem

## Scenario 9 — Console logs verification
- [ ] Server console pokazuje: `Created new slot ...`, `New character needs identity flow`, `Login OK`, `lotusrp_skin_role_selected`, `lotusrp_skin_identity_created`, `skinFinalized`, `lotusrp_charselect_identity_complete`
- [ ] F8 NUI dev tools: `[lotus-skin NUI] msg: ShowSkinCreator`, `[lotus-skin NUI] msg: HideSkinCreator`
- [ ] Brak SCRIPT ERRORów w F8 ani w konsoli serwera
```

- [ ] **Step 2: Commit**

```bash
git add docs/superpowers/qa/2026-04-29-skin-creator-qa-checklist.md
git commit -m "qa(lotus-skin): manual test checklist for skin creator v1"
```

---

## Self-review checklist (executor: zignoruj, to dla mnie)

**Spec coverage:**
- ✅ §1 scope/in-out — Tasks 4 (categories), 6 (skin), 7 (refactor) cover the in-scope features.
- ✅ §2 architecture — Tasks 5 (camera), 6 (skin proxy), 11 (server), 3 (charselect detection).
- ✅ §3 categories+illenium API — Tasks 4 (data), 6 (proxy), 10 (UI).
- ✅ §4 layout — Tasks 8 (HTML), 9 (CSS).
- ✅ §5 data flow / message contracts — Tasks 6 (Lua callbacks), 10 (NUI dispatch).
- ✅ §6 save/cancel/disconnect — Tasks 6 (saveSkin), 11 (server marker), 3+6 (resume flow).
- ✅ §7 DB schema — Task 2 (migration).
- ✅ §8 routing bucket — żaden task nie zmienia, bo już działa (zostaje as-is).
- ✅ §9 file structure — Tasks 1 (fxmanifest), 4/5/6 (new files), 7 (refactored), 13 (icon pack).
- ✅ §10 risks — flagged inline (illenium API surface — Task 6 step 1 comment, Task 13 README).

**Placeholder scan:**
- Każdy step zawiera konkretny kod albo konkretną komendę.
- Brak "TBD", "implement later", "similar to Task N" bez powtórzonego kodu.

**Type consistency:**
- `setComponent` payload `{ slot, drawable, texture }` — used identically in skin.lua (Task 6) and app.js (Task 10).
- `setProp` payload `{ propId, drawable, texture }` — same.
- `LotusSkinCamera` exposed module — referenced consistently in Task 5 (definition) and Task 6 (consumer).
- `LotusSkinCategories` global — defined in Task 4, but app.js uses its own `SKIN_CATEGORIES` mirror (Task 10) — flagged as DRY-debt comment in Task 10 step 1.
- `lotusrp:client:resumeSkinFlow` — defined in Task 3 (server side), handled in Task 6 (client side). ✓
