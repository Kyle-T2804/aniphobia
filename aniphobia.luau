local library = loadstring(game:HttpGet("https://raw.githubusercontent.com/pubmain/LinoriaLib/refs/heads/main/Library.lua"))() 
local thememanager = loadstring(game:HttpGet("https://raw.githubusercontent.com/pubmain/LinoriaLib/refs/heads/main/addons/ThemeManager.lua"))() 
local savemanager = loadstring(game:HttpGet("https://raw.githubusercontent.com/pubmain/LinoriaLib/refs/heads/main/addons/SaveManager.lua"))() 

local options = library.Options
local toggles = library.Toggles
library.ToggleKeybind = "Del"

local execname = identifyexecutor() or "Hub"

local window = library:CreateWindow({
	Title = "Aniphobia | " .. execname,
	Center = true,
	AutoShow = true,
	Resizable = true,
	ShowCustomCursor = true,
	UnlockMouseWhileOpen = true,
	TabPadding = 4,
	MenuFadeTime = 0.5,
	NotifySide = "Right",
	ShowToggleFrameInKeybinds = true,
})

local tabs = {
    main = window:AddTab("Aim"),
    guns = window:AddTab("Guns"),
    melee = window:AddTab("Melee"),
    autofarm = window:AddTab("Autofarm"),
    visuals = window:AddTab("Visuals"),
    world = window:AddTab("World"),
    vehicle = window:AddTab("Vehicle"),
    config = window:AddTab("Configs")
}

local main = tabs.main:AddLeftGroupbox("Targeting")
local circleGroup = tabs.main:AddRightGroupbox("Field of view")
local profileGroup = tabs.guns:AddRightGroupbox("Weapon profiles")
local itemteleports = tabs.world:AddRightTabbox()
local poiteleports = tabs.world:AddRightGroupbox("Location teleport")
local objectvisuals = tabs.visuals:AddLeftTabbox()
local placementVisuals = tabs.visuals:AddRightTabbox()
local lightingGroup = tabs.world:AddLeftGroupbox("World lighting")
local misc = tabs.world:AddLeftGroupbox("Miscellaneous")

local lighting = cloneref(game:GetService("Lighting"))
local runserv = cloneref(game:GetService("RunService"))
local startergui = cloneref(game:GetService("StarterGui"))
local localplayer = cloneref(game:GetService("Players")).LocalPlayer
local character = localplayer.Character
local players = game:GetService("Players")
local input = game:GetService("UserInputService")
local overlay = Instance.new("ScreenGui")
overlay.Name = "AniphobiaOverlay"
overlay.ResetOnSpawn = false
overlay.IgnoreGuiInset = true
overlay.ScreenInsets = Enum.ScreenInsets.None
overlay.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
overlay.Parent = localplayer:WaitForChild("PlayerGui")

local function create(class, parent, properties)
    local item = Instance.new(class)
    for key, value in properties do item[key] = value end
    item.Parent = parent
    return item
end

-- Linoria returns the slider controller but keeps its input frame private.
-- Look only at the frames added by this call, including sliders in hidden tabs.
local editing
local function cancelEdit()
    if editing then
        local box = editing
        editing = nil
        box:Destroy()
    end
end

local function parseSliderValue(slider, text)
    local value = tonumber((text:gsub(",", ".")))
    if not value or value ~= value or math.abs(value) == math.huge then return nil end
    local precision = 10 ^ slider.Rounding
    local maximum = slider.AllowOverflow and math.huge or slider.Max
    if value == slider.ScaleBase and value >= slider.Min and value <= maximum then
        return value, value
    end
    local scaled = math.clamp(value, slider.Min, maximum) * precision
    if math.abs(scaled) == math.huge then return nil end
    return math.clamp(math.round(scaled) / precision, slider.Min, maximum), value
end

-- Keep the drag scale fixed. Linoria clamps SetValue and draws an unbounded
-- fill, so extend the scale only while setting or displaying a larger number.
local function allowTypedOverflow(slider)
    slider.AllowOverflow = true
    local display, setValue = slider.Display, slider.SetValue
    function slider:Display()
        local maximum = self.Max
        self.Max = math.max(maximum, self.Value)
        display(self)
        self.Max = maximum
    end
    function slider:SetValue(raw)
        if self.Disabled then return end
        local value = parseSliderValue(self, tostring(raw))
        if value == nil then return end
        if value <= self.Max then return setValue(self, value) end
        self.Value = value
        self:Display()
        library:SafeCallback(self.Callback, value)
        library:SafeCallback(self.Changed, value)
    end
end

-- Keep native numbers in profiles and in the drag handler. Only format and
-- parse relative units when the current item has a usable reference value.
local function unitPicker(group, id, title, native)
    local units = {mode = "Multiplier", sliders = {}}
    local modes = {"Multiplier", "Percent change"}
    if native then table.insert(modes, "Original units") end
    group:AddDropdown(id, {
        Text = title, Values = modes, Default = units.mode,
        Tooltip = "1× keeps the original value. 2× adds 100%. Changing units leaves saved values alone.",
        Callback = function(mode)
            cancelEdit()
            units.mode = mode
            for _, control in units.sliders do control:Display() end
        end,
    })
    return units
end

local function useUnits(control, units)
    control.ScaleUnits = units
    table.insert(units.sliders, control)
    return control
end

local function relativeBase(slider)
    local base = slider.ScaleBase
    if slider.ScaleUnits and slider.ScaleUnits.mode ~= "Original units"
        and base and base ~= 0 and math.abs(base) < math.huge then return base end
end

local function scaleText(value, base, mode, exact)
    local precision = exact and "%.12g" or "%.6g"
    if mode == "Multiplier" then
        return value == 0 and "0×" or string.format(precision, value / base) .. "×"
    end
    local delta = (value - base) / base * 100
    if delta == 0 then return "0%" end
    return (delta > 0 and "+" or "") .. string.format(precision, delta) .. "%"
end

local function nativeText(control, value)
    local base = relativeBase(control)
    if not base then return nil end
    local label = control.Text:gsub(" %([^()]+%)$", "")
    return label .. "  " .. scaleText(value, base, control.ScaleUnits.mode)
end

local function entryText(slider, value)
    local base = relativeBase(slider)
    return base and scaleText(value, base, slider.ScaleUnits.mode, true) or tostring(value)
end

local function parseEntry(slider, text)
    local base = relativeBase(slider)
    if not base then return parseSliderValue(slider, text) end
    local multiplier = slider.ScaleUnits.mode == "Multiplier"
    text = text:lower():gsub("%s+$", ""):gsub("×$", "x"):gsub("−", "-")
    local suffix = text:sub(-1)
    if suffix == "x" or suffix == "%" then
        multiplier = suffix == "x"
        text = text:sub(1, -2)
    end
    local n = tonumber((text:gsub(",", ".")))
    if not n then return nil end
    local factor = if multiplier then n else (n + 100) / 100
    local value = factor * base
    return parseSliderValue(slider, tostring(value))
end

local function editSlider(slider, bar)
    if slider.Disabled or not slider.Visible or library:MouseIsOverOpenedFrame() then return end
    cancelEdit()
    local initial = entryText(slider, slider.Value)
    local box = create("TextBox", bar, {
        Name = "ExactValue", Text = initial,
        ClearTextOnFocus = false,
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = library.MainColor,
        BorderColor3 = library.AccentColor, TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.Code, TextSize = 13, ZIndex = 30,
    })
    editing = box
    box.FocusLost:Connect(function(enter)
        if editing ~= box then return end
        local text = box.Text
        cancelEdit()
        if not enter or slider.Disabled or not slider.Visible or text == initial then return end
        local value, requested = parseEntry(slider, text)
        if value == nil then
            library:Notify("Enter a finite number.")
            return
        end
        if requested < slider.Min or (not slider.AllowOverflow and requested > slider.Max) then
            local limit = entryText(slider, value) .. (relativeBase(slider) and "" or slider.Suffix or "")
            library:Notify("Adjusted to the allowed limit of " .. limit .. ".")
        end
        slider:SetValue(value)
        library:AttemptSave()
    end)
    box:CaptureFocus()
    box.CursorPosition = #box.Text + 1
    box.SelectionStart = 1
end

local function addSlider(group, id, info)
    local container = group.Container
    local existing = {}
    for _, child in container:GetChildren() do existing[child] = true end
    local hint = "Right-click to type. Enter applies, Esc cancels."
    if info.AllowOverflow then
        hint ..= " Typed values can exceed the drag range."
    elseif not info.DynamicLimits then
        hint ..= " Range " .. info.Min .. " to " .. info.Max .. "."
    end
    info.Tooltip = info.Tooltip and (info.Tooltip .. " " .. hint) or hint
    local slider = group:AddSlider(id, info)
    if info.AllowOverflow then allowTypedOverflow(slider) end
    for _, outer in container:GetChildren() do
        if existing[outer] or not outer:IsA("Frame") then continue end
        local bar = outer:FindFirstChildOfClass("Frame")
        if bar and bar:FindFirstChildOfClass("TextLabel") then
            bar.InputBegan:Connect(function(event)
                if event.UserInputType == Enum.UserInputType.MouseButton2 then editSlider(slider, bar) end
            end)
            break
        end
    end
    return slider
end

library:GiveSignal(input.InputBegan:Connect(function(event)
    if editing and event.KeyCode == Enum.KeyCode.Escape then cancelEdit() end
end))

-- Control IDs are stable so saved configurations remain independent per category.
local function controls(group, state, prefix)
    state.revision = state.revision or 0
    local function bind(key, label, default, id)
        state[key] = default
        return prefix .. (id or key), {
            Text = label, Default = default,
            Callback = function(value)
                state[key] = value
                state.revision += 1
            end,
        }
    end
    local function toggle(key, label, default, id)
        group:AddToggle(bind(key, label, default, id))
    end
    local function slider(key, label, default, min, max, decimals, id)
        local index, args = bind(key, label, default, id)
        args.Min, args.Max, args.Rounding, args.Compact = min, max, decimals or 0, true
        args.AllowOverflow = key == "range" or key == "limit" or key == "width"
            or key == "textSize" or key == "barWidth" or key == "fovwidth"
        addSlider(group, index, args)
    end
    local function color(key, label, default)
        local index, args = bind(key, label, default)
        args.Title = label
        group:AddLabel(label):AddColorPicker(index, args)
    end
    local function choice(key, label, values, default)
        local index, args = bind(key, label, default)
        args.Values, args.Multi = values, false
        group:AddDropdown(index, args)
    end
    local parent = group
    local function when(key)
        group = parent
        if not key then return end
        group = parent:AddDependencyBox()
        local id = prefix .. key
        group:SetupDependencies({{toggles[id], true}})
    end
    return toggle, slider, color, choice, when
end

