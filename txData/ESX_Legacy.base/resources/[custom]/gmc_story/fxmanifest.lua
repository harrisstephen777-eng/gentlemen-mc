fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_story'
author 'Gentlemen-MC'
description 'Gentlemen MC storyline missions (arc 1: Hang-Around)'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { '@gmc_time/shared.lua', 'config.lua' }

client_scripts { '@gmc_basics/util.lua', 'client/main.lua', 'client/life.lua', 'client/lounge.lua', 'client/oldlady.lua' }

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
    'server/jobs.lua',
    'server/lounge.lua',
    'server/oldlady.lua',
}

dependencies {
    'gmc_basics',
    'es_extended',
    'oxmysql',
    'ox_lib',
    'gmc_club',
    'gmc_time',
}
