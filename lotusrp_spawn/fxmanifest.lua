fx_version 'cerulean'
game 'gta5'

author 'LotusRP'
description 'LotusRP Spawn Controller - cinematic camera & player freeze'
version '2.0.0'

dependencies {
    'lotusrp_shared',
    'lotusrp_splash'
}

client_scripts {
    'config.lua',
    'client.lua'
}

server_scripts {
    'config.lua',
    'server.lua'
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/tv.html'
}
