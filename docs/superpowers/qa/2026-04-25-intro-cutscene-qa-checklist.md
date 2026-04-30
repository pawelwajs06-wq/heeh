# QA Pass: `lotusrp_intro` Cut-scenka

**Data utworzenia:** 2026-04-25
**Branch:** `feature/spawn-animation-rework-2026-04-24`
**Plan:** [`docs/superpowers/plans/2026-04-25-intro-cutscene.md`](../plans/2026-04-25-intro-cutscene.md) Task 18
**Spec:** [`docs/superpowers/specs/2026-04-25-intro-cutscene-design.md`](../specs/2026-04-25-intro-cutscene-design.md) sekcja 11

---

## Pre-flight checks (przed pierwszym scenariuszem)

- [ ] Wszystkie 17 commitów aplikowane na branchu (zobacz `git log --oneline | head -25`)
- [ ] `lotusrp_intro/` w `resources/`, dodane do `server.cfg` (`ensure lotusrp_intro`)
- [ ] Kolejność `ensure` w `server.cfg`: `lotusrp_shared` → `lotusrp_loadingscreen` → `lotusrp_splash` → `lotusrp_intro` → `lotusrp_charselect`
- [ ] `qbx_core` schema sprawdzona — kolumny `players.skin` (JSON) i `players.charinfo` (JSON) istnieją; jeśli nie, `lotusrp_intro/server.lua` query w `lotusrp:intro:fetchCharacters` wymaga adaptacji
- [ ] `Config.Debug = false` w `lotusrp_intro/config.lua` (production state)

---

## Scenariusze testowe (10 z spec sekcja 11)

Wykonaj każdy. Wpisz ✅ PASS / ❌ FAIL z uwagami. Jeśli FAIL — flag dla kolejnej iteracji.

### Test 1 — Pierwsze wejście świeżego konta

**Pre:** Usuń wpis z `players` table w DB dla testowego konta. `DELETE FROM players WHERE license = 'license:abc...'`. Wyloguj-zaloguj.

**Expected:**
- [ ] Loading screen → splash WITAJ NA LOTUSRP (3.2s) → cutscenka 5s
- [ ] Pełna 5s cutscenka, brak skipa (Spacebar nie reaguje)
- [ ] Ped = `mp_m_freemode_01` z default componentami (biała koszulka, jeansy)
- [ ] Charselect mountuje się, pokazuje "STWÓRZ NOWĄ"
- [ ] KVP `lotusrp_intro_seen` po cutscence ustawione na `'1'` (verify in F8: `print(GetResourceKvpString('lotusrp_intro_seen'))`)

**Wynik:** ⏳ NIE WYKONANO

---

### Test 2 — Drugie wejście tego samego konta z 1 postacią

**Pre:** Po Test 1 stwórz postać przez charselect+identity, potwierdź, wejdź do gry. Wyloguj. Zaloguj ponownie.

**Expected:**
- [ ] Pełna 5s cutscenka (lub Spacebar skip dostępny)
- [ ] Ped od początku ma appearance slotu 1 (NIE default freemode)
- [ ] Cop celuje w peda gracza, heli z reflektorem nad sceną
- [ ] Po cutscence charselect z postacią slot 1

**Wynik:** ⏳ NIE WYKONANO

---

### Test 3 — Switch slotów same-gender (M+M lub F+F)

**Pre:** Konto z 2 postaciami tej samej płci.

**Steps:** W charselect: hover slot 1 → hover slot 2 → hover slot 1.

**Expected:**
- [ ] Instant component swap (clothes/face/hair zmieniają się natychmiast)
- [ ] Kamera nie drgnie (orbit cam dalej responsywna na mysz)
- [ ] Brak NUI mask fade (czarny ekran nie pojawia się)
- [ ] `WORLD_HUMAN_SIT_LEDGE` anim kontynuuje się bez przerwy
- [ ] Cop dalej celuje w tego samego peda

**Wynik:** ⏳ NIE WYKONANO

---

### Test 4 — Switch slotów cross-gender M↔F

**Pre:** Konto z 1× M postać + 1× F postać.

**Steps:** W charselect: hover M → hover F → hover M.

**Expected:**
- [ ] 150ms NUI fade czarny przy każdej zmianie (mask div fade-in/out)
- [ ] Pod fade peda się respawnuje (entity handle się zmienia, sprawdź F8: `print(exports.lotusrp_intro:GetPreviewPed())`)
- [ ] Anim siedzenia wraca po respawnie
- [ ] Cop ponownie celuje w nowego peda (`TaskAimGunAtEntity` re-target)
- [ ] Total visual disruption ~150ms, akceptowalne

**Wynik:** ⏳ NIE WYKONANO

---

### Test 5 — Skip podczas cutscenki (drugie+ wejście)

**Pre:** KVP `lotusrp_intro_seen = '1'`. Wyloguj-zaloguj.

