fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_club'
author 'Gentlemen-MC'
description 'Motorcycle club core: ranks (hang-around to president), rep, clubhouse and club stash.'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }

client_scripts { '@gmc_basics/util.lua', 'client/main.lua' }

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

dependencies {
    'gmc_basics',
    'es_extended',
    'oxmysql',
    'ox_inventory',
    'ox_lib',
}
