fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_taxi'
author 'Gentlemen-MC'
description 'Call a cab from the phone: it drives to you and takes you where you pick. Controller friendly.'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { 'server.lua' }

dependencies { 'es_extended', 'ox_lib', 'gmc_basics' }