**Steps:** W trakcie cutscenki (np. po 2s) naciśnij Spacebar.

**Expected:**
- [ ] 400ms fast fade out
- [ ] Kamera teleportuje na W3 (close-up na pedzie)
- [ ] Fade in
- [ ] `lotusrp:intro:finished` event firuje natychmiast
- [ ] Charselect mountuje się normalnie

**Wynik:** ⏳ NIE WYKONANO

---

### Test 6 — Resource restart w trakcie cutscenki

**Pre:** Aktywna cutscenka (po splashu, przed charselect).

**Steps:** W trakcie cutscenki w server console:
```
restart lotusrp_intro
```

**Expected:**
- [ ] `onResourceStop` triggeruje TeardownScene w F8 logach (jeśli Config.Debug=true)
- [ ] Wszystkie entity (ped/cop/heli) usunięte (sprawdź wzrokowo lub via F8: `print(GetClosestObjectOfType(...))`)
- [ ] Real player widoczny + unfrozen
- [ ] Routing bucket reset NIE następuje (server keeps it dla bezpieczeństwa)
- [ ] Gracz musi się przelogować żeby wrócić do flow

**Wynik:** ⏳ NIE WYKONANO

---

### Test 7 — 200 graczy stress test

⚠️ **Wymaga test environment lub minimum 10 graczy + ekstrapolacja.**

**Steps:** Logowanie zmasowane (10+ graczy w 30s window).

**Expected:**
- [ ] Każdy gracz widzi swoją scenę (peda + cop + heli)
- [ ] Żaden gracz nie widzi peda/cop/heli innego gracza w kadrze (verify: 2 graczy razem, każdy w noclipie obok dźwigu)
- [ ] Server CPU < 50% peak podczas masowego logowania (sprawdź `txAdmin` lub `htop`)
- [ ] Brak desyncu, duplikatów entity, lub crash logów

**Wynik:** ⏳ NIE WYKONANO

---

### Test 8 — DB timeout (sztucznie 4s opóźnienie)

**Pre:** Modyfikuj `lotusrp_intro/server.lua` tymczasowo:
```lua
RegisterNetEvent('lotusrp:intro:fetchCharacters', function()
    Wait(4000)  -- ⚠️ TEST ONLY — usuń po teście
    -- ... reszta funkcji
end)
```

Restart resource. Wyloguj-zaloguj.

**Expected:**
- [ ] Klient czeka max 3s na response (`fetchDeadline = GetGameTimer() + 3000`)
- [ ] Po timeout: `fetchedCharData = false`, fallback do default skin
- [ ] Cutscenka leci normalnie z `mp_m_freemode_01` default
- [ ] Brak crash, gracz dochodzi do charselectu

**Cleanup po teście:** Usuń `Wait(4000)`.

**Wynik:** ⏳ NIE WYKONANO

---

### Test 9 — Heli `polmav` nie załaduje się

**Pre:** Tymczasowo zmień `Config.Helicopter.model = 'invalid_model_hash_xyz'` w `lotusrp_intro/config.lua`. Restart resource.

**Expected:**
- [ ] Cutscenka leci dalej z pedem + cop, **bez heli** (sky empty above scene)
- [ ] Log warning `[lotusrp_intro:scene] spawnHelicopter FAIL: invalid_model_hash_xyz load failed — DEGRADED scene without heli`
- [ ] Ped/cop działają normalnie, kamera kończy na pedzie
- [ ] Charselect mountuje się normalnie

**Cleanup:** Przywróć `Config.Helicopter.model = 'polmav'`.

**Wynik:** ⏳ NIE WYKONANO

---

### Test 10 — Anti-cheat: client wysłał intro:finished przed gate'em

**Pre:** Aktywna cutscenka.

**Steps:** W F8 jako gracz po 200ms od splash:finished:
```lua
TriggerServerEvent('lotusrp:intro:finishedAck', false)
```

**Expected:**
- [ ] Server log: `[lotusrp_intro:server] INVALID(introFinishedAck too early (200ms < 4500))`
- [ ] ACK ignorowany — `state.introFinishedAt` zostaje 0
- [ ] Po prawidłowym ACK po 5s (z normalnego flow): server akceptuje
- [ ] Po 5+ takich invalid eventach w 5s: kick z reason `lotusrp:antiflood — too many invalid events`

**Wynik:** ⏳ NIE WYKONANO

---

## Final summary

**Total scenarios:** 10
**Passed:** _ / 10
**Failed:** _ / 10
**Not tested:** _ / 10

**Blockers found:** _

**Open questions for next iteration:** _

---

## Sign-off

- **QA executor:** _ (Twoje imię)
- **Date:** _
- **Verdict:** ✅ READY TO MERGE / 🔧 NEEDS FIXES (lista poniżej)

**Fixes needed (jeśli FAILe):**
- _
