fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_gangs'
author 'Gentlemen-MC'
description 'Street gangs and their neighborhood territories. They buy their drugs and guns from the motorcycle clubs, and loyalty decides who is an ally and who is an enemy.'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { '@gmc_time/shared.lua', 'config.lua', 'zones.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'ox_inventory', 'gmc_basics', 'gmc_time', 'gmc_turf' }
