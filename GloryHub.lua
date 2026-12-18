--[[
    ⚡ Glory Hub – Hub tối ưu FPS & đồ họa cho Roblox (Luau)
    ------------------------------------------------------------
    CÁCH DÙNG
      • Dev/game của bạn: đặt vào StarterPlayer > StarterPlayerScripts dưới dạng LocalScript.
      • Hoặc chạy bằng trình thực thi (executor) tuỳ ý của bạn.
    PHÍM TẮT: RightShift = ẩn/hiện menu.
    TAB ENGINE: chunk culling, entity culling, tầm render thích ứng (kiểu Sodium) + giảm tải logic (kiểu Lithium).

    NGUYÊN TẮC: chỉ chỉnh ĐỒ HỌA / HIỂN THỊ phía client.
    KHÔNG có tính năng gây mất cân bằng (không speed, fly, ESP, aimbot, đổi vật lý...).
    Mọi thay đổi đều có thể khôi phục lại bằng công tắc hoặc nút "Khôi phục".
]]

--// Services
local Players          = game:GetService("Players")
local Lighting         = game:GetService("Lighting")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")
local StarterGui       = game:GetService("StarterGui")
local Stats            = game:GetService("Stats")
local Workspace        = game:GetService("Workspace")

local lp      = Players.LocalPlayer
local Terrain = Workspace:FindFirstChildOfClass("Terrain")

--// Hàm tuỳ chọn của executor (không có thì bỏ qua)
local setfps = (getgenv and getgenv().setfpscap) or setfpscap
local sethidden = (getgenv and getgenv().sethiddenproperty) or sethiddenproperty

local function notify(title, text)
	pcall(function()
		StarterGui:SetCore("SendNotification", { Title = title, Text = text, Duration = 4 })
	end)
end

--=====================================================================
--  1. LƯU / KHÔI PHỤC GIÁ TRỊ GỐC
--=====================================================================
local OrigMap = setmetatable({}, { __mode = "k" })

local function osSet(obj, prop, val)
	if not obj then return end
	local rec = OrigMap[obj]
	if not rec then rec = {}; OrigMap[obj] = rec end
	if rec[prop] == nil then
		local ok, cur = pcall(function() return obj[prop] end)
		if ok then rec[prop] = cur end
	end
	pcall(function() obj[prop] = val end)
end

local function osRestore(obj, prop)
	local rec = obj and OrigMap[obj]
	if rec and rec[prop] ~= nil then
		pcall(function() obj[prop] = rec[prop] end)
		rec[prop] = nil
	end
end

local function osToggle(on, obj, prop, val)
	if on then osSet(obj, prop, val) else osRestore(obj, prop) end
end

--=====================================================================
--  2. ENGINE TỐI ƯU INSTANCE (quét + tự áp dụng cho vật thể mới)
--=====================================================================
local Rules, Originals, Active, Counter = {}, {}, {}, 0

local function inCharacter(inst)
	local m = inst:FindFirstAncestorOfClass("Model")
	while m do
		if m:FindFirstChildOfClass("Humanoid") then return true end
		m = m:FindFirstAncestorOfClass("Model")
	end
	return false
end

Rules.materials = {
	skipChar = true,
	fn = function(i)
		if i:IsA("BasePart") and not i:IsA("Terrain") then
			local m = i.Material
			if m ~= Enum.Material.Neon and m ~= Enum.Material.Glass and m ~= Enum.Material.ForceField then
				return { Material = Enum.Material.SmoothPlastic, Reflectance = 0 }
			end
		end
	end,
}
Rules.shadows = {
	fn = function(i)
		if i:IsA("BasePart") then return { CastShadow = false } end
		if i:IsA("Light") then return { Shadows = false } end
	end,
}
Rules.fidelity = {
	fn = function(i)
		if i:IsA("MeshPart") then return { RenderFidelity = Enum.RenderFidelity.Performance } end
	end,
}
Rules.textures = {
	skipChar = true,
	fn = function(i)
		if i:IsA("Decal") then return { Transparency = 1 } end -- gồm cả Texture
	end,
}
Rules.particles = {
	fn = function(i)
		if i:IsA("ParticleEmitter") or i:IsA("Trail") or i:IsA("Beam") or i:IsA("Fire")
			or i:IsA("Smoke") or i:IsA("Sparkles") then
			return { Enabled = false }
		end
	end,
}
Rules.postfx = {
	fn = function(i)
		if i:IsA("PostEffect") and string.sub(i.Name, 1, 6) ~= "HubFX_" then
			return { Enabled = false }
		end
	end,
}

for cat in Rules do
	Originals[cat] = setmetatable({}, { __mode = "k" })
	Active[cat] = false
end

local function applyRule(cat, inst)
	local rule = Rules[cat]
	local props = rule.fn(inst)
	if not props then return end
	if rule.skipChar and inCharacter(inst) then return end
	local rec = Originals[cat][inst]
	if not rec then rec = {}; Originals[cat][inst] = rec end
	for p, v in props do
		if rec[p] == nil then
			local ok, cur = pcall(function() return inst[p] end)
			if ok then rec[p] = cur end
		end
		pcall(function() inst[p] = v end)
	end
	Counter += 1
end

local function scan(cat)
	local n = 0
	for _, root in { Workspace, Lighting } do
		for _, inst in root:GetDescendants() do
			if not Active[cat] then return end
			applyRule(cat, inst)
			n += 1
			if n % 400 == 0 then task.wait() end
		end
	end
end

local function revert(cat)
	for inst, rec in Originals[cat] do
		if inst.Parent then
			for p, v in rec do pcall(function() inst[p] = v end) end
		end
	end
	Originals[cat] = setmetatable({}, { __mode = "k" })
end

local function setCategory(cat, on)
	Active[cat] = on
	if on then task.spawn(scan, cat) else revert(cat) end
end

local function onAdded(inst)
	for cat, on in Active do
		if on then applyRule(cat, inst) end
	end
end
Workspace.DescendantAdded:Connect(onAdded)
Lighting.DescendantAdded:Connect(onAdded)

--=====================================================================
--  3. CẤU HÌNH + HÀM HIỆU ỨNG
--=====================================================================
local Config = {
	animThrottle = false, animDist = 120,
	nameDist = false, nameDistance = 40,
	fovOn = false, fov = 70, fovOrig = 70,
	lockTime = false, time = 14,
	auto = false, autoTarget = 40,
	rainbow = false, uiAlpha = 0.05,
	bloom = false, color = false, sunrays = false, dof = false,
	saturation = 0.15, contrast = 0.08,
	safeMode = false,
}

local function setQuality(level)
	pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel:FromValue(level) end)
	pcall(function()
		local gs = UserSettings():GetService("UserGameSettings")
		gs.SavedQualityLevel = (level == 0) and Enum.SavedQualitySetting.Automatic
			or Enum.SavedQualitySetting["QualityLevel" .. level]
	end)
end

local function fx(name, class, props, on)
	local e = Lighting:FindFirstChild("HubFX_" .. name)
	if on then
		if not e then
			e = Instance.new(class)
			e.Name = "HubFX_" .. name
			e.Parent = Lighting
		end
		for k, v in props do pcall(function() e[k] = v end) end
	elseif e then
		e:Destroy()
	end
end

local function updateColorFx()
	fx("Color", "ColorCorrectionEffect", {
		Saturation = Config.saturation, Contrast = Config.contrast,
		TintColor = Color3.fromRGB(255, 250, 245),
	}, Config.color)
end

local function setWater(on)
	if not Terrain then return end
	osToggle(on, Terrain, "WaterWaveSize", 0)
	osToggle(on, Terrain, "WaterWaveSpeed", 0)
	osToggle(on, Terrain, "WaterReflectance", 0)
end

