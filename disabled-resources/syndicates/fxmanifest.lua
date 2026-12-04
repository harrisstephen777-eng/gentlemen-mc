fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'syndicates'
author 'Gentlemen-MC'
description 'Crew-based turf and stash management with restricted boss menus.'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }

client_scripts { 'client/main.lua' }

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

dependencies {
    'es_extended',
    'ox_inventory',
    'ox_lib',
    'oxmysql',
}
