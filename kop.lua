-- PAPAYA HUB (CHOP ONLY)
-- chop -> pickup -> Farm -> back to zone -> no target = server hop -> repeat
-- + auto save settings + auto resume after hop + WalkSpeed +35 + anti AFK
-- + instant re-pickup when the carried fruit is dropped
-- + respawn jika tombol Farm / Base tidak ditemukan
-- + tidak berhenti sendiri (hanya Stop / X) + auto rejoin saat disconnect
-- Save this file as PapayaHub.lua in the executor's workspace folder.

if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local Pathfinding = game:GetService("PathfindingService")
local player = Players.LocalPlayer

if not player.Character then player.CharacterAdded:Wait() end
player:WaitForChild("PlayerGui")
workspace:WaitForChild("Lobby", 30)
workspace:WaitForChild("Plots", 30)

if _G._HubCleanup then pcall(_G._HubCleanup) end
-- matikan script tes / auto pickup terpisah supaya tidak bentrok
if _G._TesPickupCleanup then pcall(_G._TesPickupCleanup) end
if _G._AutoPickupCleanup then pcall(_G._AutoPickupCleanup) end

local TUNGGU_ZONA = 0.5     -- seconds to wait at a zone for trees to load
local MIN_PEMAIN = 1      -- hop only to servers with MIN..MAKS players
local MAKS_PEMAIN = 2
local TAMBAHAN_SPEED = 50
local HOP_SETELAH_ANTAR = false -- true = hop after every delivered fruit
local RADIUS_JATUH = 40   -- jarak cari buah yang jatuh
local BATAS_AMBIL = 8     -- detik mencoba ambil ulang

---------------------------------------------------------------------------
-- AUTO SAVE
---------------------------------------------------------------------------
local FILE_SETTING = "PapayaHub_Settings.json"
local SETTING = {}
pcall(function()
    if isfile(FILE_SETTING) then
        local data = HttpService:JSONDecode(readfile(FILE_SETTING))
        if type(data) == "table" then SETTING = data end
    end
end)
local function simpan()
    pcall(function() writefile(FILE_SETTING, HttpService:JSONEncode(SETTING)) end)
end
if type(SETTING.dikunjungi) ~= "table" then SETTING.dikunjungi = {} end

---------------------------------------------------------------------------
-- DATA
---------------------------------------------------------------------------
local ZONA = 29
local BUAH_LIST = {
    "Apple","Banana","Strawberry","Grapes","Blackberry",
    "Pear","Mango","Pepper","Pineapple","Watermelon",
    "Dragonfruit","Golden Apple","Golden Pepper","Starfruit",
    "Durian","Crystal Pomegranate","Spirit Plum","Storm Cherry",
    "Coral Kiwi","Ember Fig","Frost Peach","Star Coconut",
    "Brass Acorn","Neon Avocado","Iron Pinecone","Plasma Lemon",
    "Zero-G Melon","Quantum Berry","Gravity Papaya",
}
local MUTASI_LIST = {
    "Normal","Shiny","Wet","Toxic","Electric","Bloom","Frozen","Gold",
    "Diamond","Rainbow","Chocolate","Volcanic","Aurora","Nebula","Astral","Void",
    "Dark Matter","Divine","Glitched","CandyCane","Gingerbread","Sugarplum","Jolly",
}

local function norm(s)
    return (tostring(s):gsub("%s", ""):lower())
end

local sudahAda = {}
for _, nama in ipairs(MUTASI_LIST) do sudahAda[norm(nama)] = true end
local function tambahMutasi(teks)
    for m in tostring(teks):gmatch("[^%+]+") do
        m = m:match("^%s*(.-)%s*$")
        if m ~= "" and not sudahAda[norm(m)] then
            sudahAda[norm(m)] = true
            table.insert(MUTASI_LIST, m)
        end
    end
end
pcall(function()
    local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
    for nama in pairs(Config.EggFeed.MutationSounds) do tambahMutasi(nama) end
end)
pcall(function()
    for _, folder in ipairs({workspace.Lobby:FindFirstChild("TreeZones"),
        workspace:FindFirstChild("GroundFruits")}) do
        for _, o in ipairs(folder:GetDescendants()) do
            local m = o:GetAttribute("Mutation")
            if m then tambahMutasi(m) end
        end
    end
end)

local ZONA_BUAH = nil -- fruit of the special zone
local TEBANG, MUTASI_TEBANG, MUTASI_PICKUP = {}, {}, {}
local GIANT_PILIHAN, GIANT_KHUSUS = {}, {}
local PILIH_ZONA, MUTASI_KHUSUS = {}, {}
local SIZE = {pilihan = 0, khusus = 0}

local function muat(kunci, tabel)
    if type(SETTING[kunci]) == "table" then
        for nama, v in pairs(SETTING[kunci]) do
            if v == true then tabel[nama] = true end
        end
    end
    SETTING[kunci] = tabel
end
if type(SETTING.zonaKhusus) ~= "table" then SETTING.zonaKhusus = {["Gravity Papaya"] = true} end
if type(SETTING.mutasiKhusus) ~= "table" then
    SETTING.mutasiKhusus = table.clone(type(SETTING.mutasiTebang) == "table" and SETTING.mutasiTebang or {})
end
muat("tebang", TEBANG)
muat("mutasiTebang", MUTASI_TEBANG)
muat("mutasiPickup", MUTASI_PICKUP)
muat("giantPilihan", GIANT_PILIHAN)
muat("giantKhusus", GIANT_KHUSUS)
muat("zonaKhusus", PILIH_ZONA)
muat("mutasiKhusus", MUTASI_KHUSUS)
if type(SETTING.size) == "table" then
    for kunci in pairs(SIZE) do SIZE[kunci] = tonumber(SETTING.size[kunci]) or 0 end
end
SETTING.size = SIZE
for _, tabel in ipairs({MUTASI_TEBANG, MUTASI_PICKUP, MUTASI_KHUSUS}) do
    for nama in pairs(tabel) do tambahMutasi(nama) end
end

-- the one zone the character walks to: special zone, else highest selected
local function aturZona()
    ZONA, ZONA_BUAH = 29, nil
    for z, nama in ipairs(BUAH_LIST) do
        if PILIH_ZONA[nama] then ZONA, ZONA_BUAH = z, nama end
    end
    if ZONA_BUAH then return end
    for z = #BUAH_LIST, 1, -1 do
        if TEBANG[BUAH_LIST[z]] or GIANT_KHUSUS[BUAH_LIST[z]] then ZONA = z break end
    end
