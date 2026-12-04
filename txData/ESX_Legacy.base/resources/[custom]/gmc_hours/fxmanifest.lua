fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_hours'
author 'Gentlemen-MC'
description 'Opening hours: closed shops can not be entered (you are put back outside)'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }

dependencies { 'ox_lib', 'gmc_basics', 'gmc_time' }
