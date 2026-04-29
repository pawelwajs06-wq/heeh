# Skin Creator — Design Spec

**Status:** draft, pending implementation
**Owner:** Pawel Wajs
**Resource:** `lotus-skin`
**Created:** 2026-04-29
**Sits in flow:** splash → intro → charselect → identity → charcustom → **skin creator** → spawn select

---

## 1. Goals & Scope

### 1.1 Goals

- Wymienić martwe wywołania `TriggerEvent('skinchanger:*', ...)` w `lotus-skin/client/main.lua` na pełen, działający kreator wyglądu zintegrowany z **illenium-appearance**.
- Wizualnie spójny z resztą LotusRP (ta sama paleta czerwieni co charselect, glass-effect, scanlines).
- UX bliski referencji `1.PNG` — panel po lewej, ped na środku/prawej, hint controls po prawej krawędzi, save zielony przycisk na dole panelu.
- Każdy gracz w trakcie tworzenia widzi tylko siebie (routing bucket isolation, zachowane z intro flow).
- Vanilla GTA — pełne pokrycie ikon wariantów. Custom mod-clothing — fallback do tile numerycznego, pełne ikony w v2.

### 1.2 In v1 scope

- 2 taby: **Wygląd postaci**, **Ubiór**.
- Pod **Wygląd**: twarz bazowa, rysy twarzy (5 sub-kategorii), skóra/cera, pieprzyki, zmarszczki, opalenizna, włosy + 2 kolory, brwi + kolor, zarost + kolor (M only), oczy, makijaż/róż/szminka (K only).
- Pod **Ubiór**: maska, czapka, okulary, kolczyki, łańcuchy, t-shirt, marynarka, kamizelka, spodnie, buty, plecak, zegarek, bransoletka.
- Toggle row pod tabami: czapka/okulary/maska/górne/spodnie/buty (hide/show).
- Save flow: tylko "Zatwierdź postać" → zapis do DB przez illenium → przejście do spawn select.
- Disconnect mid-creator → przy reconnect resume od skin step (skip role/identity/charcustom które są w DB).
- Late-edit (po skończeniu kreatora): **out of scope v1**, planowane jako osobny resource (barber/clothing shop w mieście).

### 1.3 Out of v1 scope

- ❌ Tatuaże — osobny shop w mieście, v2.
- ❌ HeadBlend dominance / parent inheritance — illenium dostaje defaultowe 0.5/0.5.
- ❌ Sylwetka / mięśnie (`face_md_weight`, body blemishes).
- ❌ Wardrobe / outfit save — osobny resource, v2.
- ❌ Photo tool dla custom mod-clothing (`lotus-skin-photos`) — v2.
- ❌ Cancel / Pomiń — gracz musi kliknąć "Zatwierdź" żeby kontynuować.
- ❌ Kasowanie ESC handler'a — `Escape` jest no-op podczas kreatora.

---

## 2. Architecture

```
NUI (lotus-skin/html)
├── index.html — ekran #screen-skin
├── style.css  — LotusRP red palette, glass effect
├── app.js     — stan UI, ←/→, kategorie, color grid
└── img/clothing/*.png  ← illenium icon pack (vanilla)
                         ↕ NUI message + fetch callback
Lua client (lotus-skin/client/skin.lua — NEW)
├── OpenSkinCreator(gender)
├── ApplyComponent / ApplyProp / ApplyHeadOverlay / ApplyHair / etc.
├── SaveAndClose() → illenium savePlayerAppearance + spawn select
└── Camera (LMB rotate / RMB up-down / scroll zoom)
                         ↕ exports['illenium-appearance']
illenium-appearance (external)
├── setPedAppearance(ped, data)
├── savePlayerAppearance() → playerskins
├── getPedAppearance(ped)
└── (gender-conditional logic, native calls)
                         ↕ MySQL
playerskins (qbx_core schema, illenium-managed)
└── (citizenid, skin JSON, model, active=1)
```

