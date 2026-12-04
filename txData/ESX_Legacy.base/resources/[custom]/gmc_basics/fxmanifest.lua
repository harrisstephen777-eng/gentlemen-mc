fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_basics'
author 'Gentlemen-MC'
description 'Server basics: ATMs (withdraw/deposit) and license granting (stands in for esx_license)'
version '1.0.0'

shared_script '@ox_lib/init.lua'
client_scripts { 'util.lua', 'client.lua' }

-- shared helpers other gmc_* resources load with '@gmc_basics/util.lua'
files { 'util.lua' }
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua',
}

dependencies { 'es_extended', 'oxmysql', 'ox_lib' }