local function setNoClouds(on)
	local c = Terrain and Terrain:FindFirstChildOfClass("Clouds")
	osToggle(on, c, "Enabled", false)
end

local function setFlatAtmo(on)
	local a = Lighting:FindFirstChildOfClass("Atmosphere")
	osToggle(on, a, "Density", 0.05)
	osToggle(on, a, "Haze", 0)
	osToggle(on, a, "Glare", 0)
end

-- Giảm tải animation của người chơi ở xa (chỉ hiển thị, không ảnh hưởng gameplay)
local frozen = setmetatable({}, { __mode = "k" })
local function unfreezeAll()
	for tr, sp in frozen do
		pcall(function() tr:AdjustSpeed(sp) end)
		frozen[tr] = nil
	end
end

task.spawn(function()
	local nameWasOn = false
	while true do
		task.wait(0.4)
		local cam = Workspace.CurrentCamera
		if cam then
			local cp = cam.CFrame.Position
			for _, p in Players:GetPlayers() do
				local char = p.Character
				if p ~= lp and char then
					local hrp = char:FindFirstChild("HumanoidRootPart")
					local hum = char:FindFirstChildOfClass("Humanoid")
					if hum and Config.nameDist then
						hum.NameDisplayDistance = Config.nameDistance
						hum.HealthDisplayDistance = Config.nameDistance
					elseif hum and nameWasOn then
						hum.NameDisplayDistance = 100
						hum.HealthDisplayDistance = 100
					end
					local animator = hum and hum:FindFirstChildOfClass("Animator")
					if Config.animThrottle and hrp and animator then
						local far = (hrp.Position - cp).Magnitude > Config.animDist
						for _, tr in animator:GetPlayingAnimationTracks() do
							if far and frozen[tr] == nil then
								frozen[tr] = (tr.Speed ~= 0) and tr.Speed or 1
								tr:AdjustSpeed(0)
							elseif not far and frozen[tr] ~= nil then
								tr:AdjustSpeed(frozen[tr])
								frozen[tr] = nil
							end
						end
					end
				end
			end
			nameWasOn = Config.nameDist
		end
	end
end)

--=====================================================================
--  3b. ENGINE NÂNG CAO (kiểu Sodium / Lithium)
--=====================================================================
-- ===== SODIUM-STYLE: chunk culling theo không gian, cập nhật chia nhỏ theo ngân sách/frame =====
local Engine = {
	chunkCull = false, entityCull = false, frustum = false, fogHide = false,
	adaptive = false, humanoidTrim = false,
	chunkSize = 96, renderDist = 600, effectDist = 160, entityDist = 300,
	budget = 800, margin = 40, busy = false,
}

local chunks, chunkList = {}, {}
local registered = setmetatable({}, { __mode = "k" })
local queue, queued, qh, qt = {}, {}, 1, 1
local cullGen = 0

local function updateFog()
	if Engine.fogHide then
		osSet(Lighting, "FogEnd", Engine.renderDist * 1.05)
		osSet(Lighting, "FogStart", Engine.renderDist * 0.55)
	else
		osRestore(Lighting, "FogEnd")
		osRestore(Lighting, "FogStart")
	end
end

-- Mỗi chunk giữ danh sách "item" song song: instance / property / giá trị ẩn / cấp độ ẩn
--   cấp 1 (xa vừa): tắt bóng đổ, đèn, hạt, beam, trail
--   cấp 2 (quá xa): ẩn hẳn part, decal, SurfaceGui
local function addItem(ch, inst, prop, hideVal, lvl)
	local n = ch.n + 1
	ch.n = n
	ch.inst[n], ch.prop[n], ch.val[n], ch.lv[n] = inst, prop, hideVal, lvl
end

local function addChildItem(ch, c)
	if c:IsA("Decal") then
		local ok = pcall(function() return c.LocalTransparencyModifier end)
		addItem(ch, c, ok and "LocalTransparencyModifier" or "Transparency", 1, 2)
	elseif c:IsA("Light") or c:IsA("ParticleEmitter") or c:IsA("Beam") or c:IsA("Trail") then
		addItem(ch, c, "Enabled", false, 1)
	elseif c:IsA("SurfaceGui") then
		addItem(ch, c, "Enabled", false, 2)
	end
end

local function touch(ch, firstIdx)
	if firstIdx < ch.cursor then ch.cursor = firstIdx end
	if ch.level > 0 and not queued[ch] then
		queued[ch] = true
		queue[qt] = ch
		qt += 1
	end
end

local function registerPart(part)
	if registered[part] or not part:IsA("BasePart") or part:IsA("Terrain") then return end
	if not part.Anchored or part.Transparency >= 1 then return end
	local sz = part.Size
	local s = Engine.chunkSize
	if math.max(sz.X, sz.Y, sz.Z) > s * 0.75 then return end -- vật thể khổng lồ (nền, đường...) luôn hiển thị
	if inCharacter(part) then return end

	local pos = part.Position
	local key = math.floor(pos.X / s) .. "," .. math.floor(pos.Y / s) .. "," .. math.floor(pos.Z / s)
	local r = Vector3.one * (sz.Magnitude / 2)
	local ch = chunks[key]
	if not ch then
		ch = {
			inst = {}, prop = {}, val = {}, lv = {}, orig = {},
			n = 0, cursor = 1, level = 0, bmin = pos - r, bmax = pos + r,
		}
		chunks[key] = ch
		table.insert(chunkList, ch)
	else
		ch.bmin = ch.bmin:Min(pos - r)
		ch.bmax = ch.bmax:Max(pos + r)
	end
	ch.center = (ch.bmin + ch.bmax) / 2
	ch.radius = (ch.bmax - ch.bmin).Magnitude / 2
	registered[part] = ch

	local first = ch.n + 1
	addItem(ch, part, "LocalTransparencyModifier", 1, 2)
	if part.CastShadow then addItem(ch, part, "CastShadow", false, 1) end
	for _, c in part:GetChildren() do
		if c:IsA("Attachment") then
			for _, a in c:GetChildren() do addChildItem(ch, a) end
		else
			addChildItem(ch, c)
		end
	end
	touch(ch, first)
end

-- Áp dụng trạng thái chunk (idempotent, chia nhỏ theo budget thao tác)
local function applyChunk(ch, budget)
	local lvl, i, n = ch.level, ch.cursor, ch.n
	local inst, prop, val, lv, orig = ch.inst, ch.prop, ch.val, ch.lv, ch.orig
	while i <= n and budget > 0 do
		local obj = inst[i]
		if obj.Parent then
			local o = orig[i]
			if lvl >= lv[i] then
				if o == nil then
					local p = prop[i]
					orig[i] = obj[p]
					obj[p] = val[i]
					budget -= 1
				end
			elseif o ~= nil then
				obj[prop[i]] = o
				orig[i] = nil
				budget -= 1
			end
		end
		i += 1
	end
	ch.cursor = i
	return budget
end

local function releaseChunks()
	cullGen += 1
	local list = chunkList
	chunks, chunkList = {}, {}
	registered = setmetatable({}, { __mode = "k" })
	queue, queued, qh, qt = {}, {}, 1, 1
	Engine.busy = true
	task.spawn(function()
		for k, ch in list do
			ch.level = 0
			ch.cursor = 1
			pcall(applyChunk, ch, math.huge)
			if k % 30 == 0 then task.wait() end
		end
		Engine.busy = false
	end)
end

local function startCull()
	task.spawn(function()
		while Engine.busy do task.wait() end
		if not Engine.chunkCull then return end
		cullGen += 1
		local gen = cullGen
		local n = 0
		for _, inst in Workspace:GetDescendants() do
			if gen ~= cullGen or not Engine.chunkCull then return end
			if inst:IsA("BasePart") then registerPart(inst) end
			n += 1
			if n % 300 == 0 then task.wait() end
		end
	end)
end

