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
