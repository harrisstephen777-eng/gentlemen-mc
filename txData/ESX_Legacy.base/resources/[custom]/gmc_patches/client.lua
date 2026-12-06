-- Club back patches: swap the Bikers DLC cut textures for our patched ones at runtime.
local TEX = { 'jbib_diff_001_a_uni', 'jbib_diff_002_a_uni', 'jbib_diff_002_b_uni', 'jbib_diff_003_a_uni', 'jbib_diff_003_b_uni' }
local txd = CreateRuntimeTxd('gmc_patches')
for _, t in ipairs(TEX) do
    CreateRuntimeTextureFromImage(txd, t, 'img/' .. t .. '.png')
    -- the game may name the dictionary with or without its pack folder; cover both
    AddReplaceTexture(t, t, 'gmc_patches', t)
    AddReplaceTexture('mp_m_freemode_01_mp_m_bikerdlc_01/' .. t, t, 'gmc_patches', t)
end

-- (2026-12-06) The player's OWN club cut: torso 158 colour 1 (jbib_diff_001_b) gets the
-- club's name, the center patch picked at the Patch Maker and the club colours, painted
-- live by html/cut.html. exports.gmc_patches:OwnCut(name, patchName, colorLabel)
local OWN_TEX = 'jbib_diff_001_b_uni'
local COLOURS = {
    Black = { 'e6e6e6', '0f0f0f' }, Red = { 'c81e1e', '140a0a' }, White = { 'f0f0f0', '141414' },
    Orange = { 'e67814', '140a05' }, Blue = { '3264c8', 'ebf0f5' }, Green = { '288c3c', '0f140f' },
    Purple = { '7832a0', 'f0ebf5' }, Yellow = { 'ebc81e', '0f0f0f' },
}
local own = nil -- { dui, key }
local ownTxd, ownN = nil, 0
local function enc(s) return (tostring(s):gsub('[^%w%-_%.~]', function(c) return ('%%%02X'):format(string.byte(c)) end)) end

exports('OwnCut', function(name, patchName, colorLabel)
    local key = ('%s|%s|%s'):format(name or '', patchName or '', colorLabel or '')
    if own and own.key == key then return end
    if own then if own.dui then DestroyDui(own.dui) end own = nil end
    if not name then RemoveReplaceTexture(OWN_TEX, OWN_TEX) return end
    -- (2026-12-06, user: "the center patch still not on my back") the live DUI paint never showed
    -- in game; a picture file does (same as the NPC club cuts). A cut rendered ahead of time
    -- sits in img/own_<name>_<patch>_<colour>.png; the DUI is only the fallback.
    local function slug(v) return (tostring(v or ''):lower():gsub('[^%w]', '')) end
    local file = ('img/own_%s_%s_%s.png'):format(slug(name), slug(patchName), slug(colorLabel))
    if LoadResourceFile(GetCurrentResourceName(), file) then
        ownTxd = ownTxd or CreateRuntimeTxd('gmc_owncut')
        ownN = ownN + 1
        local tname = 'cut' .. ownN
        CreateRuntimeTextureFromImage(ownTxd, tname, file)
        AddReplaceTexture(OWN_TEX, OWN_TEX, 'gmc_owncut', tname)
        AddReplaceTexture('mp_m_freemode_01_mp_m_bikerdlc_01/' .. OWN_TEX, OWN_TEX, 'gmc_owncut', tname)
        own = { key = key }
        print(('[gmc_patches] own cut from picture %s'):format(file))
        return
    end
    local c = COLOURS[colorLabel or ''] or COLOURS.Black
    local url = ('nui://gmc_patches/html/cut.html?name=%s&patch=%s&col=%s&ink=%s'):format(enc(name), enc(patchName or ''), c[1], c[2])
    local dui = CreateDui(url, 512, 512)
    ownTxd = ownTxd or CreateRuntimeTxd('gmc_owncut')
    ownN = ownN + 1
    local tname = 'cut' .. ownN
    CreateRuntimeTextureFromDuiHandle(ownTxd, tname, GetDuiHandle(dui))
    AddReplaceTexture(OWN_TEX, OWN_TEX, 'gmc_owncut', tname)
    AddReplaceTexture('mp_m_freemode_01_mp_m_bikerdlc_01/' .. OWN_TEX, OWN_TEX, 'gmc_owncut', tname)
    own = { dui = dui, key = key }
    print(('[gmc_patches] own cut painted: %s / %s / %s'):format(name, patchName or '?', colorLabel or '?'))
end)

-- the cut to wear for it
exports('OwnCutDrawable', function() return 158, 1 end)

AddEventHandler('onResourceStop', function(r) if r == GetCurrentResourceName() and own and own.dui then DestroyDui(own.dui) end end)
