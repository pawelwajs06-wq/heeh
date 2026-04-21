fx_version 'cerulean'
game 'gta5'

author 'LotusRP'
description 'LotusRP Loading Screen'
version '2.0.0'

loadscreen 'html/index.html'
loadscreen_cursor_shape 'arrow'
loadscreen_manual_shutdown 'yes'
server_script 'server.lua'
client_script 'client.lua'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/config.js',
    'html/assets/**/*'
}