local function setChunkCull(on)
	Engine.chunkCull = on
	if on then startCull() else releaseChunks() end
end

local restartToken = 0
local function restartCullDebounced()
	restartToken += 1
	local t = restartToken
	task.delay(0.8, function()
		if t == restartToken and Engine.chunkCull then
			releaseChunks()
			startCull()
		end
	end)
end

-- Vòng đánh giá + áp dụng (mỗi frame tối đa 600 chunk được đánh giá, N thao tác được áp dụng)
local evalIdx = 0
RunService.Heartbeat:Connect(function()
	if not Engine.chunkCull then return end
	local cam = Workspace.CurrentCamera
	if not cam then return end

	local total = #chunkList
	if total > 0 then
		local cf = cam.CFrame
		local camPos, look = cf.Position, cf.LookVector
		local limit
		if Engine.frustum then
			local vp = cam.ViewportSize
			local tv = math.tan(math.rad(cam.FieldOfView) / 2)
			local th = tv * (vp.X / math.max(vp.Y, 1))
			limit = math.atan(math.sqrt(tv * tv + th * th)) + math.rad(Engine.margin)
		end
		local rd, ed = Engine.renderDist, Engine.effectDist
		for _ = 1, math.min(total, 600) do
			evalIdx = evalIdx % total + 1
			local ch = chunkList[evalIdx]
			local off = ch.center - camPos
			local d = off.Magnitude
			local dd = d - ch.radius
			local cur = ch.level
			local lvl
			-- hysteresis 7% để tránh nhấp nháy ở biên
			if dd > ((cur >= 2) and rd * 0.93 or rd) then
				lvl = 2
			elseif dd > ((cur >= 1) and ed * 0.93 or ed) then
				lvl = 1
			else
				lvl = 0
			end
			if limit and lvl < 2 and dd > 60 then
				local dm = math.max(d, 1e-3)
				local ang = math.acos(math.clamp(off:Dot(look) / dm, -1, 1))
				local size = math.asin(math.min(ch.radius / dm, 1))
				if ang - size > limit then lvl = 2 end
			end
			if lvl ~= cur then
				ch.level = lvl
				ch.cursor = 1
				if not queued[ch] then
					queued[ch] = true
					queue[qt] = ch
					qt += 1
				end
			end
		end
	end

	local budget = Engine.budget
	while budget > 0 and qh < qt do
		local ch = queue[qh]
		local ok, left = pcall(applyChunk, ch, budget)
		if not ok then
			ch.cursor = ch.n + 1
			left = budget
		end
		budget = left
		if ch.cursor > ch.n then
			queue[qh] = nil
			queued[ch] = nil
			qh += 1
		end
	end
	if qh >= qt then qh, qt = 1, 1 end
end)

-- ===== ENTITY CULLING: ẩn nhân vật/NPC ở xa (chỉ hiển thị phía client) =====
local entities = {}

local function trackEntity(model)
	if not model or not model:IsA("Model") or entities[model] or model == lp.Character then return end
	entities[model] = { hidden = false, items = {} }
end

