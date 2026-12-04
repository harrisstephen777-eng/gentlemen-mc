fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_world'
author 'Gentlemen-MC'
description 'Talk to anyone on the street: chat, directions, give money, rob, scare off, recruit for your club'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { 'server.lua' }

dependencies { 'es_extended', 'ox_lib', 'gmc_basics' }