-- Autofarm
do
    local panel = tabs.autofarm:AddLeftGroupbox("Controls")
    local settings = tabs.autofarm:AddRightGroupbox("Preferences")

    -- ── Remote lookup ──────────────────────────────────────────────
    local replicatedStorage = game:GetService("ReplicatedStorage")
    local remotesFolder     = replicatedStorage:FindFirstChild("Remotes")
    local inflictEvent      = remotesFolder and remotesFolder:FindFirstChild("InflictTarget")

    if not inflictEvent then
        warn("[Autofarm] InflictTarget remote not found — autofarm will not work.")
    end

    -- ── Loop state ────────────────────────────────────────────────
    local running    = false
    local loopThread = nil
    local debugPrint = false

    -- ── Payload builder ───────────────────────────────────────────
    -- ClientHitSize uses the target's real head size. Diagnostic confirmed
    -- sizes vary (2×1×1 for most, but 1.74×0.87×0.87 and 2.392×1.196×1.196
    -- exist) — a hardcoded value would silently skip those targets.
    local function makePayload(headSize)
        return {
            {
                ChargeLevel   = 0,
                ClientHitSize = headSize,
                Distance      = 0.97081500291824,
                ModuleName    = "1",
                BulletId      = "11,32|Bullet_{87C!+ 4 C 6 - 8 3 7 3 - 4 6 5 1!1 E D E - 0 A A F 1 C A D 5 7 D 6 }"
            },
            {
                ChargeLevel   = false,
                ClientHitSize = false,
                Distance      = false,
                ModuleName    = false,
                BulletId      = true
            }
        }
    end

    -- ── Helpers ───────────────────────────────────────────────────
    local function findGun(name)
        if not name then return end
        local char = localplayer.Character
        if char then
            local tool = char:FindFirstChild(name)
            if tool and tool:IsA("Tool") then return tool end
        end
        local bag = localplayer:FindFirstChildOfClass("Backpack")
        if bag then
            local tool = bag:FindFirstChild(name)
            if tool and tool:IsA("Tool") then return tool end
        end
    end

    local function collectTargets(range, priority)
        local folder = workspace:FindFirstChild("Waifus")
        if not folder then return {} end

        local char     = localplayer.Character
        local selfRoot = char and char:FindFirstChild("HumanoidRootPart")
        local targets  = {}

        for _, model in folder:GetChildren() do
            if not model:IsA("Model") then continue end
            local hum = model:FindFirstChildOfClass("Humanoid")
            if not hum or hum.Health <= 0 then continue end
            local head = model:FindFirstChild("Head")
            if not head or not head:IsA("BasePart") then continue end

            local root = model:FindFirstChild("HumanoidRootPart")
            local dist = (selfRoot and root)
                and (root.Position - selfRoot.Position).Magnitude
                or math.huge

            if range and range > 0 and dist > range then continue end

            table.insert(targets, {
                head     = head,
                health   = hum.Health,
                distance = dist,
            })
        end

        if priority == "Lowest health" then
            table.sort(targets, function(a, b) return a.health < b.health end)
        elseif priority == "Highest health" then
            table.sort(targets, function(a, b) return a.health > b.health end)
        else
            table.sort(targets, function(a, b) return a.distance < b.distance end)
        end

        return targets
    end

    -- ── Kill loop ─────────────────────────────────────────────────
    local function killLoop()
        while running do
            local gunName  = options.autofarmGun.Value
            local range    = options.autofarmRange.Value or 0
            local priority = options.autofarmPriority.Value or "Nearest"
            local interval = options.autofarmInterval.Value or 0.1

            local gun = gunName and findGun(gunName)
            if gun and inflictEvent then
                local targets = collectTargets(range, priority)
                for _, target in targets do
                    if not running then break end
                    local head = target.head
                    if head and head.Parent then
                        local size = head.Size
                        -- Guard against invalid / zero sizes
                        if not (size and size.X > 0 and size.Y > 0 and size.Z > 0) then
                            size = Vector3.new(2, 1, 1)
                        end
                        if debugPrint then
                            print(("[Autofarm] %s → %s  size=(%.2f, %.2f, %.2f)"):format(
                                gunName, head.Parent.Name, size.X, size.Y, size.Z))
                        end
                        pcall(function()
                            inflictEvent:FireServer("Gun", gun, head, makePayload(size))
                        end)
                    end
                end
            end

            task.wait(interval)
        end
    end

    -- ── Toggle (wired to the loop) ────────────────────────────────
    local toggle = panel:AddToggle("autofarmEnabled", {
        Text = "Autofarm", Default = false,
        Callback = function(value)
            if value then
                if running then return end
                if not inflictEvent then
                    library:Notify("InflictTarget remote not found.")
                    task.defer(function()
                        toggles.autofarmEnabled:SetValue(false)
                    end)
                    return
                end
                running    = true
                loopThread = task.spawn(killLoop)
            else
                running = false
                if loopThread then
                    task.cancel(loopThread)
                    loopThread = nil
                end
            end
        end,
    })
    toggle:AddKeyPicker("autofarmKey", {
        Text = "Autofarm", Default = "K", Mode = "Toggle", SyncToggleState = true,
    })
    panel:AddLabel("Hits use each target's real head size for ClientHitSize.", true)
    panel:AddDivider()

    -- ── Gun dropdown (unchanged) ──────────────────────────────────
    local preferred, refreshing
    local guns = panel:AddDropdown("autofarmGun", {
        Text = "Gun", Values = {}, AllowNull = true, Searchable = true,
        Callback = function(name)
            if not refreshing then preferred = name end
        end,
    })
    local inventory = panel:AddLabel("No guns found.", true)

    local function refresh()
        if library.Unloaded then return end
        local names, seen = {}, {}
        local function collect(container)
            if not container then return end
            for _, item in container:GetChildren() do
                if item:IsA("Tool") and item:FindFirstChild("GunClient") and not seen[item.Name] then
                    seen[item.Name] = true
                    table.insert(names, item.Name)
                end
            end
        end
        collect(localplayer:FindFirstChildOfClass("Backpack"))
        collect(localplayer.Character)
        table.sort(names)
        local changed = #names ~= #guns.Values
        for i, name in names do
            if guns.Values[i] ~= name then changed = true break end
        end
        if not changed then return end
        refreshing = true
        guns:SetValues(names)
        local selection = seen[preferred] and preferred or nil
        if guns.Value ~= selection then guns:SetValue(selection) end
        guns:Display()
        refreshing = false
        inventory:SetText(#names == 0 and "No guns found." or
            (#names == 1 and "1 gun available" or #names .. " guns available"))
    end

    local queued, added, removing
    local function queueRefresh(item)
        if queued or library.Unloaded then return end
        if item and item.Name ~= "GunClient" and not item:IsA("Tool") and not item:IsA("Backpack") then return end
        queued = true
        task.defer(function()
            queued = false
            refresh()
        end)
    end
    local function watchCharacter()
        if added then added:Disconnect() end
        if removing then removing:Disconnect() end
        local char = localplayer.Character
        if char then
            added    = char.DescendantAdded:Connect(queueRefresh)
            removing = char.DescendantRemoving:Connect(queueRefresh)
        end
        queueRefresh()
    end
    library:GiveSignal(localplayer.DescendantAdded:Connect(queueRefresh))
    library:GiveSignal(localplayer.DescendantRemoving:Connect(queueRefresh))
    library:GiveSignal(localplayer:GetPropertyChangedSignal("Character"):Connect(watchCharacter))
    library:OnUnload(function()
        if added then added:Disconnect() end
        if removing then removing:Disconnect() end
        running = false
        if loopThread then task.cancel(loopThread) loopThread = nil end
    end)
    watchCharacter()
    refresh()

    -- ── Preferences ───────────────────────────────────────────────
    settings:AddDropdown("autofarmPriority", {
        Text = "Priority", Values = {"Nearest", "Lowest health", "Highest health"}, Default = "Nearest",
    })
    addSlider(settings, "autofarmInterval", {
        Text = "Cycle interval", Min = 0.05, Max = 5, Default = 0.1, Rounding = 2, Suffix = " s", Compact = true,
    })
    addSlider(settings, "autofarmRange", {
        Text = "Range (0 = unlimited)", Min = 0, Max = 10000, Default = 0, Rounding = 0, Suffix = " studs", Compact = true,
    })
    settings:AddToggle("autofarmDebug", {
        Text = "Print fired head sizes (debug)", Default = false,
        Callback = function(v) debugPrint = v end,
    })
    settings:AddButton("Reset preferences", function()
        options.autofarmPriority:SetValue("Nearest")
        options.autofarmInterval:SetValue(0.1)
        options.autofarmRange:SetValue(0)
    end)
end

local function waifus()
    return workspace:FindFirstChild("Waifus")
end

local stopAim, stopESP

local walkspeedcon
local jumppowercon
local stopWorld
local staffdetectorcon
local meleeauracon

local lootfolder = game:GetService("Workspace"):FindFirstChild("LootItems", true) -- hopefully only one loot folder
local ammofolder = game:GetService("Workspace"):FindFirstChild("AmmoBoxes")
local vehiclefolder = game:GetService("Workspace"):FindFirstChild("Vehicles")
local ogcframe

local oldlighting = {
    Ambient = lighting.Ambient,
    OutdoorAmbient = lighting.OutdoorAmbient,
    Brightness = lighting.Brightness,
    ClockTime = lighting.ClockTime,
    FogColor = lighting.FogColor,
    FogStart = lighting.FogStart,
    FogEnd = lighting.FogEnd,
    GlobalShadows = lighting.GlobalShadows,
    ColorShift_Top = lighting.ColorShift_Top,
    ColorShift_Bottom = lighting.ColorShift_Bottom,
    EnvironmentDiffuseScale = lighting.EnvironmentDiffuseScale,
    EnvironmentSpecularScale = lighting.EnvironmentSpecularScale,
    ShadowSoftness = lighting.ShadowSoftness
}

local newlighting = table.clone(oldlighting)

local pois = { -- idfk what to call them, tried to sort by biome
    Spawn = CFrame.new(5987.57031, 16.5, 1156.05176, 1, 0, 0, 0, 1, 0, 0, 0, 1),
    Chruch = CFrame.new(2801.84644, 115.682617, -3469.67188, 1, -1.10121211e-10, 1.09368284e-05, 1.09052239e-10, 1, 9.77408021e-08, -1.09368284e-05, -9.77408021e-08, 1),
    Garage = CFrame.new(4710.32227, 214.540283, -3484.44849, 0.537308574, 7.04511649e-08, 0.843385696, -1.95816453e-12, 1, -8.35324983e-08, -0.843385696, 4.48810766e-08, 0.537308574),
    Campgrounds = CFrame.new(-3689.74365, 426.016876, 4537.26562, 0.57354486, 7.39772545e-08, 0.81917417, 5.98888439e-11, 1, -9.03490474e-08, -0.81917417, 5.1868291e-08, 0.57354486),
    Town = CFrame.new(2378.50049, 245.499985, -2276.53662, 1, 2.80253043e-10, -5.80242568e-06, -2.80690304e-10, 1, -7.53593952e-08, 5.80242568e-06, 7.53593952e-08, 1),
    GeneralStore = CFrame.new(-1529.76697, 549.602905, -907.772705, 1, 1.02848452e-09, -1.99808583e-05, -1.02773434e-09, 1, 3.75444209e-08, 1.99808583e-05, -3.75443996e-08, 1),
    Town2 = CFrame.new(4032.1228, 214.540283, -4890.06494, 0.0104378518, -7.10990644e-09, 0.999945521, -2.86922552e-09, 1, 7.14024395e-09, -0.999945521, -2.94359803e-09, 0.0104378518),
    Farm = CFrame.new(-2833.5, 212.142212, -4971.66406, 1, -6.80612094e-11, -1.43421803e-05, 6.91225757e-11, 1, 7.40031041e-08, 1.43421803e-05, -7.40031041e-08, 1),
    LittleRedRock = CFrame.new(-1571.7196, 363.837921, 4629.05908, 0.707112789, 3.91231332e-08, 0.707100749, 8.69078698e-11, 1, -5.54158461e-08, -0.707100749, 3.92467072e-08, 0.707112789),
    MilitaryCheckpoint = CFrame.new(2106.74731, 562.060791, 1021.68262, 0.866034448, -6.84037227e-09, 0.499984324, 7.90957369e-11, 1, 1.35441702e-08, -0.499984324, -1.16901715e-08, 0.866034448),
    BigCity = CFrame.new(-2200.21973, 363.834045, 1950.64746, -0.0130356885, 1.0783384e-08, -0.999915004, -1.2999025e-08, 1, 1.09537659e-08, 0.999915004, 1.31407099e-08, -0.0130356885),
    Tunnel =  CFrame.new(75.8673325, 363.838531, 2870.13159, -0.999939263, -5.89948215e-08, -0.0110214977, -5.9181712e-08, 1, 1.66309633e-08, 0.0110214977, 1.72822237e-08, -0.999939263),
    Oilfield = CFrame.new(-1872.19775, 323.040833, 5569.59619, -0.335672826, -3.99522193e-08, -0.941978633, -2.32102977e-08, 1, -3.41421256e-08, 0.941978633, 1.04030207e-08, -0.335672826),
    RangerStation = CFrame.new(-2942.698, 478.68634, 4452.89062, 0.279120117, -1.04641718e-09, -0.960256219, 4.65067496e-09, 1, 2.62096539e-10, 0.960256219, -4.53899585e-09, 0.279120117),
    UnnamedCity = CFrame.new(-4753.72656, 461.458984, 5370.6167, -0.420061201, -1.13679643e-08, 0.907495797, -2.697975e-08, 1, 3.83671185e-11, -0.907495797, -2.44678944e-08, -0.420061201),
    DriveIn = CFrame.new(-3678.05981, 403.437622, 6358.90332, 0.906787574, -4.37712266e-08, 0.421587795, 4.91969532e-09, 1, 9.32429884e-08, -0.421587795, -8.24774986e-08, 0.906787574),
    RadioStation = CFrame.new(1677.93359, 728.692566, -467.033844, 0.999978244, 1.4129669e-08, 0.0065926956, -1.37665781e-08, 1, -5.51200827e-08, -0.0065926956, 5.50281278e-08, 0.999978244),
    Woodmill = CFrame.new(3412.73047, 702.275269, 171.531189, -0.252075523, 5.88380651e-08, -0.967707574, -1.10960912e-08, 1, 6.36918855e-08, 0.967707574, 2.67929359e-08, -0.252075523),
    GoldRushCasino = CFrame.new(4354.12939, 702.275757, -1386.62708, -0.829878628, 6.86719162e-08, -0.557944, 2.46416203e-08, 1, 8.64286775e-08, 0.557944, 5.79766706e-08, -0.829878628),
    Bridge = CFrame.new(4321.82959, 214.540283, -2877.57959, 0.532867968, 1.49249484e-08, 0.84619838, -3.67798272e-08, 1, 5.52334312e-09, -0.84619838, -3.40662432e-08, 0.532867968),
    MiningSite = CFrame.new(-5033.01465, 609.094666, -1250.09045, -0.350035757, -4.61072815e-08, 0.936736345, 2.76262035e-09, 1, 5.02535187e-08, -0.936736345, 2.01783745e-08, -0.350035757),
    Junkyard = CFrame.new(-3703.76221, 268.084229, 1932.23645, 0.99996525, -5.82172852e-11, -0.00833883509, 1.83872292e-10, 1, 1.50678865e-08, 0.00833883509, -1.50688955e-08, 0.99996525),
    TumbleWeed = CFrame.new(-8293.91211, 212.621979, 870.174561, -0.863627434, -5.0147321e-08, -0.504130602, -4.78630504e-08, 1, -1.74785573e-08, 0.504130602, 9.03426756e-09, -0.863627434),
    Racetrack = CFrame.new(-5982.41406, 212.633423, -2887.49341, -0.998292863, -9.12524545e-09, -0.0584069118, -6.32177954e-09, 1, -4.81836473e-08, 0.0584069118, -4.77321542e-08, -0.998292863),
    DesertGasStation = CFrame.new(-7360.72705, 212.628632, -2373.35767, 0.906328142, -3.90909989e-08, 0.42257461, 1.89837417e-11, 1, 9.24660171e-08, -0.42257461, -8.37965359e-08, 0.906328142),
    DesertCheckpoint = CFrame.new(-8354.36621, 212.623657, -619.24707, -0.999991655, 6.8980438e-10, -0.00409051264, 6.89012403e-10, 1, 1.95022998e-10, 0.00409051264, 1.92202948e-10, -0.999991655),
    MilitaryBase = CFrame.new(-5470.07178, 212.650604, -5007.16455, -0.00476636924, -2.09601261e-08, 0.999988616, -3.77700218e-08, 1, 2.07803357e-08, -0.999988616, -3.76705458e-08, -0.00476636924),
    Silo = CFrame.new(-8544.0459, 256.574188, -3617.67554, 0.645818174, -7.09905663e-08, 0.763491273, 3.76430798e-08, 1, 6.11401632e-08, -0.763491273, -1.0745266e-08, 0.645818174),
    Prison = CFrame.new(-6919.08643, 268.078186, 1932.01428, 0.999997973, -4.04168681e-08, 0.00202428736, 4.03272509e-08, 1, 4.43114843e-08, -0.00202428736, -4.42297612e-08, 0.999997973),
    PowerPlant = CFrame.new(-5271.32617, 268.081787, 1386.19324, 0.999946952, -1.8482579e-08, -0.0102981143, 1.91460803e-08, 1, 6.43307558e-08, 0.0102981143, -6.45245137e-08, 0.999946952),
    Mansion = CFrame.new(544.336853, 212.651062, -4101.25244, 0.0201368686, -2.18897398e-08, -0.999797225, 9.08551545e-09, 1, -2.17111893e-08, 0.999797225, -8.64647731e-09, 0.0201368686),
    InsideSilo = CFrame.new(-8786.00684, 240.073883, -3728.62671, -0.77181226, -4.15307682e-08, 0.635850489, -1.52182018e-08, 1, 4.68430486e-08, -0.635850489, 2.64775384e-08, -0.77181226),
    NukeLaunchRoom = CFrame.new(-8743.53809, 219.07373, -3843.15747, -0.626683116, 5.10456886e-08, -0.779274166, 1.17298548e-07, 1, -2.88259674e-08, 0.779274166, -1.09472474e-07, -0.626683116),
}

local poinames = {
    "Spawn",
    "Chruch",
    "Garage",
    "Campgrounds",
    "Town",
    "GeneralStore",
    "Town2",
    "Farm" ,
    "LittleRedRock",
    "MilitaryCheckpoint",
    "BigCity",
    "Tunnel",
    "Oilfield",
    "RangerStation",
    "UnnamedCity",
    "DriveIn",
    "RadioStation",
    "Woodmill",
    "GoldRushCasino",
    "Bridge",
    "MiningSite",
    'Junkyard',
    "TumbleWeed",
    "Racetrack",
    "DesertGasStation",
    "DesertCheckpoint",
    "MilitaryBase",
    "Silo",
    "Prison",
    "PowerPlant",
    "Mansion", 
    "InsideSilo",
    "NukeLaunchRoom"    
}

-- Silent aim uses the same projectile settings as the weapon controls.
local weapon = {}
local startWeapons, stopWeapons

do
    local projectilehandler = require(game:GetService("ReplicatedStorage"):FindFirstChild("Modules"):WaitForChild("ProjectileHandler"))
    local getsettings = require(game:GetService("ReplicatedStorage"):FindFirstChild("Modules"):WaitForChild("GetSetting"))
    local ogprojectilesim = projectilehandler.SimulateProjectile

    local aim = {}
    local toggle, slider, color, choice, when = controls(main, aim, "")
    toggle("silentaim", "Silent aim", false)
    choice("hitbox", "Target body part", {"Head", "Torso", "HumanoidRootPart"}, "Head")
    choice("silenttype", "Choose target nearest to", {"mouse", "position"}, "mouse")
    slider("silentdistance", "Range (studs, 0 = unlimited)", 2500, 0, 10000)
    slider("silentchance", "Hit chance (%)", 100, 0, 100)
    toggle("silentvisible", "Require line of sight", false)
    toggle("silentpredict", "Predict motion and bullet drop", true)
    toggle("silentmarker", "Show selected target", false)
    when("silentmarker")
    color("markercolor", "Target marker color", Color3.fromRGB(255, 207, 90))
    toggle, slider, color, choice, when = controls(circleGroup, aim, "")
    choice("fovcenter", "FOV center", {"cursor", "screen center"}, "cursor")
    slider("silentfov", "Targeting circle size", 30, 1, 180)
    toggle("showfov", "Show FOV circle", false)
    when("showfov")
    color("fovcolor", "Circle color", Color3.fromRGB(125, 210, 255))
    slider("fovwidth", "Circle thickness (px)", 2, 1, 6)
    slider("fovtrans", "Circle transparency", 0.1, 0, 1, 2)
    slider("fovfill", "Circle fill opacity", 0, 0, 1, 2)

    local circle = create("Frame", overlay, {
        Name = "FOV", AnchorPoint = Vector2.new(0.5, 0.5), Visible = false,
        BorderSizePixel = 0, ZIndex = 4,
    })
    create("UICorner", circle, {CornerRadius = UDim.new(1, 0)})
    local stroke = create("UIStroke", circle, {})
    local marker = create("Frame", overlay, {
        Name = "SelectedTarget", AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(9, 9), Visible = false, BorderSizePixel = 0, ZIndex = 5,
    })
    create("UICorner", marker, {CornerRadius = UDim.new(1, 0)})
    create("UIStroke", marker, {Thickness = 1, Color = Color3.new(0, 0, 0)})

    -- Use the same viewport coordinates and radius for rendering and selection.
    local function fovGeometry(camera)
        local center = aim.fovcenter == "cursor" and input:GetMouseLocation() or camera.ViewportSize / 2
        return center, camera.ViewportSize.Magnitude * aim.silentfov / 360
    end

    local function selectTarget(camera)
        local folder = waifus()
        local character = localplayer.Character
        local selfRoot = character and character:FindFirstChild("HumanoidRootPart")
        if not folder or not selfRoot or not camera then return end
        local center, radius = fovGeometry(camera)
        local bestPart, bestRoot, bestScore = nil, nil, math.huge
        local params
        if aim.silentvisible then
            params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = {character, camera}
        end
        for _, model in folder:GetChildren() do
            if not model:IsA("Model") then continue end
            local hum = model:FindFirstChildOfClass("Humanoid")
            local root = model:FindFirstChild("HumanoidRootPart")
            if not hum or hum.Health <= 0 or hum:GetState() == Enum.HumanoidStateType.Dead then continue end
            if not root or not root:IsA("BasePart") then continue end
            local part = model:FindFirstChild(aim.hitbox)
            if not part and aim.hitbox == "Torso" then part = model:FindFirstChild("UpperTorso") end
            if not part or not part:IsA("BasePart") then continue end
            local score = (root.Position - selfRoot.Position).Magnitude
            if aim.silentdistance > 0 and score > aim.silentdistance then continue end
            if aim.silenttype == "mouse" then
                local point, visible = camera:WorldToViewportPoint(part.Position)
                if not visible then continue end
                score = (Vector2.new(point.X, point.Y) - center).Magnitude
                if score > radius then continue end
            end
            if score >= bestScore then continue end
            if params then
                local origin = camera.CFrame.Position
                local hit = workspace:Raycast(origin, part.Position - origin, params)
                if hit and not hit.Instance:IsDescendantOf(model) then continue end
            end
            bestPart, bestRoot, bestScore = part, root, score
        end
        return bestPart, bestRoot
    end

    local preview, elapsed = nil, 0
    local render = runserv.RenderStepped:Connect(function(dt)
        local camera = workspace.CurrentCamera
        circle.Visible = camera ~= nil and aim.showfov and aim.silenttype == "mouse"
        if circle.Visible then
            local center, radius = fovGeometry(camera)
            circle.Position = UDim2.fromOffset(center.X, center.Y)
            circle.Size = UDim2.fromOffset(radius * 2, radius * 2)
            circle.BackgroundColor3, circle.BackgroundTransparency = aim.fovcolor, 1 - aim.fovfill
            stroke.Color, stroke.Thickness, stroke.Transparency = aim.fovcolor, aim.fovwidth, aim.fovtrans
        end
        marker.Visible = false
        if not camera or not aim.silentaim or not aim.silentmarker then
            preview = nil
            elapsed = 0.05
            return
        end
        elapsed += dt
        if elapsed >= 0.05 then
            preview = selectTarget(camera)
            elapsed = 0
        end
        if preview and preview.Parent then
            local point, visible = camera:WorldToViewportPoint(preview.Position)
            marker.Position = UDim2.fromOffset(point.X, point.Y)
            marker.BackgroundColor3, marker.Visible = aim.markercolor, visible
        end
    end)

    -- Find the first flight time where a shot at the configured speed can
    -- meet the moving target. A miss or invalid input falls back to direct aim.
    local function intercept(origin, target, velocity, speed, acceleration)
        if type(speed) ~= "number" or not (speed > 0 and speed < math.huge) then return target end
        local delta = target - origin
        local distance = delta.Magnitude
        if distance < 0.001 then return target end
        local function offset(t)
            return delta + velocity * t - acceleration * (0.5 * t * t)
        end
        local lo = 0
        local hi = math.min(15, distance / (speed + velocity.Magnitude))
        for _ = 1, 96 do
            if offset(hi).Magnitude <= speed * hi then
                for _ = 1, 18 do
                    local mid = (lo + hi) / 2
                    if offset(mid).Magnitude > speed * mid then lo = mid else hi = mid end
                end
                return origin + offset(hi)
            end
            if hi >= 15 then break end
            lo, hi = hi, math.min(15, hi * 1.08)
        end
        return target
    end

    local function predict(tool, misc, origin, target, velocity)
        local settings = getsettings(tool, {
            ModuleName = misc.ModuleName, ModNames = misc.ModNames, BulletId = misc.BulletId,
        }, nil, nil)
        if not settings then return target end
        local speed = settings.BulletSpeed
        local charged = settings.ChargedShotAdvanceEnabled and settings.ChargeAlterTable
        if charged and type(charged.BulletSpeed) == "table" then
            speed = charged.BulletSpeed["Level" .. (misc.ChargeLevel or 1)] or speed
        end
        -- Explicit acceleration already includes the equipped weapon's drop adjustment.
        local acceleration = settings.Acceleration
        if typeof(acceleration) ~= "Vector3" then
            local gravity = workspace.Gravity * (weapon.nodrop and weapon.gravitypercent / 100 or 1)
            acceleration = Vector3.new(0, -gravity, 0)
        end
        return intercept(origin, target, velocity, speed, acceleration)
    end

    local function simulate(v1, tool, v3, bullets, muzzle, v6, misc, replicate)
        if aim.silentaim and replicate and type(bullets) == "table" and muzzle
            and math.random(1, 100) <= aim.silentchance then
            local part, root = selectTarget(workspace.CurrentCamera)
            if part then
                local origin
                if typeof(muzzle) == "Instance" then
                    origin = muzzle:IsA("Attachment") and muzzle.WorldPosition or muzzle.Position
                else
                    origin = muzzle.WorldPosition or muzzle.Position
                end
                local target = part.Position
                if aim.silentpredict and not weapon.hitscan and type(misc) == "table" then
                    local ok, point = pcall(predict, tool, misc, origin, target, root.AssemblyLinearVelocity)
                    if ok and point then target = point end
                end
                local offset = target - origin
                if offset.Magnitude > 0 then
                    for _, bullet in bullets do
                        if type(bullet) == "table" then bullet[1] = offset.Unit end
                    end
                end
            end
        end
        return ogprojectilesim(v1, tool, v3, bullets, muzzle, v6, misc, replicate)
    end
    projectilehandler.SimulateProjectile = simulate
    stopAim = function()
        aim.silentaim = false
        render:Disconnect()
        if projectilehandler.SimulateProjectile == simulate then
            projectilehandler.SimulateProjectile = ogprojectilesim
        end
    end
end

-- These profile-only controls have no dependencies or keybinds. Updating their
-- display directly avoids relaying each value to every dependency box in the hub.
local function displayProfileValue(control, value)
    if control.Value == value then return end
    if control.Type == "Toggle" or control.Type == "Slider" then
        control.Value = value
        control:Display()
    else
        control:SetValue(value)
    end
end

-- Melee profiles hold only edited fields. The tool's own configuration
-- supplies the remaining values, including defaults for newly added weapons.
local meleeEditor = {profiles = {}}
do
    local panel = tabs.melee:AddLeftGroupbox("Equipped weapon")
    local status = panel:AddLabel("Equip a melee weapon.", true)
    local units = unitPicker(panel, "meleeScaleUnits", "Melee slider units", true)
    local pages = tabs.melee:AddRightTabbox()
    local fields, ignore = {}, {}
    local tool, config, baseline, profile
    local enabled, syncing, stopped = false, false, false
    local serial = 0

    local function restore()
        if not config then return end
        for key, value in baseline do
            if profile[key] ~= nil then config[key] = value end
        end
    end

    local function updateEditCount()
        local count = 0
        for key in profile do
            if fields[key] and fields[key].Visible then count += 1 end
        end
        status:SetText(tool.Name .. (count == 0 and " • Original values" or
            (" • " .. count .. (count == 1 and " edit" or " edits"))))
    end

    local function refresh()
        syncing = true
        for key, control in fields do
            local supported = config ~= nil and type(baseline[key]) == type(control.Default)
            local visible = enabled and supported
            if control.Visible ~= visible then control:SetVisible(visible) end
            if visible then
                if control.Type == "Slider" then control.ScaleBase = baseline[key] end
                local value = profile[key]
                if type(value) ~= type(baseline[key]) then value = nil end
                if type(value) == "number" then value = parseSliderValue(control, tostring(value)) end
                if value == nil then value = baseline[key] end
                if enabled and profile[key] ~= nil then config[key] = value end
                if control.Type == "Slider" then
                    -- Equal raw values can represent different ratios after a swap.
                    control.Value = value
                    control:Display()
                else
                    displayProfileValue(control, value)
                end
            end
        end
        syncing = false
        if config then
            updateEditCount()
        elseif tool and not enabled then
            status:SetText(tool.Name .. " • Original settings")
        elseif not tool or not enabled then
            status:SetText("Equip a melee weapon.")
        end
    end

    panel:AddToggle("customMelee", {
        Text = "Use per-weapon settings", Default = false,
        Tooltip = "Turning this off restores the original values and keeps saved edits.",
        Callback = function(value)
            enabled = value
            meleeEditor.select(tool, true, true)
        end,
    })

    local function field(page, key, label, max, decimals, min)
        local id = "melee_" .. key
        table.insert(ignore, id)
        local function edit(value)
            if syncing or not enabled or not config or type(value) ~= type(baseline[key]) then return end
            local hadEdit = profile[key] ~= nil
            config[key] = value
            if value == baseline[key] then profile[key] = nil else profile[key] = value end
            if hadEdit ~= (profile[key] ~= nil) then updateEditCount() end
            meleeEditor.profiles[tool.Name] = profile
            meleeEditor.save()
        end
        if max then
            fields[key] = useUnits(addSlider(page, id, {
                Text = label, Default = min or 0, Min = min or 0, Max = max,
                AllowOverflow = key ~= "criticalChance" and key ~= "bluntChance",
                FormatDisplayValue = nativeText,
                Rounding = decimals or 0, Compact = true, Visible = false, Callback = edit,
            }), units)
        else
            page:AddToggle(id, {Text = label, Default = false, Visible = false, Callback = edit})
            fields[key] = toggles[id]
        end
    end

    local strike = pages:AddTab("Strike")
    field(strike, "canMelee", "Allow melee attacks")
    field(strike, "meleeAutomatic", "Repeat swings while held")
    field(strike, "damage", "Base damage", 1000)
    field(strike, "meleeCooldown", "Between swings (s)", 10, 2)
    field(strike, "meleeRange", "Reach (studs)", 100, 1)
    field(strike, "meleeHitLimit", "Targets per swing", 50)
    field(strike, "knockback", "Knockback", 100, 1)
    field(strike, "damageOnTouch", "Damage on contact")

    local effects = pages:AddTab("Effects")
    field(effects, "lifesteal", "Life steal", 100, 1)
    field(effects, "critical", "Critical hits")
    field(effects, "criticalChance", "Critical chance (%)", 100, 1)
    field(effects, "criticalMultiplier", "Critical damage (×)", 10, 2)
    field(effects, "blunt", "Blunt effect")
    field(effects, "bluntChance", "Blunt chance (%)", 100, 1)
    field(effects, "bluntTime", "Blunt duration (s)", 30, 2)

    local guard = pages:AddTab("Guard")
    field(guard, "canBlock", "Allow blocking")
    field(guard, "blockTime", "Block duration (s)", 60, 2)
    field(guard, "blockCooldown", "Block cooldown (s)", 60, 2)

    local throwing = pages:AddTab("Throw")
    field(throwing, "canThrow", "Allow throwing")
    field(throwing, "throwPhysics", "Use throw physics")
    field(throwing, "throwAmount", "Throw count", 100)
    field(throwing, "throwVelocity", "Throw speed (studs/s)", 1000)
    field(throwing, "throwCooldown", "Throw cooldown (s)", 30, 2)
    field(throwing, "refillTime", "Refill time (s)", 60, 2)
    field(throwing, "lifetime", "Time until despawn (s)", 60, 2)

    local blast = pages:AddTab("Blast")
    field(blast, "explosive", "Enable explosions")
    field(blast, "explodeOnTouch", "Explode on contact")
    field(blast, "explosionRadius", "Blast radius (studs)", 100, 1)
    field(blast, "explodeTime", "Fuse time (s)", 30, 2)
    savemanager:SetIgnoreIndexes(ignore)

    -- The handler keeps one state table for the character. Reuse it across
    -- swings and weapon swaps, but never reuse the previous tool's config.
    local cachedState, cachedCharacter
    local function fromState(state, item)
        if not state or rawget(state, "currentMelee") ~= item then return end
        local entry = rawget(state, item)
        local values = type(entry) == "table" and rawget(entry, "configuration")
        if type(values) == "table" and type(values.meleeCooldown) == "number" then return values end
    end

    -- The handler stores a per-tool entry even while currentMelee is nil.
    -- Cache the handler only. Selection still validates the actual equipped tool.
    function meleeEditor.prime(items)
        if stopped or not filtergc then return end
        if cachedCharacter == localplayer.Character and cachedState then return end
        for _, state in filtergc("table", {Keys = {"canBlock"}}) do
            for _, item in items do
                local entry = rawget(state, item)
                local values = type(entry) == "table" and rawget(entry, "configuration")
                if type(values) == "table" and type(values.meleeCooldown) == "number" then
                    cachedState, cachedCharacter = state, localplayer.Character
                    return
                end
            end
        end
    end

    local function findConfig(item)
        if not filtergc then return end
        for _, state in filtergc("table", {Keys = {"currentMelee"}}) do
            local values = fromState(state, item)
            if values then
                cachedState = state
                return values
            end
        end
    end

    function meleeEditor.select(item, force, keepState)
        if stopped or (item == tool and not force) then return end
        serial += 1
        local request = serial
        if (force and not keepState) or cachedCharacter ~= localplayer.Character then
            cachedState, cachedCharacter = nil, localplayer.Character
        end
        if config then
            cancelEdit()
            restore()
        end
        tool, config, baseline, profile = item, nil, nil, nil
        if not enabled and not force then
            status:SetText(item and (item.Name .. " • Original settings") or "Equip a melee weapon.")
            return
        end
        if not enabled or not item then
            refresh()
            return
        end

        local function attach(allowLookup)
            if stopped or serial ~= request or item.Parent ~= localplayer.Character then return end
            local values = fromState(cachedState, item)
            if not values and allowLookup then
                local ok, result = pcall(findConfig, item)
                if ok then values = result end
            end
            if stopped or serial ~= request or item.Parent ~= localplayer.Character then return end
            if not values then
                if allowLookup then
                    status:SetText("No melee settings found. Try Refresh.")
                else
                    refresh()
                    status:SetText("Reading " .. item.Name .. "…")
                    task.delay(0.25, function() attach(true) end)
                end
                return
            end
            if table.isfrozen(values) then
                refresh()
                status:SetText("This weapon's settings are read-only.")
                return
            end
            config, baseline = values, table.clone(values)
            profile = meleeEditor.profiles[item.Name] or {}
            refresh()
        end
        attach(force == true)
    end

    panel:AddButton("Refresh equipped weapon", function() meleeEditor.select(tool, true) end)
    panel:AddButton({
        Text = "Reset this weapon", DoubleClick = true,
        Func = function()
            if not config then return end
            restore()
            meleeEditor.profiles[tool.Name] = nil
            profile = {}
            refresh()
            meleeEditor.save()
        end,
    })
    panel:AddLabel("1× is this weapon’s original value. Settings starting at zero use original units. Right-click to type.", true)
    function meleeEditor.stop()
        stopped = true
        restore()
    end
end

do
    local auto = tabs.melee:AddLeftGroupbox("Automatic attacks")
    local melee = game:GetService("ReplicatedStorage"):FindFirstChild("MeleeSystem"):WaitForChild("MeleeEvent")
    local maxdistance = 12
    local cooldown = 0.5
    local lastswing = 0

    auto:AddToggle('meleeaura',{
        Default = false,
        Text = "Auto melee attacks",
        Tooltip = "Automatically attack nearby enemies with an equipped melee weapon.",
        Callback = function(v)
            options.meleeauradistance:SetVisible(v)
            options.meleeauracooldown:SetVisible(v)

            if v then
                meleeauracon = runserv.Heartbeat:Connect(function()
                    local tool = localplayer and localplayer.Character and localplayer.Character:FindFirstChildOfClass("Tool")

                    if tool and tool:FindFirstChild("MeleeHitbox") then
                        local folder = waifus()
                        if not folder then return end
                        for _,v in folder:GetChildren() do
                            if localplayer and localplayer.Character and v then
                                local root = v and v:FindFirstChild("HumanoidRootPart")
                                local hum = v and v:FindFirstChildOfClass("Humanoid")
                                local selfroot = localplayer and localplayer.Character and localplayer.Character:FindFirstChild("HumanoidRootPart")

                                if v and root and hum and selfroot and hum.Health > 0 and hum:GetState() ~= Enum.HumanoidStateType.Dead then
                                    local currentdistance = (root.Position - selfroot.Position).Magnitude

                                    if v and currentdistance <= maxdistance and tick() - cooldown >= lastswing then
                                        lastswing = tick()

                                        melee:FireServer(
                                            "hit",
                                            {
                                                v
                                            }
                                        )
                                    end
                                end
                            end
                        end
                    end
                end)
            else
                if meleeauracon then
                    meleeauracon:Disconnect()
                    meleeauracon = nil
                end
            end
        end
    })

    addSlider(auto, 'meleeauradistance',{
        Min = 1,
        Max = 12,
        Rounding = 1,
        Default = maxdistance,
        Compact = true,
        Text = "Melee range (studs)",
        Visible = false,
        Tooltip = "Maximum distance to an enemy in studs.",
        Callback = function(v) 
            maxdistance = v
        end
    })
    addSlider(auto, 'meleeauracooldown',{
        Min = 0,
        Max = 1,
        Rounding = 1,
        Default = cooldown,
        Compact = true,
        Text = "Attack interval (seconds)",
        Visible = false,
        Tooltip = "Time between melee attacks in seconds.",
        Callback = function(v) 
            cooldown = v
        end
    })

end

-- Vehicle tuning. Only the module belonging to the current seat is active.
local vehicleEditor = {profiles = {}}
do
    local panel = tabs.vehicle:AddLeftGroupbox("Current vehicle")
    local tuning = tabs.vehicle:AddRightGroupbox("Tuning")
    local status = panel:AddLabel("Take a seat to tune a vehicle.", true)
    local units = unitPicker(panel, "vehicleScaleUnits", "Vehicle slider units", true)
    local rows, bindings, ignored = {}, {}, {"vehicleSection"}
    local active, enabled, ready, stopped, syncing
    local section
    local rowCount = 10
    local order = {"Drive", "Handling", "Brakes", "Suspension", "Flight", "Surface grip", "Other"}
    -- Page, display name, upper limit, precision, lower limit.
    local schema = {
        MaxSpeed = {"Drive", "Top speed", 500},
        MaxReverseSpeed = {"Drive", "Reverse speed", 200},
        MaxGearSpeed = {"Drive", "Gear speed limit", 50, 1},
        Acceleration = {"Drive", "Acceleration", 200, 2},
        Torque = {"Drive", "Motor torque", 200000},
        SteerSpeed = {"Handling", "Steering speed", 500, 1},
        MaxSteerAngle = {"Handling", "Steering angle", 90, 1},
        TiltAmount = {"Handling", "Lean amount", 2, 2},
        Traction = {"Handling", "Traction", 10, 2},
        SkidThreshold = {"Handling", "Skid threshold", 200, 1},
        OffRoadEffectsSpeed = {"Handling", "Off-road effect speed", 200, 1},
        BrakeTorque = {"Brakes", "Brake torque", 200000},
        BrakeAcceleration = {"Brakes", "Braking force", 1000},
        HandbrakeTorque = {"Brakes", "Handbrake torque", 250000},
        HandbrakeAcceleration = {"Brakes", "Handbrake force", 1000},
        SpringMaxLength = {"Suspension", "Maximum length", 12, 2},
        SpringMinLength = {"Suspension", "Minimum length", 12, 2},
        SpringFreeLength = {"Suspension", "Rest length", 12, 2},
        SpringStiffness = {"Suspension", "Stiffness", 250000},
        SpringDamping = {"Suspension", "Damping", 30000},
        SpringMaxForce = {"Suspension", "Max force (0 = unlimited)", 1000000},
        RotorSpeed = {"Flight", "Rotor speed", 6000, 0, -6000},
        VerticalAcceleration = {"Flight", "Vertical acceleration", 300, 1},
        MaxVerticalSpeed = {"Flight", "Vertical speed", 500, 1},
        HorizontalAcceleration = {"Flight", "Forward acceleration", 500, 1},
        MaxHorizontalSpeed = {"Flight", "Forward speed", 1000, 1},
        Drag = {"Flight", "Drag", 200, 2},
        TurnSpeed = {"Flight", "Turn speed", 360, 1},
        Tilt = {"Flight", "Tilt", 90, 1},
    }

    local function currentSeat()
        local char = localplayer.Character
        local humanoid = char and char:FindFirstChildOfClass("Humanoid")
        local vehicle = humanoid and humanoid.SeatPart
        local folder = workspace:FindFirstChild("Vehicles")
        if not vehicle or not folder or not vehicle:IsDescendantOf(folder) then return end
        while vehicle and vehicle.Parent ~= folder do vehicle = vehicle.Parent end
        if not vehicle then return end
        local module = vehicle:FindFirstChild("Configuration")
        return vehicle, module and module:IsA("ModuleScript") and module or nil
    end

    local function applyField(field, value)
        if field.curve then
            if value == 100 then
                field.curve:SetKeys(field.original)
            else
                local factor, keys = value / 100, {}
                for i, key in field.original do
                    local scaled = FloatCurveKey.new(key.Time, key.Value * factor, key.Interpolation)
                    if key.Interpolation == Enum.KeyInterpolationMode.Cubic then
                        scaled.LeftTangent = key.LeftTangent * factor
                        scaled.RightTangent = key.RightTangent * factor
                    end
                    keys[i] = scaled
                end
                field.curve:SetKeys(keys)
            end
        elseif value == field.base then
            field.owner[field.key] = field.original
        elseif field.id == "SpringMaxForce" and value == 0 then
            field.owner[field.key] = math.huge
        else
            field.owner[field.key] = value
        end
        field.value = value
    end

    local function restore(state)
        if not state then return end
        for _, field in state.fields do
            if field.value ~= field.base then
                local ok = pcall(applyField, field, field.base)
                if not ok then warn("Could not restore " .. field.id) end
            end
        end
    end

    local function addField(state, owner, key, id, spec)
        local value = owner[key]
        local field = {id = id, key = key, owner = owner, original = value, label = spec[2]}
        if typeof(value) == "Instance" and value:IsA("FloatCurve") then
            field.original = value:GetKeys()
            if #field.original == 0 then return end
            field.curve, field.base = value, 100
            field.min, field.max, field.precision, field.suffix = 0, 500, 1, "%"
        elseif type(value) == "number" and not table.isfrozen(owner) then
            if id == "SpringMaxForce" and value == math.huge then value = 0 end
            if not (math.abs(value) < math.huge) then return end
            field.base = value
            field.min = math.min(spec[5] or 0, value)
            field.max = math.max(spec[3], value * 2)
            field.precision = spec[4] or 0
        else
            return
        end
        field.value = field.base
        state.fields[id] = field
        local page = state.pages[spec[1]]
        table.insert(page, field)
    end

    local function readFields(state, settings)
        for _, name in order do state.pages[name] = {} end
        for key, value in settings do
            if type(key) ~= "string" then continue end
            if key == "MaterialTractionMultipliers" and type(value) == "table" then
                for material, multiplier in value do
                    if type(multiplier) ~= "number" then continue end
                    local name = tostring(material):gsub("^Enum%.Material%.", "")
                    addField(state, value, material, "Grip." .. name, {"Surface grip", name, 5, 2})
                end
            elseif schema[key] then
                addField(state, settings, key, key, schema[key])
            elseif type(value) == "number" or (typeof(value) == "Instance" and value:IsA("FloatCurve")) then
                local label = key:gsub("(%l)(%u)", "%1 %2")
                local span = type(value) == "number" and math.max(10, math.abs(value) * 3) or 100
                addField(state, settings, key, key, {"Other", label, span, 2, -span})
            end
        end
        for _, name in order do
            local fields = state.pages[name]
            table.sort(fields, function(a, b) return a.label < b.label end)
            for first = 1, #fields, rowCount do
                local title = name
                if #fields > rowCount then title ..= " " .. math.ceil(first / rowCount) end
                state.sections[title] = {fields = fields, first = first}
                table.insert(state.titles, title)
            end
        end
    end

    local function showSection(title)
        cancelEdit()
        syncing = true
        table.clear(bindings)
        local page = active and active.sections[title]
        for i, slider in rows do
            local field = page and page.fields[page.first + i - 1]
            slider.ScaleBase = field and field.base or nil
            if field then
                bindings[i] = field
                slider.Min, slider.Max, slider.Rounding = field.min, field.max, field.precision
                slider.Text, slider.Suffix = field.label, field.suffix or ""
                slider.Value = field.value
                slider:Display()
            end
            slider:SetVisible(field ~= nil)
        end
        syncing = false
    end

    local function validNumber(field, value)
        return type(value) == "number" and value >= field.min and value < math.huge
    end

    local function validValue(state, field, value)
        if not validNumber(field, value) then return false end
        local fields = state.fields
        if field.id == "SpringMinLength" and fields.SpringMaxLength then
            return value <= fields.SpringMaxLength.value
        end
        if field.id == "SpringMaxLength" and fields.SpringMinLength then
            return value >= fields.SpringMinLength.value
        end
        return true
    end

    local function editField(i, value)
        local field = bindings[i]
        if syncing or not enabled or not active or not field then return end
        local vehicle, module = currentSeat()
        if vehicle ~= active.vehicle or module ~= active.module then return end
        if not validValue(active, field, value) or not pcall(applyField, field, value) then
            syncing = true
            rows[i]:SetValue(field.value)
            syncing = false
            library:Notify("Setting unavailable or outside the suspension limits.")
            return
        end
        local profile = vehicleEditor.profiles[active.name] or {}
        if value == field.base then profile[field.id] = nil else profile[field.id] = value end
        vehicleEditor.profiles[active.name] = profile
        vehicleEditor.save()
    end

    local function loadProfile(state)
        local profile = vehicleEditor.profiles[state.name]
        if not profile then return end
        -- Validate the pair together so both ends may move beyond the stock range.
        local low, high = state.fields.SpringMinLength, state.fields.SpringMaxLength
        local function desired(field)
            if not field then return end
            local value = profile[field.id]
            if validNumber(field, value) then return value end
            return field.base
        end
        local validPair = not low or not high or desired(low) <= desired(high)
        for _, field in state.fields do
            local value = desired(field)
            if value ~= field.base and (validPair or (field ~= low and field ~= high)) then
                if not pcall(applyField, field, value) then warn("Could not apply " .. field.id) end
            end
        end
    end

    local function detach()
        local previous = active
        active = nil
        if previous then
            cancelEdit()
            restore(previous)
        end
        showSection(nil)
        section:SetVisible(false)
    end

    local function attach(state)
        local ok, settings = pcall(require, state.module)
        if stopped or active ~= state then return end
        local vehicle, module = currentSeat()
        if vehicle ~= state.vehicle or module ~= state.module then return end
        if not ok or type(settings) ~= "table" or not pcall(readFields, state, settings) then
            status:SetText(state.name .. " • Cannot read vehicle settings.")
            return
        end
        if #state.titles == 0 then
            status:SetText(state.name .. " • No editable settings.")
            return
        end
        loadProfile(state)
        status:SetText(state.name .. " • Tuning active")
        section:SetValues(state.titles)
        section:SetValue(state.titles[1])
        section:SetVisible(true)
    end

    local lastVehicle, lastModule
    local function checkSeat(force)
        if stopped or not ready then return end
        local vehicle, module = currentSeat()
        if not force and lastVehicle == vehicle and lastModule == module then return end
        lastVehicle, lastModule = vehicle, module
        if active then detach() end
        if not vehicle then
            status:SetText("Take a seat to tune a vehicle.")
            return
        end
        if not enabled then
            status:SetText(vehicle.Name .. " • Original settings")
            return
        end
        if not module then
            status:SetText(vehicle.Name .. " • Waiting for Configuration.")
            return
        end
        active = {vehicle = vehicle, module = module, name = vehicle.Name, fields = {}, pages = {}, titles = {}, sections = {}}
        status:SetText(vehicle.Name .. " • Reading settings…")
        task.spawn(attach, active)
    end

    panel:AddToggle("vehicleTuning", {
        Text = "Enable vehicle tuning", Default = false,
        Callback = function(value)
            enabled = value
            checkSeat(true)
        end,
    })
    panel:AddButton("Refresh vehicle", function() checkSeat(true) end)
    panel:AddButton({
        Text = "Reset this vehicle type", DoubleClick = true,
        Func = function()
            if not active then library:Notify("Enable tuning while seated first.") return end
            vehicleEditor.profiles[active.name] = nil
            vehicleEditor.save()
            checkSeat(true)
        end,
    })
    panel:AddLabel("Settings save by vehicle name. Leaving the seat restores the original values.", true)
    panel:AddLabel("1× is stock. Values starting at zero use original units. In original units, 100% is the stock curve.", true)
    section = tuning:AddDropdown("vehicleSection", {
        Text = "Category", Values = {}, Default = 1, AllowNull = false, Visible = false,
        Callback = showSection,
    })
    for i = 1, rowCount do
        local id = "vehicleTuneRow" .. i
        table.insert(ignored, id)
        rows[i] = useUnits(addSlider(tuning, id, {
            Text = "Setting", Default = 0, Min = 0, Max = 1, Rounding = 2,
            Compact = true, Visible = false, DynamicLimits = true, AllowOverflow = true,
            FormatDisplayValue = nativeText,
            Callback = function(value) editField(i, value) end,
        }), units)
    end
    savemanager:SetIgnoreIndexes(ignored)
    local connection
    function vehicleEditor.start(save)
        if stopped then return end
        ready, vehicleEditor.save = true, save
        local elapsed = 0
        connection = runserv.Heartbeat:Connect(function(dt)
            elapsed += dt
            if elapsed >= 0.2 then
                elapsed = 0
                checkSeat(false)
            end
        end)
        checkSeat(true)
    end
    function vehicleEditor.stop()
        stopped = true
        if connection then connection:Disconnect() end
        detach()
    end
end

-- Weapon controls
do
    local section = tabs.guns:AddLeftTabbox()
    local ammo = section:AddTab("Ammo")
    local fire = section:AddTab("Timing")
    local optics = section:AddTab("Sights")
    local ballistics = tabs.guns:AddLeftTabbox()
    local aim = ballistics:AddTab("Accuracy")
    local rounds = ballistics:AddTab("Ballistics")
    local style = ballistics:AddTab("Style")
    local playback = tabs.guns:AddLeftTabbox()
    local reloadClips = playback:AddTab("Reload")
    local otherClips = playback:AddTab("Animations")
    local extras = tabs.guns:AddRightTabbox()
    local actions = extras:AddTab("Tools")
    local sight = extras:AddTab("Crosshair")
    local preview = extras:AddTab("Preview")
    local sectionOf = {}
    local toolCache = setmetatable({}, {__mode = "k"})
    local cache, records = nil, {}
    local snapshots = setmetatable({}, {__mode = "k"})
    local connections = {}
    local activeKeys = {}
    local stopped, queued, rescan, initialized = false, false, false, false
    local equipSerial = 0
    local equipped, equippedClient, profileKey, onChange
    local loading = false
    local defaults, profiles = {}, {}
    local status = profileGroup:AddLabel("Shared weapon defaults", true)
    local storage = profileGroup:AddLabel("Equip a gun to customize it.", true)
    local path = "aniphobia/weapon-profiles.json"
    local json = game:GetService("HttpService")
    local dirty, writable, saveSerial = false, true, 0
    local function displayName(name)
        return (name:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
    end
    local function updateStatus()
        local name = profileKey and displayName(profileKey)
        status:SetText(name and ("Editing • " .. name) or "Editing • Shared defaults")
        if not writable then
            storage:SetText("Session only. Profile storage unavailable.")
        elseif name and profiles[profileKey] then
            storage:SetText(dirty and "Saving profiles…" or "Custom profile • Saved")
        else
            storage:SetText(name and "Using shared values. The first edit saves a profile." or "Equip a gun to edit just that gun. Save shared values in Configs.")
        end
    end

    local function flush()
        if not dirty or not writable then return end
        local ok = pcall(function()
            writefile(path, json:JSONEncode({
                version = 1, guns = profiles, melee = meleeEditor.profiles, vehicles = vehicleEditor.profiles,
            }))
        end)
        dirty = not ok
        if not ok then
            writable = false
            library:Notify("Profiles could not be saved. Changes will last for this session.")
        end
        updateStatus()
    end

    local function saveSoon()
        local firstChange = not dirty
        dirty = true
        saveSerial += 1
        local serial = saveSerial
        if firstChange then updateStatus() end
        task.delay(0.45, function()
            if not stopped and serial == saveSerial then flush() end
        end)
    end

    local function validated(id, value)
        local control = options[id] or toggles[id]
        if type(defaults[id]) == "boolean" then
            if type(value) == "boolean" then return value end
        elseif type(defaults[id]) == "number" then
            return parseSliderValue(control, tostring(value))
        elseif type(value) == "string" and table.find(control.Values, value) then
            return value
        end
    end

    local function readProfiles()
        local ok = pcall(function()
            if not (isfile and readfile and writefile) then error("Storage unavailable") end
            if not isfile(path) then return end
            local data = json:JSONDecode(readfile(path))
            assert(data.version == 1 and type(data.guns) == "table")
            for category, editor in {melee = meleeEditor, vehicles = vehicleEditor} do
                if type(data[category]) == "table" then
                    for name, values in data[category] do
                        if type(name) == "string" and type(values) == "table" then editor.profiles[name] = values end
                    end
                end
            end
            for name, values in data.guns do
                if type(name) ~= "string" or type(values) ~= "table" then continue end
                local profile = {}
                for id in defaults do
                    local value = validated(id, values[id])
                    if value ~= nil then profile[id] = value end
                end
                profiles[name] = profile
            end
        end)
        if not ok then
            writable = false
            library:Notify("Could not read saved profiles. Existing data will be left intact.")
        end
    end

    -- Discovery only stores references. Applying a profile is always done later
    -- for the equipped tool, never while indexing backpack contents.
    local function newCache()
        return {records = setmetatable({}, {__mode = "k"}), found = {}}
    end

    local function belongsTo(target, item)
        local owner = rawget(target, "Tool")
        if typeof(owner) == "Instance" and owner:IsA("Tool") then return owner == item end
        local name = rawget(target, "ToolName") or rawget(target, "WeaponName") or rawget(target, "GunName")
        return type(name) ~= "string" or name == "" or name == item.Name
    end

    local function register(dest, item, target, kind, settings)
        if type(target) ~= "table" or snapshots[target] or not belongsTo(target, item) then return end
        local record = dest.records[target]
        if not record then
            record = {saved = {}}
            snapshots[record.saved] = true
            dest.records[target] = record
        end
        if settings then record.settings = settings end
        if record[kind] then return end
        record[kind] = true
        if kind == "gun" then
            local animations = rawget(target, "ShotgunPumpinAnimations")
            if type(animations) == "table" then
                for _, animation in animations do register(dest, item, animation, "pump") end
            end
        end
    end

    local function registerFire(batch, fn)
        local settings = debug.getupvalue(fn, 2)
        if type(settings) ~= "table" or not (rawget(settings, "AmmoPerMag") or rawget(settings, "FireRate")) then return end
        local config = debug.getupvalue(fn, 1)
        local live = debug.getupvalue(fn, 3)
        for item, dest in batch do
            if not belongsTo(settings, item) then continue end
            register(dest, item, settings, "gun")
            if type(config) == "table" and type(rawget(config, "Ammo")) == "number" then
                register(dest, item, config, "reserve")
            end
            if type(live) == "table" and (rawget(live, "Mag") or rawget(live, "CurrentFireRate")) then
                register(dest, item, live, "live", settings)
            end
        end
        local extra = debug.getupvalue(fn, 24)
        if type(extra) == "table" and (rawget(extra, "Recoil") or rawget(extra, "Spread")) then
            for item, dest in batch do
                if belongsTo(settings, item) then register(dest, item, extra, "accuracy") end
            end
        end
    end

    -- Only client view settings. Each row maps a profile slider to the
    -- matching fields on guns that supply them, including empty variants.
    local viewGroups = {
        {optics, "adjustSensitivity", "Adjust aiming sensitivity", {
            {"aimMouse", "Mouse sensitivity", {"ADSMouseSensitivity"}, 1},
            {"scopeMotion", "Scope motion", {"ScopeSensitivity"}, 1, true},
        }},
        {optics, "adjustZoom", "Adjust zoom timing", {
            {"zoomInTime", "Zoom in", {"TweenLength"}},
            {"zoomOutTime", "Zoom out", {"TweenLengthNAD"}},
            {"scopeWait", "Scope delay", {"ScopeDelay"}},
        }},
        {style, "adjustIdle", "Adjust idle animations", {
            {"idlePlayback", "Idle speed", {"IdleAnimationSpeed", "EmptyIdleAnimationSpeed"}, 1},
            {"aimIdlePlayback", "Aimed idle speed", {"AimIdleAnimationSpeed", "EmptyAimIdleAnimationSpeed"}, 1},
        }},
        {style, "adjustInspect", "Adjust inspect animation", {
            {"inspectPlayback", "Inspect speed", {"InspectAnimationSpeed", "EmptyInspectAnimationSpeed"}, 1},
        }},
        {style, "adjustAimCross", "Resize aimed crosshair", {
            {"aimCrossSize", "Aimed size", {"ADSCrossScale"}},
        }},
        {reloadClips, "adjustReloadPlayback", "Set reload playback speed", {
            {"emptyReloadPlayback", "Empty magazine", {"ReloadAnimationSpeed"}, 1},
            {"partialReloadPlayback", "Partial magazine", {"TacticalReloadAnimationSpeed"}, 1},
        }},
        {reloadClips, "adjustShellPlayback", "Set shell loading speed", {
            {"openPlayback", "Opening animation", {"PreShotgunReloadAnimationSpeed"}, 1},
            {"insertPlayback", "Shell insertion", {"ShotgunClipinAnimationSpeed"}, 1},
        }},
        {otherClips, "adjustEquipPlayback", "Equip animations", {
            {"equipPlayback", "Loaded weapon", {"EquippedAnimationSpeed"}, 1},
            {"emptyEquipPlayback", "Empty weapon", {"EmptyEquippedAnimationSpeed"}, 1},
        }},
        {otherClips, "adjustChargePlayback", "Charge animations", {
            {"chargePlayback", "Hip fire", {"ChargingAnimationSpeed"}, 1},
            {"aimChargePlayback", "While aiming", {"AimChargingAnimationSpeed"}, 1},
        }},
        {otherClips, "adjustHeatPlayback", "Overheat animation", {
            {"heatPlayback", "Playback speed", {"OverheatAnimationSpeed"}, 1},
        }},
        {otherClips, "adjustSwitchPlayback", "Mode switch animations", {
            {"switchPlayback", "Fire mode", {"SwitchAnimationSpeed"}, 1},
            {"altPlayback", "Alternate mode", {"AltAnimationSpeed"}, 1},
        }},
    }
    local function hasViewChanges()
        if weapon.customAimFov or weapon.customAimCross then return true end
        for _, group in viewGroups do
            if weapon[group[2]] then return true end
        end
        return false
    end

    -- One query per group for the entire batch, not one per weapon.
    local function discover(batch, current)
        if not filtergc then return end
        local function match(kind, keys)
            for _, target in filtergc("table", {Keys = keys}) do
                for item, dest in batch do register(dest, item, target, kind) end
            end
            if current then
                task.wait()
                return current()
            end
            return true
        end
        local function mark(kind)
            for _, dest in batch do dest.found[kind] = true end
        end
        if current or (not cache.found.gun and (weapon.infiniteammo or weapon.instantreload or weapon.rapidfire
            or weapon.instantrev or weapon.hitscan or weapon.customspeed or weapon.nodrop
            or weapon.customrange or weapon.nobounce or hasViewChanges())) then
            if not match("gun", {"AmmoCost", "AmmoPerMag"}) then return end
            if not match("gun", {"FireRate", "MaximumFireRate"}) then return end
            mark("gun")
        end
        if current or (not cache.found.accuracy and (weapon["no recoil"] or weapon["no spread"] or weapon.scopesway)) then
            if not match("accuracy", {"Recoil"}) then return end
            mark("accuracy")
        end
        if current or (not cache.found.penetration and weapon["infinite penetration"]) then
            if not match("penetration", {"PenetrationAmount", "PenetrationDepth", "DamageThroughWall", "IgnoreHumanoids"}) then return end
            mark("penetration")
        end
        if current or (not cache.found.sprint and weapon.runwithgun) then
            if not match("sprint", {"HoldDownEnabled"}) then return end
            mark("sprint")
        end
    end

    local function indexRuntime(batch, current)
        if not (getgc and debug and debug.getinfo and debug.getupvalue) then return end
        local started = os.clock()
        for _, fn in getgc(false) do
            if os.clock() - started >= 0.0015 then
                task.wait()
                if not current() then return end
                started = os.clock()
            end
            if type(fn) ~= "function" then continue end
            local info = debug.getinfo(fn)
            if info and info.name == "Fire" and string.find(info.short_src or "", "GunClient", 1, true) then
                pcall(registerFire, batch, fn)
            end
        end
        for _, dest in batch do dest.found.runtime = true end
    end

    local recoilFields = {
        "Recoil", "RecoilSpeed", "AngleXMax", "AngleXMin", "AngleYMax", "AngleYMin",
        "AngleZMax", "AngleZMin", "ScopeKnockbackSpeed", "ScopeKnockbackMultiplier",
        "ADSRecoilRedution", "ADSRecoilReduction",
    }
    local spreadFields = {
        "Spread", "SpreadX", "SpreadY", "MinSpread", "MaxSpread", "SpreadIncrement",
        "HipFireSpread", "AimSpread", "ADSSpread", "CrossExpansion",
    }
    local reloadSpeeds = {
        "ShotgunClipinSpeed", "ShellClipinSpeed", "PreShotgunReloadSpeed", "ShotgunPumpinSpeed",
    }
    local function rateForDuration(rate, factor)
        if factor == 0 then return math.huge end
        return rate / factor
    end

    -- Compute each change from the pre-toggle value, even when two controls
    -- affect the same field. Releasing the last override restores that field.
    local function update(target, record, reset)
        local saved = record.saved
        if reset and not next(saved) then return end
        local changed = false
        local locked = table.isfrozen(target)
        local function write(key, value)
            if rawget(target, key) == value then return end
            if not changed and locked then setreadonly(target, false) end
            changed = true
            rawset(target, key, value)
        end
        local function original(key)
            local slot = saved[key]
            if slot then return slot.value end
            return rawget(target, key)
        end
        local function put(key, value)
            local old = original(key)
            if old == nil or typeof(old) ~= typeof(value) then return end
            local slot = saved[key] or {value = old}
            saved[key] = slot
            slot.pending = value
        end
        local function scale(key, factor, speed)
            local value = original(key)
            if type(value) == "number" then
                put(key, speed and rateForDuration(value, factor) or value * factor)
            end
        end

        if not reset then
            local mag = weapon.infiniteammo and weapon.ammomode ~= "reserve"
            local reserve = weapon.infiniteammo and weapon.ammomode ~= "magazine"
            if reserve and (record.gun or record.reserve or record.live) then
                put("Ammo", math.huge)
                put("MaxAmmo", math.huge)
                put("LimitedAmmoEnabled", false)
            end
            if mag and (record.gun or record.live) then
                put("AmmoPerMag", math.huge)
                put("AmmoCost", 0)
                put("Mag", math.huge)
            end
            if record.gun or record.accuracy then
                if weapon["no recoil"] then
                    for _, key in recoilFields do scale(key, weapon.recoilpercent / 100) end
                    if weapon.recoilpercent == 0 then put("CameraRecoilingEnabled", false) end
                end
                if weapon["no spread"] then
                    for _, key in spreadFields do scale(key, weapon.spreadpercent / 100) end
                end
                if weapon.scopesway then scale("ScopeSwaySpeed", weapon.swaypercent / 100) end
            end
            local reload = weapon.reloadpercent / 100
            if record.pump and weapon.instantreload then
                scale("ShotgunPumpinAnimationSpeed", reload, true)
            end
            if record.gun then
                if weapon.customAimFov then put("ADSFieldOfView", weapon.aimFov) end
                if weapon.customAimCross then put("HideCrosshair", weapon.aimCrossMode == "Hide") end
                for _, group in viewGroups do
                    if not weapon[group[2]] then continue end
                    for _, row in group[4] do
                        -- Scope motion uses a divisor in the camera calculation.
                        local factor = weapon[row[1]] / 100
                        if row[5] then factor = 1 / factor end
                        if factor == 1 then continue end
                        for _, key in row[3] do scale(key, factor) end
                    end
                end
                if weapon.rapidfire then
                    if weapon.firemode == "fixed seconds" then
                        put("FireRate", weapon.firerate)
                        put("MaximumFireRate", weapon.firerate)
                        put("FireRateIncrement", 0)
                    else
                        scale("FireRate", weapon.firepercent / 100)
                    end
                    if weapon.forceauto then put("Auto", true) end
                    if weapon.skipdelays then
                        for _, key in {"DelayBeforeFiring", "DelayAfterFiring", "ChargingTime",
                            "LaserBeamStartupDelay", "LaserBeamStopDelay", "ShotgunPumpinSpeed"} do
                            put(key, 0)
                        end
                    end
                end
                if weapon.instantreload then
                    scale("ReloadTime", reload)
                    scale("TacticalReloadTime", reload)
                    -- Existing profiles link playback to duration. Manual playback
                    -- takes precedence, even at 1× where the original is restored.
                    if not weapon.adjustReloadPlayback then
                        scale("ReloadAnimationSpeed", reload, true)
                        scale("TacticalReloadAnimationSpeed", reload, true)
                    end
                    for _, key in reloadSpeeds do scale(key, reload, true) end
                end
                if weapon.instantrev and target.MinigunEnabled then
                    local rev = weapon.revpercent / 100
                    scale("DelayBeforeFiring", rev)
                    scale("FireRateIncrement", rev, true)
                    scale("MinigunRevUpAnimationSpeed", rev, true)
                    scale("MinigunRevDownAnimationSpeed", rev, true)
                end
                if weapon.hitscan then
                    put("ProjectileType", "Normal")
                    put("ProjectileMotion", false)
                    put("BulletType", "Normal")
                    put("UseBulletSpeed", true)
                    put("BulletSpeed", math.huge)
                    put("DecayVelocity", 0)
                elseif weapon.customspeed then
                    scale("BulletSpeed", weapon.speedpercent / 100)
                end
                if weapon.nodrop or weapon.hitscan then
                    local gravity = weapon.hitscan and 0 or weapon.gravitypercent / 100
                    for _, key in {"Acceleration", "Gravity"} do
                        local value = original(key)
                        local kind = typeof(value)
                        if kind == "Vector3" or kind == "Vector2" or kind == "number" then
                            put(key, value * gravity)
                        end
                    end
                end
                if weapon.customrange then put("Range", weapon.gunrange == 0 and math.huge or weapon.gunrange) end
                if weapon.nobounce then put("BounceAmount", 0) end
            end
            if record.live and weapon.instantrev and weapon.revpercent == 0 and record.settings.MinigunEnabled then
                local maxRate = record.settings.MaximumFireRate
                if type(maxRate) == "number" then put("CurrentFireRate", maxRate) end
                put("HoldDown", true)
            end
            if (record.gun or record.penetration) and weapon["infinite penetration"] then
                put("PenetrationAmount", 9e9)
                put("PenetrationDepth", 9e9)
                put("DamageThroughWall", true)
                put("IgnoreHumanoids", false)
            end
            if (record.gun or record.sprint) and weapon.runwithgun then put("HoldDownEnabled", false) end
        end
        for key, slot in saved do
            -- Commit only the final value when two controls share a field.
            if slot.pending ~= nil then
                write(key, slot.pending)
                slot.pending = nil
            else
                write(key, slot.value)
                saved[key] = nil
            end
        end
        if changed and locked then setreadonly(target, true) end
    end

    local function applyAll(reset)
        -- Live minigun rates depend on the updated maximum in the settings.
        for target, record in records do
            if not record.live then update(target, record, reset) end
        end
        for target, record in records do
            if record.live then update(target, record, reset) end
        end
    end

    local function hasOverrides()
        if not equipped then return false end
        for _, key in activeKeys do
            if weapon[key] then return true end
        end
        return false
    end

    local function needsRuntime()
        return hasOverrides() and (weapon.infiniteammo or weapon.instantrev or not filtergc or not next(records))
    end

    local function resolveRuntime()
        if cache.found.runtime or cache.pending == equipSerial or not needsRuntime() then return end
        local serial, dest, item = equipSerial, cache, equipped
        local function current()
            return not stopped and serial == equipSerial and needsRuntime()
        end
        dest.pending = serial
        task.defer(function()
            if current() then indexRuntime({[item] = dest}, current) end
            if dest.pending == serial then dest.pending = nil end
            if current() then applyAll(false) end
        end)
    end

    local function schedule(scan)
        if stopped or not initialized then return end
        rescan = rescan or scan
        if queued then return end
        queued = true
        task.defer(function()
            queued = false
            if stopped then return end
            local scanNeeded = rescan
            rescan = false
            if not hasOverrides() then
                applyAll(true)
                return
            end
            if scanNeeded and not cache.warming then discover({[equipped] = cache}) end
            applyAll(false)
            if scanNeeded and not cache.warming then resolveRuntime() end
        end)
    end

    -- A stationary, screen-centered overlay. No per-frame work or targeting.
    local palette = {
        White = Color3.new(1, 1, 1), Lime = Color3.fromRGB(150, 255, 80),
        Cyan = Color3.fromRGB(77, 229, 255), Pink = Color3.fromRGB(255, 113, 185),
        Gold = Color3.fromRGB(255, 210, 79),
    }
    local reticle = create("Frame", overlay, {
        Name = "WeaponCrosshair", BackgroundTransparency = 1, Visible = false,
        Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(0, 0), ZIndex = 6,
    })
    local parts = {}
    for i = 1, 5 do
        parts[i] = create("Frame", reticle, {
            AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0, ZIndex = 6,
        })
    end
    local function drawSight()
        local style = weapon.sightStyle
        reticle.Visible = equipped ~= nil and style ~= "Off"
        if not reticle.Visible then return end
        local length, width = weapon.sightLength, weapon.sightWidth
        local offset = weapon.sightGap + length / 2
        for i, part in parts do
            local dot, horizontal = i == 5, i <= 2
            part.Visible = if dot then style ~= "Cross" else style ~= "Dot"
            part.BackgroundColor3 = palette[weapon.sightColor]
            part.BackgroundTransparency = 1 - weapon.sightOpacity / 100
            local delta = if i % 2 == 0 then offset else -offset
            part.Position = UDim2.fromOffset(horizontal and delta or 0, (not horizontal and not dot) and delta or 0)
            part.Size = UDim2.fromOffset(horizontal and length or width, (horizontal or dot) and width or length)
        end
    end
    local function sightEnabled() return weapon.sightStyle ~= "Off" end
    local function sightArms() return sightEnabled() and weapon.sightStyle ~= "Dot" end
    -- A local worksheet with sample values. No firing loop, inventory changes
    -- or weapon refreshes are needed to estimate a timeline.
    local previewSummary, lastSummary
    local function refreshPreview()
        if not previewSummary then return end
        local capacity = weapon.previewCapacity
        local groups = math.ceil(capacity / weapon.previewBurst)
        local pauses = 0
        if weapon.previewHeat > 0 then
            local shots = math.max(1, math.ceil(weapon.previewHeatLimit / weapon.previewHeat))
            pauses = math.floor((capacity - 1) / shots)
        end
        local first = weapon.previewEquip + weapon.previewCharge
        local last = first + (groups - 1) * (weapon.previewPause + weapon.previewCharge)
            + (capacity - groups) * weapon.previewInterval + pauses * weapon.previewCooldown
        local ready = last + weapon.previewReload
        local text = if ready < math.huge then string.format(
            "%g burst%s  •  %g cooling stop%s\nFirst shot  %.2f s\nLast shot  %.2f s\nReload complete  %.2f s",
            groups, groups == 1 and "" or "s", pauses, pauses == 1 and "" or "s", first, last, ready)
            else "Values too large to preview."
        if text ~= lastSummary then
            lastSummary = text
            previewSummary:SetText(text)
        end
    end
    local function needsWeaponRefresh(id)
        return sectionOf[id] ~= sight and sectionOf[id] ~= preview
    end
    local visibility = {
        sightColor = sightEnabled,
        aimCrossMode = function() return weapon.customAimCross end,
        ammomode = function() return weapon.infiniteammo end,
        firemode = function() return weapon.rapidfire end,
        forceauto = function() return weapon.rapidfire end,
        skipdelays = function() return weapon.rapidfire end,
        customspeed = function() return not weapon.hitscan end,
        nodrop = function() return not weapon.hitscan end,
    }
    local function showControls()
        for id, condition in visibility do
            local control = toggles[id] or options[id]
            local visible = condition()
            if control and control.Visible ~= visible then control:SetVisible(visible) end
        end
        drawSight()
        refreshPreview()
    end
    local function changed(key, value, scan)
        if weapon[key] == value then return end
        weapon[key] = value
        if not initialized or loading then return end
        onChange(key, value)
        if sectionOf[key] == preview then
            refreshPreview()
            return
        end
        if sectionOf[key] == sight then
            if key == "sightStyle" then showControls() else drawSight() end
            return
        end
        if not visibility[key] or toggles[key] or key == "firemode" then showControls() end
        schedule(scan)
    end
    local function toggle(group, key, label, default, modifier, hint)
        sectionOf[key] = group
        weapon[key] = default or false
        if not modifier then table.insert(activeKeys, key) end
        group:AddToggle(key, {
            Text = label, Default = weapon[key], Tooltip = hint,
            Callback = function(value) changed(key, value, value and not modifier) end,
        })
    end
    local function choice(group, key, label, values, names)
        sectionOf[key] = group
        weapon[key] = values[1]
        group:AddDropdown(key, {
            Text = label, Default = values[1], Values = values, Multi = false,
            FormatDisplayValue = names and function(value) return names[value] or value end,
            Callback = function(value) changed(key, value, false) end,
        })
    end
    local function slider(group, key, label, default, min, max, visible, suffix, decimals, hint, format)
        sectionOf[key] = group
        weapon[key] = default
        visibility[key] = visible
        return addSlider(group, key, {
            Text = label, Default = default, Min = min, Max = max, Rounding = decimals or 0,
            Compact = true, Visible = visible(), Suffix = suffix or "%",
            Tooltip = hint, FormatDisplayValue = format, AllowOverflow = key ~= "sightOpacity" and key ~= "aimFov",
            Callback = function(value) changed(key, value, false) end,
        })
    end

    local scaleUnits = unitPicker(profileGroup, "gunScaleUnits", "Weapon slider units")
    profileGroup:AddLabel("1× is unchanged. 2× is +100%. 0.5× is −50%.", true)

    local function scaleSlider(group, key, label, min, max, visible, hint, format)
        local function display(control, value)
            local amount = scaleText(value, 100, scaleUnits.mode)
            if format then return format(control, value, amount) end
            return control.Text .. "  " .. amount
        end
        local control = slider(group, key, label, 100, min, max, visible, "%", 1, hint, display)
        control.ScaleBase = 100
        useUnits(control, scaleUnits)
    end
    local function durationText(control, value, amount)
        return control.Text .. "  " .. amount .. (value == 0 and " (instant)" or "")
    end
    local durationHint = "0.5× (−50%) takes half as long. 0× (−100%) is instant."
    local scaleHint = "0× (−100%) removes the effect. 1.5× (+50%) increases it by half."
    toggle(ammo, "infiniteammo", "Unlimited ammo")
    choice(ammo, "ammomode", "Keep full", {"both", "magazine", "reserve"}, {
        both = "Magazine and reserve", magazine = "Magazine only", reserve = "Reserve only",
    })
    ammo:AddDivider()
    toggle(ammo, "instantreload", "Adjust reload duration", false, false,
        "For independent animation speed, open the Reload tab.")
    scaleSlider(ammo, "reloadpercent", "Reload time", 0, 200, function() return weapon.instantreload end,
        durationHint, durationText)
    ammo:AddDivider()
    toggle(ammo, "runwithgun", "Shoot while sprinting")

    toggle(fire, "rapidfire", "Adjust time between shots")
    choice(fire, "firemode", "Set the interval using", {"fixed seconds", "% of original"}, {
        ["fixed seconds"] = "Seconds between shots", ["% of original"] = "Relative to original",
    })
    slider(fire, "firerate", "Shot interval", 0.015, 0, 1, function()
        return weapon.rapidfire and weapon.firemode == "fixed seconds"
    end, " s", 3, "Shorter intervals mean faster fire. RPM is the theoretical rate before other delays.",
        function(_, v)
            if v == 0 then return "No shot interval" end
            return string.format("%.3f s  •  %.0f RPM", v, 60 / v)
        end)
    scaleSlider(fire, "firepercent", "Shot interval", 1, 200, function()
        return weapon.rapidfire and weapon.firemode == "% of original"
    end, "A shorter interval means faster fire. Halving the interval doubles the rate.",
        function(_, v, amount) return string.format("%s interval  •  %.3g× rate", amount, 100 / v) end)
    toggle(fire, "forceauto", "Hold to fire continuously", true, true)
    toggle(fire, "skipdelays", "Skip charge and shot delays", true, true,
        "Also affects pump actions and beam startup or shutdown delays.")
    fire:AddDivider()
    toggle(fire, "instantrev", "Adjust minigun spin-up")
    scaleSlider(fire, "revpercent", "Spin-up time", 0, 200, function() return weapon.instantrev end,
        durationHint, durationText)

    aim:AddLabel("0× (−100%) turns the effect off.", true)
    toggle(aim, "no recoil", "Adjust recoil")
    scaleSlider(aim, "recoilpercent", "Recoil strength", 0, 200, function() return weapon["no recoil"] end, scaleHint)
    toggle(aim, "no spread", "Adjust bullet spread")
    scaleSlider(aim, "spreadpercent", "Bullet spread", 0, 200, function() return weapon["no spread"] end, scaleHint)
    toggle(aim, "scopesway", "Adjust scope sway")
    scaleSlider(aim, "swaypercent", "Sway speed", 0, 200, function() return weapon.scopesway end, scaleHint)

    toggle(rounds, "hitscan", "Instant travel (hitscan)", false, false,
        "Disables bullet travel time and drop. Turn this off to edit speed and gravity again.")
    toggle(rounds, "customspeed", "Adjust bullet speed")
    scaleSlider(rounds, "speedpercent", "Bullet speed", 10, 1000, function()
        return weapon.customspeed and not weapon.hitscan
    end, "2× (+100%) doubles the original speed.")
    toggle(rounds, "nodrop", "Adjust bullet drop")
    scaleSlider(rounds, "gravitypercent", "Bullet gravity", 0, 200, function()
        return weapon.nodrop and not weapon.hitscan
    end, scaleHint)
    toggle(rounds, "customrange", "Set maximum distance")
    slider(rounds, "gunrange", "Range", 0, 0, 50000, function() return weapon.customrange end, " studs", 0,
        "Enter 0 for unlimited range.", function(_, v) return v == 0 and "Unlimited range" or nil end)
    toggle(rounds, "nobounce", "Disable ricochets")
    toggle(rounds, "infinite penetration", "Infinite penetration")

    optics:AddLabel("Release aim and aim again to see changes. Available effects depend on the gun.", true)
    reloadClips:AddLabel("Set reload duration under Ammo. Enable manual playback here to adjust the animation separately.", true)
    otherClips:AddLabel("Adjust animation playback. The time each action takes stays the same.", true)
    toggle(optics, "customAimFov", "Set field of view while aiming")
    slider(optics, "aimFov", "Aimed view", 50, 1, 120, function() return weapon.customAimFov end,
        "°", 1, "Smaller angles zoom in further.")
    for _, group in viewGroups do
        local page, key, title, rows = table.unpack(group)
        toggle(page, key, title)
        for _, row in rows do
            local hint = if key == "adjustZoom" then durationHint
                elseif page == reloadClips or page == otherClips then "2× plays twice as fast. Only affects guns with this animation."
                elseif row[5] then "How far the scope graphic moves with the mouse."
                else "Relative to the gun's original setting."
            scaleSlider(page, row[1], row[2], row[4] or 0, 200, function() return weapon[key] end, hint)
        end
    end
    toggle(style, "customAimCross", "Set built-in crosshair visibility")
    choice(style, "aimCrossMode", "While aiming", {"Hide", "Show"})
    style:AddLabel("These settings affect the gun's own crosshair. The Crosshair tab controls a separate overlay.", true)

    choice(sight, "sightStyle", "Screen center crosshair", {"Off", "Cross", "Dot", "Cross + dot"})
    choice(sight, "sightColor", "Color", {"White", "Lime", "Cyan", "Pink", "Gold"})
    slider(sight, "sightLength", "Arm length", 7, 1, 30, sightArms, " px")
    slider(sight, "sightGap", "Center gap", 4, 0, 30, sightArms, " px")
    slider(sight, "sightWidth", "Thickness", 2, 1, 10, sightEnabled, " px")
    slider(sight, "sightOpacity", "Opacity", 100, 0, 100, sightEnabled)
    sight:AddLabel("Shown while a gun is equipped. Each gun can use its own style.", true)

    preview:AddLabel("Timing estimate only. These sample values save per gun and do not affect gameplay.", true)
    local previewPage = "Magazine and burst"
    preview:AddDropdown("cyclePreviewPage", {
        Text = "Preview settings", Default = previewPage,
        Values = {previewPage, "Action times", "Heat"},
        Callback = function(value)
            cancelEdit()
            previewPage = value
            showControls()
        end,
    })
    savemanager:SetIgnoreIndexes({"cyclePreviewPage"})
    local function previewField(page, id, label, default, min, max, suffix, hint)
        slider(preview, id, label, default, min, max, function() return previewPage == page end,
            suffix, suffix == " s" and 3 or 0, hint)
    end
    previewField("Magazine and burst", "previewCapacity", "Magazine size", 30, 1, 200, " rounds")
    previewField("Magazine and burst", "previewBurst", "Shots per burst", 3, 1, 20, "", "Use 1 for single shots.")
    previewField("Magazine and burst", "previewInterval", "Within burst", 0.08, 0, 1, " s", "Gap between shots in one burst.")
    previewField("Magazine and burst", "previewPause", "Between bursts", 0.3, 0, 5, " s", "Pause before charging the next burst.")
    previewField("Action times", "previewEquip", "Equip time", 0.5, 0, 5, " s")
    previewField("Action times", "previewCharge", "Charge per burst", 0, 0, 5, " s")
    previewField("Action times", "previewReload", "Empty reload", 2, 0, 10, " s")
    previewField("Heat", "previewHeat", "Heat per shot", 0, 0, 100, "", "Zero disables cooling pauses.")
    previewField("Heat", "previewHeatLimit", "Overheat threshold", 100, 1, 500, "")
    previewField("Heat", "previewCooldown", "Cooling pause", 2, 0, 15, " s",
        "Each pause resets heat. The estimate counts pauses before the last round only.")
    preview:AddDivider()
    previewSummary = preview:AddLabel("", true)
    refreshPreview()

    local function setControl(id, value)
        local control = toggles[id] or options[id]
        control:SetValue(value)
    end
    local factory = table.clone(weapon)
    local function applyClassicPreset()
        setControl("ammomode", "both")
        setControl("firemode", "% of original")
        setControl("firepercent", 50)
        setControl("forceauto", false)
        setControl("skipdelays", false)
        for _, id in {"recoilpercent", "spreadpercent", "swaypercent", "reloadpercent", "revpercent", "gunrange"} do
            setControl(id, 0)
        end
        for _, id in {"infiniteammo", "instantreload", "rapidfire", "instantrev", "no recoil",
            "no spread", "scopesway", "hitscan", "customrange", "nobounce"} do
            setControl(id, true)
        end
    end
    actions:AddButton({
        Text = "Apply classic preset", DoubleClick = true, Func = applyClassicPreset,
        Tooltip = "Sets unlimited ammo and range, instant reload, spin-up and travel, half the shot interval, and no recoil, spread, sway or ricochets.",
    })
    actions:AddButton("Turn off gun overrides", function()
        for _, id in activeKeys do setControl(id, false) end
    end)
    actions:AddButton("Refresh equipped gun", function()
        if not equipped then library:Notify("Equip a gun first.") return end
        equipSerial += 1
        applyAll(true)
        cache = newCache()
        toolCache[equippedClient] = cache
        records = cache.records
        schedule(true)
    end)

    local function loadSelection()
        cancelEdit()
        loading = true
        local values = profiles[profileKey] or defaults
        for id, fallback in defaults do
            local value = values[id]
            if value == nil then value = fallback end
            if weapon[id] ~= value then
                weapon[id] = value
                displayProfileValue(toggles[id] or options[id], value)
            end
        end
        loading = false
        showControls()
        updateStatus()
    end

    onChange = function(id, value)
        if profileKey then
            profiles[profileKey] = table.clone(weapon)
            saveSoon()
        else
            defaults[id] = value
        end
    end

    -- Copy a snapshot so subsequent edits or a gun swap cannot change it.
    local sections = {
        Ammo = ammo, Timing = fire, Sights = optics, Accuracy = aim,
        Ballistics = rounds, Style = style, Crosshair = sight,
        ["Reload animations"] = reloadClips, ["Other animations"] = otherClips, Preview = preview,
    }
    actions:AddDivider()
    local scope = actions:AddDropdown("gunEditSection", {
        Text = "Settings to copy or reset", Default = "Accuracy",
        Values = {"Ammo", "Timing", "Sights", "Accuracy", "Ballistics", "Style", "Crosshair",
            "Reload animations", "Other animations", "Preview", "All sections"},
    })
    savemanager:SetIgnoreIndexes({"gunEditSection"})
    local copied
    local clipboard = actions:AddLabel("Copy settings, equip another gun, then paste.", true)
    local function sectionValues(name, source)
        local values = {}
        for id, group in sectionOf do
            if name == "All sections" or group == sections[name] then values[id] = source[id] end
        end
        return values
    end
    local function applySection(values)
        if not initialized then return end
        local target = profileKey and table.clone(weapon) or defaults
        local modified, needsRefresh = false, false
        for id, value in values do
            if target[id] ~= value then
                modified = true
                if needsWeaponRefresh(id) then needsRefresh = true end
                target[id] = value
            end
        end
        if not modified then library:Notify("These settings already match.") return end
        if profileKey then
            profiles[profileKey] = target
            saveSoon()
        end
        loadSelection()
        if needsRefresh then schedule(true) end
    end
    actions:AddButton("Copy selected settings", function()
        copied = sectionValues(scope.Value, weapon)
        local source = profileKey or "Shared defaults"
        clipboard:SetText("Copied " .. scope.Value .. " • " .. displayName(source))
    end)
    actions:AddButton({Text = "Paste copied settings", DoubleClick = true, Func = function()
        if not copied then library:Notify("Copy settings first.") return end
        applySection(copied)
    end})
    actions:AddButton({Text = "Reset selected settings", DoubleClick = true, Func = function()
        applySection(sectionValues(scope.Value, profileKey and defaults or factory))
    end})
    actions:AddLabel("Reset uses shared values for a gun and original menu values for shared settings.", true)

    -- Hub configs read and write the shared defaults. Loading one while holding
    -- a customized gun must not overwrite that gun's saved settings.
    local function separateHubDefaults()
        for _, kind in {"Slider", "Toggle", "Dropdown"} do
            local parser = savemanager.Parser[kind]
            local save, load = parser.Save, parser.Load
            parser.Save = function(id, object)
                if defaults[id] ~= nil then return save(id, {Value = defaults[id], Multi = false}) end
                return save(id, object)
            end
            parser.Load = function(id, data)
                if defaults[id] == nil then return load(id, data) end
                local value = validated(id, data.value)
                if value == nil then return end
                defaults[id] = value
                if not profiles[profileKey] then
                    loading = true
                    setControl(id, value)
                    loading = false
                    showControls()
                    if needsWeaponRefresh(id) then schedule(true) end
                end
            end
        end
    end

    profileGroup:AddButton("Save equipped gun now", function()
        if not profileKey then library:Notify("Equip a gun first.") return end
        profiles[profileKey] = table.clone(weapon)
        dirty = true
        flush()
        updateStatus()
    end)
    profileGroup:AddButton({
        Text = "Remove equipped gun profile", DoubleClick = true,
        Func = function()
            if not profileKey then library:Notify("Equip a gun first.") return end
            profiles[profileKey] = nil
            saveSoon()
            loadSelection()
            schedule(true)
        end,
    })
    profileGroup:AddLabel("Right-click to type past the drag limit. Use the selected units or type 1.5x or +50%. Enter applies, Esc cancels.", true)

    -- Collect new clients once, including tools added after loading. Returning
    -- an already cached weapon to the backpack does not launch another scan.
    local generation = 0
    local seenMelee = setmetatable({}, {__mode = "k"})
    local warming, queuedWarm, rerun = false, false, false
    local function queueBackpack()
        if stopped or queuedWarm then return end
        if warming then
            rerun = true
            return
        end
        queuedWarm = true
        task.defer(function()
            queuedWarm = false
            if stopped then return end
            local bag = localplayer:FindFirstChildOfClass("Backpack")
            if not bag then return end
            local batch, meleeItems = {}, {}
            for _, item in bag:GetChildren() do
                if not item:IsA("Tool") then continue end
                local client = item:FindFirstChild("GunClient")
                if client then
                    if not toolCache[client] then
                        local dest = newCache()
                        dest.warming = true
                        batch[item], toolCache[client] = dest, dest
                    end
                elseif not seenMelee[item] and item:FindFirstChild("MeleeHitbox") then
                    seenMelee[item] = true
                    table.insert(meleeItems, item)
                end
            end
            if not next(batch) and #meleeItems == 0 then return end
            warming = true
            local ticket = generation
            local function current()
                return not stopped and generation == ticket and bag.Parent == localplayer
            end
            local ok, reason = pcall(function()
                if #meleeItems > 0 then meleeEditor.prime(meleeItems) end
                if not next(batch) or not current() then return end
                discover(batch, current)
                if current() then indexRuntime(batch, current) end
            end)
            if not ok then warn("Weapon preload failed: " .. tostring(reason)) end
            for _, dest in batch do
                dest.warming = nil
                if not ok or not next(dest.records) then table.clear(dest.found) end
                if dest == cache and current() then schedule(true) end
            end
            warming = false
            if rerun then
                rerun = false
                queueBackpack()
            end
        end)
    end

    local function selectEquipped()
        if stopped then return end
        local char = localplayer.Character
        local gun, client, meleeTool
        if char then
            for _, child in char:GetChildren() do
                if not child:IsA("Tool") then continue end
                client = child:FindFirstChild("GunClient")
                if client then
                    gun = child
                    break
                elseif child:FindFirstChild("MeleeHitbox") or char:FindFirstChild("MeleeHandlerClient") then
                    meleeTool = child
                end
            end
        end
        meleeEditor.select(not gun and meleeTool or nil)
        if gun == equipped and client == equippedClient then return end
        equipSerial += 1
        applyAll(true)
        equipped, equippedClient = gun, client
        profileKey = gun and gun.Name
        -- Weak client keys also invalidate the lookup when GunClient is replaced.
        local previous = client and toolCache[client]
        local cold = gun and (not previous or (not previous.warming and not next(previous.records)))
        if cold or not gun then
            cache = newCache()
            if client then toolCache[client] = cache end
        else
            cache = previous
        end
        records = cache.records
        loadSelection()
        if not hasOverrides() then return end
        if cold then
            -- Wait for the tool's local settings to initialize once. Short-lived
            -- equips should never start a lookup for a weapon that's already gone.
            local serial = equipSerial
            task.delay(0.2, function()
                if not stopped and serial == equipSerial and not next(records) then schedule(true) end
            end)
        else
            schedule(true)
        end
    end

    local selectionQueued = false
    local function queueSelection(item)
        if stopped or selectionQueued then return end
        if not item:IsA("Tool") and item.Name ~= "GunClient" and item.Name ~= "MeleeHitbox" then return end
        selectionQueued = true
        task.defer(function()
            selectionQueued = false
            selectEquipped()
        end)
    end

    local function watchCharacter(char)
        if connections.added then connections.added:Disconnect() end
        if connections.removed then connections.removed:Disconnect() end
        generation += 1
        table.clear(toolCache)
        table.clear(seenMelee)
        equippedClient = nil
        if char then
            connections.added = char.DescendantAdded:Connect(queueSelection)
            connections.removed = char.DescendantRemoving:Connect(queueSelection)
        end
        selectEquipped()
        queueBackpack()
    end

    startWeapons = function()
        if stopped then return end
        defaults = table.clone(weapon)
        readProfiles()
        meleeEditor.save = saveSoon
        vehicleEditor.start(saveSoon)
        separateHubDefaults()
        initialized = true
        showControls()
        updateStatus()
        connections.character = localplayer:GetPropertyChangedSignal("Character"):Connect(function()
            watchCharacter(localplayer.Character)
        end)
        connections.backpack = localplayer.DescendantAdded:Connect(function(item)
            if item:IsA("Tool") then
                local client = item:FindFirstChild("GunClient")
                if (client and toolCache[client]) or seenMelee[item] then return end
            elseif item.Name == "GunClient" and toolCache[item] then
                return
            end
            if item:IsA("Backpack") or item:IsA("Tool") or item.Name == "GunClient" or item.Name == "MeleeHitbox" then
                queueBackpack()
            end
        end)
        watchCharacter(localplayer.Character)
    end
    stopWeapons = function()
        stopped = true
        flush()
        for _, connection in connections do connection:Disconnect() end
        applyAll(true)
        table.clear(toolCache)
    end
end

do
    local loottab = itemteleports:AddTab("Loot")
    local teleportobject
    local loot = {}

    local function getloot()
        table.clear(loot)

        for _,v in lootfolder:GetChildren() do -- ui lib treats object with same name as same entry ffs, would do counting method but debugid is easier and shorter
            if v and v.Name then
                local uid = v.Name .. v:GetDebugId()
                table.insert(loot, uid)
            end
        end
    end

    loottab:AddDropdown('lootobjects',{
		Values = loot,
		Default = loot[1] or "None",
		Multi = false,
		Text = "Loot item",
		Callback = function(v)
            for _,l in lootfolder:GetChildren() do
                if string.find(v, l.Name) then
                    teleportobject = l
                end
            end
		end
	})

    lootteleport = loottab:AddButton({
        Text = "Teleport to selection",
        Func = function()
            if localplayer and localplayer.Character and teleportobject ~= nil then
                localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame = CFrame.new(teleportobject.Position)
            end
        end,
        DoubleClick = false,
        Visible = true
    })

    refreshdropdown = loottab:AddButton({
        Text = "Refresh list",
        Func = function()
            teleportobject = nil
            options.lootobjects:SetValues({})
            getloot()
            options.lootobjects:SetValues(loot)
        end,
        DoubleClick = false,
        Visible = true
    })

    loottab:AddDivider()

    saveoldcframe = loottab:AddButton({
        Text = "Save current position",
        Func = function()
            if localplayer and localplayer.Character then
                ogcframe = localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame
            end
        end,
        DoubleClick = false,
        Visible = true
    })

    teleportooldcframe = loottab:AddButton({
        Text = "Return to saved position",
        Func = function()
            if localplayer and localplayer.Character and ogcframe then
                localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame = ogcframe
            end
        end,
        DoubleClick = false,
        Visible = true
    })
end

do
    local ammotab = itemteleports:AddTab("Ammo")
    local teleportobject
    local ammo = {}

    local function getloot()
        table.clear(ammo)

        for _,v in ammofolder:GetChildren() do
            if v and v.Name then
                local uid = v.Name .. v:GetDebugId()
                table.insert(ammo, uid)
            end
        end
    end

    ammotab:AddDropdown('ammoobjects',{
		Values = ammo,
		Default = ammo[1] or "None",
		Multi = false,
		Text = "Ammo box",
		Callback = function(v)
            for _,l in ammofolder:GetChildren() do
                if string.find(v, l.Name) then
                    teleportobject = l
                end
            end
		end
	})

    ammoteleport = ammotab:AddButton({
        Text = "Teleport to selection",
        Func = function()
            if localplayer and localplayer.Character and teleportobject ~= nil then
                localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame = CFrame.new(teleportobject.Position)
            end
        end,
        DoubleClick = false,
        Visible = true
    })

    refreshdropdown = ammotab:AddButton({
        Text = "Refresh list",
        Func = function()
            teleportobject = nil
            options.ammoobjects:SetValues({})
            getloot()
            options.ammoobjects:SetValues(ammo)
        end,
        DoubleClick = false,
        Visible = true
    })

    ammotab:AddDivider()

    saveoldcframe = ammotab:AddButton({
        Text = "Save current position",
        Func = function()
            if localplayer and localplayer.Character then
                ogcframe = localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame
            end
        end,
        DoubleClick = false,
        Visible = true
    })

    teleportooldcframe = ammotab:AddButton({
        Text = "Return to saved position",
        Func = function()
            if localplayer and localplayer.Character and ogcframe then
                localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame = ogcframe
            end
        end,
        DoubleClick = false,
        Visible = true
    })
end

do
    local vehicletab = itemteleports:AddTab("Vehicles")
    local teleportobject
    local vehicles = {}

    local function getloot()
        table.clear(vehicles)

        for _,v in vehiclefolder:GetChildren() do
            if v and v.Name then
                local uid = v.Name .. v:GetDebugId()
                table.insert(vehicles, uid)
            end
        end
    end

    vehicletab:AddDropdown('vehicleobjects',{
		Values = vehicles,
		Default = vehicles[1] or "None",
		Multi = false,
		Text = "Vehicle",
		Callback = function(v)
            for _,l in vehiclefolder:GetChildren() do
                if string.find(v, l.Name) then
                    teleportobject = l
                end
            end
		end
	})

    vehicleteleport = vehicletab:AddButton({
        Text = "Teleport to selection",
        Func = function()
            if localplayer and localplayer.Character and teleportobject ~= nil then
                localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame = CFrame.new(teleportobject:GetPivot().Position)
            end
        end,
        DoubleClick = false,
        Visible = true
    })

    refreshdropdown = vehicletab:AddButton({
        Text = "Refresh list",
        Func = function()
            teleportobject = nil
            options.vehicleobjects:SetValues({})
            getloot()
            options.vehicleobjects:SetValues(vehicles)
        end,
        DoubleClick = false,
        Visible = true
    })

    vehicletab:AddDivider()

    saveoldcframe = vehicletab:AddButton({
        Text = "Save current position",
        Func = function()
            if localplayer and localplayer.Character then
                ogcframe = localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame
            end
        end,
        DoubleClick = false,
        Visible = true
    })

    teleportooldcframe = vehicletab:AddButton({
        Text = "Return to saved position",
        Func = function()
            if localplayer and localplayer.Character and ogcframe then
                localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame = ogcframe
            end
        end,
        DoubleClick = false,
        Visible = true
    })
end

do
    local selectedpoi = pois.Spawn or nil

    poiteleports:AddDropdown('pois',{
		Values = poinames,
		Default = poinames[1] or "None",
		Multi = false,
		Text = "Destination",
		Callback = function(v)
            selectedpoi = pois[v]
		end
	})

    poiteleport = poiteleports:AddButton({
        Text = "Teleport to selection",
        Func = function()
            if localplayer and localplayer.Character and selectedpoi ~= nil then
                localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame = selectedpoi
            end
        end,
        DoubleClick = false,
        Visible = true
    })

    poiteleports:AddDivider()

    saveoldcframe = poiteleports:AddButton({
        Text = "Save current position",
        Func = function()
            if localplayer and localplayer.Character then
                ogcframe = localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame
            end
        end,
        DoubleClick = false,
        Visible = true
    })

    teleportooldcframe = poiteleports:AddButton({
        Text = "Return to saved position",
        Func = function()
            if localplayer and localplayer.Character and ogcframe then
                localplayer.Character:FindFirstChild("HumanoidRootPart").CFrame = ogcframe
            end
        end,
        DoubleClick = false,
        Visible = true
    })
end

do
    local movement = tabs.world:AddLeftGroupbox("Movement")
    local jumppower = 20
    local walkspeed = 18

    movement:AddToggle('walkspeedoverride',{
        Default = false,
        Text = "Override walk speed",
        Callback = function(v)
            options.walkspeed:SetVisible(v)

            if v then
                walkspeedcon = runserv.Heartbeat:Connect(function()
                    if localplayer and localplayer.Character then
                        local hum = localplayer and localplayer.Character and localplayer.Character:FindFirstChildOfClass("Humanoid")

                        if hum and hum.WalkSpeed and hum.WalkSpeed ~= walkspeed then
                            hum.WalkSpeed = walkspeed
                        end
                    end
                end)
            else
                if walkspeedcon then
                    walkspeedcon:Disconnect()
                    walkspeedcon = nil
                end
            end
        end
    })
    addSlider(movement, 'walkspeed',{
        AllowOverflow = true,
        Min = 1,
        Max = 500,
        Rounding = 0,
        Default = walkspeed,
        Compact = true,
        Text = "Walk speed (studs/s)",
        Visible = false,
        Callback = function(v) 
            walkspeed = v
        end
    })

    movement:AddToggle('jumppoweroverride',{
        Default = false,
        Text = "Override jump power",
        Callback = function(v)
            options.jumppower:SetVisible(v)
            
            if v then
                jumppowercon = runserv.Heartbeat:Connect(function()
                    if localplayer and localplayer.Character then
                        local hum = localplayer and localplayer.Character and localplayer.Character:FindFirstChildOfClass("Humanoid")

                        if hum and hum.JumpPower and hum.JumpPower ~= jumppower then
                            hum.JumpPower = jumppower
                        end
                    end
                end)
            else
                if jumppowercon then
                    jumppowercon:Disconnect()
                    jumppowercon = nil
                end
            end
        end
    })
    addSlider(movement, 'jumppower',{
        AllowOverflow = true,
        Min = 1,
        Max = 350,
        Rounding = 0,
        Default = jumppower,
        Compact = true,
        Text = "Jump power",
        Visible = false,
        Callback = function(v) 
            jumppower = v
        end
    })
end

misc:AddToggle('staffdetector',{
    Default = false,
    Text =  "Staff notifications",
    Tooltip = "Notify when a staff member is present or joins the server.",
    Callback = function(v)
        if v then
            staffdetectorcon = game:GetService("Players").PlayerAdded:Connect(function(p) 
                if p then
                    local rank = p:GetRoleInGroup(10668871)

                    if rank == "Guest" then return end
                    if rank == "Verified" then return end
                    if rank == "Influencer" then return end

                    if rank then
                        local msg = "staff joined " .. "(" .. p.Name .. ", " .. rank ..")"

                        if msg then
                            library:Notify({
                                Title = "Staff notifications",
                                Description = msg,
                                Time = 5,
                            })
                        end
                    end
                end
            end)

            for _,p in game:GetService("Players"):GetPlayers() do
                if p then
                    local rank = p:GetRoleInGroup(10668871)

                    if rank == "Guest" then return end
                    if rank == "Verified" then return end
                    if rank == "Influencer" then return end

                    if rank then
                        local msg = "staff found " .. "(" .. p.Name .. ", " .. rank ..")"

                        if msg then
                            library:Notify({
                                Title = "Staff notifications",
                                Description = msg,
                                Time = 5,
                            })
                        end
                    end
                end
            end
        else
            if staffdetectorcon then
                staffdetectorcon:Disconnect()
                staffdetectorcon = nil
            end
        end
    end
})

do
    local groups = {}
    local black = Color3.new(0, 0, 0)
    local white = Color3.new(1, 1, 1)
    local outlines = create("Folder", workspace, {Name = "AniphobiaHighlights"})

    local function category(id, tint, source, living, placement)
        local tabs = placement and placementVisuals or objectvisuals
        local group = tabs:AddTab(placement or (id:sub(1, 1):upper() .. id:sub(2)))
        local cfg = {source = source, entries = {}, id = id, placement = placement}
        table.insert(groups, cfg)
        local toggle, slider, color, choice, when = controls(group, cfg, id)
        toggle("esp", "Enable " .. id .. " ESP", false)
        slider("range", "Range (studs, 0 = unlimited)", placement and 0 or (living and 1500 or 600), 0, 10000)
        slider("limit", "Max targets (nearest first)", living and 50 or 30, 1, 150)
        if not placement then toggle("hideDead", "Hide dead or destroyed targets", living) end
        group:AddDivider()
        toggle("chams", "Highlight models (chams)", true)
        when("chams")
        color("color", "Fill color", tint)
        slider("esptrans", "Fill transparency", 0.65, 0, 1, 2)
        color("edge", "Outline color", tint)
        slider("edgeTrans", "Outline transparency", 0.05, 0, 1, 2)
        toggle("through", "Show highlights through walls", true)
        group:AddDivider()
        when()
        toggle("box", "Show bounding boxes", living or placement ~= nil)
        when("box")
        choice("boxStyle", "Box style", {"full", "corners"}, "corners")
        color("boxColor", "Box color", tint)
        slider("width", "Box thickness (px)", 2, 1, 5)
        slider("boxTrans", "Box transparency", 0, 0, 1, 2)
        group:AddDivider()
        when()
        toggle("names", "Show names", true)
        if id == "player" then
            choice("nameMode", "Name format", {"username", "display name", "both"}, "username")
        end
        toggle("distance", "Show distance", true)
        color("textColor", "Label color", placement and tint or white)
        slider("textSize", "Text size (px)", 14, 10, 24)
        toggle("shadow", "Outline text", true)
        if placement then
            cfg.hpText, cfg.hpBar = false, false
            return
        end
        group:AddDivider()
        toggle("hpText", "Show health values", living)
        toggle("hpBar", "Show health bar", living)
        when("hpText")
        choice("format", "Health display", {"current / max", "percent", "current"}, "current / max")
        when("hpBar")
        choice("barSide", "Health bar side", {"left", "right"}, "left")
        slider("barWidth", "Bar width (px)", 4, 2, 10)
        when()
        color("low", "Low health color", Color3.fromRGB(255, 80, 67))
        color("high", "Full health color", Color3.fromRGB(80, 242, 143))
    end

    category("waifu", Color3.fromRGB(255, 93, 112), waifus, true)
    category("player", Color3.fromRGB(51, 224, 207), nil, true)
    category("loot", Color3.fromRGB(121, 234, 81), function()
        if not lootfolder or not lootfolder:IsDescendantOf(workspace) then
            lootfolder = workspace:FindFirstChild("LootItems", true)
        end
        return lootfolder
    end, false)
    category("ammo", Color3.fromRGB(253, 196, 80), function()
        return workspace:FindFirstChild("AmmoBoxes")
    end, false)
    category("vehicle", Color3.fromRGB(114, 151, 255), function()
        return workspace:FindFirstChild("Vehicles")
    end, false)
    category("key", Color3.fromRGB(255, 220, 80), function()
        return workspace:FindFirstChild("KeyPlacements")
    end, false, "Key")
    category("code", Color3.fromRGB(101, 216, 255), function()
        return workspace:FindFirstChild("CodePlacements")
    end, false, "Code")

    local function readNumber(obj, field)
        local value = obj:GetAttribute(field)
        if type(value) == "number" then return value end
        local child = obj:FindFirstChild(field)
        if child and (child:IsA("NumberValue") or child:IsA("IntValue")) then
            return child.Value
        end
    end

    local function health(obj)
        local hum = obj:FindFirstChildOfClass("Humanoid")
        if hum then return hum.Health, hum.MaxHealth end
        return readNumber(obj, "Health"), readNumber(obj, "MaxHealth")
    end

    local function healthLabel(hp, maximum, ratio, format)
        if ratio and format == "percent" then return math.round(100 * ratio) .. "%" end
        if ratio and format == "current / max" then
            return math.ceil(hp) .. " / " .. math.ceil(maximum) .. " HP"
        end
        return math.ceil(hp) .. " HP"
    end

    local function displayName(entry, cfg)
        if cfg.placement then return cfg.placement end
        local player = entry.player
        if not player then return entry.obj.Name end
        if cfg.nameMode == "display name" then return player.DisplayName end
        if cfg.nameMode == "both" then return player.DisplayName .. " (@" .. player.Name .. ")" end
        return player.Name
    end

    local function frame(parent, name, z)
        return create("Frame", parent, {
            Name = name, BorderSizePixel = 0, BackgroundTransparency = 1, ZIndex = z or 1,
        })
    end

    local function label(parent, name, y, anchor)
        return create("TextLabel", parent, {
            Name = name, AnchorPoint = Vector2.new(0.5, anchor),
            Position = UDim2.new(0.5, 0, y, y == 0 and -3 or 3),
            Size = UDim2.fromOffset(400, 24), Font = Enum.Font.GothamMedium,
            TextStrokeColor3 = black, BackgroundTransparency = 1, Text = "", ZIndex = 3,
        })
    end

    local function newPanel(entry)
        local panel = frame(overlay, entry.obj.Name)
        entry.panel = panel
        entry.title = label(panel, "Name", 0, 1)
        entry.info = label(panel, "Details", 1, 0)
        entry.track = frame(panel, "Health", 2)
        entry.track.BackgroundColor3, entry.track.BackgroundTransparency = black, 0.15
        entry.fill = frame(entry.track, "Fill")
        entry.fill.AnchorPoint = Vector2.new(0, 1)
        entry.fill.Position = UDim2.new(0, 1, 1, -1)
        entry.fill.BackgroundTransparency = 0
    end

    local function drawBox(entry, cfg)
        if not cfg.box then
            if entry.box then entry.box.Visible = false end
            return
        end
        if not entry.box then
            entry.box = frame(entry.panel, "Box")
            entry.box.Size = UDim2.fromScale(1, 1)
            entry.segments = {}
            for x = 0, 1 do
                for y = 0, 1 do
                    local function segment()
                        local line = frame(entry.box, "Edge")
                        line.AnchorPoint = Vector2.new(x, y)
                        line.Position = UDim2.fromScale(x, y)
                        table.insert(entry.segments, line)
                    end
                    segment()
                    segment()
                end
            end
        end
        entry.box.Visible = true
        local length = cfg.boxStyle == "full" and 0.5 or 0.25
        for i, line in entry.segments do
            line.Size = i % 2 == 1 and UDim2.new(length, 0, 0, cfg.width)
                or UDim2.new(0, cfg.width, length, 0)
            line.BackgroundColor3, line.BackgroundTransparency = cfg.boxColor, cfg.boxTrans
        end
    end

    local function drawPanel(entry, cfg, x, y, w, h)
        if not entry.panel then newPanel(entry) end
        local panel = entry.panel
        panel.Position, panel.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h)
        panel.Visible = true
        if entry.panelRevision == cfg.revision and not entry.dirty then return end
        if entry.panelRevision ~= cfg.revision then drawBox(entry, cfg) end
        entry.panelRevision, entry.dirty = cfg.revision, false
        local hp, maximum = entry.hp, entry.maximum
        local ratio = hp and maximum and maximum > 0 and math.clamp(hp / maximum, 0, 1) or nil
        local tint = ratio and cfg.low:Lerp(cfg.high, ratio) or cfg.textColor
        entry.track.Visible = cfg.hpBar and ratio ~= nil
        if entry.track.Visible then
            local right = cfg.barSide == "right"
            entry.track.Position = UDim2.new(right and 1 or 0, right and 3 or -cfg.barWidth - 5, 0, 0)
            entry.track.Size = UDim2.new(0, cfg.barWidth + 2, 1, 0)
            entry.fill.Size = UDim2.new(0, cfg.barWidth, ratio, -2 * ratio)
            entry.fill.BackgroundColor3 = tint
        end
        local title, info = entry.title, entry.info
        title.Visible = cfg.names
        if cfg.names then title.Text = displayName(entry, cfg) end
        title.TextColor3 = cfg.textColor
        local hasHP = cfg.hpText and hp ~= nil
        local text = hasHP and healthLabel(hp, maximum, ratio, cfg.format) or ""
        if cfg.distance then
            text ..= (hasHP and "   " or "") .. entry.distance .. " st"
        end
        info.Visible, info.Text = text ~= "", text
        info.TextColor3 = hasHP and tint or cfg.textColor
        title.TextSize, info.TextSize = cfg.textSize, cfg.textSize
        local alpha = cfg.shadow and 0.15 or 1
        title.TextStrokeTransparency, info.TextStrokeTransparency = alpha, alpha
    end

    -- Project all eight corners so rotated models and individual parts both fit.
    local function bounds(camera, obj)
        local cf, size
        if obj:IsA("Model") then
            cf, size = obj:GetBoundingBox()
        else
            cf, size = obj.CFrame, obj.Size
        end
        local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
        local half = size / 2
        for x = -1, 1, 2 do
            for y = -1, 1, 2 do
                for z = -1, 1, 2 do
                    local point = camera:WorldToViewportPoint(cf * Vector3.new(half.X*x, half.Y*y, half.Z*z))
                    if point.Z <= 0.05 then return end
                    left, top = math.min(left, point.X), math.min(top, point.Y)
                    right, bottom = math.max(right, point.X), math.max(bottom, point.Y)
                end
            end
        end
        if right < 0 or bottom < 0 or left > camera.ViewportSize.X or top > camera.ViewportSize.Y then return end
        local w, h = math.max(12, math.ceil(right - left)), math.max(12, math.ceil(bottom - top))
        return math.round((left + right - w)/2), math.round((top + bottom - h)/2), w, h
    end

    local function clearEntry(entry)
        if entry.highlight then entry.highlight:Destroy() end
        if entry.panel then entry.panel:Destroy() end
    end

    local function refreshGroup(cfg, origin)
        local candidates = {}
        local function consider(obj, player)
            if not obj or not obj:IsDescendantOf(workspace) then return end
            local target = obj
            if cfg.placement then
                -- Identically named placements are empty until a child appears.
                local children = obj:GetChildren()
                if #children == 0 then return end
                -- Prefer the pickup itself. A prompt or attachment uses its host part.
                for _, child in children do
                    if child:IsA("BasePart") or (child:IsA("Model") and child:FindFirstChildWhichIsA("BasePart", true)) then
                        target = child
                        break
                    end
                end
            end
            if not target:IsA("BasePart") and not target:IsA("Model") then
                target = obj:FindFirstChildWhichIsA("BasePart", true)
            end
            if not target then return end
            if target:IsA("Model") and not target:FindFirstChildWhichIsA("BasePart", true) then return end
            local distance = (target:GetPivot().Position - origin).Magnitude
            if cfg.range > 0 and distance > cfg.range then return end
            local hp, maximum
            if not cfg.placement then hp, maximum = health(obj) end
            if cfg.hideDead and hp and hp <= 0 then return end
            local entry = cfg.entries[obj] or {obj = obj, player = player}
            local rounded = math.round(distance)
            if entry.hp ~= hp or entry.maximum ~= maximum or entry.distance ~= rounded or entry.name ~= obj.Name then
                entry.dirty = true
            end
            entry.target, entry.distance, entry.name = target, rounded, obj.Name
            entry.sortDistance = distance
            entry.hp, entry.maximum = hp, maximum
            table.insert(candidates, entry)
        end
        if cfg.id == "player" then
            for _, player in players:GetPlayers() do
                if player ~= localplayer then consider(player.Character, player) end
            end
        else
            local folder = cfg.source()
            if folder then
                for _, child in folder:GetChildren() do consider(child) end
            end
        end
        table.sort(candidates, function(a, b) return a.sortDistance < b.sortDistance end)
        local keep = {}
        for i = 1, math.min(cfg.limit, #candidates) do
            local entry = candidates[i]
            keep[entry.obj] = entry
        end
        for obj, entry in cfg.entries do
            if not keep[obj] then clearEntry(entry) end
        end
        cfg.entries = keep
    end

    local function drawEntry(entry, cfg, camera)
        if cfg.chams and (entry.chamRevision ~= cfg.revision or entry.adornee ~= entry.target) then
            local highlight = entry.highlight or create("Highlight", outlines, {})
            entry.highlight = highlight
            entry.chamRevision, entry.adornee = cfg.revision, entry.target
            highlight.Adornee = entry.target
            highlight.DepthMode = cfg.through and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
            highlight.FillColor, highlight.FillTransparency = cfg.color, cfg.esptrans
            highlight.OutlineColor, highlight.OutlineTransparency = cfg.edge, cfg.edgeTrans
        elseif not cfg.chams and entry.highlight then
            entry.highlight:Destroy()
            entry.highlight, entry.adornee = nil, nil
        end
        if cfg.box or cfg.names or cfg.distance or (entry.hp and (cfg.hpBar or cfg.hpText)) then
            local x, y, w, h = bounds(camera, entry.target)
            if x then
                drawPanel(entry, cfg, x, y, w, h)
                return
            end
        end
        if entry.panel then entry.panel.Visible = false end
    end

    local function clearGroup(cfg)
        for _, entry in cfg.entries do clearEntry(entry) end
        table.clear(cfg.entries)
        cfg.active = false
    end

    -- Refresh membership and health at 5 Hz, project moving objects at frame rate.
    local elapsed = 0
    local render = runserv.RenderStepped:Connect(function(dt)
        local camera = workspace.CurrentCamera
        if not camera then
            for _, cfg in groups do
                if cfg.active then clearGroup(cfg) end
            end
            return
        end
        elapsed += dt
        local refresh = elapsed >= 0.2
        if refresh then elapsed = 0 end
        local char = localplayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        local origin = root and root.Position or camera.CFrame.Position
        for _, cfg in groups do
            if not cfg.esp then
                if cfg.active then clearGroup(cfg) end
                continue
            end
            if refresh or not cfg.active then
                refreshGroup(cfg, origin)
                cfg.active = true
            end
            for obj, entry in cfg.entries do
                if obj.Parent and entry.target.Parent then
                    drawEntry(entry, cfg, camera)
                else
                    clearEntry(entry)
                    cfg.entries[obj] = nil
                end
            end
        end
    end)
    stopESP = function()
        render:Disconnect()
        for _, cfg in groups do clearGroup(cfg) end
        outlines:Destroy()
    end
end

-- Layer quick lighting changes over the existing manual controls. Capture
-- each property when first overridden, including later time/weather changes.
do
    local manual, bright, clearFog, inventory = false, false, false, false
    local original, applied, atmospheres = {}, {}, {}
    local backpack = Enum.CoreGuiType.Backpack
    local previousBackpack
    -- Uniform ambient light works at night without moving the sun or
    -- repeatedly triggering the game's day/night transitions.
    local fullbright = {
        Brightness = 0, GlobalShadows = false,
        Ambient = Color3.new(1, 1, 1), OutdoorAmbient = Color3.new(1, 1, 1),
    }
    local function syncLighting()
        for name, custom in newlighting do
            local value
            if manual then value = custom end
            if bright and fullbright[name] ~= nil then value = fullbright[name] end
            if clearFog and (name == "FogStart" or name == "FogEnd") then
                value = name == "FogEnd" and 1000000 or 999999
            end
            if value ~= nil then
                local current = lighting[name]
                if current ~= applied[name] then original[name] = current end
                if current ~= value then lighting[name] = value end
                applied[name] = lighting[name]
            elseif original[name] ~= nil then
                if lighting[name] == applied[name] then lighting[name] = original[name] end
                original[name], applied[name] = nil, nil
            end
        end
    end

    local function syncAtmosphere()
        for atmosphere, saved in atmospheres do
            if not clearFog or atmosphere.Parent ~= lighting then
                if atmosphere.Density == 0 then atmosphere.Density = saved.Density end
                if atmosphere.Haze == 0 then atmosphere.Haze = saved.Haze end
                atmospheres[atmosphere] = nil
            end
        end
        if clearFog then
            for _, child in lighting:GetChildren() do
                if not child:IsA("Atmosphere") then continue end
                local saved = atmospheres[child] or {Density = child.Density, Haze = child.Haze}
                atmospheres[child] = saved
                if child.Density ~= 0 then saved.Density, child.Density = child.Density, 0 end
                if child.Haze ~= 0 then saved.Haze, child.Haze = child.Haze, 0 end
            end
        end
    end

    local function syncInventory()
        if inventory then
            local ok, current = pcall(startergui.GetCoreGuiEnabled, startergui, backpack)
            if not ok then return end
            if previousBackpack == nil then previousBackpack = current end
            if not current then pcall(startergui.SetCoreGuiEnabled, startergui, backpack, true) end
        elseif previousBackpack ~= nil then
            if pcall(startergui.SetCoreGuiEnabled, startergui, backpack, previousBackpack) then
                previousBackpack = nil
            end
        end
    end

    lightingGroup:AddToggle("fullbright", {
        Text = "Fullbright", Default = false,
        Tooltip = "Even lighting without shadows. Leaves the day/night clock alone.",
        Callback = function(value)
            bright = value
            syncLighting()
        end,
    })
    lightingGroup:AddToggle("removefog", {
        Text = "Remove fog", Default = false,
        Tooltip = "Clear distance fog and atmospheric haze.",
        Callback = function(value)
            clearFog = value
            syncLighting()
            syncAtmosphere()
        end,
    })
    misc:AddToggle("alwaysinventory", {
        Text = "Always enable inventory", Default = false,
        Tooltip = "Keep the Roblox Backpack and hotbar available while seated and after respawning.",
        Callback = function(value)
            inventory = value
            syncInventory()
        end,
    })
    -- Apply lighting after the game's frame updates. The slower housekeeping
    -- timer must never alternate between game lighting and fullbright.
    local renderName = "AniphobiaWorldLighting"
    runserv:BindToRenderStep(renderName, Enum.RenderPriority.Last.Value + 1, function()
        if manual or bright or clearFog then syncLighting() end
    end)
    local elapsed = 0
    local heartbeat = runserv.Heartbeat:Connect(function(dt)
        elapsed += dt
        if elapsed < 0.15 then return end
        elapsed = 0
        if clearFog then syncAtmosphere() end
        if inventory or previousBackpack ~= nil then syncInventory() end
    end)
    stopWorld = function()
        runserv:UnbindFromRenderStep(renderName)
        heartbeat:Disconnect()
        manual, bright, clearFog, inventory = false, false, false, false
        syncLighting()
        syncAtmosphere()
        syncInventory()
    end

    lightingGroup:AddToggle("lighthingoverride", {
        Text = "Manual lighting", Default = false,
        Callback = function(value)
            manual = value
            syncLighting()
        end,
    })

    local worldvisuals = lightingGroup:AddDependencyBox()
    worldvisuals:SetupDependencies({{toggles.lighthingoverride, true}})

    worldvisuals:AddLabel('Ambient'):AddColorPicker('Ambient',{
        Title = "Ambient",
        Default = oldlighting.Ambient,
        Callback = function(v)
            newlighting.Ambient = v
        end
    })

    worldvisuals:AddLabel('Outdoor ambient color'):AddColorPicker('OutdoorAmbient',{
        Title = "Outdoor ambient color",
        Default =  oldlighting.OutdoorAmbient,
        Callback = function(v)
            newlighting.OutdoorAmbient = v
        end
    })

    addSlider(worldvisuals, 'Brightness',{
        AllowOverflow = true,
        Min = 0,
        Max = 10,
        Rounding = 1,
        Default = oldlighting.Brightness,
        Compact = true,
        Text = "Brightness",
        Callback = function(v) 
            newlighting.Brightness = v
        end
    })

    addSlider(worldvisuals, 'ClockTime',{
        Min = 0,
        Max = 24,
        Rounding = 1,
        Default = oldlighting.ClockTime,
        Compact = true,
        Text = "Time of day (hours)",
        Callback = function(v) 
            newlighting.ClockTime = v
        end
    })

    worldvisuals:AddLabel('Fog color'):AddColorPicker('FogColor',{
        Title = "Fog color",
        Default =  oldlighting.FogColor,
        Callback = function(v)
            newlighting.FogColor = v
        end
    })

    addSlider(worldvisuals, 'FogStart',{ -- game uses culling so doesnt rlly make a difference
        AllowOverflow = true,
        Min = 0,
        Max = 9999,
        Rounding = 0,
        Default = oldlighting.FogStart,
        Compact = true,
        Text = "Fog start (studs)",
        Callback = function(v) 
            newlighting.FogStart = v
        end
    })

    addSlider(worldvisuals, 'FogEnd',{
        AllowOverflow = true,
        Min = 0,
        Max = 9999,
        Rounding = 0,
        Default = oldlighting.FogEnd,
        Compact = true,
        Text = "Fog end (studs)",
        Callback = function(v) 
            newlighting.FogEnd = v
        end
    })

    worldvisuals:AddToggle('GlobalShadows',{
        Default = oldlighting.GlobalShadows,
        Text = "Enable global shadows",
        Callback = function(v)
            newlighting.GlobalShadows = v
        end
    })

    worldvisuals:AddLabel('Upper color shift'):AddColorPicker('ColorShift_Top',{
        Title = "Upper color shift",
        Default = oldlighting.ColorShift_Top,
        Callback = function(v)
            newlighting.ColorShift_Top = v
        end
    })

    worldvisuals:AddLabel('Lower color shift'):AddColorPicker('ColorShift_Bottom',{
        Title = "Lower color shift",
        Default =  oldlighting.ColorShift_Bottom,
        Callback = function(v)
            newlighting.ColorShift_Bottom = v
        end
    })

    addSlider(worldvisuals, 'EnvironmentDiffuseScale',{
        Min = 0,
        Max = 1,
        Rounding = 1,
        Default = oldlighting.EnvironmentDiffuseScale,
        Compact = true,
        Text = "Diffuse lighting",
        Callback = function(v) 
            newlighting.EnvironmentDiffuseScale = v
        end
    })

    addSlider(worldvisuals, 'EnvironmentSpecularScale',{
        Min = 0,
        Max = 1,
        Rounding = 1,
        Default = oldlighting.EnvironmentSpecularScale,
        Compact = true,
        Text = "Reflections",
        Callback = function(v) 
            newlighting.EnvironmentSpecularScale = v
        end
    })

    addSlider(worldvisuals, 'ShadowSoftness',{
        Min = 0,
        Max = 1,
        Rounding = 1,
        Default = oldlighting.ShadowSoftness,
        Compact = true,
        Text = "Shadow softness",
        Callback = function(v) 
            newlighting.ShadowSoftness = v
        end
    })

    worldvisuals:AddDivider()

    lightingreset = worldvisuals:AddButton({
        Text = "Reset lighting",
        Func = function()
            options.Ambient:SetValue(oldlighting.Ambient)
            options.OutdoorAmbient:SetValue(oldlighting.OutdoorAmbient)
            options.Brightness:SetValue(oldlighting.Brightness)
            options.ClockTime:SetValue(oldlighting.ClockTime)
            options.FogColor:SetValue(oldlighting.FogColor)
            options.FogStart:SetValue(oldlighting.FogStart)
            options.FogEnd:SetValue(oldlighting.FogEnd)
            options.GlobalShadows:SetValue(oldlighting.GlobalShadows)
            options.ColorShift_Top:SetValue(oldlighting.ColorShift_Top)
            options.ColorShift_Bottom:SetValue(oldlighting.ColorShift_Bottom)
            options.EnvironmentDiffuseScale:SetValue(oldlighting.EnvironmentDiffuseScale)
            options.EnvironmentSpecularScale:SetValue(oldlighting.EnvironmentSpecularScale)
            options.ShadowSoftness:SetValue(oldlighting.ShadowSoftness)
        end,
        DoubleClick = false,
        Visible = true
    })
end

library:OnUnload(function()
    cancelEdit()
    stopWorld()
    vehicleEditor.stop()
    stopAim()
    stopESP()
    overlay:Destroy()
    meleeEditor.stop()
    stopWeapons()

    if walkspeedcon then
        walkspeedcon:Disconnect()
        walkspeedcon = nil
    end

    if jumppowercon then
        jumppowercon:Disconnect()
        jumppowercon = nil
    end

    if staffdetectorcon then
        staffdetectorcon:Disconnect()
        staffdetectorcon = nil
    end

    if meleeauracon then
        meleeauracon:Disconnect()
        meleeauracon = nil
    end

    library.Unloaded = true
end)

local configgroupbox = tabs.config:AddRightGroupbox("Menu settings")

configgroupbox:AddLabel("Toggle menu key"):AddKeyPicker("menukeybind", { 
    Default = "Insert", 
    NoUI = true, 
    Text = "Toggle menu key" 
})
library.ToggleKeybind = options.menukeybind

configgroupbox:AddButton("Unload", function() library:Unload() end)

thememanager:SetLibrary(library)
savemanager:SetLibrary(library)
thememanager:SetFolder("aniphobia")
savemanager:SetFolder('aniphobia')
savemanager:BuildConfigSection(tabs.config)
thememanager:ApplyToTab(tabs.config)
-- Let Linoria finish its deferred slider callbacks before loading user values.
task.defer(function()
    if library.Unloaded then return end
    savemanager:LoadAutoloadConfig()
    startWeapons()
end)