local function setEntityHidden(model, rec, hide)
	if rec.hidden == hide then return end
	rec.hidden = hide
	if hide then
		local items = {}
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") or d:IsA("Decal") then
				local ok, cur = pcall(function() return d.LocalTransparencyModifier end)
				items[#items + 1] = { d, ok and "LocalTransparencyModifier" or "Transparency", ok and cur or d.Transparency }
			elseif d:IsA("BillboardGui") then
				items[#items + 1] = { d, "Enabled", d.Enabled }
			end
		end
		rec.items = items
		for _, it in items do
			pcall(function() it[1][it[2]] = (it[2] == "Enabled") and false or 1 end)
		end
	else
		for _, it in rec.items do
			pcall(function() it[1][it[2]] = it[3] end)
		end
		rec.items = {}
	end
end

local function startEntities()
	task.spawn(function()
		local n = 0
		for _, d in Workspace:GetDescendants() do
			if not Engine.entityCull then return end
			if d:IsA("Humanoid") then trackEntity(d.Parent) end
			n += 1
			if n % 400 == 0 then task.wait() end
		end
	end)
end

local function stopEntities()
	for model, rec in entities do
		pcall(setEntityHidden, model, rec, false)
		entities[model] = nil
	end
end

local function setEntityCull(on)
	Engine.entityCull = on
	if on then startEntities() else stopEntities() end
end

task.spawn(function()
	while true do
		task.wait(0.3)
		local cam = Workspace.CurrentCamera
		if cam and Engine.entityCull then
			local cp = cam.CFrame.Position
			for model, rec in entities do
				if not model.Parent then
					entities[model] = nil
				else
					local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
					if root then
						local d = (root.Position - cp).Magnitude
						if d > Engine.entityDist then
							pcall(setEntityHidden, model, rec, true)
						elseif d < Engine.entityDist * 0.9 then
							pcall(setEntityHidden, model, rec, false)
						end
					end
				end
			end
		end
	end
end)

-- Vật thể/phần tử mới sinh ra khi đang chạy
Workspace.DescendantAdded:Connect(function(inst)
	if Engine.chunkCull then
		if inst:IsA("BasePart") then
			task.defer(registerPart, inst)
		else
			local p = inst.Parent
			if p and p:IsA("Attachment") then p = p.Parent end
			local ch = p and registered[p]
			if ch then
				local first = ch.n + 1
				addChildItem(ch, inst)
				if ch.n >= first then touch(ch, first) end
			end
		end
	end
	if Engine.entityCull and inst:IsA("Humanoid") then
		task.defer(trackEntity, inst.Parent)
	end
end)

-- ===== LITHIUM-STYLE: giảm tải logic =====
local TrimStates = {
	Enum.HumanoidStateType.Climbing, Enum.HumanoidStateType.Swimming,
	Enum.HumanoidStateType.FallingDown, Enum.HumanoidStateType.Ragdoll,
}
local function trimAll(on)
	for _, p in Players:GetPlayers() do
		local ch = p.Character
		local hum = (p ~= lp) and ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then
			for _, st in TrimStates do
				pcall(function() hum:SetStateEnabled(st, not on) end)
			end
		end
	end
end
task.spawn(function()
	while true do
		task.wait(2)
		if Engine.humanoidTrim then trimAll(true) end
	end
end)

local function setPhysicsThrottle(on)
	local ok = pcall(function()
		local ph = settings().Physics
		ph.AllowSleep = true
		ph.PhysicsEnvironmentalThrottle = on and Enum.EnviromentalPhysicsThrottle:FromName("Skip4")
			or Enum.EnviromentalPhysicsThrottle.DefaultAuto
	end)
	if not ok then notify("Glory Hub", "Môi trường này chặn chỉnh Physics settings") end
end

local meshLvlOrig
local function setMeshLod(on)
	local ok = pcall(function()
		local r = settings().Rendering
		if on then
			meshLvlOrig = meshLvlOrig or r.MeshPartDetailLevel
			r.MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level00
		elseif meshLvlOrig then
			r.MeshPartDetailLevel = meshLvlOrig
			meshLvlOrig = nil
		end
	end)
	if not ok then notify("Glory Hub", "Môi trường này chặn chỉnh MeshPartDetailLevel") end
end

function Engine.statsText()
	local hid, fxo = 0, 0
	for _, ch in chunkList do
		if ch.level >= 2 then hid += 1 elseif ch.level == 1 then fxo += 1 end
	end
	local eh, ec = 0, 0
	for _, rec in entities do
		ec += 1
		if rec.hidden then eh += 1 end
	end
	return string.format("Chunk: %d (ẩn %d • tắt hiệu ứng %d)\nThực thể ẩn: %d/%d", #chunkList, hid, fxo, eh, ec)
end

--=====================================================================
--  4. GIAO DIỆN
--=====================================================================
local Theme = {
	bg = Color3.fromRGB(16, 17, 25), panel = Color3.fromRGB(23, 24, 36),
	item = Color3.fromRGB(33, 35, 50), off = Color3.fromRGB(62, 65, 88),
	text = Color3.fromRGB(236, 239, 255), sub = Color3.fromRGB(150, 156, 184),
	accent = Color3.fromRGB(110, 122, 255),
}
local AccentFns, Controls = {}, {}

local function onAccent(fn) table.insert(AccentFns, fn); fn() end
local function setAccent(c)
	Theme.accent = c
	for _, fn in AccentFns do fn() end
end


-- ===== LƯU / TẢI CẤU HÌNH (cần executor có writefile/readfile/isfile) =====
local HttpService = game:GetService("HttpService")
local genv = getgenv and getgenv() or {}
local fsWrite, fsRead, fsIsFile = genv.writefile or writefile, genv.readfile or readfile, genv.isfile or isfile
local fsMkdir, fsIsFolder, fsDel = genv.makefolder or makefolder, genv.isfolder or isfolder, genv.delfile or delfile
local CFG_DIR, CFG_FILE = "GloryHub", "GloryHub/config.json"
local SaveSystem = { autoSave = true, canSave = ((fsWrite and fsRead and fsIsFile) ~= nil) }
local Touched, loading, saveToken = {}, false, 0

local function collect()
	local data = { v = 1, autoSave = SaveSystem.autoSave, toggles = {}, sliders = {} }
	for k, c in Controls do
		if c.kind == "toggle" and k ~= "autoSave" then
			data.toggles[k] = c.get()
		elseif c.kind == "slider" and Touched[k] then
			data.sliders[k] = c.get()
		end
	end
	if Theme.userAccent then
		local a = Theme.userAccent
		data.accent = { a.R, a.G, a.B }
	end
	return data
end

function SaveSystem.save(silent)
	if not SaveSystem.canSave then
		if not silent then notify("Glory Hub", "Môi trường này không hỗ trợ lưu file (cần writefile)") end
		return false
	end
	pcall(function()
		if fsMkdir and not (fsIsFolder and fsIsFolder(CFG_DIR)) then fsMkdir(CFG_DIR) end
	end)
	local ok = pcall(function() fsWrite(CFG_FILE, HttpService:JSONEncode(collect())) end)
	if not silent then notify("Glory Hub", ok and "Đã lưu cấu hình" or "Lưu cấu hình thất bại") end
	return ok
end

-- startup = true: chỉ bật lại các mục đang BẬT (không đụng gì tới mục tắt); false: áp dụng đầy đủ
function SaveSystem.load(startup)
	if not SaveSystem.canSave then
		if not startup then notify("Glory Hub", "Môi trường này không hỗ trợ đọc file (cần readfile)") end
		return false
	end
	if not fsIsFile(CFG_FILE) then
		if not startup then notify("Glory Hub", "Chưa có cấu hình nào được lưu") end
		return false
	end
	local ok, data = pcall(function() return HttpService:JSONDecode(fsRead(CFG_FILE)) end)
	if not ok or type(data) ~= "table" then
		if not startup then notify("Glory Hub", "File cấu hình bị lỗi") end
		return false
	end
	loading = true
	pcall(function()
		if type(data.accent) == "table" and #data.accent == 3 then
			local c = Color3.new(data.accent[1], data.accent[2], data.accent[3])
			Theme.userAccent = c
			setAccent(c)
		end
		for k, v in data.sliders or {} do
			local c = Controls[k]
			if c and c.kind == "slider" and type(v) == "number" and not (k == "fpscap" and not setfps) then
				c.set(v)
			end
		end
		for k, v in data.toggles or {} do
			local c = Controls[k]
			if c and c.kind == "toggle" and (v or not startup) then c.set(v and true or false) end
		end
		if data.autoSave ~= nil and Controls.autoSave then
			SaveSystem.autoSave = data.autoSave and true or false
			Controls.autoSave.set(SaveSystem.autoSave, true)
		end
	end)
	loading = false
	if not startup then notify("Glory Hub", "Đã tải cấu hình") end
	return true
end

function SaveSystem.delete()
	if SaveSystem.canSave and fsDel and fsIsFile(CFG_FILE) then
		pcall(fsDel, CFG_FILE)
		notify("Glory Hub", "Đã xoá cấu hình đã lưu")
	else
		notify("Glory Hub", "Không có cấu hình để xoá")
	end
end

local function markDirty()
	if loading or not SaveSystem.autoSave or not SaveSystem.canSave then return end
	saveToken += 1
	local tk = saveToken
	task.delay(1, function()
		if tk == saveToken then SaveSystem.save(true) end
	end)
end

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in props do o[k] = v end
	if parent then o.Parent = parent end
	return o
end
local function corner(o, r) return new("UICorner", { CornerRadius = UDim.new(0, r) }, o) end

-- Logo Glory Hub (pixel-art 15x13, vẽ bằng Frame -> không cần upload asset)
local LOGO_ASSET = "" -- nếu đã upload logo lên Roblox, dán "rbxassetid://ID" vào đây để dùng ảnh thay vì vẽ
local LOGO_GRID = {
	"............yy.",
	"...........yyyy",
	"..l.......y..yy",
	".llldyyyyyy.yy.",
	"..ldyy....dyy..",
	"...dy.....yy...",
	"...dy....yy....",
	"...dy..yyyyy...",
	"..yyy.yyyddy...",
	".y.dyyy..dyd...",
	"y..yyyyyyyd....",
	"yyyyyddddd.....",
	".yy............",
}
local LOGO_COLORS = {
	y = Color3.fromRGB(253, 246, 97),
	d = Color3.fromRGB(121, 117, 43),
	l = Color3.fromRGB(255, 250, 182),
}
local function buildLogo(parent, px, pos, anchor)
	local w, h = #LOGO_GRID[1], #LOGO_GRID
	local box = new("Frame", {
		BackgroundTransparency = 1, Size = UDim2.fromOffset(w * px, h * px),
		Position = pos or UDim2.new(), AnchorPoint = anchor or Vector2.new(0, 0),
	}, parent)
	if LOGO_ASSET ~= "" then
		new("ImageLabel", {
			BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Image = LOGO_ASSET,
			ScaleType = Enum.ScaleType.Fit, ResampleMode = Enum.ResamplerMode.Pixelated,
		}, box)
		return box
	end
	for y, rowStr in LOGO_GRID do
		local x = 1
		while x <= w do
			local c = string.sub(rowStr, x, x)
			if c ~= "." then
				local x2 = x
				while x2 < w and string.sub(rowStr, x2 + 1, x2 + 1) == c do x2 += 1 end
				new("Frame", {
					Position = UDim2.fromScale((x - 1) / w, (y - 1) / h),
					Size = UDim2.fromScale((x2 - x + 1) / w, 1 / h),
					BackgroundColor3 = LOGO_COLORS[c], BorderSizePixel = 0,
				}, box)
				x = x2 + 1
			else
				x += 1
			end
		end
	end
	return box
end


local parentGui = (gethui and gethui()) or lp:WaitForChild("PlayerGui")
local old = parentGui:FindFirstChild("GloryHub")
if old then old:Destroy() end

local Gui = new("ScreenGui", {
	Name = "GloryHub", ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, parentGui)

-- Cửa sổ chính
local Main = new("Frame", {
	Name = "Main", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(560, 370), BackgroundColor3 = Theme.bg, BorderSizePixel = 0,
	ClipsDescendants = true,
}, Gui)
corner(Main, 14)
local mainStroke = new("UIStroke", { Thickness = 1.5, Transparency = 0.2 }, Main)
onAccent(function() mainStroke.Color = Theme.accent end)
local Scale = new("UIScale", {}, Main)

local function fitScale()
	local vp = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	Scale.Scale = math.clamp(math.min(vp.X / 600, vp.Y / 420), 0.55, 1.1)
end
fitScale()
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitScale)
end

-- Thanh tiêu đề
local Title = new("Frame", { Size = UDim2.new(1, 0, 0, 38), BackgroundColor3 = Theme.panel, BorderSizePixel = 0 }, Main)
local titleLbl = new("TextLabel", {
	BackgroundTransparency = 1, Position = UDim2.fromOffset(48, 0), Size = UDim2.new(0.5, 0, 1, 0),
	Text = "Glory Hub  •  FPS & Đồ họa", TextXAlignment = Enum.TextXAlignment.Left,
	Font = Enum.Font.SourceSansBold, TextSize = 18,
}, Title)
onAccent(function() titleLbl.TextColor3 = Theme.accent end)
buildLogo(Title, 2, UDim2.fromOffset(10, 6))

local fpsTitle = new("TextLabel", {
	BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -46, 0, 0),
	Size = UDim2.new(0, 160, 1, 0), Text = "", TextXAlignment = Enum.TextXAlignment.Right,
	Font = Enum.Font.SourceSansSemibold, TextSize = 15, TextColor3 = Theme.sub,
}, Title)

local closeBtn = new("TextButton", {
	AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(28, 24),
	BackgroundColor3 = Theme.item, Text = "✕", TextColor3 = Theme.text, Font = Enum.Font.SourceSansBold,
	TextSize = 15, AutoButtonColor = true,
}, Title)
corner(closeBtn, 6)

-- Kéo cửa sổ
do
	local dragging, startIn, startPos
	Title.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging, startIn, startPos = true, i.Position, Main.Position
			i.Changed:Connect(function()
				if i.UserInputState == Enum.UserInputState.End then dragging = false end
			end)
		end
	end)
	UserInputService.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = (i.Position - startIn) / Scale.Scale
			Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
end

-- Sidebar + nội dung
local Side = new("Frame", {
	Position = UDim2.fromOffset(0, 38), Size = UDim2.new(0, 124, 1, -38),
	BackgroundColor3 = Theme.panel, BorderSizePixel = 0,
}, Main)
new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, Side)
new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, Side)