### 2.1 Separation of concerns

- **NUI** — stan UI, walidacja w przeglądarce, dispatch fetch'ów. Bez wiedzy o GTA natywach.
- **Lua client (`skin.lua`)** — orkiestracja: kamera, routing focus, **proxy do illenium**. Nie woła samodzielnie `SetPedComponentVariation` itd. — wszystko przez `exports['illenium-appearance']`.
- **illenium-appearance** — silnik: GTA natywy, schema `playerskins`, gender-conditional logic.
- **Lua server (`server/main.lua`)** — gate'y (czy gracz w identity flow), audyt logger (`lib.logger`), bucket reset post-spawn.

### 2.2 Co odpada

- `TriggerEvent('skinchanger:*', ...)` — usuwane całkowicie z `lotus-skin/client/main.lua`, `tattoos.lua`, `wardrobe.lua` (gdzie używane w bieżącym v1 flow).
- Cały blok `OpenSkinMenu` w `client/main.lua` — refaktoryzowany do delegacji do nowego `skin.lua`.

---

## 3. Categories — illenium API mapping

### 3.1 Tab `WYGLĄD POSTACI` (17 kategorii)

| # | Kategoria | UX | illenium data | Płeć |
|---|---|---|---|---|
| 1 | Twarz bazowa | ←/→ + miniatura (0-20) | `headBlend.shapeFirst` | both |
| 2 | Twarz (rysy) | 5 sub-akordeonów × slidery -1.0…+1.0 | `faceFeatures[0..19]` | both |
| 3 | Skóra (cera) | ←/→ + opacity slider | `headOverlays.complexion` | both |
| 4 | Pieprzyki / piegi | ←/→ + opacity | `headOverlays.moleAndFreckles` | both |
| 5 | Zmarszczki | ←/→ + opacity | `headOverlays.ageing` | both |
| 6 | Opalenizna | ←/→ + opacity | `headOverlays.sunDamage` | both |
| 7 | Włosy — fryzura | ←/→ + miniatura | `hair.style` | both |
| 8 | Włosy — kolor podst. | color grid (64) | `hair.color` | both |
| 9 | Włosy — pasemka | color grid | `hair.highlight` | both |
| 10 | Brwi — kształt | ←/→ + opacity | `headOverlays.eyebrows.style/opacity` | both |
| 11 | Brwi — kolor | color grid | `headOverlays.eyebrows.color` | both |
| 12 | Zarost — kształt | ←/→ + opacity | `headOverlays.beard.style/opacity` | M only |
| 13 | Zarost — kolor | color grid | `headOverlays.beard.color` | M only |
| 14 | Oczy — kolor | color grid (32) | `eyeColor` | both |
| 15 | Makijaż | ←/→ + opacity + color | `headOverlays.makeup.*` | K only |
| 16 | Róż | ←/→ + opacity + color | `headOverlays.blush.*` | K only |
| 17 | Szminka | ←/→ + color | `headOverlays.lipstick.*` | K only |

**Sub-kategorie kategorii #2 (rysy twarzy):**

- **Nos** — szerokość, wys. czubka, dł. czubka, wys. mostu, opadanie czubka, skręt (`faceFeatures[0..5]`)
- **Brwi (kształt)** — wysokość, przesunięcie do przodu (`faceFeatures[6..7]`)
- **Policzki** — wys. kości policzkowych, szer. kości, szer. policzków (`faceFeatures[8..10]`)
- **Usta i oczy** — przymrużenie oczu, grubość ust (`faceFeatures[11..12]`)
- **Szczęka i podbródek** — szer. żuchwy, dł. żuchwy, opad podbródka, dł. podbródka, szer. podbródka, dołek, grubość szyi (`faceFeatures[13..19]`)

### 3.2 Tab `UBIÓR` (13 kategorii)

