fx_version 'cerulean'
game 'gta5'

author 'LotusRP'
description 'LotusRP Intro - 5s drone cutscene before charselect'
version '1.0.0'

dependencies {
    'lotusrp_shared',
    'lotusrp_splash',
    'qbx_core',
    'oxmysql',
    'ox_lib',
}

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/scene.lua',
    'client/camera.lua',
    'client/appearance.lua',
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua',
}
