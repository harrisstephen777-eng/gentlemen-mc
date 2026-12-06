fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_prison'
author 'Gentlemen-MC'
description 'Bolingbroke comes alive: inmates, guards, crews holding parts of the yard, fights, prison rep, riots'
version '1.1.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua', 'life_client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua', 'life_server.lua' }

dependencies { 'ox_lib', 'oxmysql', 'gmc_basics' }