| # | Kategoria | UX | illenium slot |
|---|---|---|---|
| 1 | Maska | ←/→ drawable + ←/→ texture | `components[1]` |
| 2 | Czapka | ←/→ drawable + ←/→ texture | `props[0]` |
| 3 | Okulary | ←/→ drawable + ←/→ texture | `props[1]` |
| 4 | Kolczyki | ←/→ drawable + ←/→ texture | `props[2]` |
| 5 | Łańcuchy | ←/→ drawable + ←/→ texture | `components[7]` |
| 6 | T-shirt | ←/→ drawable + ←/→ texture | `components[8]` |
| 7 | Marynarka | ←/→ drawable + ←/→ texture | `components[11]` |
| 8 | Kamizelka | ←/→ drawable + ←/→ texture | `components[9]` |
| 9 | Spodnie | ←/→ drawable + ←/→ texture | `components[4]` |
| 10 | Buty | ←/→ drawable + ←/→ texture | `components[6]` |
| 11 | Plecak | ←/→ drawable + ←/→ texture | `components[5]` |
| 12 | Zegarek | ←/→ drawable + ←/→ texture | `props[6]` |
| 13 | Bransoletka | ←/→ drawable + ←/→ texture | `props[7]` |

### 3.3 Toggle row (zawsze widoczny pod tabami)

🪖 Czapka · 🕶️ Okulary · 😷 Maska · 👕 Górne · 👖 Spodnie · 👟 Buty.
Klik = zapisuje aktualną wartość → ustawia drawable na 0/-1 (ukryta). Ponowny klik = przywraca poprzednią wartość.

### 3.4 Mapowanie ikon (vanilla z paczki illenium)

- Ubrania/akcesoria: `lotus-skin/html/img/clothing/{gender}_{slot_or_prop}_{drawable}.png`
- Włosy: `hair/{gender}_{style}.png`
- Brwi: `eyebrows/{gender}_{style}.png`
- Zarost: `beard/{style}.png` (M only)
- Twarz bazowa: `face/{gender}_{shape}.png` (21 sztuk per płeć)
- Fallback gdy plik brakuje: tile z numerem (`42`) na czarnym tle z czerwoną obwódką

**Kolory** — pobrane raz przy starcie kreatora przez `GetPedHairRgbColor(i)` itd., wysłane w initial payload do NUI jako tablica RGB. Color grid renderuje je jako swatche 8×8.

---

## 4. UI Layout

Panel skin creatora zajmuje **lewą krawędź ekranu** (440px, 100vh), ped widoczny na środku/prawej, hint controls na prawej krawędzi.

### 4.1 Struktura panelu (top → bottom)

1. **Header** — LotusRP logo, "Tworzenie postaci" subtitle.
2. **Top tabs** — `WYGLĄD POSTACI` | `UBIÓR`. Active = czerwone tło + glow shadow.
3. **Category list** — scrollowalna pionowo, akordeon (single-expanded). Klik kategorii → expand inline.
4. **Active category content** — pojawia się pod nazwą rozwiniętej kategorii w tym samym scroll containerze.
5. **Toggle row** (always-visible, pod scroll area) — 6 ikon hide/show.
6. **Save button** (always-visible, bottom of panel) — zielony "ZATWIERDŹ POSTAĆ".

### 4.2 Komponenty UI

**Slider** (rysy twarzy):
- HTML5 `<input type="range">` styled
- Live preview: `oninput` → debounced 100ms → fetch do Lua

**←/→ + thumbnail** (włosy, ubrania, etc.):
- 2 strzałki + miniatura w środku + counter "5 / 76"
- Klik strzałki = instant fetch (rate limit 250ms server-side per slot)

**Color grid** (kolory włosów/oczu/etc.):
- 8×8 swatchy renderowane z RGB w initial payload
- Aktualnie wybrany ma red ring + ✓
- Klik swatch = instant fetch

