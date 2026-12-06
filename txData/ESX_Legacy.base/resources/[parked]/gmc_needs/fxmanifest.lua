fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_needs'
author 'Gentlemen-MC'
description 'Hunger and sleep: the game tells you when to eat and sleep; no sleep and you pass out'
version '1.0.0'

shared_script '@ox_lib/init.lua'
client_scripts { '@gmc_basics/util.lua', 'client.lua' }

dependencies { 'ox_lib', 'gmc_basics' }
