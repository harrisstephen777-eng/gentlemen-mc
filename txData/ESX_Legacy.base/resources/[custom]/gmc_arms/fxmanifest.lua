fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_arms'
author 'Gentlemen-MC'
description 'Ammu-Nation: the full catalog (pistols to rifles, ammo, armor), controller menus'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { 'server.lua' }

dependencies { 'ox_lib', 'ox_inventory', 'gmc_basics' }
