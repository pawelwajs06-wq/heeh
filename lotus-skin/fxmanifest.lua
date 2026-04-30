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
