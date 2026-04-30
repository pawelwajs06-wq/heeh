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
