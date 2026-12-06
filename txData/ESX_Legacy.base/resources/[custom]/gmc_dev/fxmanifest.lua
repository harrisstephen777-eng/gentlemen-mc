fx_version 'cerulean'
game 'gta5'
lua54 'yes'
description 'Gentlemen-MC developer tools (console only): look at a spot with a scripted camera, find walls/doors'
shared_script '@ox_lib/init.lua'
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_script 'server.lua'
