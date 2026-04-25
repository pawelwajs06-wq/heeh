fx_version 'cerulean'
game 'gta5'

author 'LotusRP'
description 'LotusRP Character Select - own multichar replacement with 3D preview'
version '2.0.0'

dependencies {
    'lotusrp_shared',
    'lotusrp_splash',
    'lotusrp_spawn',
    'qbx_core',
    'oxmysql',
}

client_scripts {
    'config.lua',
    'client.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'config.lua',
    'server.lua',
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/assets/logo.svg',
}
