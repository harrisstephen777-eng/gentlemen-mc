fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gmc_time'
author 'Gentlemen-MC'
description 'One shared game clock (day of week + time) for the whole server'
version '1.0.0'

shared_script 'shared.lua'
client_script 'client.lua'
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua',
}

dependency 'oxmysql'
