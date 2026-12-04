fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_supply'
author 'Gentlemen-MC'
description 'Cartel shipments for the dominant club: order product, then pick it up at the docks, an air drop, out of the water or from a shipping container, and bring it back to the compound.'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { '@gmc_time/shared.lua', 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'ox_inventory', 'gmc_basics', 'gmc_time', 'gmc_turf' }
