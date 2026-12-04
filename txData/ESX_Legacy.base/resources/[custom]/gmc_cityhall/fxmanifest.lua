fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_cityhall'
author 'Gentlemen-MC'
description 'City Hall: driver and gun licenses, vehicle registration (24-hour temporary tags), police pull-overs and tows'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { '@gmc_time/shared.lua', 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'gmc_basics', 'gmc_time' }