local Content = new("Frame", {
	Position = UDim2.fromOffset(132, 46), Size = UDim2.new(1, -140, 1, -54), BackgroundTransparency = 1,
}, Main)

local Pages, TabBtns = {}, {}
local function newPage(name)
	local sf = new("ScrollingFrame", {
		Name = name, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), BorderSizePixel = 0,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3, Visible = false,
	}, Content)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, sf)
	new("UIPadding", { PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 8) }, sf)
	Pages[name] = sf
	return sf
end

local function selectTab(name)
	for n, p in Pages do p.Visible = (n == name) end
	for n, b in TabBtns do
		local sel = (n == name)
		b.BackgroundColor3 = sel and Theme.accent or Theme.item
		b.TextColor3 = sel and Color3.new(1, 1, 1) or Theme.sub
	end
end
local currentTab = "FPS"

local function newTab(name, label, order)
	local b = new("TextButton", {
		LayoutOrder = order, Size = UDim2.new(1, 0, 0, 32), BackgroundColor3 = Theme.item,
		Text = label, TextColor3 = Theme.sub, Font = Enum.Font.SourceSansSemibold, TextSize = 16,
		AutoButtonColor = false,
	}, Side)
	corner(b, 8)
	TabBtns[name] = b
	b.Activated:Connect(function() currentTab = name; selectTab(name) end)
	return newPage(name)
end
onAccent(function() selectTab(currentTab) end)

-- Thành phần UI -------------------------------------------------------
local function row(page, h)
	local f = new("Frame", { BackgroundColor3 = Theme.item, Size = UDim2.new(1, 0, 0, h), BorderSizePixel = 0 }, page)
	corner(f, 8)
	return f
end

local function header(page, text)
	new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), Text = "  " .. string.upper(text),
		TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.SourceSansBold, TextSize = 13,
		TextColor3 = Theme.sub,
	}, page)
end

local function toggle(page, key, title, desc, cb)
	local f = row(page, 48)
	new("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 5), Size = UDim2.new(1, -80, 0, 20),
		Text = title, TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.SourceSansSemibold,
		TextSize = 16, TextColor3 = Theme.text,
	}, f)
	local descLbl = new("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 25), Size = UDim2.new(1, -80, 0, 18),
		Text = desc or "", TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.SourceSans,
		TextSize = 13, TextColor3 = Theme.sub, TextTruncate = Enum.TextTruncate.AtEnd,
	}, f)
	local sw = new("TextButton", {
		Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(42, 22),
	}, f)
	corner(sw, 11)
	local knob = new("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3), BackgroundColor3 = Color3.new(1, 1, 1) }, sw)
	corner(knob, 8)
	local state, locked = false, false
	local function paint()
		sw.BackgroundColor3 = (state and not locked) and Theme.accent or Theme.off
		sw.BackgroundTransparency = locked and 0.4 or 0
		TweenService:Create(knob, TweenInfo.new(0.15, Enum.EasingStyle.Quad),
			{ Position = state and UDim2.fromOffset(23, 3) or UDim2.fromOffset(3, 3) }):Play()
	end
	local function set(v, silent)
		state = v and true or false
		paint()
		if not silent then
			markDirty()
			if cb then task.spawn(cb, state) end
		end
	end
	local function setLocked(v)
		locked = v and true or false
		descLbl.Text = locked and "🔒 Bị khoá bởi Chế độ an toàn" or (desc or "")
		descLbl.TextColor3 = locked and Color3.fromRGB(250, 160, 80) or Theme.sub
		paint()
	end
	sw.Activated:Connect(function()
		if locked then
			notify("Glory Hub", "Mục này đang bị khoá bởi Chế độ an toàn")
			return
		end
		set(not state)
	end)
	Controls[key] = { kind = "toggle", set = set, get = function() return state end, setLocked = setLocked }
	onAccent(paint)
	return f
end

local function slider(page, key, title, min, max, step, default, fmt, cb)
	local f = row(page, 56)
	new("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 5), Size = UDim2.new(1, -90, 0, 20),
		Text = title, TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.SourceSansSemibold,
		TextSize = 16, TextColor3 = Theme.text,
	}, f)
	local vlabel = new("TextLabel", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 5),
		Size = UDim2.fromOffset(80, 20), TextXAlignment = Enum.TextXAlignment.Right,
		Font = Enum.Font.SourceSansBold, TextSize = 15, TextColor3 = Theme.sub,
	}, f)
	local bar = new("Frame", {
		Position = UDim2.new(0, 12, 0, 38), Size = UDim2.new(1, -24, 0, 6), BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
	}, f)
	corner(bar, 3)
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0 }, bar)
	corner(fill, 3)
	onAccent(function() fill.BackgroundColor3 = Theme.accent end)

	local val = default
	local function set(v, silent)
		v = math.clamp(math.round(v / step) * step, min, max)
		val = v
		fill.Size = UDim2.fromScale((v - min) / (max - min), 1)
		vlabel.Text = (type(fmt) == "function") and fmt(v) or string.format(fmt or "%d", v)
		if not silent then
			Touched[key] = true
			markDirty()
			if cb then cb(v) end
		end
	end
	set(default, true)
	Controls[key] = { kind = "slider", set = set, get = function() return val end }

	local dragging = false
	local function fromX(x)
		local a = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
		set(min + (max - min) * a)
	end
	local hit = new("TextButton", {
		Text = "", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 0, 28),
	}, f)
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			fromX(i.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			fromX(i.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

local function button(page, text, cb)
	local b = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 36), Text = text, TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.SourceSansBold, TextSize = 16, AutoButtonColor = true, BorderSizePixel = 0,
	}, page)
	corner(b, 8)
	onAccent(function() b.BackgroundColor3 = Theme.accent end)
	b.Activated:Connect(cb)
	return b
