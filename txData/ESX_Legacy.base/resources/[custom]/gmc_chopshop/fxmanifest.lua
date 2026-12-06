fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_chopshop'
author 'Gentlemen-MC'
description 'Chop shop on Elysian Island: chop stolen rides for dirty money, or buy papers for them'
version '1.0.0'

shared_script '@ox_lib/init.lua'
shared_scripts { 'config.lua' }
client_scripts { '@gmc_basics/util.lua', 'client.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', 'server.lua' }

dependencies { 'es_extended', 'oxmysql', 'ox_lib', 'ox_inventory', 'gmc_basics' }
