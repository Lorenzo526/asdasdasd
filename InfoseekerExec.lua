```
--[[
    InfoSeek v8.1
    dual source + clearer detail cards
    LeakCheck = detection
    ProxyNova COMB = plaintext when available
]]

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local HttpService      = game:GetService("HttpService")
local CoreGui          = game:GetService("CoreGui")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer      = Players.LocalPlayer

local CONFIG = {
    ESPEnabled  = true,
    RateLimitMs = 900,
}

local ESPObjects   = {}
local LeakCache    = {}
local Scanned      = {}
local GUI          = nil
local Scanning     = false
local SelectedUser = nil
local Spectating   = nil
local Camera       = workspace.CurrentCamera

local function httpGet(url)
    local ok, res = pcall(function()
        return game:HttpGet(url, true)
    end)
    return ok and res or nil
end

local function safeJson(str)
    local ok, data = pcall(HttpService.JSONDecode, HttpService, str)
    return ok and data or nil
end

local function checkLeaks(username)
    if Scanned[username] then
        return LeakCache[username]
    end
    Scanned[username] = true

    local result = {count = 0, records = {}}

    -- LeakCheck Public
    local lcRaw = httpGet("https://leakcheck.io/api/public?check=" .. HttpService:UrlEncode(username))
    if lcRaw then
        local data = safeJson(lcRaw)
        if data then
            local found = tonumber(data.found) or 0
            if found > 0 then
                result.count = result.count + found
                if type(data.sources) == "table" then
                    for _, src in ipairs(data.sources) do
                        table.insert(result.records, {
                            source   = "LeakCheck: " .. (src.name or "unknown"),
                            date     = src.date or "?",
                            email    = nil,
                            password = nil,
                            fields   = src.fields or data.fields,
                            type     = "source"
                        })
                    end
                else
                    table.insert(result.records, {
                        source   = "LeakCheck",
                        date     = "?",
                        email    = nil,
                        password = nil,
                        fields   = data.fields,
                        type     = "source"
                    })
                end
            end
        end
    end

    task.wait(0.35)

    -- ProxyNova COMB (plaintext)
    local pnRaw = httpGet("https://api.proxynova.com/comb?query=" .. HttpService:UrlEncode(username))
    if pnRaw then
        local data = safeJson(pnRaw)
        if data and type(data.lines) == "table" and #data.lines > 0 then
            local pnCount = tonumber(data.count) or #data.lines
            result.count = result.count + pnCount
            for _, line in ipairs(data.lines) do
                local email, password = line:match("^(.-):(.+)$")
                table.insert(result.records, {
                    source   = "ProxyNova COMB",
                    date     = "?",
                    email    = email or line,
                    password = password or "—",
                    raw      = line,
                    type     = "cred"
                })
            end
        end
    end

    LeakCache[username] = result
    return result
end

local function teleportTo(username)
    local target = Players:FindFirstChild(username)
    if not target or not target.Character then return end
    local hrp = target.Character:FindFirstChild("HumanoidRootPart")
    local myHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if hrp and myHrp then
        myHrp.CFrame = hrp.CFrame * CFrame.new(0, 0, 3)
    end
end

local function startSpectate(username)
    local target = Players:FindFirstChild(username)
    if not target or not target.Character then return end
    local hum = target.Character:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    Spectating = target
    Camera.CameraSubject = hum
end

local function stopSpectate()
    Spectating = nil
    if LocalPlayer.Character then
        local hum = LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if hum then Camera.CameraSubject = hum end
    end
end

local function createESP(player)
    if player == LocalPlayer or ESPObjects[player] then return end
    local char = player.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local bb = Instance.new("BillboardGui")
    bb.Name = "InfoSeekESP"
    bb.Adornee = hrp
    bb.Size = UDim2.new(0, 200, 0, 50)
    bb.StudsOffset = Vector3.new(0, 3, 0)
    bb.AlwaysOnTop = true
    bb.Parent = CoreGui

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 1, 0)
    label.BackgroundTransparency = 1
    label.Text = player.Name
    label.TextColor3 = Color3.fromRGB(0, 255, 128)
    label.TextStrokeTransparency = 0.4
    label.Font = Enum.Font.GothamBold
    label.TextSize = 14
    label.Parent = bb

    ESPObjects[player] = {gui = bb, label = label}
end

local function removeESP(player)
    if ESPObjects[player] then
        pcall(function() ESPObjects[player].gui:Destroy() end)
        ESPObjects[player] = nil
    end
end

local function clearAllESP()
    for p in pairs(ESPObjects) do removeESP(p) end
end

local function rebuildAllESP()
    clearAllESP()
    if not CONFIG.ESPEnabled then return end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") then
            createESP(plr)
        end
    end
end

local function updateESPLabels()
    for player, data in pairs(ESPObjects) do
        if not player.Parent or not player.Character then
            removeESP(player)
        else
            local info = LeakCache[player.Name]
            if info and info.count > 0 then
                data.label.Text = player.Name .. " [" .. info.count .. "]"
                data.label.TextColor3 = Color3.fromRGB(255, 60, 60)
            else
                data.label.Text = player.Name
                data.label.TextColor3 = Color3.fromRGB(0, 255, 128)
            end
        end
    end
end

local function createGUI()
    if GUI then GUI:Destroy() end

    local screen = Instance.new("ScreenGui")
    screen.Name = "InfoSeek"
    screen.ResetOnSpawn = false
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    screen.Parent = CoreGui

    local main = Instance.new("Frame")
    main.Size = UDim2.new(0, 620, 0, 480)
    main.Position = UDim2.new(0.5, -310, 0.5, -240)
    main.BackgroundColor3 = Color3.fromRGB(16, 16, 20)
    main.BorderSizePixel = 0
    main.Parent = screen
    Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)

    local titleBar = Instance.new("Frame")
    titleBar.Size = UDim2.new(1, 0, 0, 36)
    titleBar.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
    titleBar.BorderSizePixel = 0
    titleBar.Parent = main
    Instance.new("UICorner", titleBar).CornerRadius = UDim.new(0, 10)

    local title = Instance.new("TextLabel")
    title.Name = "Title"
    title.Size = UDim2.new(1, -50, 1, 0)
    title.Position = UDim2.new(0, 14, 0, 0)
    title.BackgroundTransparency = 1
    title.Text = "InfoSeek — dual (LeakCheck + COMB)"
    title.TextColor3 = Color3.fromRGB(230, 230, 240)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 15
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = titleBar

    local close = Instance.new("TextButton")
    close.Size = UDim2.new(0, 28, 0, 28)
    close.Position = UDim2.new(1, -32, 0, 4)
    close.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
    close.Text = "X"
    close.TextColor3 = Color3.fromRGB(220, 80, 80)
    close.Font = Enum.Font.GothamBold
    close.TextSize = 14
    close.Parent = titleBar
    Instance.new("UICorner", close).CornerRadius = UDim.new(0, 6)
    close.MouseButton1Click:Connect(function()
        stopSpectate()
        screen:Destroy()
        GUI = nil
    end)

    local listFrame = Instance.new("ScrollingFrame")
    listFrame.Name = "PlayerList"
    listFrame.Size = UDim2.new(0, 280, 1, -90)
    listFrame.Position = UDim2.new(0, 10, 0, 46)
    listFrame.BackgroundColor3 = Color3.fromRGB(12, 12, 16)
    listFrame.BorderSizePixel = 0
    listFrame.ScrollBarThickness = 3
    listFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
    listFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
    listFrame.Parent = main
    Instance.new("UICorner", listFrame).CornerRadius = UDim.new(0, 8)

    local listLayout = Instance.new("UIListLayout")
    listLayout.Padding = UDim.new(0, 4)
    listLayout.Parent = listFrame

    local listHeader = Instance.new("TextLabel")
    listHeader.Size = UDim2.new(1, -8, 0, 22)
    listHeader.BackgroundTransparency = 1
    listHeader.Text = "  LEAKED USERS  (SCAN ALL)"
    listHeader.TextColor3 = Color3.fromRGB(140, 140, 150)
    listHeader.Font = Enum.Font.GothamBold
    listHeader.TextSize = 11
    listHeader.TextXAlignment = Enum.TextXAlignment.Left
    listHeader.Parent = listFrame

    local detail = Instance.new("Frame")
    detail.Name = "Detail"
    detail.Size = UDim2.new(1, -310, 1, -90)
    detail.Position = UDim2.new(0, 300, 0, 46)
    detail.BackgroundColor3 = Color3.fromRGB(12, 12, 16)
    detail.BorderSizePixel = 0
    detail.Parent = main
    Instance.new("UICorner", detail).CornerRadius = UDim.new(0, 8)

    local detailTitle = Instance.new("TextLabel")
    detailTitle.Name = "DetailTitle"
    detailTitle.Size = UDim2.new(1, -16, 0, 28)
    detailTitle.Position = UDim2.new(0, 10, 0, 6)
    detailTitle.BackgroundTransparency = 1
    detailTitle.Text = "Select a player after scanning"
    detailTitle.TextColor3 = Color3.fromRGB(210, 210, 220)
    detailTitle.Font = Enum.Font.GothamBold
    detailTitle.TextSize = 14
    detailTitle.TextXAlignment = Enum.TextXAlignment.Left
    detailTitle.Parent = detail

    local detailBody = Instance.new("ScrollingFrame")
    detailBody.Name = "DetailBody"
    detailBody.Size = UDim2.new(1, -16, 1, -42)
    detailBody.Position = UDim2.new(0, 8, 0, 36)
    detailBody.BackgroundTransparency = 1
    detailBody.ScrollBarThickness = 3
    detailBody.CanvasSize = UDim2.new(0, 0, 0, 0)
    detailBody.AutomaticCanvasSize = Enum.AutomaticSize.Y
    detailBody.Parent = detail

    local bodyLayout = Instance.new("UIListLayout")
    bodyLayout.Padding = UDim.new(0, 6)
    bodyLayout.Parent = detailBody

    local scanBtn = Instance.new("TextButton")
    scanBtn.Name = "ScanBtn"
    scanBtn.Size = UDim2.new(0, 140, 0, 32)
    scanBtn.Position = UDim2.new(0, 10, 1, -40)
    scanBtn.BackgroundColor3 = Color3.fromRGB(0, 130, 255)
    scanBtn.Text = "SCAN ALL"
    scanBtn.TextColor3 = Color3.new(1, 1, 1)
    scanBtn.Font = Enum.Font.GothamBold
    scanBtn.TextSize = 13
    scanBtn.Parent = main
    Instance.new("UICorner", scanBtn).CornerRadius = UDim.new(0, 6)

    local espBtn = Instance.new("TextButton")
    espBtn.Name = "EspBtn"
    espBtn.Size = UDim2.new(0, 90, 0, 32)
    espBtn.Position = UDim2.new(0, 160, 1, -40)
    espBtn.BackgroundColor3 = Color3.fromRGB(40, 170, 90)
    espBtn.Text = "ESP ON"
    espBtn.TextColor3 = Color3.new(1, 1, 1)
    espBtn.Font = Enum.Font.GothamBold
    espBtn.TextSize = 13
    espBtn.Parent = main
    Instance.new("UICorner", espBtn).CornerRadius = UDim.new(0, 6)

    local stopSpecBtn = Instance.new("TextButton")
    stopSpecBtn.Size = UDim2.new(0, 110, 0, 32)
    stopSpecBtn.Position = UDim2.new(0, 260, 1, -40)
    stopSpecBtn.BackgroundColor3 = Color3.fromRGB(180, 60, 60)
    stopSpecBtn.Text = "STOP SPECTATE"
    stopSpecBtn.TextColor3 = Color3.new(1, 1, 1)
    stopSpecBtn.Font = Enum.Font.GothamBold
    stopSpecBtn.TextSize = 12
    stopSpecBtn.Parent = main
    Instance.new("UICorner", stopSpecBtn).CornerRadius = UDim.new(0, 6)
    stopSpecBtn.MouseButton1Click:Connect(stopSpectate)

    local function clearDetail()
        for _, c in ipairs(detailBody:GetChildren()) do
            if c:IsA("Frame") or c:IsA("TextLabel") then c:Destroy() end
        end
    end

    local function showDetail(username)
        clearDetail()
        local info = LeakCache[username] or {count = 0, records = {}}
        detailTitle.Text = username .. "  (" .. info.count .. " hits)"

        if info.count == 0 then
            local empty = Instance.new("TextLabel")
            empty.Size = UDim2.new(1, 0, 0, 40)
            empty.BackgroundTransparency = 1
            empty.Text = "No hits from either source"
            empty.TextColor3 = Color3.fromRGB(140, 140, 150)
            empty.Font = Enum.Font.Gotham
            empty.TextSize = 13
            empty.Parent = detailBody
            return
        end

        local hasCred = false
        for _, rec in ipairs(info.records) do
            if rec.type == "cred" then hasCred = true break end
        end

        if not hasCred then
            local note = Instance.new("TextLabel")
            note.Size = UDim2.new(1, -4, 0, 36)
            note.BackgroundColor3 = Color3.fromRGB(40, 30, 20)
            note.BorderSizePixel = 0
            note.Text = "  LeakCheck found hits but ProxyNova has no plaintext for this name"
            note.TextColor3 = Color3.fromRGB(255, 180, 80)
            note.Font = Enum.Font.Gotham
            note.TextSize = 12
            note.TextXAlignment = Enum.TextXAlignment.Left
            note.Parent = detailBody
            Instance.new("UICorner", note).CornerRadius = UDim.new(0, 5)
        end

        for i, rec in ipairs(info.records) do
            local isCred = rec.type == "cred"
            local card = Instance.new("Frame")
            card.Size = UDim2.new(1, -4, 0, isCred and 82 or 58)
            card.BackgroundColor3 = isCred and Color3.fromRGB(20, 35, 25) or Color3.fromRGB(22, 22, 28)
            card.BorderSizePixel = 0
            card.Parent = detailBody
            Instance.new("UICorner", card).CornerRadius = UDim.new(0, 6)

            local src = Instance.new("TextLabel")
            src.Size = UDim2.new(1, -12, 0, 18)
            src.Position = UDim2.new(0, 8, 0, 4)
            src.BackgroundTransparency = 1
            src.Text = "[" .. i .. "] " .. (rec.source or "?")
            src.TextColor3 = isCred and Color3.fromRGB(0, 255, 140) or Color3.fromRGB(255, 90, 90)
            src.Font = Enum.Font.GothamBold
            src.TextSize = 12
            src.TextXAlignment = Enum.TextXAlignment.Left
            src.Parent = card

            if isCred then
                local emailLbl = Instance.new("TextLabel")
                emailLbl.Size = UDim2.new(1, -12, 0, 18)
                emailLbl.Position = UDim2.new(0, 8, 0, 26)
                emailLbl.BackgroundTransparency = 1
                emailLbl.Text = "EMAIL: " .. tostring(rec.email or "—")
                emailLbl.TextColor3 = Color3.fromRGB(200, 200, 210)
                emailLbl.Font = Enum.Font.Gotham
                emailLbl.TextSize = 12
                emailLbl.TextXAlignment = Enum.TextXAlignment.Left
                emailLbl.Parent = card

                local passLbl = Instance.new("TextLabel")
                passLbl.Size = UDim2.new(1, -12, 0, 20)
                passLbl.Position = UDim2.new(0, 8, 0, 48)
                passLbl.BackgroundTransparency = 1
                passLbl.Text = "PASSWORD: " .. tostring(rec.password or "—")
                passLbl.TextColor3 = Color3.fromRGB(0, 255, 160)
                passLbl.Font = Enum.Font.GothamBold
                passLbl.TextSize = 13
                passLbl.TextXAlignment = Enum.TextXAlignment.Left
                passLbl.Parent = card
            else
                local fieldTxt = "fields: "
                if type(rec.fields) == "table" then
                    fieldTxt = fieldTxt .. table.concat(rec.fields, ", ")
                else
                    fieldTxt = fieldTxt .. tostring(rec.fields or "—")
                end
                local fieldLbl = Instance.new("TextLabel")
                fieldLbl.Size = UDim2.new(1, -12, 0, 28)
                fieldLbl.Position = UDim2.new(0, 8, 0, 24)
                fieldLbl.BackgroundTransparency = 1
                fieldLbl.Text = fieldTxt
                fieldLbl.TextColor3 = Color3.fromRGB(180, 180, 190)
                fieldLbl.Font = Enum.Font.Gotham
                fieldLbl.TextSize = 12
                fieldLbl.TextXAlignment = Enum.TextXAlignment.Left
                fieldLbl.TextWrapped = true
                fieldLbl.Parent = card
            end
        end
    end

    local function refreshList()
        for _, c in ipairs(listFrame:GetChildren()) do
            if c:IsA("Frame") or c:IsA("TextButton") then c:Destroy() end
        end

        local leakedCount = 0
        for name, info in pairs(LeakCache) do
            if info.count > 0 then leakedCount += 1 end

            local row = Instance.new("Frame")
            row.Size = UDim2.new(1, -6, 0, 32)
            row.BackgroundColor3 = (SelectedUser == name) and Color3.fromRGB(50, 50, 70) or Color3.fromRGB(26, 26, 32)
            row.BorderSizePixel = 0
            row.Parent = listFrame
            Instance.new("UICorner", row).CornerRadius = UDim.new(0, 5)

            local nameBtn = Instance.new("TextButton")
            nameBtn.Size = UDim2.new(1, -110, 1, 0)
            nameBtn.BackgroundTransparency = 1
            nameBtn.Text = "  " .. name
            nameBtn.TextColor3 = Color3.fromRGB(220, 220, 230)
            nameBtn.Font = Enum.Font.Gotham
            nameBtn.TextSize = 13
            nameBtn.TextXAlignment = Enum.TextXAlignment.Left
            nameBtn.Parent = row
            nameBtn.MouseButton1Click:Connect(function()
                SelectedUser = name
                showDetail(name)
                refreshList()
            end)

            local badge = Instance.new("TextLabel")
            badge.Size = UDim2.new(0, 24, 0, 20)
            badge.Position = UDim2.new(1, -108, 0.5, -10)
            badge.BackgroundColor3 = info.count > 0 and Color3.fromRGB(200, 50, 50) or Color3.fromRGB(50, 50, 60)
            badge.Text = tostring(info.count)
            badge.TextColor3 = Color3.new(1, 1, 1)
            badge.Font = Enum.Font.GothamBold
            badge.TextSize = 11
            badge.Parent = row
            Instance.new("UICorner", badge).CornerRadius = UDim.new(0, 4)

            local tpBtn = Instance.new("TextButton")
            tpBtn.Size = UDim2.new(0, 36, 0, 22)
            tpBtn.Position = UDim2.new(1, -78, 0.5, -11)
            tpBtn.BackgroundColor3 = Color3.fromRGB(0, 120, 200)
            tpBtn.Text = "TP"
            tpBtn.TextColor3 = Color3.new(1, 1, 1)
            tpBtn.Font = Enum.Font.GothamBold
            tpBtn.TextSize = 11
            tpBtn.Parent = row
            Instance.new("UICorner", tpBtn).CornerRadius = UDim.new(0, 4)
            tpBtn.MouseButton1Click:Connect(function() teleportTo(name) end)

            local specBtn = Instance.new("TextButton")
            specBtn.Size = UDim2.new(0, 36, 0, 22)
            specBtn.Position = UDim2.new(1, -38, 0.5, -11)
            specBtn.BackgroundColor3 = Color3.fromRGB(140, 60, 180)
            specBtn.Text = "SPEC"
            specBtn.TextColor3 = Color3.new(1, 1, 1)
            specBtn.Font = Enum.Font.GothamBold
            specBtn.TextSize = 10
            specBtn.Parent = row
            Instance.new("UICorner", specBtn).CornerRadius = UDim.new(0, 4)
            specBtn.MouseButton1Click:Connect(function() startSpectate(name) end)
        end

        title.Text = "InfoSeek — " .. leakedCount .. " leaked (dual)"
    end

    scanBtn.MouseButton1Click:Connect(function()
        if Scanning then return end
        Scanning = true
        scanBtn.Text = "SCANNING..."
        scanBtn.BackgroundColor3 = Color3.fromRGB(70, 70, 80)

        local list = {}
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                table.insert(list, plr.Name)
            end
        end

        task.spawn(function()
            for i, name in ipairs(list) do
                scanBtn.Text = "SCAN " .. i .. "/" .. #list
                checkLeaks(name)
                refreshList()
                updateESPLabels()
                task.wait(CONFIG.RateLimitMs / 1000)
            end
            Scanning = false
            scanBtn.Text = "SCAN ALL"
            scanBtn.BackgroundColor3 = Color3.fromRGB(0, 130, 255)
            refreshList()
        end)
    end)

    espBtn.MouseButton1Click:Connect(function()
        CONFIG.ESPEnabled = not CONFIG.ESPEnabled
        if CONFIG.ESPEnabled then
            espBtn.Text = "ESP ON"
            espBtn.BackgroundColor3 = Color3.fromRGB(40, 170, 90)
            rebuildAllESP()
            updateESPLabels()
        else
            espBtn.Text = "ESP OFF"
            espBtn.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
            clearAllESP()
        end
    end)

    local dragging, dragStart, startPos
    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
        end
    end)
    titleBar.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
                                      startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)

    GUI = screen
end

Players.PlayerAdded:Connect(function(plr)
    plr.CharacterAdded:Connect(function()
        task.wait(0.5)
        if CONFIG.ESPEnabled then createESP(plr) end
    end)
end)

Players.PlayerRemoving:Connect(function(plr)
    removeESP(plr)
    if Spectating == plr then stopSpectate() end
end)

for _, plr in ipairs(Players:GetPlayers()) do
    if plr ~= LocalPlayer then
        if plr.Character then
            task.delay(0.4, function()
                if CONFIG.ESPEnabled then createESP(plr) end
            end)
        end
        plr.CharacterAdded:Connect(function()
            task.wait(0.5)
            if CONFIG.ESPEnabled then createESP(plr) end
        end)
    end
end

RunService.RenderStepped:Connect(function()
    if CONFIG.ESPEnabled then updateESPLabels() end
end)

createGUI()
print("[InfoSeek v8.1] dual — LeakCheck hits + ProxyNova plaintext when available")
```
