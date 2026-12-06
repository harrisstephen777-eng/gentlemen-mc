fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_hoops'
author 'Gentlemen-MC'
description 'Pick up a ball and shoot hoops on the city basketball courts'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_script 'server.lua'

dependencies { 'ox_lib', 'gmc_basics' }
