fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_tattoo'
author 'Gentlemen-MC'
description 'Tattoos from the Patch Maker: browse with the controller, saved to your character'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'gmc_basics', 'gmc_time' }
