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
