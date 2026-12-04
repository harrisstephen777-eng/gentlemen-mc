fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_turf'
author 'Gentlemen-MC'
description 'The dominant club: its compound, the drug and gun supply, street and club sales (watch for undercovers), takeovers, raids and alliances'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { '@gmc_time/shared.lua', 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'ox_inventory', 'gmc_basics', 'gmc_time' }
