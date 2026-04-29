/* =====================================================================
 * lotus-skin / html/app.js
 *
 * Bridges the 4-screen onboarding flow + skin/tattoo menu with the Lua
 * RegisterNUICallback handlers in client/main.lua. Wires the global
 * onclick handlers referenced inline in index.html.
 *
 * NUI message contract (Lua → NUI):
 *   ShowRoleSelect       { state: bool }
 *   ShowIdentityCreate   { state: bool }
 *   ShowCharacterCustom  { state: bool }
 *   ShowSpawnSelect      { state: bool, locations: [{id,label,description,icon}] }
 *   ShowSkinCreator      { state: bool, payload: { gender, currentState, palettes } }
 *   HideSkinCreator      {}
 *   SkinSaveResult       { ok: bool, message? }
 *
 * NUI callbacks (NUI → Lua):
 *   SelectRole               { role }
 *   SaveIdentity             { firstname, lastname, dob, gender, height, weight }
 *   ConfirmCharacterCustom   {}
 *   SelectSpawn              { locationId }
 *   saveSkin                 {}
 *   setHeadShape             { shape }
 *   setHeadOverlay           { type, style?, color? }
 *   setHair                  { style?, color?, highlight? }
 *   setFaceFeature           { index, value }
 *   setComponent             { slot, drawable, texture }
 *   setProp                  { propId, drawable, texture }
 *   setEyeColor              { color }
 *   cameraOrbit              { direction: 'left'|'right' }
 *   cameraVertical           { direction: 'up'|'down' }
 *   cameraZoom               { direction: number }
 * ===================================================================== */

