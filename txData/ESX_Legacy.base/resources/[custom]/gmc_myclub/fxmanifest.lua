fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_myclub'
author 'Gentlemen-MC'
description 'Found your own motorcycle club: recruit NPCs, they ask to join, ride with you as an escort'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { '@gmc_time/shared.lua', 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'gmc_basics', 'gmc_time', 'gmc_club' }
