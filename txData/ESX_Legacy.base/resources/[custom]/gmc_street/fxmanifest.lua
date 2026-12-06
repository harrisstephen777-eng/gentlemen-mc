fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_street'
author 'Gentlemen-MC'
description 'Street rep: getaways and prison time get you noticed - clubs and gangs send somebody to recruit you'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'gmc_basics', 'gmc_law', 'gmc_turf', 'gmc_gangs' }
