fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_law'
author 'Gentlemen-MC'
description 'Police & consequences: wanted level, surrender/arrest, jail, fines, hospital respawn'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'ox_inventory', 'gmc_basics' }
