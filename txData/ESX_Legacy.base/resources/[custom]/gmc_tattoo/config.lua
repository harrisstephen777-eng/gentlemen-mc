Config = {}

Config.Price = 350          -- per tattoo (cash first, then bank)
Config.RemovePrice = 500    -- laser off everything
Config.Shop = vector3(322.1, 180.5, 103.6) -- the Patch Maker's tattoo shop (Vinewood)
Config.ShopHours = { 6, 20 }

-- Designs, grouped. GTA's own tattoo art; names that don't exist in this game
-- build are skipped automatically in the browser.
-- %s is replaced by M or F for your character.
Config.Sets = {
    { label = 'Biker', collection = 'mpbiker_overlays', pattern = 'MP_MP_Biker_Tat_%03d_%s', from = 0, to = 75 },
    { label = 'Classic', collection = 'multiplayer_overlays', pattern = 'FM_Tat_%s_%03d', from = 0, to = 47, sexFirst = true },
    { label = 'Beach', collection = 'mpbeach_overlays', pattern = 'MP_Bea_%s_%s_%03d', parts = { 'Back', 'Chest', 'Head', 'LArm', 'RArm', 'Lleg', 'Rleg', 'Neck', 'Stom' }, from = 0, to = 2 },
}

-- Build the full list (shared so the server can check what you buy)
function TattooList(sex) -- sex: 'M' or 'F'
    local list = {}
    for _, set in ipairs(Config.Sets) do
        if set.parts then
            for _, part in ipairs(set.parts) do
                for i = set.from, set.to do
                    list[#list + 1] = { set = set.label, collection = set.collection, overlay = set.pattern:format(sex, part, i) }
                end
            end
        else
            for i = set.from, set.to do
                local name = set.sexFirst and set.pattern:format(sex, i) or set.pattern:format(i, sex)
                list[#list + 1] = { set = set.label, collection = set.collection, overlay = name }
            end
        end
    end
    return list
end