end

-- Tạo các tab
local pFPS    = newTab("FPS",    "🚀 FPS", 1)
local pGfx    = newTab("Gfx",    "🎨 Đồ họa", 2)
local pSky    = newTab("Sky",    "🌤 Bầu trời", 3)
local pMotion = newTab("Motion", "🏃 Chuyển động", 4)
local pDeco   = newTab("Deco",   "✨ Giao diện", 5)
local pEngine = newTab("Engine", "⚙ Engine", 6)
local pInfo   = newTab("Info",   "📊 Thông tin", 7)

--=====================================================================
--  5. NỘI DUNG CÁC TAB
--=====================================================================
-- Preset ---------------------------------------------------------------
local NoPreset = { auto = true, rainbow = true, lockTime = true, fovOn = true, fpsOverlay = true, autoSave = true, safeMode = true }

-- Các mục bị khoá khi bật Chế độ an toàn: chỉ những gì CHỈNH SỬA vật thể / nhân vật
-- của game (world parts, decal, particle, humanoid của người khác...). Ánh sáng, hậu kỳ,
-- bầu trời, mức đồ họa Roblox và FOV không đụng tới vật thể của game nên vẫn được giữ.
local LockedKeys = {
	materials = true, shadows = true, fidelity = true, textures = true, particles = true,
	animThrottle = true, nameDist = true, auto = true,
	chunkCull = true, entityCull = true, frustum = true, adaptive = true,
	humanoidTrim = true, physicsThrottle = true, meshLod = true,
}

local function applySafeMode(on)
	Config.safeMode = on
	for key in LockedKeys do
		local c = Controls[key]
		if c then
			if c.get and c.get() then c.set(false) end
			if c.setLocked then c.setLocked(on) end
		end
	end
	if on then
		notify("Glory Hub", "Đã bật Chế độ an toàn: khoá các tối ưu sửa vật thể/nhân vật")
	end
end
local Presets = {
	potato = { quality = 1, dist = 350, on = { "materials", "shadows", "fidelity", "textures", "particles", "postfx",
		"globalShadows", "envReflect", "water", "noClouds", "flatAtmo", "animThrottle", "nameDist",
		"chunkCull", "entityCull", "fogHide", "humanoidTrim", "meshLod" } },
	balanced = { quality = 5, dist = 700, on = { "fidelity", "shadows", "globalShadows", "water", "noClouds",
		"animThrottle", "nameDist", "chunkCull", "fogHide", "humanoidTrim" } },
	pretty = { quality = 10, dist = 1200, on = { "fidelity", "bloom", "color", "sunrays" } },
	restore = { quality = 0, dist = 600, on = {} },
}
local function applyPreset(name)
	local p = Presets[name]
	local set = {}
	for _, k in p.on do set[k] = true end
	for k, c in Controls do
		if c.kind == "toggle" and not NoPreset[k] then
			local want = set[k] == true
			if Config.safeMode and LockedKeys[k] then want = false end
			c.set(want)
		end
	end
	Controls.quality.set(p.quality)
	Controls.renderDist.set(p.dist)
	if name == "restore" then
		osRestore(Lighting, "Brightness"); osRestore(Lighting, "ClockTime")
		Controls.brightness.set(Lighting.Brightness, true)
		for k in Touched do Touched[k] = nil end
		markDirty()
		notify("Glory Hub", "Đã khôi phục đồ họa gốc")
	end
end

-- Tab FPS --------------------------------------------------------------
header(pFPS, "An toàn")
local safeRow = toggle(pFPS, "safeMode", "🛡 Chế độ an toàn",
	"Khoá các tối ưu sửa vật thể/nhân vật của game, chỉ giữ ánh sáng, hậu kỳ, bầu trời & mức đồ họa",
	function(v) applySafeMode(v) end)
new("UIStroke", { Thickness = 1.5, Color = Color3.fromRGB(250, 160, 80), Transparency = 0.25 }, safeRow)

header(pFPS, "Cài đặt nhanh")
button(pFPS, "🥔  Siêu mượt (FPS tối đa)", function() applyPreset("potato") end)
button(pFPS, "⚖️  Cân bằng", function() applyPreset("balanced") end)
button(pFPS, "🌸  Đẹp (giữ hiệu ứng)", function() applyPreset("pretty") end)
button(pFPS, "♻️  Khôi phục mặc định", function() applyPreset("restore") end)

header(pFPS, "Tối ưu render")
local CatToggles = {
	{ "materials", "Vật liệu đơn giản", "Đổi sang SmoothPlastic (giữ Neon/Glass)" },
	{ "shadows",   "Tắt bóng đổ vật thể", "CastShadow & bóng của đèn" },
	{ "fidelity",  "Mesh chi tiết thấp", "RenderFidelity → Performance" },
	{ "textures",  "Ẩn Decal / Texture", "Giảm tải VRAM (không đụng nhân vật)" },
	{ "particles", "Tắt hạt & hiệu ứng", "Lửa, khói, trail, beam, sparkles" },
	{ "postfx",    "Tắt hiệu ứng hậu kỳ", "Bloom, Blur, DOF, SunRays, ColorCorrection" },
}
for _, t in CatToggles do
	toggle(pFPS, t[1], t[2], t[3], function(v) setCategory(t[1], v) end)
end

slider(pFPS, "quality", "Mức đồ họa Roblox", 0, 10, 1, 0,
	function(v) return v == 0 and "Auto" or tostring(v) end,
	function(v) setQuality(v) end)

slider(pFPS, "fpscap", "Giới hạn FPS (cần executor)", 30, 360, 10, 60, "%d",
	function(v)
		if setfps then setfps(v) else notify("Glory Hub", "Môi trường này không hỗ trợ đổi FPS cap") end
	end)

toggle(pFPS, "auto", "Tự động tối ưu", "Tự bật dần các tối ưu khi FPS thấp", function(v) Config.auto = v end)
slider(pFPS, "autoTarget", "FPS mục tiêu (tự động)", 20, 120, 5, 40, "%d", function(v) Config.autoTarget = v end)

-- Tab Đồ họa -----------------------------------------------------------
header(pGfx, "Ánh sáng & môi trường")
toggle(pGfx, "globalShadows", "Tắt bóng toàn cục", "Lighting.GlobalShadows = false", function(v)
	osToggle(v, Lighting, "GlobalShadows", false)
end)
toggle(pGfx, "envReflect", "Giảm phản chiếu môi trường", "EnvironmentSpecular/Diffuse = 0", function(v)
	osToggle(v, Lighting, "EnvironmentSpecularScale", 0)
	osToggle(v, Lighting, "EnvironmentDiffuseScale", 0)
end)
toggle(pGfx, "water", "Nước phẳng", "Tắt sóng & phản chiếu nước", setWater)
toggle(pGfx, "terrainDeco", "Tắt cỏ Terrain", "Terrain.Decoration = false", function(v)
	if Terrain then osToggle(v, Terrain, "Decoration", false) end
end)
if sethidden then
	toggle(pGfx, "tech", "Công nghệ Compatibility", "Nhẹ nhất cho máy yếu (cần executor)", function(v)
		pcall(function()
			sethidden(Lighting, "Technology", v and Enum.Technology.Compatibility or Enum.Technology.ShadowMap)
		end)
	end)
end
slider(pGfx, "brightness", "Độ sáng", 0, 5, 0.1, Lighting.Brightness, "%.1f", function(v)
	osSet(Lighting, "Brightness", v)
end)

