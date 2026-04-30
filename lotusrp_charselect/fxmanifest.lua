fx_version 'cerulean'
game 'gta5'

lua54                     'yes'
use_experimental_fxv2_oal 'yes'

author      'LotusRP'
description 'LotusRP Character Select - own multichar replacement with 3D preview'
version     '2.0.0'

dependencies {
    'lotusrp_shared',
    'lotusrp_splash',
    'lotusrp_intro',
    'qbx_core',
    'oxmysql',
    'ox_lib',
}

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua',
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/assets/logo.svg',
    'html/assets/logo.png',
}
