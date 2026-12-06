fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_skidrow'
author 'Gentlemen-MC'
description 'Skid Row homeless camp in Mission Row and the shelter (free bed, fights get you thrown out)'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'ox_lib', 'oxmysql', 'gmc_basics', 'es_extended' }
