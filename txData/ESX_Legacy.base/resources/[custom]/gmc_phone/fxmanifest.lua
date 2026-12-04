fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_phone'
author 'Gentlemen-MC'
description 'Controller phone: slides up on the right, app grid (Cab, Maps, Bank, Calendar). No mouse, no NUI.'
version '1.0.0'

shared_script '@ox_lib/init.lua'
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_script 'server.lua'
dependencies { 'ox_lib', 'gmc_basics' }
