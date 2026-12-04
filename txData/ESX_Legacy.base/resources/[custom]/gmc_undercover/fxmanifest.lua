fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_undercover'
author 'Gentlemen-MC'
description 'A fixed cast of undercover cops. Same name, same face, same clothes forever - only a hat, glasses or jacket changes. Learn them.'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { '@gmc_time/shared.lua', 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'gmc_basics', 'gmc_time' }
