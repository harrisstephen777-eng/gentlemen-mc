fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_interact'
author 'Gentlemen-MC'
description 'Use things around the city with the controller: sit on benches and chairs, throw things in the trash, dig through dumpsters, vending machines, water coolers, gym workouts (strength)'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua', 'gym_client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'ox_inventory', 'gmc_basics' }