header(pGfx, "Hiệu ứng làm đẹp")
toggle(pGfx, "bloom", "Bloom nhẹ", "Ánh sáng mềm, rất nhẹ cho GPU", function(v)
	Config.bloom = v
	fx("Bloom", "BloomEffect", { Intensity = 0.35, Size = 22, Threshold = 0.95 }, v)
end)
toggle(pGfx, "color", "Chỉnh màu điện ảnh", "Tăng bão hoà & tương phản", function(v)
	Config.color = v; updateColorFx()
end)
slider(pGfx, "sat", "Độ bão hoà", -0.5, 0.6, 0.05, Config.saturation, "%.2f", function(v)
	Config.saturation = v; updateColorFx()
end)
toggle(pGfx, "sunrays", "Tia nắng", "SunRaysEffect nhẹ", function(v)
	Config.sunrays = v
	fx("Sun", "SunRaysEffect", { Intensity = 0.08, Spread = 0.6 }, v)
end)
toggle(pGfx, "dof", "Xoá phông xa nhẹ", "DepthOfField rất nhẹ", function(v)
	Config.dof = v
	fx("DOF", "DepthOfFieldEffect", { FarIntensity = 0.12, NearIntensity = 0, FocusDistance = 80, InFocusRadius = 70 }, v)
end)

-- Tab Bầu trời ---------------------------------------------------------
header(pSky, "Tối ưu bầu trời")
toggle(pSky, "noClouds", "Tắt mây Terrain", "Giảm tải render bầu trời", setNoClouds)
toggle(pSky, "flatAtmo", "Giảm Atmosphere", "Bớt sương mù/haze/glare", setFlatAtmo)
slider(pSky, "stars", "Số lượng sao", 0, 5000, 250, 3000, "%d", function(v)
	local s = Lighting:FindFirstChildOfClass("Sky")
	if s then osSet(s, "StarCount", v) end
end)
toggle(pSky, "noCelestial", "Ẩn mặt trời/mặt trăng", "CelestialBodiesShown = false", function(v)
	local s = Lighting:FindFirstChildOfClass("Sky")
	if s then osToggle(v, s, "CelestialBodiesShown", false) end
end)
header(pSky, "Thời gian (chỉ hiển thị với bạn)")
toggle(pSky, "lockTime", "Khoá giờ trong ngày", "Giữ bầu trời ở giờ bạn chọn", function(v)
	Config.lockTime = v
	if not v then osRestore(Lighting, "ClockTime") end
end)
slider(pSky, "time", "Giờ", 0, 24, 0.5, Config.time, "%.1fh", function(v) Config.time = v end)

-- Tab Chuyển động ------------------------------------------------------
header(pMotion, "Tối ưu chuyển động")
toggle(pMotion, "animThrottle", "Đóng băng animation ở xa", "Người chơi xa không tốn CPU animation", function(v)
	Config.animThrottle = v
	if not v then unfreezeAll() end
end)
slider(pMotion, "animDist", "Khoảng cách đóng băng", 40, 400, 10, Config.animDist, "%d studs", function(v)
	Config.animDist = v
end)
toggle(pMotion, "nameDist", "Rút gọn bảng tên", "Chỉ hiện tên/máu trong tầm gần", function(v) Config.nameDist = v end)
slider(pMotion, "nameDistance", "Tầm hiện tên", 10, 100, 5, Config.nameDistance, "%d studs", function(v)
	Config.nameDistance = v
end)
header(pMotion, "Camera")
toggle(pMotion, "fovOn", "Tuỳ chỉnh FOV", "Góc nhìn mượt/rộng hơn (60–100)", function(v)
	local cam = Workspace.CurrentCamera
	if v and cam then Config.fovOrig = cam.FieldOfView end
	Config.fovOn = v
	if not v and cam then cam.FieldOfView = Config.fovOrig end
end)
slider(pMotion, "fov", "FOV", 60, 100, 1, Config.fov, "%d°", function(v) Config.fov = v end)

-- Tab Giao diện / Trang trí -------------------------------------------
header(pDeco, "Màu chủ đạo")
do
	local f = row(pDeco, 46)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8),
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, f)
	new("UIPadding", { PaddingLeft = UDim.new(0, 12) }, f)
	for _, c in { Color3.fromRGB(110, 122, 255), Color3.fromRGB(255, 99, 132), Color3.fromRGB(52, 211, 153),
		Color3.fromRGB(251, 191, 36), Color3.fromRGB(56, 189, 248), Color3.fromRGB(192, 132, 252) } do
		local b = new("TextButton", { Size = UDim2.fromOffset(30, 30), BackgroundColor3 = c, Text = "" }, f)
		corner(b, 15)
		b.Activated:Connect(function()
			if Controls.rainbow.get() then Controls.rainbow.set(false) end
			Theme.userAccent = c
			setAccent(c)
			markDirty()
		end)
	end
end
toggle(pDeco, "rainbow", "Màu cầu vồng", "Viền & nút đổi màu liên tục", function(v) Config.rainbow = v end)
slider(pDeco, "uiAlpha", "Độ trong suốt menu", 0, 0.6, 0.05, Config.uiAlpha, "%.2f", function(v)
	Config.uiAlpha = v
	Main.BackgroundTransparency = v
end)
toggle(pDeco, "fpsOverlay", "Bảng FPS nhỏ", "Hiện FPS / ping / RAM ở góc màn hình", function(v)
	Gui.Overlay.Visible = v
end)

-- Tab Thông tin --------------------------------------------------------
header(pDeco, "Cấu hình")
toggle(pDeco, "autoSave", "Tự động lưu",
	SaveSystem.canSave and "Lưu sau mỗi thay đổi (GloryHub/config.json)" or "Cần executor hỗ trợ writefile / readfile",
	function(v)
		SaveSystem.autoSave = v
		if v then SaveSystem.save(true) end
	end)
Controls.autoSave.set(true, true)
button(pDeco, "💾  Lưu cấu hình ngay", function() SaveSystem.save(false) end)
button(pDeco, "📂  Tải cấu hình đã lưu", function() SaveSystem.load(false) end)
button(pDeco, "🗑  Xoá cấu hình đã lưu", function() SaveSystem.delete() end)

header(pEngine, "Sodium – Render engine")
toggle(pEngine, "chunkCull", "Chunk culling", "Chia map thành chunk; ẩn chunk xa, tắt bóng/đèn/hạt ở tầm giữa", setChunkCull)
slider(pEngine, "renderDist", "Tầm render", 150, 2000, 25, Engine.renderDist, "%d studs", function(v)
	Engine.renderDist = v; updateFog()
end)
slider(pEngine, "effectDist", "Tầm bóng & hiệu ứng", 40, 600, 10, Engine.effectDist, "%d studs", function(v)
	Engine.effectDist = v
end)
slider(pEngine, "chunkSize", "Kích thước chunk", 48, 256, 16, Engine.chunkSize, "%d studs", function(v)
	Engine.chunkSize = v; restartCullDebounced()
end)
slider(pEngine, "budget", "Ngân sách thao tác / frame", 100, 3000, 100, Engine.budget, "%d", function(v)
	Engine.budget = v
end)
toggle(pEngine, "fogHide", "Sương che pop-in", "Fog khớp tầm render để che chỗ vật thể biến mất", function(v)
	Engine.fogHide = v; updateFog()
end)
toggle(pEngine, "frustum", "Frustum culling (thử nghiệm)", "Ẩn chunk ngoài tầm nhìn; có thể mất bóng đổ từ phía sau", function(v)
	Engine.frustum = v
end)
slider(pEngine, "margin", "Biên frustum", 15, 70, 5, Engine.margin, "%d°", function(v) Engine.margin = v end)
toggle(pEngine, "adaptive", "Tầm render thích ứng", "Tự co/giãn tầm render theo FPS mục tiêu (tab FPS)", function(v)
	Engine.adaptive = v
end)

