-- Club back patches: swap the Bikers DLC cut textures for our patched ones at runtime.
local TEX = { 'jbib_diff_001_a_uni', 'jbib_diff_002_a_uni', 'jbib_diff_002_b_uni', 'jbib_diff_003_a_uni', 'jbib_diff_003_b_uni' }
local txd = CreateRuntimeTxd('gmc_patches')
for _, t in ipairs(TEX) do
    CreateRuntimeTextureFromImage(txd, t, 'img/' .. t .. '.png')
    -- the game may name the dictionary with or without its pack folder; cover both
    AddReplaceTexture(t, t, 'gmc_patches', t)
    AddReplaceTexture('mp_m_freemode_01_mp_m_bikerdlc_01/' .. t, t, 'gmc_patches', t)
end