end
aturZona()

local function giantDari(o)
    return tonumber(o:GetAttribute("Giant")) or 0
end
local function cocok(objek, pilihan)
    for m in tostring(objek:GetAttribute("Mutation") or "Normal"):gmatch("[^%+]+") do
        for nama in pairs(pilihan) do
            if norm(nama) == norm(m) then return true end
        end
    end
    return false
end
local function lolosGiant(o)
    local nama, g = o:GetAttribute("Fruit"), giantDari(o)
    if g <= 0 then return false end
    if TEBANG[nama] and GIANT_PILIHAN[nama] and g >= SIZE.pilihan then return true end
    return GIANT_KHUSUS[nama] == true and g >= SIZE.khusus
end
local function lolosKhusus(o)
    return ZONA_BUAH ~= nil and o:GetAttribute("Fruit") == ZONA_BUAH and cocok(o, MUTASI_KHUSUS)
end
local function lolos(o)
    if lolosGiant(o) or lolosKhusus(o) then return true end
    return TEBANG[o:GetAttribute("Fruit")] == true and cocok(o, MUTASI_TEBANG)
end
local ambilGiant = false

local jalan, sesi, hidup = false, 0, true
local koneksi = {}
local function sambung(sinyal, fungsi)
    local k = sinyal:Connect(fungsi)
    table.insert(koneksi, k)
    return k
end
local function badan()
    local c = player.Character
    if not c then return end
    local hum = c:FindFirstChildOfClass("Humanoid")
    local root = c:FindFirstChild("HumanoidRootPart")
    if hum and root and hum.Health > 0 then return hum, root, c end
end

---------------------------------------------------------------------------
-- GUI
---------------------------------------------------------------------------
local W = {
    latar = Color3.fromHex("1C1230"),
    kartu = Color3.fromHex("33245A"),
    papaya = Color3.fromRGB(255, 132, 58),
    daging = Color3.fromRGB(255, 200, 135),
    daun = Color3.fromRGB(120, 225, 130),
    merah = Color3.fromRGB(235, 87, 87),
    teks = Color3.fromRGB(255, 255, 255),
    redup = Color3.fromHex("CFC4EE"),
}

local function buat(kelas, induk, prop)
    local o = Instance.new(kelas)
    for k, v in pairs(prop) do o[k] = v end
    o.Parent = induk
    return o
end
local function bulat(o, r)
    buat("UICorner", o, {CornerRadius = UDim.new(0, r)})
end
local function label(induk, x, y, w, h, teks, ukuran, warna, font)
    return buat("TextLabel", induk, {
        BackgroundTransparency = 1, Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(w, h), Text = teks, TextSize = ukuran,
        TextColor3 = warna, Font = font or Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
    })
end
local function tombol(induk, x, y, w, h, teks, warna, ukuran)
    local b = buat("TextButton", induk, {
        Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
        Text = teks, TextSize = ukuran or 12, Font = Enum.Font.GothamBold,
        BackgroundColor3 = warna or W.kartu, BorderSizePixel = 0, TextColor3 = W.teks,
    })
    bulat(b, 8)
    return b
end