header(pEngine, "Entity culling")
toggle(pEngine, "entityCull", "Ẩn nhân vật/NPC ở xa", "Chỉ ẩn hiển thị với bạn, không ảnh hưởng gameplay", setEntityCull)
slider(pEngine, "entityDist", "Tầm hiện thực thể", 80, 1000, 20, Engine.entityDist, "%d studs", function(v)
	Engine.entityDist = v
end)

header(pEngine, "Lithium – Giảm tải logic")
toggle(pEngine, "humanoidTrim", "Rút gọn state Humanoid người khác", "Tắt Climbing/Swimming/Ragdoll... trên máy bạn", function(v)
	Engine.humanoidTrim = v; trimAll(v)
end)
toggle(pEngine, "physicsThrottle", "Throttle physics môi trường", "Skip bớt bước physics ở xa (nếu được phép)", setPhysicsThrottle)
toggle(pEngine, "meshLod", "Mesh LOD mức thấp (hệ thống)", "MeshPartDetailLevel = Level00 (nếu được phép)", setMeshLod)

header(pInfo, "Thống kê thời gian thực")
local infoBox = row(pInfo, 190)
local infoLbl = new("TextLabel", {
	BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 8), Size = UDim2.new(1, -24, 1, -16),
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	Font = Enum.Font.SourceSansSemibold, TextSize = 17, TextColor3 = Theme.text, RichText = true, Text = "",
}, infoBox)
local fpsMin, fpsMax = math.huge, 0
button(pInfo, "↺  Đặt lại Min/Max", function() fpsMin, fpsMax = math.huge, 0 end)
new("TextLabel", {
	BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 60), TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	Font = Enum.Font.SourceSans, TextSize = 14, TextColor3 = Theme.sub,
	Text = "Glory Hub chỉ thay đổi hiển thị phía client. Không có tính năng gây mất cân bằng. RightShift để ẩn/hiện menu.",
}, pInfo)

-- Nút mở menu + overlay FPS -------------------------------------------
local Launcher = new("TextButton", {
	Name = "Launcher", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
	Size = UDim2.fromOffset(40, 40), Text = "", TextSize = 22, TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.SourceSansBold, Visible = false,
}, Gui)
corner(Launcher, 20)
buildLogo(Launcher, 2, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
onAccent(function() Launcher.BackgroundColor3 = Theme.accent end)

local Overlay = new("Frame", {
	Name = "Overlay", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -10),
	Size = UDim2.fromOffset(190, 24), BackgroundColor3 = Theme.bg, BackgroundTransparency = 0.25,
	BorderSizePixel = 0, Visible = false,
}, Gui)
corner(Overlay, 8)
local overlayLbl = new("TextLabel", {
	BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = Enum.Font.SourceSansBold,
	TextSize = 14, TextColor3 = Theme.text, Text = "",
}, Overlay)

local function setOpen(v)
	Main.Visible = v
	Launcher.Visible = not v
end
closeBtn.Activated:Connect(function() setOpen(false) end)
Launcher.Activated:Connect(function() setOpen(true) end)
UserInputService.InputBegan:Connect(function(i, gp)
	if not gp and i.KeyCode == Enum.KeyCode.RightShift then setOpen(not Main.Visible) end
end)

--=====================================================================
--  6. VÒNG LẶP CHÍNH (FPS, FOV, giờ, cầu vồng, tự động tối ưu)
--=====================================================================
local acc, frames, fps, hue = 0, 0, 60, 0
RunService.RenderStepped:Connect(function(dt)
	acc += dt; frames += 1
	if acc >= 0.5 then
		fps = math.floor(frames / acc + 0.5)
		frames, acc = 0, 0
		if fps < fpsMin then fpsMin = fps end
		if fps > fpsMax then fpsMax = fps end

		local ping, mem = 0, 0
		pcall(function() ping = math.floor(Stats.Network.ServerStatsItem["Data Ping"]:GetValue()) end)
		pcall(function() mem = math.floor(Stats:GetTotalMemoryUsageMb()) end)
		local col = fps >= 55 and "#4ade80" or (fps >= 30 and "#facc15" or "#f87171")
		fpsTitle.Text = string.format("%d FPS", fps)
		fpsTitle.TextColor3 = Color3.fromHex(string.sub(col, 2))
		overlayLbl.Text = string.format("FPS %d  •  Ping %dms  •  RAM %dMB", fps, ping, mem)
		infoLbl.Text = string.format(
			"FPS hiện tại: <font color='%s'><b>%d</b></font>\nThấp nhất / Cao nhất: %s / %d\nPing: %d ms\nRAM client: %d MB\nVật thể đã tối ưu: %d\n%s",
			col, fps, fpsMin == math.huge and "-" or tostring(fpsMin), fpsMax, ping, mem, Counter, Engine.statsText())
	end

	local cam = Workspace.CurrentCamera
	if Config.fovOn and cam then cam.FieldOfView = Config.fov end
	if Config.lockTime then Lighting.ClockTime = Config.time end
	if Config.rainbow then
		hue = (hue + dt * 0.15) % 1
		setAccent(Color3.fromHSV(hue, 0.55, 1))
	end
end)

-- Tự động tối ưu theo FPS
task.spawn(function()
	local order = { "particles", "shadows", "fidelity", "postfx", "textures", "materials" }
	local low, step = 0, 1
	while true do
		task.wait(1)
		if Engine.adaptive and Engine.chunkCull then
			local rd = Engine.renderDist
			if fps < Config.autoTarget then
				rd = math.max(150, rd * 0.92)
			elseif fps > Config.autoTarget + 20 then
				rd = math.min(2000, math.max(rd + 25, rd * 1.05))
			end
			if math.abs(rd - Engine.renderDist) > 1 then
				Controls.renderDist.set(rd, true)
				Engine.renderDist = Controls.renderDist.get()
				updateFog()
			end
		end
		if Config.auto and fps < Config.autoTarget then
			low += 1
			if low >= 4 and step <= #order then
				local key = order[step]
				if Controls[key] and not Controls[key].get() then
					Controls[key].set(true)
					notify("Glory Hub", "FPS thấp → bật: " .. key)
				end
				step += 1; low = 0
			end
		else
			low = 0
		end
	end
end)

--=====================================================================
--  7. KHỞI ĐỘNG
--=====================================================================
selectTab(currentTab)
SaveSystem.load(true) -- tự tải cấu hình đã lưu (nếu có)

Main.Visible = false
Main.Size = UDim2.fromOffset(560, 0)
task.spawn(function()
	local Splash = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(220, 200), BackgroundColor3 = Theme.bg, BorderSizePixel = 0,
		ClipsDescendants = true, ZIndex = 50,
	}, Gui)
	corner(Splash, 16)
	new("UIStroke", { Thickness = 2, Color = Theme.accent }, Splash)
	new("UIScale", { Scale = Scale.Scale }, Splash)
	buildLogo(Splash, 8, UDim2.new(0.5, 0, 0, 28), Vector2.new(0.5, 0))
	new("TextLabel", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 148),
		Size = UDim2.new(1, 0, 0, 30), Text = "Glory Hub", TextColor3 = Theme.accent,
		Font = Enum.Font.SourceSansBold, TextSize = 26,
	}, Splash)
	new("TextLabel", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 176),
		Size = UDim2.new(1, 0, 0, 18), Text = "FPS & Graphics Optimizer", TextColor3 = Theme.sub,
		Font = Enum.Font.SourceSans, TextSize = 14,
	}, Splash)
	task.wait(1.3)
	TweenService:Create(Splash, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Size = UDim2.fromOffset(0, 0) }):Play()
	task.wait(0.3)
	Splash:Destroy()
	Main.Visible = true
	TweenService:Create(Main, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Size = UDim2.fromOffset(560, 370) }):Play()
	notify("Glory Hub", "Đã tải xong • RightShift để ẩn/hiện")
end)