(function () {
    'use strict';

    // ----- NUI helper -------------------------------------------------
    const RES = (window.GetParentResourceName && window.GetParentResourceName()) || 'lotus-skin';
    const isInGame = location.protocol !== 'file:';

    function nui(action, payload) {
        if (!isInGame) return Promise.resolve({});
        return fetch(`https://${RES}/${action}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(payload || {}),
        }).then(r => r.json()).catch(() => ({}));
    }

    // ----- Screen visibility ------------------------------------------
    function show(id) {
        const el = document.getElementById(id);
        if (el) el.classList.add('is-active');
    }
    function hide(id) {
        const el = document.getElementById(id);
        if (el) el.classList.remove('is-active');
    }
    function hideAllScreens() {
        document.querySelectorAll('.ls-screen').forEach(s => s.classList.remove('is-active'));
    }

    // ----- Role select ------------------------------------------------
    let selectedRole = null;

    window.selectRole = function (el) {
        document.querySelectorAll('.role-card').forEach(c => c.classList.remove('is-selected'));
        el.classList.add('is-selected');
        selectedRole = el.dataset.role;
        const btn = document.getElementById('role-btn');
        if (btn) btn.disabled = false;
    };

    window.confirmRole = async function () {
        if (!selectedRole) return;
        const res = await nui('SelectRole', { role: selectedRole });
        // Lua sends ShowIdentityCreate on success — nothing to do here on fail.
        if (!res || !res.ok) {
            // simple visual feedback
            const btn = document.getElementById('role-btn');
            if (btn) {
                btn.disabled = true;
                setTimeout(() => { btn.disabled = false; }, 1500);
            }
        }
    };

    // ----- Identity ---------------------------------------------------
    let selectedGender = 0;
    const identityState = {
        firstname: '',
        lastname:  '',
        dob:       '',
        gender:    0,
        height:    175,
        weight:    70,
    };

    window.pickGender = function (g, el) {
        selectedGender = g | 0;
        identityState.gender = selectedGender;
        document.querySelectorAll('.gender-opt').forEach(c => {
            c.classList.remove('active');
            const dot = c.querySelector('.gender-dot');
            if (dot) dot.classList.remove('active');
        });
        el.classList.add('active');
        const dot = el.querySelector('.gender-dot');
        if (dot) dot.classList.add('active');
    };

    window.confirmIdentity = async function () {
        const fn  = (document.getElementById('inp-firstname').value || '').trim();
        const ln  = (document.getElementById('inp-lastname').value  || '').trim();
        const dob = (document.getElementById('inp-dob').value       || '').trim();

        // Mirror server-side validation (lotus-skin/server/main.lua:188-190)
        if (fn.length < 2 || fn.length > 32) return shake('inp-firstname');
        if (ln.length < 2 || ln.length > 32) return shake('inp-lastname');
        if (!/^\d{2}\/\d{2}\/\d{4}$/.test(dob)) return shake('inp-dob');

        identityState.firstname = fn;
        identityState.lastname  = ln;
        identityState.dob       = dob;

        const res = await nui('SaveIdentity', {
            firstname: fn,
            lastname:  ln,
            dob,
            gender: selectedGender,
            height: identityState.height,
            weight: identityState.weight,
        });
        if (!res || !res.ok) shake('screen-identity');
    };

    // ----- Char custom (height / weight) -----------------------------
    function bindSlider(id, valId) {
        const el = document.getElementById(id);
        const v  = document.getElementById(valId);
        if (!el || !v) return;
        const sync = () => { v.textContent = el.value; };
        el.addEventListener('input', sync);
        sync();
    }

    window.confirmCharCustom = async function () {
        const h = parseInt(document.getElementById('sl-height').value, 10) || 175;
        const w = parseInt(document.getElementById('sl-weight').value, 10) || 70;
        identityState.height = h;
        identityState.weight = w;

        // Re-save identity with the real height/weight (server clamps).
        await nui('SaveIdentity', {
            firstname: identityState.firstname,
            lastname:  identityState.lastname,
            dob:       identityState.dob,
            gender:    identityState.gender,
            height:    h,
            weight:    w,
        });

        // Lua opens the skin menu in the same handler — fire-and-forget OK.
        await nui('ConfirmCharacterCustom', {});
    };

    // ----- Spawn select ----------------------------------------------
    let selectedSpawn = null;

    function renderSpawnList(locations) {
        const list = document.getElementById('spawn-list');
        if (!list) return;
        list.innerHTML = '';
        selectedSpawn = null;
        const btn = document.getElementById('spawn-btn');
        if (btn) btn.disabled = true;

        (locations || []).forEach(loc => {
            const card = document.createElement('div');
            card.className = 'spawn-card';
            card.dataset.id = loc.id;
            const title = document.createElement('div');
            title.className = 'spawn-card__title';
            title.textContent = loc.label || loc.id;
            const desc = document.createElement('div');
            desc.className = 'spawn-card__desc';
            desc.textContent = loc.description || '';
            const body = document.createElement('div');
            body.appendChild(title);
            body.appendChild(desc);
            card.appendChild(body);
            card.addEventListener('click', () => {
                document.querySelectorAll('.spawn-card').forEach(c => c.classList.remove('is-selected'));
                card.classList.add('is-selected');
                selectedSpawn = loc.id;
                if (btn) btn.disabled = false;
            });
            list.appendChild(card);
        });
    }

    window.confirmSpawn = async function () {
        if (!selectedSpawn) return;
        const btn = document.getElementById('spawn-btn');
        if (btn) btn.disabled = true;
        await nui('SelectSpawn', { locationId: selectedSpawn });
    };

    window.goBack = function (targetId) {
        hideAllScreens();
        show(targetId);
    };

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
            { id: 'makeup',        label: 'Makijaż',                icon: '💄', uxType: 'arrows_opacity_color', overlay: 'makeUp',   palette: 'makeup', genderOnly: 'female' },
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

    // illenium FACE_FEATURES names — order MUST match illenium-appearance/game/constants.lua
    // and skin.lua's FACE_FEATURE_NAMES table. Used by buildSlider to look up the
    // current value from the dict illenium returns.
    const FACE_FEATURE_NAMES = [
        'noseWidth',
        'nosePeakHigh',
        'nosePeakSize',
        'noseBoneHigh',
        'nosePeakLowering',
        'noseBoneTwist',
        'eyeBrownHigh',
        'eyeBrownForward',
        'cheeksBoneHigh',
        'cheeksBoneWidth',
        'cheeksWidth',
        'eyesOpening',
        'lipsThickness',
        'jawBoneWidth',
        'jawBoneBackSize',
        'chinBoneLowering',
        'chinBoneLenght',  // typo preserved — that's how illenium spells it
        'chinBoneSize',
        'chinHole',
        'neckThickness',
    ];

    function buildSlider(idx) {
        const wrap = document.createElement('div');
        wrap.className = 'skin-slider-row';
        const featName = FACE_FEATURE_NAMES[idx];
        const features = skinState.currentState.faceFeatures || {};
        const cur = (featName && typeof features[featName] === 'number') ? features[featName] : 0;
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
            const v = parseFloat(input.value);
            valEl.textContent = v.toFixed(2);
            if (featName) {
                skinState.currentState.faceFeatures = features;
                features[featName] = v;
            }
            if (timer) clearTimeout(timer);
            timer = setTimeout(() => nui('setFaceFeature', { index: idx, value: v }), 100);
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
        if (cat.kind === 'component') {
            const comps = s.components || [];
            for (let i = 0; i < comps.length; i++) {
                if (comps[i].component_id === cat.slot) return comps[i].drawable ?? 0;
            }
            return 0;
        }
        if (cat.kind === 'prop') {
            const props = s.props || [];
            for (let i = 0; i < props.length; i++) {
                if (props[i].prop_id === cat.slot) return props[i].drawable ?? -1;
            }
            return -1;
        }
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
        else if (cat.kind === 'component') {
            s.components = s.components || [];
            let found = false;
            for (let i = 0; i < s.components.length; i++) {
                if (s.components[i].component_id === cat.slot) {
                    s.components[i].drawable = val;
                    found = true;
                    break;
                }
            }
            if (!found) s.components.push({ component_id: cat.slot, drawable: val, texture: 0 });
        }
        else if (cat.kind === 'prop') {
            s.props = s.props || [];
            let found = false;
            for (let i = 0; i < s.props.length; i++) {
                if (s.props[i].prop_id === cat.slot) {
                    s.props[i].drawable = val;
                    found = true;
                    break;
                }
            }
            if (!found) s.props.push({ prop_id: cat.slot, drawable: val, texture: 0 });
        }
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
                const s = skinState.currentState;
                if (cat.eyeColor) {
                    s.eyeColor = i;
                    nui('setEyeColor', { color: i });
                } else if (cat.overlayColor) {
                    // illenium expects 'makeUp' (camelCase). headOverlays may not exist yet.
                    s.headOverlays = s.headOverlays || {};
                    s.headOverlays[cat.overlayColor] = s.headOverlays[cat.overlayColor] || { style: 0, opacity: 0, color: 0 };
                    s.headOverlays[cat.overlayColor].color = i;
                    nui('setHeadOverlay', { type: cat.overlayColor, color: i });
                } else if (cat.hairField) {
                    s.hair = s.hair || { style: 0, color: 0, highlight: 0, texture: 0 };
                    s.hair[cat.hairField] = i;
                    nui('setHair', { [cat.hairField]: i });
                }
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
                    let cur = (t.kind === 'component') ? 0 : -1;
                    const arr = (t.kind === 'component')
                        ? (skinState.currentState.components || [])
                        : (skinState.currentState.props || []);
                    const idField = (t.kind === 'component') ? 'component_id' : 'prop_id';
                    for (let i = 0; i < arr.length; i++) {
                        if (arr[i][idField] === t.ref) { cur = arr[i].drawable ?? cur; break; }
                    }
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

    // ESC: no-op podczas kreatora — gracz musi kliknąć "Zatwierdź postać".
    window.addEventListener('keydown', (e) => {
        if (isSkinOpen() && e.key === 'Escape') {
            e.preventDefault();
            e.stopPropagation();
        }
    });

    function showError(msg) {
        console.error('[lotus-skin]', msg);
    }

    // ----- NUI message router -----------------------------------------
    window.addEventListener('message', (e) => {
        const d = e.data;
        if (!d || typeof d !== 'object' || typeof d.action !== 'string') return;
        // Visible in NUI dev console (F8 → resmon → "Toggle developer tools").
        console.log('[lotus-skin NUI] msg:', d.action, d);

        switch (d.action) {
            case 'ShowRoleSelect':
                if (d.state) { hideAllScreens(); show('screen-role'); }
                else hide('screen-role');
                break;

            case 'ShowIdentityCreate':
                if (d.state) { hideAllScreens(); show('screen-identity'); }
                else hide('screen-identity');
                break;

            case 'ShowCharacterCustom':
                if (d.state) { hideAllScreens(); show('screen-charcustom'); }
                else hide('screen-charcustom');
                break;

            case 'ShowSpawnSelect':
                if (d.state) {
                    hideAllScreens();
                    renderSpawnList(d.locations);
                    show('screen-spawn');
                } else {
                    hide('screen-spawn');
                }
                break;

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

            default:
                /* silently ignore unknown messages */
                break;
        }
    });

    // ----- UI initialisation ------------------------------------------
    bindSlider('sl-height', 'height-val');
    bindSlider('sl-weight', 'weight-val');

    // ----- Visual shake feedback (invalid input) ----------------------
    function shake(id) {
        const el = document.getElementById(id);
        if (!el) return;
        el.style.transition = 'transform 0.08s';
        el.style.transform = 'translateX(-6px)';
        setTimeout(() => { el.style.transform = 'translateX(6px)'; }, 80);
        setTimeout(() => { el.style.transform = 'translateX(0)'; }, 160);
    }

    // ----- Standalone preview (open html/index.html locally) ----------
    if (!isInGame) {
        window.addEventListener('load', () => {
            // Default: show role select so the page is testable in a browser.
            show('screen-role');
        });
    }
})();
