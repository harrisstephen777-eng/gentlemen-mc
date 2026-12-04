fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_jobs'
author 'Gentlemen-MC'
description 'Legal side work from the Job Center: delivery, garbage, trucking, towing, roadside mechanic, fishing'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { 'server.lua' }

dependencies { 'es_extended', 'ox_lib', 'ox_inventory', 'gmc_basics' }