**Opacity slider** — dodatkowy bar 0-100% pod thumbnail dla overlays (skóra, pieprzyki, zmarszczki, makijaż).

**Toggle button** (toggle row) — kwadratowy przycisk z ikoną, active (= ukryte) = czerwone tło + przekreślenie.

### 4.3 Hint controls (off-panel, prawa krawędź)

Vertical stack 3 itemów:
- 🖱️ **LPM** — Obracanie postaci
- 🖱️ **PPM** — Wysokość kamery
- 🖲️ **SCROLL** — Przybliżenie

Background: półprzeźroczysty czarny + red border + blur.

### 4.4 Ped preview

Off-panel, niewidzialny div — rendering robi gra (illenium aplikuje zmiany na pedzie na żywo). Mouse events pass-through do gry z wyjątkiem panelu i hintów (NUI focus management).

---

## 5. Data flow & message contracts

### 5.1 NUI → Lua callbacks

| Event | Payload | Akcja |
|---|---|---|
| `setHeadShape` | `{ shape: 0..20 }` | Twarz bazowa |
| `setFaceFeature` | `{ index: 0..19, value: -1.0..1.0 }` | Slider (debounce 100ms NUI-side) |
| `setHeadOverlay` | `{ type, style, opacity?, color? }` | Skóra/brwi/zarost/makijaż/etc. |
| `setHair` | `{ style?, color?, highlight? }` | Włosy |
| `setEyeColor` | `{ color: 0..31 }` | Kolor oczu |
| `setComponent` | `{ slot: 1..11, drawable, texture }` | Ubranie |
| `setProp` | `{ propId: 0..7, drawable, texture }` | Akcesoria |
| `toggleSlot` | `{ slot: 'helmet'\|'glasses'\|'mask'\|'top'\|'pants'\|'shoes' }` | Hide/show |
| `cameraOrbit` | `{ direction: 'left'\|'right' }` | LMB drag |
| `cameraVertical` | `{ direction: 'up'\|'down' }` | RMB drag |
| `cameraZoom` | `{ direction: -1\|+1 }` | Scroll |
| `saveSkin` | `{}` | Zapisz + zamknij + spawn |

Każdy `set*` callback po stronie Lua:
1. Walidacja inputu (typy, zakresy — szczególnie `value ∈ [-1, 1]`).
2. Wywołanie `exports['illenium-appearance']:setPedAppearance(cache.ped, partialUpdate)`.
3. `cb({ ok = true })` zawsze (live preview, nawet jeśli wartość poza zakresem → clamped).

### 5.2 Lua → NUI

| Action | Kiedy | Payload |
|---|---|---|
| `ShowSkinCreator` | start kreatora | `{ gender, currentState, variantCounts, palettes }` |
| `HideSkinCreator` | po save / force-close | `{}` |
| `SkinSaveResult` | po `saveSkin` | `{ ok: bool, message?: string }` |

