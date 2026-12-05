fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_prison'
author 'Gentlemen-MC'
description 'Bolingbroke comes alive: inmates, guards, crews holding parts of the yard, fights between gangs and clubs'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }

dependencies { 'ox_lib', 'gmc_basics' }
