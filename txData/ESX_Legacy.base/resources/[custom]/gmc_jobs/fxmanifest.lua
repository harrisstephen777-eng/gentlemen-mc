fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_jobs'
author 'Gentlemen-MC'
description 'Legal side work from the Job Center: delivery, garbage, trucking, towing, roadside mechanic, fishing'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua', 'ems.lua', 'jobs_transport.lua', 'jobs_doctor.lua', 'jobs_police.lua', 'jobs_city.lua', 'jobs_country.lua' }
server_scripts { 'server.lua', 'server_extra.lua', 'server_jobs3.lua' }

dependencies { 'es_extended', 'ox_lib', 'ox_inventory', 'gmc_basics' }