**Initial payload struktura** (NUI cache'uje):

```jsonc
{
  "gender": "male",
  "currentState": {
    "headShape": 0,
    "faceFeatures": [0, 0, /* ...19 */],
    "skin": { "style": 0, "opacity": 1.0 },
    "hair": { "style": 0, "color": 0, "highlight": 0 },
    "components": { "1": [0, 0], "4": [0, 0] /* ... */ },
    "props": { "0": [-1, 0] /* ... */ }
  },
  "variantCounts": {
    "headShapes": 21,
    "hairStyles": 73,
    "components": { "1": { "drawables": 17, "textures": [3, 4, /* ... */] } /* ... */ },
    "props": { "0": { "drawables": 156, "textures": [/* ... */] } /* ... */ }
  },
  "palettes": {
    "hair":   [[0,0,0], [142,72,52] /* ...64 */],
    "makeup": [[200,15,15] /* ... */],
    "eye":    [[80,140,200] /* ...32 */]
  }
}
```

### 5.3 Throttling

| Akcja | Throttle |
|---|---|
| Face feature slider drag | NUI debounce 100ms (max 10/s) |
| ←/→ click | instant; server rate limit 250ms per slot |
| Color swatch | instant; server rate limit 250ms |
| Camera | instant |

### 5.4 Error handling

- **illenium nie wystartowane** → `GetResourceState('illenium-appearance') ~= 'started'` przy starcie kreatora → toast `[ox_lib:notify] error` + log + nie otwiera UI.
- **Invalid input z NUI** (gracz mógł edytować JS) → server-side clamp + `lib.logger` strike. Bez crash.
- **Save fail** → `SkinSaveResult { ok = false }` → toast w NUI, save button znów aktywny, gracz może ponowić.

---

## 6. Save / Cancel / Disconnect flow

### 6.1 Save (klik "Zatwierdź postać")

1. NUI → `saveSkin`.
2. Lua → `exports['illenium-appearance']:savePlayerAppearance()` (illenium pisze do `playerskins`).
3. Lua → `TriggerServerEvent('lotusrp:server:skinFinalized', citizenid)`.
4. Server → `UPDATE players SET skin_finalized_at = UNIX_TIMESTAMP() WHERE citizenid = ?`.
5. Server → `lib.logger(src, 'lotusrp_skin_finalized', cid)`.
6. Server → `SkinSaveResult { ok = true }` → NUI animacja success → `HideSkinCreator`.
7. Lua → `lib.callback.await('lotusrp:server:getSpawnLocations')` → NUI `ShowSpawnSelect`.

### 6.2 Cancel — nie istnieje w v1

- `Escape` key handler **usunięty** z `app.js`.
- Brak X button w panelu.
- Jedyne wyjście: kliknij "Zatwierdź postać".

### 6.3 Disconnect mid-creator

- Klient się rozłącza → standardowy `playerDropped`.
- Wiersz `players` zostaje (`firstname` ustawione, `skin_finalized_at = NULL`).
- `playerskins` puste (illenium nie zapisał).

Przy reconnect:
- Charselect listing pokazuje slot z `firstname`.
- Klik "Przejdź dalej" → `selectCharacter` → wykrywa `needsSkin = true` → Login + `TriggerClientEvent('lotusrp:client:resumeSkinFlow', src)`.
- lotus-skin handler `resumeSkinFlow` → otwiera od razu skin creator (skip role/identity/charcustom).

---

## 7. DB schema

### 7.1 Brak zmian w `playerskins`

Używamy istniejącej tabeli z qbx_core. illenium do niej zapisuje przez `savePlayerAppearance()`.

### 7.2 Nowa kolumna w `players`

```sql
ALTER TABLE players
    ADD COLUMN IF NOT EXISTS skin_finalized_at INT UNSIGNED NULL DEFAULT NULL;
```

Migracja idzie przez istniejący `ensureColumn()` mechanism w `lotus-skin/server/main.lua` (analogicznie do `role`, `role_set_at`, `tattoos`).

### 7.3 Wykrywanie stanu w `selectCharacter`

```lua
local needsIdentity = not charinfo.firstname or #charinfo.firstname == 0
local needsSkin     = not needsIdentity and (row.skin_finalized_at == nil)
```

3 ścieżki:
1. `needsIdentity` → `lotusrp:client:startIdentityFlow` (full flow od role).
2. `needsSkin` → `lotusrp:client:resumeSkinFlow` (skip do skin step). **NEW event.**
3. neither → normal Login + spawn.

---

## 8. Routing bucket isolation

Już rozwiązane na poziomie intro/charselect. **Bez zmian architektury.** Tylko korekta momentu reset:

| Krok | Bucket | Reset by |
|---|---|---|
| Splash | `offset + src` | — |
| Intro cutscene | `offset + src` | — |
| Charselect (existing char) | `offset + src` → `0` | charselect/server po `Login` |
| Charselect (new char) | `offset + src` (zostaje) | — |
| Identity → charcustom → skin creator | `offset + src` | — |
| Save skin → spawn select | `offset + src` (zostaje) | — |
| Klik "Wejdź do gry" w spawn | → `0` | charselect/server po `identityFlowComplete` |

Zmiana nie jest potrzebna w obecnym kodzie — `lotusrp:server:identityFlowComplete` event odpala się dopiero po `SelectSpawn` (już tak jest w `lotus-skin/client/main.lua`).

---

## 9. File structure

```
lotus-skin/
├── client/
│   ├── main.lua              ← refaktor, OpenSkinMenu deleguje do skin.lua
│   ├── skin.lua              ← NEW, główna logika
│   ├── camera.lua            ← NEW, kamera (LMB/PPM/scroll)
│   ├── tattoos.lua           ← zostaje, niewpięte w v1 flow (czeka v2)
│   ├── tattooList.lua        ← zostaje
│   └── wardrobe.lua          ← zostaje, niewpięte w v1 flow
├── data/
│   └── categories.lua        ← NEW, definicja 2 tabów × kategorie + mapowanie do illenium API
├── html/
│   ├── index.html            ← #screen-skin sekcja zastąpiona nową
│   ├── style.css             ← rozbudowany
│   ├── app.js                ← rozbudowany
│   └── img/
│       ├── clothing/         ← NEW, paczka ikon vanilla z illenium (~5k PNG)
│       ├── hair/             ← NEW
│       ├── eyebrows/         ← NEW
│       ├── beard/            ← NEW
│       └── face/             ← NEW (21 ikon × 2 płcie)
├── server/
│   └── main.lua              ← skin save flow zaktualizowany, nowa migracja
├── locales/
│   ├── pl.json               ← rozszerzony
│   └── en.json
├── shared/init.lua
├── config.lua
└── fxmanifest.lua            ← `'illenium-appearance'` jako optional, files glob `html/img/**/*.png`
```

### 9.1 Setup paczki ikon (jednorazowy, instrukcja w README v1)

1. Pobierz `iLLeniumStudios/illenium-appearance` z github (i tak wymagany na serwerze).
2. Skopiuj `illenium-appearance/web/assets/clothes-icons/` → `lotus-skin/html/img/clothing/`.
3. Analogicznie hair/eyebrows/beard/face.
4. (v2: jeśli serwer ma custom mod-clothing → uruchom `lotus-skin-photos` żeby dorobić icony custom-modów.)

---

## 10. Open risks / questions

- **illenium-appearance API surface** — opieram się na publicznej dokumentacji + qbx_core integration code (`exports['illenium-appearance']:setPedAppearance`). Przy implementacji weryfikujemy faktyczne sygnatury z wersji którą gracz zainstaluje (najnowsza release).
- **Czy `savePlayerAppearance()` istnieje czy nazywa się inaczej** — sprawdzimy w `illenium-appearance/server/main.lua` przy implementacji. Jeśli nie istnieje, zrobimy ręczny INSERT do `playerskins` z appearance JSON.
- **Counter `variantCounts.components[1].textures[d]`** — wymaga iteracji per-drawable po `GetNumberOfPedTextureVariations` natywie. Robimy raz przy starcie kreatora, cache'ujemy w NUI. Może być powolne dla wszystkich slotów (~5-10s preload przy pierwszym otwarciu). W razie problemu — async loading per kategoria zamiast wszystko na start.
- **Custom mod-clothing icony** — fallback do tile numerycznego. Pełne pokrycie w v2 wymaga osobnego resource'a `lotus-skin-photos` (klon `rcore_clothing_for_photos`).

---

## 11. Implementation plan

Patrz osobny plik: `docs/superpowers/plans/2026-04-29-skin-creator-plan.md` (do utworzenia po akceptacji tego speca).