local gui = buat("ScreenGui", gethui and gethui() or player.PlayerGui, {
    Name = "ChopHub", ResetOnSpawn = false, DisplayOrder = 20,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
local jendela = buat("Frame", gui, {
    Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(470, 388),
    BackgroundColor3 = W.latar, BorderSizePixel = 0, Active = true,
    Draggable = true, ClipsDescendants = true,
})
bulat(jendela, 8)
buat("UIStroke", jendela, {Color = W.papaya, Thickness = 1.5})
local layar = workspace.CurrentCamera.ViewportSize
buat("UIScale", jendela, {
    Scale = math.min(1, (layar.Y - 40) / 388, (layar.X - 40) / 470),
})

local infoAtas = label(jendela, 12, 0, 376, 42, "Chop", 13, W.teks)
local bKecil = tombol(jendela, 398, 6, 30, 30, "–")
local bTutup = tombol(jendela, 432, 6, 30, 30, "×")
local panel = buat("Frame", jendela, {
    Position = UDim2.fromOffset(8, 48), Size = UDim2.fromOffset(454, 332),
    BackgroundTransparency = 1,
})
local bStart = tombol(panel, 0, 284, 454, 48, "Start", W.papaya, 20)
bStart.TextColor3 = W.latar

local function info(teks)
    infoAtas.Text = "[v5] " .. teks
end

local function peringatan(teks)
    info(teks)
    local p = label(panel, 0, 284, 454, 48, teks, 14, W.teks)
    p.BackgroundTransparency, p.BackgroundColor3 = 0, W.merah
    p.TextXAlignment = Enum.TextXAlignment.Center
    p.ZIndex = 4
    bulat(p, 12)
    game:GetService("Debris"):AddItem(p, 4)
end

local terbuka = nil
local function tutupDaftar()
    if terbuka then terbuka.Visible = false end
    terbuka = nil
end

local function dropdown(y, judul, pilihan, dipilih, tunggal)
    local utama = tombol(panel, 0, y, 454, 36, "")
    label(utama, 14, 0, 260, 36, judul, 14, W.teks)
    local lencana = label(utama, 0, 7, 34, 22, "0", 13, W.latar, Enum.Font.GothamBlack)
    lencana.Position = UDim2.new(1, -42, 0, 7)
    lencana.BackgroundTransparency = 0
    lencana.TextXAlignment = Enum.TextXAlignment.Center
    bulat(lencana, 11)

    local daftar = buat("TextButton", panel, {
        Size = UDim2.fromOffset(454, 332), BackgroundColor3 = W.latar,
        BorderSizePixel = 0, Visible = false, Text = "",
        AutoButtonColor = false, ZIndex = 10,
    })
    bulat(daftar, 12)
    label(daftar, 12, 6, 390, 28, judul, 17, W.daging, Enum.Font.GothamBlack)
    local bX = tombol(daftar, 416, 6, 30, 30, "×", W.merah, 18)
    local cari = buat("TextBox", daftar, {
        Position = UDim2.fromOffset(10, 42), Size = UDim2.fromOffset(204, 32),
        BackgroundColor3 = W.kartu, BorderSizePixel = 0, TextColor3 = W.teks,
        PlaceholderText = "Search...", PlaceholderColor3 = W.redup, Text = "",
        Font = Enum.Font.GothamBold, TextSize = 14, ClearTextOnFocus = false,
    })
    bulat(cari, 8)
    local bSemua = tombol(daftar, 220, 42, 108, 32, "All", nil, 13)
    local bHapus = tombol(daftar, 334, 42, 110, 32, "Clear", nil, 13)
    local gulir = buat("ScrollingFrame", daftar, {
        Position = UDim2.fromOffset(10, 82), Size = UDim2.fromOffset(434, 202),
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
        ScrollBarImageColor3 = W.papaya, CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
    })
    buat("UIGridLayout", gulir, {
        CellSize = UDim2.fromOffset(138, 36), CellPadding = UDim2.fromOffset(6, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
    })
    local bSelesai = tombol(daftar, 10, 292, 434, 32, "Done", W.papaya, 15)
    bSelesai.TextColor3 = W.latar

    local baris = {}
    local function segarkan()
        local n = 0
        for _, nama in ipairs(pilihan) do
            local ada = dipilih[nama]
            if ada then n += 1 end
            baris[nama].BackgroundColor3 = ada and W.daun or W.kartu
            baris[nama].TextColor3 = ada and W.latar or W.teks
        end
        lencana.Text = tostring(n)
        lencana.BackgroundColor3 = n > 0 and W.daun or W.redup
        aturZona()
        simpan()
    end
    for i, nama in ipairs(pilihan) do
        baris[nama] = tombol(gulir, 0, 0, 138, 36, nama, W.kartu, 13)
        baris[nama].LayoutOrder = i
        baris[nama].TextWrapped = true
        sambung(baris[nama].Activated, function()
            local baru = not dipilih[nama] or nil
            if tunggal then table.clear(dipilih) end -- only one choice
            dipilih[nama] = baru
            segarkan()
        end)
    end
    sambung(cari:GetPropertyChangedSignal("Text"), function()
        local kata = norm(cari.Text)
        for _, nama in ipairs(pilihan) do
            baris[nama].Visible = norm(nama):find(kata, 1, true) ~= nil
        end
        gulir.CanvasPosition = Vector2.zero
    end)
    sambung(bSemua.Activated, function()
        for _, nama in ipairs(pilihan) do dipilih[nama] = true end
        segarkan()
    end)
    sambung(bHapus.Activated, function()
        for _, nama in ipairs(pilihan) do dipilih[nama] = nil end
        segarkan()
    end)
    bSemua.Visible = not tunggal
    sambung(bX.Activated, tutupDaftar)
    sambung(bSelesai.Activated, tutupDaftar)
    sambung(utama.Activated, function()
        tutupDaftar()
        cari.Text = ""
        terbuka, daftar.Visible = daftar, true
    end)
    segarkan()
    return utama
end

dropdown(0, "Trees", BUAH_LIST, TEBANG)
dropdown(40, "Chop mutations", MUTASI_LIST, MUTASI_TEBANG)
dropdown(80, "Pickup mutations", MUTASI_LIST, MUTASI_PICKUP)

local function barisGiant(y, judul, dipilih, kunci)
    dropdown(y, judul, BUAH_LIST, dipilih).Size = UDim2.fromOffset(374, 36)
    local wadah = buat("Frame", panel, {
        Size = UDim2.fromOffset(72, 36), Position = UDim2.fromOffset(382, y),
        BackgroundColor3 = W.kartu, BorderSizePixel = 0,
    })
    bulat(wadah, 8)
    local kotak = buat("TextBox", wadah, {
        Size = UDim2.fromOffset(48, 36), BackgroundTransparency = 1,
        TextColor3 = W.daging, Font = Enum.Font.GothamBlack, TextSize = 16,
        Text = tostring(SIZE[kunci]), ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Right,
    })
    label(wadah, 52, 0, 16, 36, "%", 15, W.daging)
    sambung(kotak.FocusLost, function()
        local n = tonumber((kotak.Text:gsub("%D", "")))
        if n then SIZE[kunci] = math.clamp(n, 0, 1000) end
        kotak.Text = tostring(SIZE[kunci])
        simpan()
    end)
end
barisGiant(120, "Selected Giant", GIANT_PILIHAN, "pilihan")
barisGiant(160, "Special Giant", GIANT_KHUSUS, "khusus")
dropdown(200, "Special zone", BUAH_LIST, PILIH_ZONA, true)
dropdown(240, "Special zone pickup mutations", MUTASI_LIST, MUTASI_KHUSUS)

---------------------------------------------------------------------------
-- TREE NOCLIP
---------------------------------------------------------------------------
local tembus = {}
local function tembusPohon()
    local zones = workspace.Lobby:FindFirstChild("TreeZones")
    for _, zona in ipairs(zones and zones:GetChildren() or {}) do
        local trees = zona:FindFirstChild("Trees")
        for _, part in ipairs(trees and trees:GetDescendants() or {}) do
            if part:IsA("BasePart") and part.CanCollide then
                tembus[part] = true
                part.CanCollide = false
            end
        end
    end
end
local function pulihkanTabrakan()
    for part in pairs(tembus) do
        if part.Parent then part.CanCollide = true end
    end
    table.clear(tembus)
end

---------------------------------------------------------------------------
-- RESPAWN
---------------------------------------------------------------------------
-- no fixed delay: continue as soon as the game has what the script needs
local function siap()
    local zones = workspace.Lobby:FindFirstChild("TreeZones")
    if not badan() or not zones or #zones:GetChildren() == 0 then return false end
    if not (player.Character:FindFirstChild("Axe") or player.Backpack:FindFirstChild("Axe")) then
        return false
    end
    for _, o in ipairs(player.PlayerGui:GetDescendants()) do
        if (o:IsA("TextLabel") or o:IsA("TextButton")) and o.ContentText == "Base" then
            return true
        end
    end
    return false
end

local jumlahRespawn = 0

-- matikan karakter, lalu tunggu karakter baru sampai siap dipakai
local function respawn(sebab)
    -- pakai sesi, bukan syarat jalan kaki (syarat itu bisa false saat mati)
    local id = sesi
    local function aktif() return jalan and sesi == id end
    if not aktif() then return end

    jumlahRespawn += 1
    info(sebab .. ", respawning...")
    local lama = player.Character
    local hum = lama and lama:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health > 0 then
        hum:UnequipTools()
        hum.Health = 0
        pcall(function() lama:BreakJoints() end)
    end

    local batas = os.clock() + 15
    while aktif() and os.clock() < batas
        and (player.Character == lama or not badan()) do
        task.wait(0.2)
    end

    -- tunggu kapak dan tombol Base muncul lagi
    batas = os.clock() + 15
    while aktif() and os.clock() < batas do
        local ok, sudah = pcall(siap)
        if ok and sudah then break end
        task.wait(0.2)
    end
    task.wait(0.2) -- beri waktu GUI tampil
end

---------------------------------------------------------------------------
-- MOVEMENT
---------------------------------------------------------------------------
local function datar(a, b)
    return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function memutar(tujuan, aktif)
    local hum, root = badan()
    if not root then return end
    local path = Pathfinding:CreatePath({AgentRadius = 3, AgentCanJump = true})
    local ok = pcall(path.ComputeAsync, path, root.Position, tujuan)
    if not ok or path.Status ~= Enum.PathStatus.Success then return end
    for i, wp in ipairs(path:GetWaypoints()) do
        if i > 12 then break end
        local batas = os.clock() + 2
        while aktif() and hum.Health > 0 and os.clock() < batas
            and datar(root.Position, wp.Position) > 5 do
            if wp.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
            hum:MoveTo(wp.Position)
            task.wait()
        end
        if not aktif() then return end
    end
end

local function keFarm(nama)
    nama = nama or "Farm"
    local target
    for _, o in ipairs(player.PlayerGui:GetDescendants()) do
        if (o:IsA("TextLabel") or o:IsA("TextButton")) and o.ContentText == nama then
            local tampak, induk, b = true, o, nil
            while induk and induk ~= player.PlayerGui do
                if induk:IsA("GuiObject") and not induk.Visible then tampak = false end
                if induk:IsA("ScreenGui") and not induk.Enabled then tampak = false end
                if not b and induk:IsA("GuiButton") then b = induk end
                induk = induk.Parent
            end
            if tampak and b then target = b break end
        end
    end
    local _, root = badan()
    if not target or not root then return end
    local sebelum = root.Position
    local function pindah()
        local batas = os.clock() + 1
        repeat
            task.wait(0.05)
            _, root = badan()
            if not root then return false end
            if (root.Position - sebelum).Magnitude >= 10 then return true end
        until os.clock() >= batas
        return false
    end
    firesignal(target.Activated)
    if not pindah() and root then
        firesignal(target.MouseButton1Click)
        pindah()
    end
    task.wait(0.1)
    _, root = badan()
    return root and root.Position
end

local function jalanKe(tujuan, dekat, aktif)
    local cek, terbaik, macet, target, teleport = 0, math.huge, 0, nil, 0
    while aktif() do
        local hum, root = badan()
        if not root then return false end
        if os.clock() - cek >= 1 then
            cek = os.clock()
            if type(tujuan) == "function" then target = tujuan() else target = tujuan end
            if target then
                local jarak = datar(root.Position, target)
                if jarak < terbaik - 3 then
                    terbaik, macet = jarak, 0
                else
                    macet += 1
                    if macet == 2 then hum.Jump = true end
                    if macet >= 4 then
                        teleport += 1
                        if teleport > 3 then
                            respawn("Character is stuck")
                            return false
                        end
                        if not keFarm() then
                            respawn("Farm not found")
                            return false
                        end
                        if not aktif() then return false end
                        memutar(target, aktif)
                        terbaik, macet, cek = math.huge, 0, 0
                        continue
                    end
                end
            end
        end
        if not target then return false, "Cannot calculate zone position" end
        local sisa = datar(root.Position, target)
        if sisa <= dekat then
            hum:MoveTo(root.Position)
            return true
        end
        local arah = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z).Unit
        hum:MoveTo(root.Position + arah * math.min(60, sisa))
        task.wait()
    end
    return false
end

---------------------------------------------------------------------------
-- TREES & FRUIT
---------------------------------------------------------------------------
local function pohonTerdekat(lewati, asal, batasJarak)
    local _, root = badan()
    local zones = workspace.Lobby:FindFirstChild("TreeZones")
    if not root or not zones then return end
    local hasil, jarak = nil, batasJarak or math.huge
    for _, o in ipairs(zones:GetDescendants()) do
        if o:IsA("Model") and o:GetAttribute("State") == "Standing"
            and (lewati[o] or 0) < 2 and lolos(o) then
            local d = (o:GetPivot().Position - (asal or root.Position)).Magnitude
            if d < jarak then hasil, jarak = o, d end
        end
    end
    return hasil
end

local function membawa()
    return player:GetAttribute("CarriedFruit") ~= nil
end

local function buahJatuh(pusat, nama)
    local folder = workspace:FindFirstChild("GroundFruits")
    for _, o in ipairs(folder and folder:GetChildren() or {}) do
        if o:GetAttribute("Fruit") == nama and (ambilGiant or cocok(o, MUTASI_PICKUP) or lolosKhusus(o))
            and datar(o:GetPivot().Position, pusat) < 80 then
            return o
        end
    end
end

local function ayun(pohon, aktif)
    local hum, root, char = badan()
    if not root then return false end
    local kapak = char:FindFirstChild("Axe") or player.Backpack:FindFirstChild("Axe")
    if not kapak then return false, "Axe not found" end
    local jangkauan = (pohon:GetAttribute("TrunkRadius") or 2.4) + 5
    local function dekat()
        return datar(root.Position, pohon:GetPivot().Position) <= jangkauan
    end
    if not dekat() then return false end

    if kapak.Parent ~= char then
        hum:UnequipTools()
        hum:EquipTool(kapak)
    end
    local darah, berubah = pohon:GetAttribute("Health"), os.clock()
    local gagal
    while aktif() and pohon.Parent and pohon:GetAttribute("State") == "Standing"
        and hum.Health > 0 and dekat() do
        local batang = pohon:GetPivot().Position + Vector3.new(0, 2.6, 0)
        root.CFrame = CFrame.lookAt(root.Position, Vector3.new(batang.X, root.Position.Y, batang.Z))
        kapak:Activate()
        local baru = pohon:GetAttribute("Health")
        if baru ~= darah then
            darah, berubah = baru, os.clock()
        elseif os.clock() - berubah > 3 then
            local cam = workspace.CurrentCamera
            cam.CFrame = CFrame.lookAt(cam.CFrame.Position, batang)
            local t = cam:WorldToViewportPoint(batang)
            local vim = game:GetService("VirtualInputManager")
            vim:SendMouseButtonEvent(t.X, t.Y, 0, true, game, 0)
            task.wait(0.05)
            vim:SendMouseButtonEvent(t.X, t.Y, 0, false, game, 0)
            if os.clock() - berubah > 12 then
                gagal = "lewati"
                break
            end
        end
        info("Chopping, HP " .. string.format("%.3g", baru or 0))
        local lanjut = os.clock() + 0.36 -- jarak ayunan tetap
        while os.clock() < lanjut and pohon.Parent
            and pohon:GetAttribute("State") == "Standing" do
            task.wait() -- langsung keluar begitu pohon tumbang
        end
    end
    if hum.Parent then hum:UnequipTools() end
    if gagal then return false, gagal end
    return aktif() and hum.Health > 0
        and (not pohon.Parent or pohon:GetAttribute("State") ~= "Standing")
end

local function posisiPrompt(prompt)
    local p = prompt.Parent
    if p:IsA("Attachment") then return p.WorldPosition end
    if p:IsA("PVInstance") then return p:GetPivot().Position end
end

local function cariPrompt(buah, pos, radius)
    for _, o in ipairs(buah:GetDescendants()) do
        if o:IsA("ProximityPrompt") and o.Enabled then return o end
    end
    local hasil, jarak = nil, radius
    for _, o in ipairs(workspace:GetDescendants()) do
        if o:IsA("ProximityPrompt") and o.Enabled then
            local di = posisiPrompt(o)
            if di and (di - pos).Magnitude < jarak then
                hasil, jarak = o, (di - pos).Magnitude
            end
        end
    end
    return hasil
end

local function buahTarget(lewati)
    local _, root = badan()
    local folder = workspace:FindFirstChild("GroundFruits")
    if not root or not folder then return end
    local hasil, jarak = nil, math.huge
    for _, o in ipairs(folder:GetChildren()) do
        if (lewati[o] or 0) < 2 and (lolosGiant(o) or lolosKhusus(o)
            or (TEBANG[o:GetAttribute("Fruit")] and cocok(o, MUTASI_PICKUP))) then
            local d = datar(o:GetPivot().Position, root.Position)
            if d < jarak then hasil, jarak = o, d end
        end
    end
    return hasil
end

local function ambilBuahTanah(lewati, aktif)
    local buah = buahTarget(lewati)
    if not buah then return end
    local function ada()
        return buah.Parent ~= nil and buah.Parent == workspace:FindFirstChild("GroundFruits")
    end
    info("Fallen fruit: " .. tostring(buah:GetAttribute("Fruit")))
    local sebelumRespawn = jumlahRespawn
    jalanKe(buah:GetPivot().Position, 5, function() return aktif() and ada() end)
    if jumlahRespawn ~= sebelumRespawn then
        lewati[buah] = 2
        return
    end
    local batas = os.clock() + 6
    while aktif() and ada() and not membawa() and os.clock() < batas do
        local hum, root = badan()
        if not root then return end
        local pos = buah:GetPivot().Position
        local ukuran = buah:IsA("Model") and buah:GetExtentsSize() or buah.Size
        local prompt = cariPrompt(buah, pos, math.max(ukuran.X, ukuran.Z) / 2 + 8)
        local di = prompt and posisiPrompt(prompt)
        if di and (root.Position - di).Magnitude <= prompt.MaxActivationDistance then
            prompt.HoldDuration = 0
            fireproximityprompt(prompt)
        else
            hum:MoveTo(di or pos)
        end
        task.wait(0)
    end
    if aktif() and ada() and not membawa() then lewati[buah] = 2 end
end

local function ambil(pusat, aktif, nama)
    local batas = os.clock() + 50
    local prompt, buahLalu, cariBerikut = nil, nil, 0
    while aktif() and os.clock() < batas do
        if membawa() then return true end
        local hum, root = badan()
        local buah = buahJatuh(pusat, nama)
        if hum and buah then
            info("Picking up fruit")
            local pos = buah:GetPivot().Position
            if buah ~= buahLalu then
                buahLalu, prompt, cariBerikut = buah, nil, 0
            end
            -- pencarian prompt itu berat, jadi tidak diulang tiap frame
            if not (prompt and prompt.Enabled and prompt:IsDescendantOf(workspace))
                and os.clock() >= cariBerikut then
                local ukuran = buah:IsA("Model") and buah:GetExtentsSize() or buah.Size
                prompt = cariPrompt(buah, pos, math.max(ukuran.X, ukuran.Z) / 2 + 8)
                cariBerikut = os.clock() + 0.1
            end
            local di = prompt and prompt:IsDescendantOf(workspace) and posisiPrompt(prompt)
            if di and (root.Position - di).Magnitude <= prompt.MaxActivationDistance then
                hum:MoveTo(root.Position)
                prompt.HoldDuration = 0
                fireproximityprompt(prompt)
                local konfirmasi = os.clock() + 0.15
                while aktif() and not membawa() and os.clock() < konfirmasi do
                    task.wait() -- lanjut begitu buah tercatat dibawa
                end
                if membawa() then return true end
            else
                hum:MoveTo(di or pos)
            end
        end
        task.wait()
    end
    return membawa()
end

---------------------------------------------------------------------------
-- AMBIL ULANG (buah jatuh saat dibawa)
---------------------------------------------------------------------------
local buahLama = {} -- buah yang sudah ada di tanah selama kita membawa

local function catatBuahLama()
    table.clear(buahLama)
    local folder = workspace:FindFirstChild("GroundFruits")
    for _, o in ipairs(folder and folder:GetChildren() or {}) do
        buahLama[o] = true
    end
end

local function ambilLagi(aktif)
    local mulai, ketemu = os.clock(), false
    local folder = workspace:FindFirstChild("GroundFruits")
    while aktif() and not membawa() and os.clock() - mulai < BATAS_AMBIL do
        local hum, root = badan()
        if not root then return end
        local buah, jarak = nil, RADIUS_JATUH
        for _, o in ipairs(folder and folder:GetChildren() or {}) do
            if not buahLama[o] then
                local d = (o:GetPivot().Position - root.Position).Magnitude
                if d < jarak then buah, jarak = o, d end
            end
        end
        if buah then
            ketemu = true
            info("Fruit dropped, picking it up again")
            local pos = buah:GetPivot().Position
            local prompt = buah:FindFirstChildWhichIsA("ProximityPrompt", true)
            if prompt and prompt.Enabled
                and (root.Position - pos).Magnitude <= prompt.MaxActivationDistance then
                prompt.HoldDuration = 0
                fireproximityprompt(prompt)
            else
                hum:MoveTo(pos)
            end
        elseif not ketemu and os.clock() - mulai > 1 then
            return -- tidak ada buah jatuh
        end
        task.wait(0)
    end
end

local function titikZona()
    local function kumpulkan(nama, ambilPos)
        local folder = workspace.Lobby:FindFirstChild(nama)
        local t = {}
        for _, z in ipairs(folder and folder:GetChildren() or {}) do
            local n, pos = z:GetAttribute("Zone"), ambilPos(z)
            if n and pos then table.insert(t, {n = n, pos = pos}) end
        end
        table.sort(t, function(a, b) return a.n < b.n end)
        return t
    end
    local data = kumpulkan("TreeZones", function(z)
        local tanah = z:FindFirstChild("Ground")
        return tanah and tanah.Position
    end)
    if #data < 2 then
        data = kumpulkan("ZoneSigns", function(z) return z:GetPivot().Position end)
    end
    for _, d in ipairs(data) do
        if d.n == ZONA then return d.pos end
    end
    if #data < 2 then return end
    local a, b = data[1], data[#data]
    if a.n == b.n then return end
    return b.pos + (b.pos - a.pos) / (b.n - a.n) * (ZONA - b.n)
end

---------------------------------------------------------------------------
-- SERVER HOP
---------------------------------------------------------------------------
local antri = queue_on_teleport or queueonteleport
local adaFile = false
pcall(function() adaFile = isfile("PapayaHub.lua") end)
local sudahAntri = false
local gagalTP, sedangHop = false, false

sambung(TeleportService.TeleportInitFailed, function(siapa)
    if siapa == player then gagalTP = true end
end)

local function cariServerSepi()
    local cursor
    for _ = 1, 5 do
        local url = "https://games.roblox.com/v1/games/" .. game.PlaceId
            .. "/servers/Public?sortOrder=1&excludeFullGames=true&limit=100"
        if cursor then url ..= "&cursor=" .. cursor end
        local ok, hasil = pcall(function()
            return HttpService:JSONDecode(game:HttpGet(url))
        end)
        if not ok or type(hasil) ~= "table" or type(hasil.data) ~= "table" then
            return nil
        end
        local daftar = {}
        for _, server in ipairs(hasil.data) do
            local n = tonumber(server.playing)
            if n and n >= MIN_PEMAIN and n <= MAKS_PEMAIN and server.id ~= game.JobId
                and not table.find(SETTING.dikunjungi, server.id) then
                table.insert(daftar, server.id)
            end
        end
        if #daftar > 0 then return daftar end
        cursor = hasil.nextPageCursor
        if type(cursor) ~= "string" then break end
        task.wait(1)
    end
    table.clear(SETTING.dikunjungi)
    return {}
end

-- jalankan script lagi otomatis setelah pindah server / rejoin
local function antriLanjut()
    if antri and adaFile and not sudahAntri then
        sudahAntri = pcall(antri, [[
if not game:IsLoaded() then game.Loaded:Wait() end
if not _G._HubCleanup then loadstring(readfile("PapayaHub.lua"))() end
]])
    end
end

-- on success the teleport ends this script; returning means the hop failed
local function hopServer(aktif)
    info("Searching for a server...")
    if not table.find(SETTING.dikunjungi, game.JobId) then
        table.insert(SETTING.dikunjungi, game.JobId)
    end
    while #SETTING.dikunjungi > 30 do table.remove(SETTING.dikunjungi, 1) end
    simpan()

    local daftar = cariServerSepi()
    if not daftar or #daftar == 0 or not aktif() then return end

    antriLanjut()
    sedangHop = true
    for _ = 1, 5 do
        if #daftar == 0 or not aktif() then break end
        local id = table.remove(daftar, math.random(#daftar)) -- acak
        info("Hopping server...")
        gagalTP = false
        local ok = pcall(TeleportService.TeleportToPlaceInstance, TeleportService,
            game.PlaceId, id, player)
        local batas = os.clock() + (ok and 20 or 2)
        while aktif() and not gagalTP and os.clock() < batas do task.wait(0.5) end
        task.wait(1)
    end
    sedangHop = false
end

---------------------------------------------------------------------------
-- LOOP
---------------------------------------------------------------------------
local function berhenti(pesan, penting)
    jalan = false
    sesi += 1
    pulihkanTabrakan()
    local hum, root = badan()
    if root then
        hum:UnequipTools()
        hum:MoveTo(root.Position)
    end
    bStart.Text, bStart.BackgroundColor3 = "Start", W.papaya
    if penting then peringatan(pesan) else info(pesan) end
end

-- go to the zone; true = a target exists there
local function periksaZona(lewati, aktif)
    info("Heading to zone " .. ZONA)
    local cek, ketemu = 0, false
    local tiba, alasan = jalanKe(titikZona, 12, function()
        if os.clock() - cek >= 0.5 then
            cek, ketemu = os.clock(), (pohonTerdekat(lewati) or buahTarget(lewati)) ~= nil
        end
        return aktif() and not ketemu
    end)
    if ketemu then return true end
    if not tiba then return false, alasan end
    local batas = os.clock() + TUNGGU_ZONA
    while aktif() and os.clock() < batas do
        if pohonTerdekat(lewati) or buahTarget(lewati) then return true end
        task.wait(0.5)
    end
    return false
end

local function proses(id)
    local function aktif() return jalan and sesi == id end
    local lewati = {} -- failed attempts per tree; skipped after 2
    local sudahAntar = false
    local gagalFarm, gagalSimpan, macetZona = 0, 0, 0

    info("Waiting for the game to load")
    local batasSiap = os.clock() + 15
    while aktif() and os.clock() < batasSiap and not siap() do task.wait(0.1) end
    if not aktif() then return end

    local aman
    local function cariFarm()
        info("Teleporting to Farm")
        local pos = keFarm()
        if pos then return pos end
        respawn("Farm not found")
    end
    local respawnTerakhir = jumlahRespawn
    while aktif() do
        -- habis respawn: posisi Farm dicari ulang dari awal
        if respawnTerakhir ~= jumlahRespawn then
            respawnTerakhir, aman = jumlahRespawn, nil
        end
        local sebelumRespawn = jumlahRespawn

        if not badan() then
            info("Waiting for respawn")
            task.wait(1)
        elseif not aman then
            -- every server: teleport to Farm first, then walk; retry until it works
            aman = cariFarm()
            if aman then
                gagalFarm = 0
            elseif aktif() then
                gagalFarm += 1
                if gagalFarm >= 3 then
                    gagalFarm = 0
                    hopServer(aktif)
                end
                task.wait(1)
            end
        elseif membawa() then
            info("Carrying fruit to Farm")
            catatBuahLama()
            local tiba = jalanKe(aman, 4, function()
                if not (aktif() and membawa()) then return false end
                catatBuahLama()
                return true
            end)
            if jumlahRespawn ~= sebelumRespawn then continue end
            local batas = os.clock() + 2
            while aktif() and membawa() and os.clock() < batas do
                catatBuahLama()
                task.wait(0.1)
            end
            if not membawa() and badan() then
                local _, root = badan()
                if datar(root.Position, aman) > 15 then ambilLagi(aktif) end
                if not membawa() then
                    gagalSimpan = 0
                    sudahAntar = HOP_SETELAH_ANTAR
                end
            elseif membawa() and tiba then
                gagalSimpan += 1
                if gagalSimpan >= 3 then
                    gagalSimpan = 0
                    respawn("Fruit not secured")
                else
                    info("Fruit not secured, trying Farm again")
                    aman = nil
                end
            end
        elseif sudahAntar then
            -- back to the zone first, then leave this server
            info("Returning to zone " .. ZONA .. " before hop")
            jalanKe(titikZona, 12, aktif)
            if not aktif() then break end
            if jumlahRespawn ~= sebelumRespawn then continue end
            if badan() then
                hopServer(aktif)
                if not aktif() then break end
                info("Hop failed, retrying in 30 seconds")
                local batas = os.clock() + 5
                while aktif() and os.clock() < batas do task.wait(1) end
            end
        elseif buahTarget(lewati) then
            ambilBuahTanah(lewati, aktif)
        else
            local pohon = pohonTerdekat(lewati)
            if not pohon then
                local ada, alasan = periksaZona(lewati, aktif)
                if not aktif() then break end
                if jumlahRespawn ~= sebelumRespawn then
                    macetZona += 1
                    if macetZona >= 3 then
                        macetZona = 0
                        hopServer(aktif)
                    end
                    continue
                end
                macetZona = 0
                if not ada then
                    if alasan then info(alasan) end
                    if badan() then
                        hopServer(aktif)
                        if not aktif() then break end
                        -- hop failed: wait, then check targets again
                        info("Hop failed, retrying in 30 seconds")
                        local batas = os.clock() + 5
                        while aktif() and os.clock() < batas
                            and not pohonTerdekat(lewati) do
                            task.wait(1)
                        end
                    end
                end
            else
                local pusat = pohon:GetPivot().Position
                local radius = pohon:GetAttribute("TrunkRadius") or 2.4
                local _, root = badan()
                if not aktif() or not root then continue end
                local arah = Vector3.new(root.Position.X - pusat.X, 0, root.Position.Z - pusat.Z)
                arah = arah.Magnitude > 0.1 and arah.Unit or Vector3.new(1, 0, 0)
                info("Heading to tree")
                local sampai = jalanKe(pusat + arah * (radius + 2.5), 2.5, function()
                    local hum, r, char = badan()
                    if r and datar(r.Position, pusat) < 25 and not char:FindFirstChild("Axe") then
                        local kapak = player.Backpack:FindFirstChild("Axe")
                        if kapak then hum:EquipTool(kapak) end
                    end
                    return aktif() and pohon.Parent ~= nil
                        and pohon:GetAttribute("State") == "Standing"
                end)
                if jumlahRespawn ~= sebelumRespawn then
                    lewati[pohon] = (lewati[pohon] or 0) + 1
                    continue
                end
                if sampai then
                    task.wait() -- satu frame saja, lalu langsung ayun
                    pohon = pohonTerdekat(lewati, pusat, 8)
                    if pohon then
                        local nama = pohon:GetAttribute("Fruit")
                        local giantPas, khususPas = lolosGiant(pohon), lolosKhusus(pohon)
                        local ok, alasan = ayun(pohon, aktif)
                        local penebang = pohon:GetAttribute("FelledBy")
                        local milikku = not penebang or tostring(penebang) == tostring(player.UserId)
                        ambilGiant = giantPas
                        if ok and milikku and (giantPas or khususPas or cocok(pohon, MUTASI_PICKUP)) then
                            if not ambil(pusat, aktif, nama) and aktif() and badan() then
                                info("Pickup failed, moving to the next target")
                            end
                        elseif alasan == "lewati" then
                            lewati[pohon] = 2
                        elseif alasan then
                            respawn(alasan)
                        elseif not ok then
                            lewati[pohon] = (lewati[pohon] or 0) + 1
                        end
                    end
                elseif aktif() and badan() and pohon.Parent
                    and pohon:GetAttribute("State") == "Standing" then
                    lewati[pohon] = (lewati[pohon] or 0) + 1
                end
            end
        end
        task.wait()
    end
end

local function tekanStart()
    if jalan then return berhenti("Stopped") end
    if not ((ZONA_BUAH and next(MUTASI_KHUSUS)) or next(GIANT_KHUSUS)
        or (next(TEBANG) and (next(MUTASI_TEBANG) or next(GIANT_PILIHAN)))) then
        return peringatan("Select zones and mutations first")
    end
    tutupDaftar()
    jalan = true
    sesi += 1
    bStart.Text, bStart.BackgroundColor3 = "Stop", W.merah
    local id = sesi
    task.spawn(function()
        -- error apa pun: tunggu sebentar lalu jalankan lagi
        while jalan and sesi == id do
            local ok, err = pcall(proses, id)
            if not ok and jalan and sesi == id then
                info("Error, restarting: " .. tostring(err))
                warn("[PapayaHub]", err)
            end
            task.wait(3)
        end
    end)
end

sambung(bStart.Activated, function()
    tekanStart()
    SETTING.chopJalan = jalan
    simpan()
end)

-- disconnect / kick: coba masuk lagi tiap 10 detik
local sedangRejoin = false
sambung(game:GetService("GuiService").ErrorMessageChanged, function(pesan)
    if sedangRejoin or sedangHop or not jalan or pesan == "" then return end
    sedangRejoin = true
    task.spawn(function()
        while hidup and jalan do
            task.wait(10)
            antriLanjut()
            pcall(TeleportService.Teleport, TeleportService, game.PlaceId, player)
        end
        sedangRejoin = false
    end)
end)

task.spawn(function()
    while hidup do
        if jalan then pcall(tembusPohon) end
        task.wait(1)
    end
end)

if not (antri and adaFile) then
    info("Auto-run after hop: OFF (save as PapayaHub.lua or use autoexec)")
end

---------------- WEBHOOK ----------------
do
    local WEBHOOK_URL = "https://discord.com/api/webhooks/1588700962497765530/EEgSmSvpztxug_V5mqsweKA8sKo1cDtdVUf26ttKAiiuTdRFTcaU-g3iKIykk_D-zqfG" -- isi URL webhook Discord di sini

    local HttpService = game:GetService("HttpService")
    local kirimHttp = request or http_request
        or (syn and syn.request) or (http and http.request)
    local total = 0

    local function kirim(judul, isi)
        if WEBHOOK_URL == "" or not kirimHttp then return end
        task.spawn(function()
            local ok, res = pcall(kirimHttp, {
                Url = WEBHOOK_URL,
                Method = "POST",
                Headers = {["Content-Type"] = "application/json"},
                Body = HttpService:JSONEncode({
                    username = "Papaya Hub",
                    embeds = {{
                        title = judul,
                        description = isi,
                        color = 16747069,
                        timestamp = DateTime.now():ToIsoDate(),
                    }},
                }),
            })
            if not ok then
                warn("[PapayaHub] Webhook gagal:", res)
            elseif res and res.StatusCode and res.StatusCode >= 300 then
                warn("[PapayaHub] Webhook ditolak:", res.StatusCode, res.Body)
            end
        end)
    end

    -- semua buah di tas dan di tangan
    local function buahDiTas()
        local hasil = {}
        for _, wadah in ipairs({player:FindFirstChild("Backpack"), player.Character}) do
            for _, t in ipairs(wadah:GetChildren()) do
                if t:IsA("Tool") and t:GetAttribute("Fruit") then
                    table.insert(hasil, t)
                end
            end
        end
        return hasil
    end

    local sedangBawa = membawa()
    sambung(player:GetAttributeChangedSignal("CarriedFruit"), function()
        local sekarang = membawa()
        if sekarang == sedangBawa then return end
        sedangBawa = sekarang
        if not sekarang then return end

        -- mulai membawa: catat isi tas sekarang
        local karakter = player.Character
        local lama = {}
        local awal = buahDiTas()
        for _, t in ipairs(awal) do lama[t] = true end

        task.spawn(function()
            while hidup and membawa() do task.wait(0.1) end
            -- tunggu maksimal 5 detik sampai buah baru muncul di tas
            local batas = os.clock() + 5
            while hidup and player.Character == karakter and os.clock() < batas do
                local isiTas = buahDiTas()
                if #isiTas > #awal then
                    for _, t in ipairs(isiTas) do
                        if not lama[t] then
                            total += 1
                            local giant = tonumber(t:GetAttribute("Giant")) or 0
                            kirim("Buah masuk tas", table.concat({
                                "**Akun:** " .. player.Name,
                                "**Buah:** " .. tostring(t:GetAttribute("Fruit")),
                                "**Nama item:** " .. t.Name,
                                "**Mutasi:** " .. tostring(t:GetAttribute("Mutation") or "lihat nama item"),
                                "**Giant:** " .. (giant > 0 and giant .. "%" or "tidak"),
                                "**Buah di tas:** " .. #isiTas,
                                "**Total sesi ini:** " .. total,
                                "**Coklat:** " .. tostring(player:GetAttribute("Chocolate") or 0),
                                "**P:** " .. tostring(player:GetAttribute("TimePoints") or 0),
                            }, "\n"))
                            return
                        end
                    end
                end
                if membawa() then return end
                task.wait(0.2)
            end
        end)
    end)
end

---------------------------------------------------------------------------
-- WINDOW, WALKSPEED, ANTI AFK
---------------------------------------------------------------------------
local kecil = SETTING.kecil == true
local function aturUkuran()
    jendela.Size = UDim2.fromOffset(470, kecil and 42 or 388)
end
aturUkuran()
sambung(bKecil.Activated, function()
    kecil = not kecil
    SETTING.kecil = kecil
    aturUkuran()
    simpan()
end)

local p = SETTING.posisi
if type(p) == "table" and #p == 4 then
    jendela.Position = UDim2.fromOffset(
        math.clamp(p[1] * layar.X + p[2], 0, math.max(0, layar.X - 100)),
        math.clamp(p[3] * layar.Y + p[4], 0, math.max(0, layar.Y - 60)))
end
local geser = 0
sambung(jendela:GetPropertyChangedSignal("Position"), function()
    geser += 1
    local ini = geser
    task.delay(0.5, function()
        if ini ~= geser then return end
        local q = jendela.Position
        SETTING.posisi = {q.X.Scale, q.X.Offset, q.Y.Scale, q.Y.Offset}
        simpan()
    end)
end)

local humAktif, dasar, terpasang
sambung(game:GetService("RunService").Heartbeat, function()
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    if hum ~= humAktif then humAktif, terpasang = hum, nil end
    if hum.WalkSpeed == terpasang then return end
    dasar = hum.WalkSpeed
    if dasar > 0 then hum.WalkSpeed = dasar + TAMBAHAN_SPEED end
    terpasang = hum.WalkSpeed
end)

sambung(player.Idled, function()
    local vu = game:GetService("VirtualUser")
    vu:CaptureController()
    vu:ClickButton2(Vector2.new())
end)
task.spawn(function()
    while hidup do
        pcall(function()
            local vim = game:GetService("VirtualInputManager")
            vim:SendKeyEvent(true, Enum.KeyCode.F15, false, game)
            task.wait(0.1)
            vim:SendKeyEvent(false, Enum.KeyCode.F15, false, game)
        end)
        task.wait(60)
    end
end)

_G._HubCleanup = function()
    if jalan then berhenti("Closed") end
    hidup = false
    for _, k in ipairs(koneksi) do k:Disconnect() end
    if humAktif and humAktif.Parent and dasar then humAktif.WalkSpeed = dasar end
    gui:Destroy()
    _G._HubCleanup = nil
end
sambung(bTutup.Activated, function()
    pcall(_G._HubCleanup)
end)

-- every execute starts by itself after 3 seconds, so the game can load
info("Starting in 3 seconds...")
task.delay(0, function()
    if not hidup or jalan then return end
    tekanStart()
    SETTING.chopJalan = jalan
    simpan()
end)
