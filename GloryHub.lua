--[[
    Glory Hub – FPS & graphics toolkit for Roblox (Luau)
    Bộ công cụ tối ưu FPS và đồ họa cho Roblox (Luau)
    ------------------------------------------------------------
    USAGE / CÁCH DÙNG
      • Your own game / Game của bạn: LocalScript trong StarterPlayer > StarterPlayerScripts.
      • Or run with an executor / Hoặc chạy bằng executor.
    KEYS / PHÍM TẮT: RightShift = show or hide the menu / ẩn hoặc hiện menu.
                     F3 = show or hide the performance HUD / ẩn hoặc hiện HUD hiệu năng.
    GAME PROFILES / PROFILE THEO GAME (tab Hiệu năng): auto-detects the game by PlaceId (or name)
      and loads a tuned profile on your first visit / tự nhận diện game và nạp profile riêng ở lần vào đầu tiên.
    LANGUAGE / NGÔN NGỮ: VI | EN (đổi trong menu, được lưu cùng cấu hình).
    SAFE MODE / CHẾ ĐỘ AN TOÀN (tab Hiệu năng): locks optimizations that edit the game's
      objects and characters / khoá các tối ưu chỉnh sửa vật thể và nhân vật của game.

    Only changes what is drawn on YOUR screen. No speed, fly, ESP, aimbot or physics changes.
    Chỉ chỉnh phần hiển thị trên máy bạn. Không có speed, fly, ESP, aimbot hay đổi vật lý.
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

--// Ngôn ngữ / Language (tự nhận theo ngôn ngữ Roblox của bạn, đổi được trong menu)
local Lang = "en"
do
	local ok, loc = pcall(function() return string.lower(lp.LocaleId) end)
	if ok and string.sub(loc, 1, 2) == "vi" then Lang = "vi" end
end
local function L(vi, en) return { vi = vi, en = en } end
local function tr(x)
	if type(x) == "table" then return x[Lang] or x.en or x.vi end
	return x
end

local ToastHook -- được gán khi giao diện sẵn sàng
local function notify(title, text, kind)
	title, text = tr(title), tr(text)
	if ToastHook then
		ToastHook(title, text, kind)
		return
	end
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

-- Cache theo Model (weak): Model có Humanoid nhớ luôn; Model chưa có thì nhớ 3 giây (Humanoid có thể đến sau)
local hasHum = setmetatable({}, { __mode = "k" })
local noHum = setmetatable({}, { __mode = "k" })
local function modelHasHumanoid(m)
	if hasHum[m] then return true end
	local now = os.clock()
	local exp = noHum[m]
	if exp and now < exp then return false end
	if m:FindFirstChildOfClass("Humanoid") then
		hasHum[m] = true
		noHum[m] = nil
		return true
	end
	noHum[m] = now + 3
	return false
end

local function inCharacter(inst)
	local m = inst:FindFirstAncestorOfClass("Model")
	local depth = 0
	while m and depth < 32 do
		if modelHasHumanoid(m) then return true end
		m = m:FindFirstAncestorOfClass("Model")
		depth += 1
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
Rules.lights = {
	fn = function(i)
		if i:IsA("Light") then return { Enabled = false } end
	end,
}
Rules.billboards = {
	fn = function(i)
		if i:IsA("BillboardGui") then return { Enabled = false } end
	end,
}
Rules.accessories = {
	fn = function(i)
		-- chỉ phụ kiện của người khác; nhân vật của bạn (tên model = tên bạn) giữ nguyên
		if i.Name == "Handle" and i:IsA("BasePart") and i.Parent and i.Parent:IsA("Accessory") then
			local m = i.Parent.Parent
			if not (m and m.Name == lp.Name) then return { Transparency = 1 } end
		end
	end,
}
Rules.particlesLite = {
	fn = function(i)
		if i:IsA("ParticleEmitter") then
			-- tính từ giá trị gốc để không bị giảm chồng nếu áp dụng hai lần
			local rec = Originals.particlesLite[i]
			return { Rate = (rec and rec.Rate or i.Rate) * 0.3 }
		end
	end,
}
Rules.vfxMisc = {
	fn = function(i)
		if i:IsA("Explosion") or i:IsA("ForceField") then return { Visible = false } end
		if i:IsA("Highlight") and string.sub(i.Name, 1, 6) ~= "HubFX_" then return { Enabled = false } end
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
	local isNew = (rec == nil)
	if isNew then rec = {} end
	local okAny = false
	for p, v in props do
		if rec[p] == nil then
			local ok, cur = pcall(function() return inst[p] end)
			if ok then rec[p] = cur end
		end
		if pcall(function() inst[p] = v end) then okAny = true end
	end
	-- chỉ đếm khi thật sự sửa được một vật thể mới
	if isNew and okAny then
		Originals[cat][inst] = rec
		Counter += 1
	end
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

local function setInstProp(inst, p, v) inst[p] = v end

local function revert(cat)
	local n = 0
	for inst, rec in Originals[cat] do
		n += 1
		-- khôi phục cả vật thể đang tạm không có Parent (có thể được gắn lại sau)
		for p, v in rec do pcall(setInstProp, inst, p, v) end
	end
	Counter = math.max(0, Counter - n)
	Originals[cat] = setmetatable({}, { __mode = "k" })
end

local ActiveCount = 0
local function setCategory(cat, on)
	Active[cat] = on
	ActiveCount = 0
	for _, v in Active do
		if v then ActiveCount += 1 end
	end
	if on then task.spawn(scan, cat) else revert(cat) end
end

local function onAdded(inst)
	if ActiveCount == 0 then return end
	for cat, on in Active do
		if on then applyRule(cat, inst) end
	end
end
-- Workspace.DescendantAdded được gộp vào một kết nối duy nhất ở mục 3b (cùng với Engine)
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
	gameAuto = true, profiled = {}, profileCard = true,
	introOn = true, introMode = "classic",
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
	budget = 800, margin = 40, busy = 0,
}

local chunks, chunkList = {}, {}
local registered = setmetatable({}, { __mode = "k" })
local queue, queued, qh, qt = {}, {}, 1, 1
local pendParts, pph, ppt = {}, 1, 1 -- hàng đợi part mới sinh, xử lý có ngân sách mỗi frame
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
local function setProp(obj, p, v) obj[p] = v end

local function applyChunk(ch, budget)
	local lvl, i, n = ch.level, ch.cursor, ch.n
	local inst, prop, val, lv, orig = ch.inst, ch.prop, ch.val, ch.lv, ch.orig
	while i <= n and budget > 0 do
		local obj = inst[i]
		local o = orig[i]
		if lvl >= lv[i] then
			if o == nil and obj.Parent then
				local p = prop[i]
				orig[i] = obj[p]
				obj[p] = val[i]
				budget -= 1
			end
		elseif o ~= nil then
			-- trả lại giá trị gốc kể cả khi vật thể đang tạm không có Parent
			pcall(setProp, obj, prop[i], o)
			orig[i] = nil
			budget -= 1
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
	pendParts, pph, ppt = {}, 1, 1
	Engine.busy += 1
	task.spawn(function()
		for k, ch in list do
			ch.level = 0
			ch.cursor = 1
			pcall(applyChunk, ch, math.huge)
			if k % 30 == 0 then task.wait() end
		end
		Engine.busy -= 1
	end)
end

local function startCull()
	task.spawn(function()
		while Engine.busy > 0 do task.wait() end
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

	-- đăng ký part mới sinh, tối đa 150 part mỗi frame
	local took = 0
	while pph < ppt and took < 150 do
		local part = pendParts[pph]
		pendParts[pph] = nil
		pph += 1
		took += 1
		if part.Parent then pcall(registerPart, part) end
	end
	if pph >= ppt then pph, ppt = 1, 1 end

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
	pcall(onAdded, inst) -- luật tối ưu (trước đây là kết nối riêng ở mục 2)
	if Engine.chunkCull then
		if inst:IsA("BasePart") then
			pendParts[ppt] = inst
			ppt += 1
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

-- Enum của Roblox viết sai chính tả thật: EnviromentalPhysicsThrottle. Tra theo tên để không phụ thuộc cách viết.
local function physicsThrottleEnum()
	for _, e in Enum:GetEnums() do
		if string.find(tostring(e), "PhysicsThrottle", 1, true) then return e end
	end
	return nil
end

local function setPhysicsThrottle(on)
	local et = physicsThrottleEnum()
	local skip4 = et and et:FromName("Skip4")
	local auto = et and et:FromName("DefaultAuto")
	if not (skip4 and auto) then
		notify("Glory Hub", L("Bản Roblox này không có tuỳ chọn throttle physics", "This Roblox version has no physics throttle option"), "warn")
		return
	end
	local ok = pcall(function()
		local ph = settings().Physics
		ph.AllowSleep = true
		ph.PhysicsEnvironmentalThrottle = on and skip4 or auto
	end)
	if not ok then notify("Glory Hub", L("Môi trường này chặn chỉnh Physics settings", "This environment blocks Physics settings"), "warn") end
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
	if not ok then notify("Glory Hub", L("Môi trường này chặn chỉnh MeshPartDetailLevel", "This environment blocks MeshPartDetailLevel"), "warn") end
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
	return string.format(tr(L("Chunk: %d (ẩn %d · tắt hiệu ứng %d)\nNhân vật bị ẩn: %d/%d", "Chunks: %d (hidden %d · effects off %d)\nCharacters hidden: %d/%d")), #chunkList, hid, fxo, eh, ec)
end

--=====================================================================
--  4. GIAO DIỆN / INTERFACE
--=====================================================================
local Theme = {
	bg = Color3.fromRGB(12, 12, 16), side = Color3.fromRGB(16, 16, 21),
	card = Color3.fromRGB(21, 21, 28), hover = Color3.fromRGB(30, 30, 39),
	line = Color3.fromRGB(37, 37, 48), off = Color3.fromRGB(56, 56, 72),
	text = Color3.fromRGB(238, 238, 245), sub = Color3.fromRGB(131, 131, 150),
	accent = Color3.fromRGB(244, 197, 66), warn = Color3.fromRGB(240, 150, 70),
	danger = Color3.fromRGB(232, 98, 98),
}
Theme.default = Theme.accent
local COL_OK, COL_MID, COL_BAD = Color3.fromRGB(74, 222, 128), Color3.fromRGB(250, 204, 21), Color3.fromRGB(248, 113, 113)

-- Đổi font ở đây nếu máy bạn hiển thị tiếng Việt chưa đẹp (ví dụ SourceSans / SourceSansSemibold / SourceSansBold)
local Fonts = { reg = Enum.Font.BuilderSans, med = Enum.Font.BuilderSansMedium, bold = Enum.Font.BuilderSansBold }

local function onColor(c)
	local lum = 0.299 * c.R + 0.587 * c.G + 0.114 * c.B
	return lum > 0.55 and Color3.fromRGB(22, 20, 12) or Color3.new(1, 1, 1)
end

local AccentFns, Controls = {}, {}
local function onAccent(fn) table.insert(AccentFns, fn); fn() end
local function setAccent(c)
	Theme.accent = c
	for _, fn in AccentFns do fn() end
end

-- ===== Ngôn ngữ: gắn text vào object, tự cập nhật khi đổi ngôn ngữ =====
local Binds, LangFns = {}, {}
local markDirty = function() end

local function bind(obj, prop, text)
	if type(text) == "table" then
		table.insert(Binds, { obj, prop, text })
		obj[prop] = tr(text)
	else
		obj[prop] = text
	end
end
local function onLang(fn) table.insert(LangFns, fn); fn() end
local function setLang(l, silent)
	if l ~= "vi" and l ~= "en" then return end
	Lang = l
	for _, b in Binds do
		if b[1].Parent then b[1][b[2]] = tr(b[3]) end
	end
	for _, fn in LangFns do fn() end
	if not silent then markDirty() end
end

-- ===== Lưu / tải cấu hình (cần executor có writefile / readfile / isfile) =====
local LockedKeys, applySafeMode -- được gán ở phần Preset bên dưới
local SaveSystem = { autoSave = true, canSave = false }
local Touched = {}

do
	local HttpService = game:GetService("HttpService")
	local genv = getgenv and getgenv() or {}
	local fsWrite, fsRead, fsIsFile = genv.writefile or writefile, genv.readfile or readfile, genv.isfile or isfile
	local fsMkdir, fsIsFolder, fsDel = genv.makefolder or makefolder, genv.isfolder or isfolder, genv.delfile or delfile
	local CFG_DIR, CFG_FILE = "GloryHub", "GloryHub/config.json"
	local loading, saveToken = false, 0
	SaveSystem.canSave = ((fsWrite and fsRead and fsIsFile) ~= nil)

	local function collect()
		local data = {
			v = 3, lang = Lang, autoSave = SaveSystem.autoSave, gameAuto = Config.gameAuto,
			profiled = Config.profiled, profileCard = Config.profileCard, introOn = Config.introOn, introMode = Config.introMode,
			toggles = {}, sliders = {},
		}
		for k, c in Controls do
			if c.kind == "toggle" and k ~= "autoSave" and k ~= "gameAuto" and k ~= "profileCard" and k ~= "introOn" then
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
			if not silent then
				notify("Glory Hub", L("Môi trường này không hỗ trợ lưu file (cần writefile)", "This environment can't save files (needs writefile)"), "warn")
			end
			return false
		end
		pcall(function()
			if fsMkdir and not (fsIsFolder and fsIsFolder(CFG_DIR)) then fsMkdir(CFG_DIR) end
		end)
		local ok = pcall(function() fsWrite(CFG_FILE, HttpService:JSONEncode(collect())) end)
		if not silent then
			notify("Glory Hub", ok and L("Đã lưu cấu hình", "Configuration saved") or L("Lưu cấu hình thất bại", "Saving failed"), ok and nil or "warn")
		end
		return ok
	end

	-- startup = true: chỉ bật lại các mục đang BẬT; false: áp dụng đầy đủ
	function SaveSystem.load(startup)
		if not SaveSystem.canSave then
			if not startup then
				notify("Glory Hub", L("Môi trường này không hỗ trợ đọc file (cần readfile)", "This environment can't read files (needs readfile)"), "warn")
			end
			return false
		end
		if not fsIsFile(CFG_FILE) then
			if not startup then notify("Glory Hub", L("Chưa có cấu hình nào được lưu", "No saved configuration yet")) end
			return false
		end
		local ok, data = pcall(function() return HttpService:JSONDecode(fsRead(CFG_FILE)) end)
		if not ok or type(data) ~= "table" then
			if not startup then notify("Glory Hub", L("File cấu hình bị lỗi", "The configuration file is corrupted"), "warn") end
			return false
		end
		loading = true
		pcall(function()
			if data.lang then setLang(data.lang, true) end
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
			local tg = data.toggles or {}
			local safe = tg.safeMode == true
			if Controls.safeMode and (safe or (not startup and tg.safeMode == false)) then
				Controls.safeMode.set(safe, true)
				applySafeMode(safe)
			end
			for k, v in tg do
				local c = Controls[k]
				if k ~= "safeMode" and not (safe and LockedKeys[k])
					and c and c.kind == "toggle" and (v or not startup) then
					c.set(v and true or false)
				end
			end
			if data.autoSave ~= nil and Controls.autoSave then
				SaveSystem.autoSave = data.autoSave and true or false
				Controls.autoSave.set(SaveSystem.autoSave, true)
			end
			if data.gameAuto ~= nil and Controls.gameAuto then
				Config.gameAuto = data.gameAuto and true or false
				Controls.gameAuto.set(Config.gameAuto, true)
			end
			if data.introOn ~= nil and Controls.introOn then
				Config.introOn = data.introOn and true or false
				Controls.introOn.set(Config.introOn, true)
			end
			if data.introMode == "classic" or data.introMode == "master" then
				Config.introMode = data.introMode
				setLang(Lang, true) -- làm mới nút chọn phiên bản
			end
			if data.profileCard ~= nil and Controls.profileCard then
				Config.profileCard = data.profileCard and true or false
				Controls.profileCard.set(Config.profileCard, true)
				if UI.profile then UI.profile.Visible = Config.profileCard end
			end
			if type(data.profiled) == "table" then
				for k, v in data.profiled do
					if v == true then Config.profiled[k] = true end
				end
			end
		end)
		loading = false
		if not startup then notify("Glory Hub", L("Đã tải cấu hình", "Configuration loaded")) end
		return true
	end

	function SaveSystem.delete()
		if SaveSystem.canSave and fsDel and fsIsFile(CFG_FILE) then
			pcall(fsDel, CFG_FILE)
			notify("Glory Hub", L("Đã xoá cấu hình đã lưu", "Saved configuration deleted"))
		else
			notify("Glory Hub", L("Không có cấu hình để xoá", "Nothing to delete"))
		end
	end

	markDirty = function()
		if loading or not SaveSystem.autoSave or not SaveSystem.canSave then return end
		saveToken += 1
		local tk = saveToken
		task.delay(1, function()
			if tk == saveToken then SaveSystem.save(true) end
		end)
	end
end

-- ===== Hàm dựng UI =====
local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in props do o[k] = v end
	if parent then o.Parent = parent end
	return o
end
local function corner(o, r) return new("UICorner", { CornerRadius = UDim.new(0, r) }, o) end
local function stroke(o, color, thick, trans)
	return new("UIStroke", { Color = color, Thickness = thick or 1, Transparency = trans or 0 }, o)
end
local function pad(o, l, t, r, b)
	return new("UIPadding", {
		PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t or l),
		PaddingRight = UDim.new(0, r or l), PaddingBottom = UDim.new(0, b or t or l),
	}, o)
end
local function tween(o, t, props, style)
	TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end
local function label(parent, props)
	local p = {
		BackgroundTransparency = 1, Font = Fonts.reg, TextSize = 14, TextColor3 = Theme.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	local text = ""
	for k, v in props do
		if k == "Text" then text = v else p[k] = v end
	end
	local l = new("TextLabel", p, parent)
	bind(l, "Text", text)
	return l
end
local function nextOrder(parent)
	local n = (parent:GetAttribute("n") or 0) + 1
	parent:SetAttribute("n", n)
	return n
end

local UI = { cards = {} }

-- ===== Logo pixel-art (vẽ bằng Frame, không cần upload asset) =====
local buildLogo
do
	local LOGO_ASSET = "" -- nếu đã upload logo lên Roblox, dán "rbxassetid://ID" vào đây để dùng ảnh thay vì vẽ
	local GRID = {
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
	local COLORS = {
		y = Color3.fromRGB(253, 246, 97),
		d = Color3.fromRGB(121, 117, 43),
		l = Color3.fromRGB(255, 250, 182),
	}
	buildLogo = function(parent, px, pos, anchor)
		local w, h = #GRID[1], #GRID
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
		for y, rowStr in GRID do
			local x = 1
			while x <= w do
				local c = string.sub(rowStr, x, x)
				if c ~= "." then
					local x2 = x
					while x2 < w and string.sub(rowStr, x2 + 1, x2 + 1) == c do x2 += 1 end
					new("Frame", {
						Position = UDim2.fromScale((x - 1) / w, (y - 1) / h),
						Size = UDim2.fromScale((x2 - x + 1) / w, 1 / h),
						BackgroundColor3 = COLORS[c], BorderSizePixel = 0,
					}, box)
					x = x2 + 1
				else
					x += 1
				end
			end
		end
		return box
	end
end

-- ===== Thành phần: card, hàng, công tắc, thanh trượt, nút =====
local LOCK_MSG = L("Bị khoá bởi Chế độ an toàn", "Locked by Safe mode")
local ActiveDrag

local function addRow(card, h)
	local n = nextOrder(card)
	local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h), LayoutOrder = n, BorderSizePixel = 0 }, card)
	if n > 1 then
		new("Frame", {
			Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -32, 0, 1),
			BackgroundColor3 = Theme.line, BorderSizePixel = 0,
		}, f)
	end
	return f
end

local function section(page, title, note)
	local wrap = new("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = nextOrder(page), BorderSizePixel = 0,
	}, page)
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, wrap)
	local head = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), LayoutOrder = 1 }, wrap)
	local hb = new("Frame", { Position = UDim2.fromOffset(2, 2), Size = UDim2.fromOffset(3, 12), BorderSizePixel = 0 }, head)
	corner(hb, 2)
	onAccent(function() hb.BackgroundColor3 = Theme.accent end)
	label(head, {
		Text = title, Font = Fonts.bold, TextSize = 13, TextColor3 = Theme.sub,
		Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(12, 0),
	})
	if note then
		label(head, {
			Text = note, TextSize = 12, TextColor3 = Theme.sub,
			Size = UDim2.new(1, -4, 1, 0), TextXAlignment = Enum.TextXAlignment.Right,
		})
	end
	local card = new("Frame", {
		BackgroundColor3 = Theme.card, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2, BorderSizePixel = 0,
	}, wrap)
	corner(card, 10)
	stroke(card, Theme.line)
	new("UIGradient", { Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(212, 212, 224)), Rotation = 90 }, card)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, card)
	table.insert(UI.cards, card)
	return card
end

local function toggle(card, key, title, desc, cb)
	local f = addRow(card, desc and 58 or 46)
	local titleLbl = label(f, {
		Text = title, Font = Fonts.med, TextSize = 15, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(16, desc and 11 or 0), Size = UDim2.new(1, -90, 0, desc and 18 or 46),
	})
	local descLbl
	if desc then
		descLbl = new("TextLabel", {
			BackgroundTransparency = 1, Font = Fonts.reg, TextSize = 13, TextColor3 = Theme.sub, Text = "",
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(16, 31), Size = UDim2.new(1, -90, 0, 16),
		}, f)
	end
	local sw = new("TextButton", {
		Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0.5), BorderSizePixel = 0,
		Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(40, 22),
	}, f)
	corner(sw, 11)
	new("UIGradient", { Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 208)), Rotation = 90 }, sw)
	local knob = new("Frame", {
		Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3),
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, sw)
	corner(knob, 8)
	stroke(knob, Color3.new(0, 0, 0), 1, 0.8)

	local state, locked = false, false
	local function paint(animate)
		sw.BackgroundColor3 = (state and not locked) and Theme.accent or Theme.off
		sw.BackgroundTransparency = locked and 0.55 or 0
		knob.BackgroundTransparency = locked and 0.4 or 0
		titleLbl.TextTransparency = locked and 0.45 or 0
		local pos = state and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3)
		if animate then tween(knob, 0.14, { Position = pos }) else knob.Position = pos end
	end
	local function refreshDesc()
		if descLbl then
			descLbl.Text = locked and tr(LOCK_MSG) or tr(desc)
			descLbl.TextColor3 = locked and Theme.warn or Theme.sub
		end
	end
	onLang(refreshDesc)

	local function set(v, silent)
		state = v and true or false
		paint(true)
		if not silent then
			markDirty()
			if cb then task.spawn(cb, state) end
		end
	end
	local function setLocked(v)
		locked = v and true or false
		refreshDesc()
		paint(false)
	end
	sw.Activated:Connect(function()
		if locked then
			notify("Glory Hub", L("Mục này đang bị khoá bởi Chế độ an toàn", "This option is locked by Safe mode"), "warn")
			return
		end
		set(not state)
	end)
	Controls[key] = { kind = "toggle", set = set, get = function() return state end, setLocked = setLocked }
	onAccent(function() paint(false) end)
	return f
end

local function slider(card, key, title, min, max, step, default, fmt, cb)
	local f = addRow(card, 64)
	label(f, {
		Text = title, Font = Fonts.med, TextSize = 15, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -140, 0, 20),
	})
	local pill = new("Frame", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 9), Size = UDim2.fromOffset(100, 22),
		BackgroundColor3 = Theme.hover, BorderSizePixel = 0,
	}, f)
	corner(pill, 6)
	local vLbl = new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = Fonts.med, TextSize = 13,
		TextColor3 = Theme.text, Text = "",
	}, pill)
	local track = new("Frame", {
		Position = UDim2.new(0, 16, 0, 46), Size = UDim2.new(1, -32, 0, 4),
		BackgroundColor3 = Theme.off, BorderSizePixel = 0,
	}, f)
	corner(track, 2)
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0 }, track)
	corner(fill, 2)
	local thumb = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(14, 14), Position = UDim2.fromScale(0, 0.5),
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, track)
	corner(thumb, 7)
	local fillGrad = new("UIGradient", {}, fill)
	local thumbStroke = stroke(thumb, Theme.accent, 2)
	onAccent(function()
		fill.BackgroundColor3 = Color3.new(1, 1, 1)
		fillGrad.Color = ColorSequence.new(Theme.accent:Lerp(Color3.new(0, 0, 0), 0.4), Theme.accent)
		thumbStroke.Color = Theme.accent
	end)

	local val = default
	local function show()
		vLbl.Text = (type(fmt) == "function") and fmt(val) or string.format(fmt or "%d", val)
	end
	onLang(show)
	local function set(v, silent)
		v = math.clamp(math.round(v / step) * step, min, max)
		val = v
		local a = (v - min) / (max - min)
		fill.Size = UDim2.fromScale(a, 1)
		thumb.Position = UDim2.fromScale(a, 0.5)
		show()
		if not silent then
			Touched[key] = true
			markDirty()
			if cb then cb(v) end
		end
	end
	set(default, true)
	Controls[key] = { kind = "slider", set = set, get = function() return val end }

	local function fromX(x)
		local a = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		set(min + (max - min) * a)
	end
	local hit = new("TextButton", {
		Text = "", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 34), Size = UDim2.new(1, 0, 0, 30),
	}, f)
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			ActiveDrag = fromX
			fromX(i.Position.X)
		end
	end)
end

-- defs: { { text = L(..), cb = fn, kind = "primary" | "danger" | nil }, ... }
local function buttons(card, defs)
	local f = addRow(card, 58)
	local box = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(16, 12), Size = UDim2.new(1, -32, 0, 34) }, f)
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, box)
	local n = #defs
	for idx, d in defs do
		local b = new("TextButton", {
			AutoButtonColor = false, Font = Fonts.med, TextSize = 14, BorderSizePixel = 0, Text = "", LayoutOrder = idx,
			Size = UDim2.new(1 / n, -8 * (n - 1) / n, 1, 0),
		}, box)
		corner(b, 8)
		bind(b, "Text", d.text)
		if d.kind == "primary" then
			new("UIGradient", { Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(205, 205, 205)), Rotation = 90 }, b)
			onAccent(function()
				b.BackgroundColor3 = Theme.accent
				b.TextColor3 = onColor(Theme.accent)
			end)
			b.MouseEnter:Connect(function() b.BackgroundTransparency = 0.12 end)
			b.MouseLeave:Connect(function() b.BackgroundTransparency = 0 end)
		else
			b.BackgroundColor3 = Theme.hover
			b.TextColor3 = (d.kind == "danger") and Theme.danger or Theme.text
			stroke(b, Theme.line)
			b.MouseEnter:Connect(function() tween(b, 0.12, { BackgroundColor3 = Theme.line }) end)
			b.MouseLeave:Connect(function() tween(b, 0.12, { BackgroundColor3 = Theme.hover }) end)
		end
		b.Activated:Connect(d.cb)
	end
end

local function swatches(card, title, colors)
	local f = addRow(card, 54)
	label(f, { Text = title, Font = Fonts.med, TextSize = 15, Position = UDim2.fromOffset(16, 0), Size = UDim2.new(0.4, 0, 1, 0) })
	local box = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0),
		Size = UDim2.fromOffset(#colors * 30 - 6, 24),
	}, f)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
		VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
	}, box)
	local rings = {}
	for idx, c in colors do
		local b = new("TextButton", {
			Text = "", AutoButtonColor = false, Size = UDim2.fromOffset(24, 24), BackgroundColor3 = c,
			BorderSizePixel = 0, LayoutOrder = idx,
		}, box)
		corner(b, 12)
		rings[idx] = stroke(b, Color3.new(1, 1, 1), 2, 1)
		b.Activated:Connect(function()
			if Controls.rainbow and Controls.rainbow.get() then Controls.rainbow.set(false) end
			Theme.userAccent = c
			setAccent(c)
			markDirty()
		end)
	end
	onAccent(function()
		for idx, c in colors do
			rings[idx].Transparency = ((not Config.rainbow) and Theme.accent == c) and 0 or 1
		end
	end)
end

local function segmented(parent, props, opts, current, pick)
	local track = new("Frame", props, parent)
	track.BackgroundColor3 = Theme.hover
	track.BorderSizePixel = 0
	corner(track, 8)
	pad(track, 2)
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, track)
	local n = #opts
	local btns = {}
	for idx, o in opts do
		local b = new("TextButton", {
			AutoButtonColor = false, BorderSizePixel = 0, Font = Fonts.med, TextSize = 13, Text = o.text,
			LayoutOrder = idx, Size = UDim2.new(1 / n, -2 * (n - 1) / n, 1, 0),
		}, track)
		corner(b, 6)
		b.Activated:Connect(function() pick(o.id) end)
		btns[o.id] = b
	end
	local function refresh()
		for id, b in btns do
			local on = (current() == id)
			b.BackgroundColor3 = Theme.accent
			b.BackgroundTransparency = on and 0 or 1
			b.TextColor3 = on and onColor(Theme.accent) or Theme.sub
		end
	end
	onAccent(refresh)
	onLang(refresh)
	return track
end

local function draggable(handle, target, onClick, getScale)
	local dragging, moved, startIn, startPos = false, false, Vector3.zero, target.Position
	handle.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging, moved, startIn, startPos = true, false, i.Position, target.Position
			i.Changed:Connect(function()
				if i.UserInputState == Enum.UserInputState.End then
					if dragging and not moved and onClick then onClick() end
					dragging = false
				end
			end)
		end
	end)
	UserInputService.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = (i.Position - startIn) / (getScale and getScale() or 1)
			if d.Magnitude > 5 then moved = true end
			if moved then
				target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			end
		end
	end)
end

-- một cặp listener dùng chung cho mọi thanh trượt
UserInputService.InputChanged:Connect(function(i)
	if ActiveDrag and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
		ActiveDrag(i.Position.X)
	end
end)
UserInputService.InputEnded:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
		ActiveDrag = nil
	end
end)

-- ===== Cửa sổ chính =====
local Gui
do
	local parentGui = (gethui and gethui()) or lp:WaitForChild("PlayerGui")
	local old = parentGui:FindFirstChild("GloryHub")
	if old then old:Destroy() end
	Gui = new("ScreenGui", {
		Name = "GloryHub", ResetOnSpawn = false, IgnoreGuiInset = true,
		DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, parentGui)
end

local TabDefs = {
	{ id = "perf", text = L("Hiệu năng", "Performance"),
		desc = L("Profile theo game, cấu hình nhanh, render và tốc độ khung hình", "Game profiles, quick presets, rendering and frame rate") },
	{ id = "gfx", text = L("Đồ họa", "Graphics"),
		desc = L("Ánh sáng, hiệu ứng thẩm mỹ và nhân vật của bạn", "Lighting, visual effects and your character") },
	{ id = "sky", text = L("Bầu trời", "Sky"),
		desc = L("Mây, sao, mặt trời và thời gian trong ngày", "Clouds, stars, sun and time of day") },
	{ id = "motion", text = L("Chuyển động", "Motion"),
		desc = L("Animation ở xa, bảng tên và camera", "Distant animations, name tags and camera") },
	{ id = "engine", text = L("Engine", "Engine"),
		desc = L("Culling theo chunk, nhân vật ở xa và giảm tải logic", "Chunk culling, distant characters and logic load") },
	{ id = "ui", text = L("Giao diện", "Interface"),
		desc = L("Ngôn ngữ, màu chủ đạo, bảng thông số và lưu cấu hình", "Language, accent color, stats overlay and saved configuration") },
	{ id = "info", text = L("Thống kê", "Stats"),
		desc = L("FPS, ping, bộ nhớ và đo hiệu quả tối ưu", "FPS, ping, memory and optimization impact") },
}
local Pages, TabRefs = {}, {}
local currentTab = "perf"
local Root, ScaleObj
local baseScale = 1
local fps, fpsMin, fpsMax = 60, math.huge, 0

local function selectTab(id)
	local prev = currentTab
	currentTab = id
	for tid, r in TabRefs do
		local on = (tid == id)
		Pages[tid].Visible = on
		if on and prev ~= id then
			Pages[tid].Position = UDim2.fromOffset(0, 12)
			tween(Pages[tid], 0.2, { Position = UDim2.fromOffset(0, 0) })
		end
		r.btn.BackgroundTransparency = on and 0 or 1
		r.bar.Visible = on
		r.lbl.TextColor3 = on and Theme.text or Theme.sub
	end
	for _, d in TabDefs do
		if d.id == id then
			UI.title.Text = tr(d.text)
			UI.subtitle.Text = tr(d.desc)
		end
	end
end

local function fitScale()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	baseScale = math.clamp(math.min(vp.X / 740, vp.Y / 500), 0.5, 1.15)
	ScaleObj.Scale = baseScale
end

do
	Root = new("Frame", {
		Name = "Root", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(680, 440), BackgroundTransparency = 1, Visible = false, ZIndex = 60,
	}, Gui)
	ScaleObj = new("UIScale", {}, Root)

	-- bóng đổ mềm (3 lớp)
	for i, t in { { 8, 16, 0.86 }, { 20, 22, 0.92 }, { 34, 28, 0.96 } } do
		local s = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 5),
			Size = UDim2.new(1, t[1], 1, t[1]), BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = t[3], BorderSizePixel = 0,
		}, Root)
		corner(s, t[2])
	end

	local Main = new("Frame", {
		Name = "Main", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.bg,
		BorderSizePixel = 0, ClipsDescendants = true,
	}, Root)
	corner(Main, 12)
	local mainStroke = stroke(Main, Color3.new(1, 1, 1), 1.5)
	local mainStrokeGrad = new("UIGradient", { Rotation = 35 }, mainStroke)
	UI.main = Main

	-- vầng sáng màu chủ đạo ở phía trên cửa sổ + đường kẻ màu trên cùng
	local glow = new("Frame", {
		Size = UDim2.new(1, 0, 0, 150), BorderSizePixel = 0, ZIndex = 0,
		BackgroundTransparency = 0,
	}, Main)
	new("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.84), NumberSequenceKeypoint.new(1, 1) }),
	}, glow)
	local topLine = new("Frame", { Size = UDim2.new(1, 0, 0, 2), BorderSizePixel = 0, ZIndex = 5 }, Main)
	local topLineGrad = new("UIGradient", {}, topLine)
	onAccent(function()
		local a = Theme.accent
		glow.BackgroundColor3 = a
		topLine.BackgroundColor3 = Color3.new(1, 1, 1)
		topLineGrad.Color = ColorSequence.new(a, a:Lerp(Color3.new(1, 1, 1), 0.55))
		mainStrokeGrad.Color = ColorSequence.new(a, Theme.line)
	end)

	-- thanh bên
	local Side = new("Frame", { Size = UDim2.new(0, 156, 1, 0), BackgroundColor3 = Theme.side, BorderSizePixel = 0 }, Main)
	UI.side = Side
	new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = Theme.line, BorderSizePixel = 0 }, Side)

	local Brand = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 64) }, Side)
	buildLogo(Brand, 2, UDim2.fromOffset(16, 19))
	new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.bold, TextSize = 17, TextColor3 = Theme.text, Text = "Glory Hub",
		TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(54, 15), Size = UDim2.new(1, -60, 0, 20),
	}, Brand)
	label(Brand, {
		Text = L("Tối ưu hiệu năng", "Performance toolkit"), TextSize = 12, TextColor3 = Theme.sub,
		Position = UDim2.fromOffset(54, 35), Size = UDim2.new(1, -60, 0, 14),
	})

	local tabList = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 72), Size = UDim2.new(1, -20, 0, 260) }, Side)
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, tabList)
	for idx, d in TabDefs do
		local btn = new("TextButton", {
			Text = "", AutoButtonColor = false, Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = Theme.hover,
			BackgroundTransparency = 1, BorderSizePixel = 0, LayoutOrder = idx,
		}, tabList)
		corner(btn, 8)
		new("UIGradient", {
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.78), NumberSequenceKeypoint.new(1, 1) }),
		}, btn)
		onAccent(function() btn.BackgroundColor3 = Theme.accent end)
		local bar = new("Frame", { Size = UDim2.fromOffset(3, 16), Position = UDim2.new(0, 0, 0.5, -8), BorderSizePixel = 0, Visible = false }, btn)
		corner(bar, 2)
		onAccent(function() bar.BackgroundColor3 = Theme.accent end)
		local lbl = label(btn, {
			Text = d.text, Font = Fonts.med, TextSize = 15, TextColor3 = Theme.sub,
			Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -16, 1, 0),
		})
		btn.MouseEnter:Connect(function() if currentTab ~= d.id then btn.BackgroundTransparency = 0.6 end end)
		btn.MouseLeave:Connect(function() if currentTab ~= d.id then btn.BackgroundTransparency = 1 end end)
		btn.Activated:Connect(function() selectTab(d.id) end)
		TabRefs[d.id] = { btn = btn, bar = bar, lbl = lbl }
	end

	label(Side, {
		Text = L("RightShift: ẩn hoặc hiện", "RightShift: show or hide"), TextSize = 11, TextColor3 = Theme.sub,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -10), Size = UDim2.new(1, 0, 0, 14),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	segmented(Side, {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 12, 1, -30), Size = UDim2.new(1, -24, 0, 28),
	}, { { id = "vi", text = "VI" }, { id = "en", text = "EN" } }, function() return Lang end, function(id) setLang(id) end)

	-- thẻ game hiện tại (lấp khoảng trống giữa danh sách tab và công tắc ngôn ngữ)
	local gc = new("Frame", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -66), Size = UDim2.new(1, -20, 0, 46),
		BackgroundColor3 = Theme.card, BorderSizePixel = 0,
	}, Side)
	corner(gc, 8)
	stroke(gc, Theme.line)
	local gcBar = new("Frame", { Position = UDim2.fromOffset(8, 10), Size = UDim2.fromOffset(3, 26), BorderSizePixel = 0 }, gc)
	corner(gcBar, 2)
	onAccent(function() gcBar.BackgroundColor3 = Theme.accent end)
	label(gc, {
		Text = L("Game hiện tại", "Current game"), TextSize = 11, TextColor3 = Theme.sub,
		Position = UDim2.fromOffset(18, 6), Size = UDim2.new(1, -24, 0, 14),
	})
	UI.sideGame = new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.bold, TextSize = 13, TextColor3 = Theme.text, Text = "...",
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(18, 21), Size = UDim2.new(1, -24, 0, 18),
	}, gc)

	-- vùng nội dung
	local Right = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(156, 0), Size = UDim2.new(1, -156, 1, 0) }, Main)
	local Top = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 56) }, Right)
	new("Frame", { Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Theme.line, BorderSizePixel = 0 }, Top)
	UI.title = new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.bold, TextSize = 20, TextColor3 = Theme.text, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(24, 9), Size = UDim2.new(0.55, 0, 0, 24),
	}, Top)
	UI.subtitle = new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.reg, TextSize = 12, TextColor3 = Theme.sub, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(24, 33), Size = UDim2.new(0.55, 0, 0, 14),
	}, Top)

	local closeBtn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(30, 30),
		BackgroundColor3 = Theme.hover, Text = "×", Font = Fonts.med, TextSize = 22, TextColor3 = Theme.sub,
		AutoButtonColor = false, BorderSizePixel = 0,
	}, Top)
	corner(closeBtn, 8)
	closeBtn.MouseEnter:Connect(function() tween(closeBtn, 0.12, { BackgroundColor3 = Theme.danger, TextColor3 = Color3.new(1, 1, 1) }) end)
	closeBtn.MouseLeave:Connect(function() tween(closeBtn, 0.12, { BackgroundColor3 = Theme.hover, TextColor3 = Theme.sub }) end)
	UI.closeBtn = closeBtn

	local pill = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -56, 0.5, 0), Size = UDim2.fromOffset(96, 28),
		BackgroundColor3 = Theme.hover, BorderSizePixel = 0,
	}, Top)
	corner(pill, 14)
	UI.fpsDot = new("Frame", { Size = UDim2.fromOffset(8, 8), Position = UDim2.new(0, 12, 0.5, -4), BackgroundColor3 = Color3.fromRGB(74, 222, 128), BorderSizePixel = 0 }, pill)
	corner(UI.fpsDot, 4)
	UI.fpsText = new("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(28, 0), Size = UDim2.new(1, -34, 1, 0),
		Font = Fonts.med, TextSize = 13, TextColor3 = Theme.text, Text = "-- FPS", TextXAlignment = Enum.TextXAlignment.Left,
	}, pill)

	UI.pageHost = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 57), Size = UDim2.new(1, 0, 1, -57) }, Right)
	pad(UI.pageHost, 24, 16, 14, 0)
	for _, d in TabDefs do
		local sf = new("ScrollingFrame", {
			Name = d.id, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
			CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.off, ScrollingDirection = Enum.ScrollingDirection.Y, Visible = false,
		}, UI.pageHost)
		new("UIListLayout", { Padding = UDim.new(0, 18), SortOrder = Enum.SortOrder.LayoutOrder }, sf)
		pad(sf, 0, 0, 10, 20)
		Pages[d.id] = sf
	end

	fitScale()
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitScale)
	end
	local function getScale() return ScaleObj.Scale end
	draggable(Top, Root, nil, getScale)
	draggable(Brand, Root, nil, getScale)
end
onLang(function() selectTab(currentTab) end)

-- ===== Thông báo (toast) =====
do
	local box = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 58),
		Size = UDim2.fromOffset(340, 300), ZIndex = 100,
	}, Gui)
	new("UIListLayout", {
		Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	}, box)
	local counter = 0
	ToastHook = function(title, text, kind)
		counter += 1
		local col = (kind == "warn") and Theme.warn or Theme.accent
		local t = new("Frame", {
			Size = UDim2.fromOffset(340, 48), BackgroundColor3 = Theme.card, BackgroundTransparency = 1,
			BorderSizePixel = 0, LayoutOrder = counter, ZIndex = 101,
		}, box)
		corner(t, 10)
		local st = stroke(t, Theme.line, 1, 1)
		local bar = new("Frame", { Size = UDim2.new(0, 3, 1, -16), Position = UDim2.fromOffset(10, 8), BackgroundColor3 = col, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 102 }, t)
		corner(bar, 2)
		local a = new("TextLabel", {
			BackgroundTransparency = 1, Font = Fonts.bold, TextSize = 14, TextColor3 = Theme.text, Text = title,
			TextXAlignment = Enum.TextXAlignment.Left, TextTransparency = 1, ZIndex = 102,
			Position = UDim2.fromOffset(24, 6), Size = UDim2.new(1, -36, 0, 18),
		}, t)
		local b = new("TextLabel", {
			BackgroundTransparency = 1, Font = Fonts.reg, TextSize = 13, TextColor3 = Theme.sub, Text = text,
			TextXAlignment = Enum.TextXAlignment.Left, TextTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 102,
			Position = UDim2.fromOffset(24, 25), Size = UDim2.new(1, -36, 0, 16),
		}, t)
		tween(t, 0.2, { BackgroundTransparency = 0.04 })
		tween(st, 0.2, { Transparency = 0 })
		tween(bar, 0.2, { BackgroundTransparency = 0 })
		tween(a, 0.2, { TextTransparency = 0 })
		tween(b, 0.2, { TextTransparency = 0 })
		task.delay(3.2, function()
			tween(t, 0.25, { BackgroundTransparency = 1 })
			tween(st, 0.25, { Transparency = 1 })
			tween(bar, 0.25, { BackgroundTransparency = 1 })
			tween(a, 0.25, { TextTransparency = 1 })
			tween(b, 0.25, { TextTransparency = 1 })
			task.wait(0.3)
			t:Destroy()
		end)
	end
end

-- ===== Nút mở menu + bảng thông số =====
do
	local Launcher = new("TextButton", {
		Name = "Launcher", AutoButtonColor = false, Text = "", AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(46, 46), BackgroundColor3 = Theme.card,
		BorderSizePixel = 0, Visible = false,
	}, Gui)
	corner(Launcher, 12)
	local ls = stroke(Launcher, Theme.accent, 1.5)
	onAccent(function() ls.Color = Theme.accent end)
	buildLogo(Launcher, 2, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	Launcher.MouseEnter:Connect(function() tween(Launcher, 0.12, { Size = UDim2.fromOffset(52, 52) }) end)
	Launcher.MouseLeave:Connect(function() tween(Launcher, 0.12, { Size = UDim2.fromOffset(46, 46) }) end)

	-- ===== Dock góc màn hình: hồ sơ nhân vật + HUD hiệu năng (F3) trong cùng một thẻ =====
	local Hud = { baseline = nil }
	UI.hud = Hud
	local HUD_KEY = Enum.KeyCode.F3
	local BARS, TICK, KEEP = 48, 0.25, 20
	local ftBuf, ftIdx = table.create(BARS, 0), 1
	local hist = { fps = {}, ft = {}, mem = {} }
	local hAcc, hFrames, hDtSum, gAcc, hTicks = 0, 0, 0, 0, 0
	local hPing, hMem = 0, 0
	local DOCK_W, PROF_H, MET_H = 300, 60, 112

	local dock = new("Frame", {
		Name = "Dock", Position = UDim2.new(0, 12, 0, 88), Size = UDim2.fromOffset(DOCK_W, MET_H),
		BackgroundColor3 = Theme.bg, BackgroundTransparency = 0.03, BorderSizePixel = 0,
		ClipsDescendants = true, Visible = false,
	}, Gui)
	corner(dock, 12)
	new("UIGradient", { Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 214)), Rotation = 90 }, dock)
	local dockStroke = stroke(dock, Color3.new(1, 1, 1), 1.5)
	local dockStrokeGrad = new("UIGradient", { Rotation = 35 }, dockStroke)
	local dockLine = new("Frame", { Size = UDim2.new(1, 0, 0, 2), BorderSizePixel = 0, ZIndex = 5 }, dock)
	local dockLineGrad = new("UIGradient", {}, dockLine)
	local dockDiv = new("Frame", {
		Position = UDim2.fromOffset(12, PROF_H - 1), Size = UDim2.new(1, -24, 0, 1),
		BackgroundColor3 = Theme.line, BorderSizePixel = 0, Visible = false,
	}, dock)
	onAccent(function()
		local a = Theme.accent
		dockLine.BackgroundColor3 = Color3.new(1, 1, 1)
		dockLineGrad.Color = ColorSequence.new(a, a:Lerp(Color3.new(1, 1, 1), 0.55))
		dockStrokeGrad.Color = ColorSequence.new(a, Theme.line)
	end)
	draggable(dock, dock)

	-- phần hồ sơ nhân vật
	local profSec = new("Frame", {
		BackgroundTransparency = 1, Size = UDim2.fromOffset(DOCK_W, PROF_H), Visible = Config.profileCard,
	}, dock)
	UI.profile = profSec
	local avatar = new("ImageLabel", {
		BackgroundColor3 = Theme.card, BorderSizePixel = 0, Image = "",
		Position = UDim2.fromOffset(12, 9), Size = UDim2.fromOffset(44, 44),
	}, profSec)
	corner(avatar, 22)
	local avStroke = stroke(avatar, Theme.accent, 2)
	onAccent(function() avStroke.Color = Theme.accent end)
	new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.bold, TextSize = 15, TextColor3 = Theme.text, Text = lp.DisplayName,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(66, 12), Size = UDim2.fromOffset(150, 18),
	}, profSec)
	new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.reg, TextSize = 12, TextColor3 = Theme.sub, Text = "@" .. lp.Name,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(66, 31), Size = UDim2.fromOffset(150, 16),
	}, profSec)
	local agePill = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(62, 24),
		BackgroundColor3 = Theme.card, BorderSizePixel = 0,
	}, profSec)
	corner(agePill, 12)
	stroke(agePill, Theme.line)
	local ageLbl = new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = Fonts.med, TextSize = 11,
		TextColor3 = Theme.text, Text = "",
	}, agePill)
	onLang(function()
		ageLbl.Text = string.format(tr(L("%d ngày", "%d days")), math.floor(lp.AccountAge))
	end)
	task.spawn(function()
		for _ = 1, 5 do
			local ok, img, ready = pcall(function()
				return Players:GetUserThumbnailAsync(lp.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
			end)
			if ok and img then
				avatar.Image = img
				if ready then return end
			end
			task.wait(2)
		end
	end)

	-- phần HUD hiệu năng
	local metSec = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(DOCK_W, MET_H), Visible = false }, dock)
	local panel = metSec
	UI.overlay = metSec

	local cells = {}
	for i, d in { { "fps", "FPS" }, { "ft", "FRAME (ms)" }, { "ping", "PING (ms)" }, { "mem", "RAM (MB)" } } do
		local x = 12 + (i - 1) * 70
		new("TextLabel", {
			BackgroundTransparency = 1, Font = Fonts.med, TextSize = 11, TextColor3 = Theme.sub, Text = d[2],
			TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(x, 10), Size = UDim2.fromOffset(66, 12),
		}, panel)
		cells[d[1]] = new("TextLabel", {
			BackgroundTransparency = 1, Font = Fonts.bold, TextSize = 20, TextColor3 = Theme.text, Text = "-",
			TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(x, 23), Size = UDim2.fromOffset(66, 24),
		}, panel)
		if i > 1 then
			new("Frame", {
				Position = UDim2.fromOffset(x - 8, 14), Size = UDim2.fromOffset(1, 32),
				BackgroundColor3 = Theme.line, BorderSizePixel = 0,
			}, panel)
		end
	end

	local graph = new("Frame", {
		BackgroundColor3 = Theme.card, BorderSizePixel = 0, ClipsDescendants = true,
		Position = UDim2.fromOffset(12, 54), Size = UDim2.fromOffset(276, 34),
	}, panel)
	corner(graph, 6)
	stroke(graph, Theme.line)
	local bars = {}
	for i = 1, BARS do
		bars[i] = new("Frame", {
			AnchorPoint = Vector2.new(0, 1), Position = UDim2.new((i - 1) / BARS, 0, 1, 0),
			Size = UDim2.new(1 / BARS, -1, 0.06, 0), BackgroundColor3 = Theme.accent, BorderSizePixel = 0,
		}, graph)
	end
	-- vạch 16.7 ms (60 FPS) nằm giữa biểu đồ; đỉnh biểu đồ = 33.3 ms (30 FPS)
	new("Frame", {
		Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(1, 0, 0, 1), ZIndex = 2, BorderSizePixel = 0,
		BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.75,
	}, graph)
	UI.overlayDelta = new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.med, TextSize = 12, TextColor3 = Theme.sub, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(12, 92), Size = UDim2.fromOffset(276, 14),
	}, panel)

	-- dock tự co giãn theo phần nào đang hiện
	local function relayout()
		local pv, mv = profSec.Visible, metSec.Visible
		metSec.Position = UDim2.fromOffset(0, pv and PROF_H or 0)
		dockDiv.Visible = pv and mv
		dock.Size = UDim2.fromOffset(DOCK_W, (pv and PROF_H or 0) + (mv and MET_H or 0))
		dock.Visible = (pv or mv) and not UI.introActive
	end
	profSec:GetPropertyChangedSignal("Visible"):Connect(relayout)
	metSec:GetPropertyChangedSignal("Visible"):Connect(relayout)
	relayout()
	UI.relayoutDock = relayout

	local function push(t, v)
		t[#t + 1] = v
		if #t > KEEP then table.remove(t, 1) end
	end
	local function avg(t)
		local n = #t
		if n == 0 then return 0 end
		local s = 0
		for _, v in t do s += v end
		return s / n
	end
	local function ftColor(v) return v <= 18 and COL_OK or (v <= 33.4 and COL_MID or COL_BAD) end
	local function barColor(v) return v <= 25 and Theme.accent or (v <= 40 and Theme.warn or Theme.danger) end

	-- chữ + màu chênh lệch so với mốc (trung bình ~5 giây gần nhất)
	function Hud.deltaInfo()
		local b = Hud.baseline
		if not b then
			return tr(L("Chưa có mốc — đặt ở tab Thống kê", "No baseline — set one in the Stats tab")), Theme.sub
		end
		local dF, dT, dM = avg(hist.fps) - b.fps, avg(hist.ft) - b.ft, avg(hist.mem) - b.mem
		local txt = string.format("%s: %+d FPS · %+.1f ms · %+d MB",
			tr(L("So với mốc", "vs baseline")), math.round(dF), dT, math.round(dM))
		return txt, (dF >= 1 and COL_OK) or (dF <= -1 and COL_BAD) or Theme.sub
	end

	function Hud.setBaseline()
		if #hist.fps < 8 then
			notify("Glory Hub", L("Đang thu thập số liệu, thử lại sau vài giây", "Still collecting data, try again in a few seconds"), "warn")
			return
		end
		Hud.baseline = { fps = avg(hist.fps), ft = avg(hist.ft), mem = avg(hist.mem) }
		notify("Glory Hub", tr(L("Đã đặt mốc: ", "Baseline set: "))
			.. string.format("%d FPS · %.1f ms", math.round(Hud.baseline.fps), Hud.baseline.ft))
	end

	function Hud.clearBaseline()
		Hud.baseline = nil
		notify("Glory Hub", L("Đã xoá mốc", "Baseline cleared"))
	end

	function Hud.frame(dt)
		ftBuf[ftIdx] = dt * 1000
		ftIdx = ftIdx % BARS + 1
		hAcc += dt; hFrames += 1; hDtSum += dt

		gAcc += dt
		if gAcc >= 0.1 then
			gAcc = 0
			if panel.Visible then
				for i = 1, BARS do
					local v = ftBuf[(ftIdx + i - 2) % BARS + 1]
					bars[i].Size = UDim2.new(1 / BARS, -1, math.clamp(v / 33.3, 0.06, 1), 0)
					bars[i].BackgroundColor3 = barColor(v)
				end
			end
		end

		if hAcc < TICK then return end
		local fpsNow, ftNow = hFrames / hAcc, hDtSum / hFrames * 1000
		hAcc, hFrames, hDtSum = 0, 0, 0
		hTicks += 1
		if hTicks % 4 == 1 then -- ping và RAM đọc mỗi ~1 giây
			pcall(function() hPing = math.floor(Stats.Network.ServerStatsItem["Data Ping"]:GetValue()) end)
			pcall(function() hMem = math.floor(Stats:GetTotalMemoryUsageMb()) end)
		end
		push(hist.fps, fpsNow); push(hist.ft, ftNow); push(hist.mem, hMem)

		local txt, col = Hud.deltaInfo()
		if panel.Visible then
			cells.fps.Text = tostring(math.round(fpsNow))
			cells.fps.TextColor3 = fpsNow >= 55 and COL_OK or (fpsNow >= 30 and COL_MID or COL_BAD)
			cells.ft.Text = string.format("%.1f", ftNow)
			cells.ft.TextColor3 = ftColor(ftNow)
			cells.ping.Text = tostring(hPing)
			cells.mem.Text = tostring(hMem)
			UI.overlayDelta.Text, UI.overlayDelta.TextColor3 = txt, col
		end
		if UI.statsDelta then
			UI.statsDelta.Text, UI.statsDelta.TextColor3 = txt, col
		end
	end

	local function setOpen(v)
		Root.Visible = v
		Launcher.Visible = not v
		if v then
			ScaleObj.Scale = baseScale * 0.94
			tween(ScaleObj, 0.26, { Scale = baseScale }, Enum.EasingStyle.Back)
		end
	end
	UI.setOpen = setOpen
	UI.launcher = Launcher
	UI.closeBtn.Activated:Connect(function() setOpen(false) end)
	draggable(Launcher, Launcher, function() setOpen(true) end)
	UserInputService.InputBegan:Connect(function(i, gp)
		if gp or UI.introActive then return end
		if i.KeyCode == Enum.KeyCode.RightShift then
			setOpen(not Root.Visible)
		elseif i.KeyCode == HUD_KEY and Controls.fpsOverlay then
			Controls.fpsOverlay.set(not Controls.fpsOverlay.get())
		end
	end)
end

--=====================================================================
--  5. NỘI DUNG CÁC TAB
--=====================================================================
local Intro = { running = false }
local NoPreset = { auto = true, rainbow = true, lockTime = true, fovOn = true, fpsOverlay = true, autoSave = true, safeMode = true, gameAuto = true, selfHighlight = true, profileCard = true, introOn = true }

-- Các mục bị khoá khi bật Chế độ an toàn: chỉ những gì CHỈNH SỬA vật thể / nhân vật của game.
-- Ánh sáng, hậu kỳ, bầu trời, mức đồ họa Roblox và FOV không đụng tới vật thể của game nên vẫn dùng được.
LockedKeys = {
	materials = true, shadows = true, fidelity = true, textures = true, particles = true,
	lights = true, billboards = true, accessories = true, particlesLite = true, vfxMisc = true,
	animThrottle = true, nameDist = true, auto = true,
	chunkCull = true, entityCull = true, frustum = true, adaptive = true,
	humanoidTrim = true, physicsThrottle = true, meshLod = true,
}

applySafeMode = function(on)
	Config.safeMode = on
	for key in LockedKeys do
		local c = Controls[key]
		if c then
			if c.get and c.get() then c.set(false) end
			if c.setLocked then c.setLocked(on) end
		end
	end
	if on then
		notify("Glory Hub", L("Đã bật Chế độ an toàn", "Safe mode is on"))
	end
end

local Presets = {
	potato = { quality = 1, dist = 350, on = { "materials", "shadows", "fidelity", "textures", "particles", "postfx",
		"globalShadows", "envReflect", "water", "noClouds", "flatAtmo", "animThrottle", "nameDist",
		"chunkCull", "entityCull", "fogHide", "humanoidTrim", "meshLod",
		"lights", "vfxMisc", "accessories", "softShadows" } },
	balanced = { quality = 5, dist = 700, on = { "fidelity", "shadows", "globalShadows", "water", "noClouds",
		"animThrottle", "nameDist", "chunkCull", "fogHide", "humanoidTrim",
		"particlesLite", "softShadows" } },
	pretty = { quality = 10, dist = 1200, on = { "fidelity", "bloom", "color", "sunrays" } },
	-- Potato: cực đoan hơn "Siêu nhẹ", dành cho máy rất yếu (đổi lại hình ảnh xấu và vật thể xa biến mất sớm)
	spud = { quality = 1, dist = 250, on = { "materials", "shadows", "fidelity", "textures", "particles", "postfx",
		"globalShadows", "envReflect", "water", "terrainDeco", "noClouds", "flatAtmo", "animThrottle", "nameDist",
		"chunkCull", "entityCull", "fogHide", "frustum", "adaptive", "humanoidTrim", "physicsThrottle", "meshLod", "tech",
		"lights", "billboards", "vfxMisc", "accessories", "softShadows" },
		vals = { effectDist = 80, entityDist = 150, animDist = 60, nameDistance = 20, chunkSize = 64, budget = 1500, margin = 30 } },
	restore = { quality = 0, dist = 600, on = {} },
}

-- Các thanh trượt mà profile được phép đặt lại; giá trị mặc định được ghi nhận lúc khởi động
local VAL_KEYS = { "effectDist", "entityDist", "animDist", "nameDistance", "chunkSize", "budget", "margin" }
local ValDefaults = {}
local function captureDefaults()
	for _, k in VAL_KEYS do
		local c = Controls[k]
		if c then ValDefaults[k] = c.get() end
	end
end

-- Áp dụng một profile: p = { quality, dist, on = {...}, vals = { sliderKey = value } }
local function applyProfile(p)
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
	local vals = p.vals or {}
	for _, k in VAL_KEYS do
		local c = Controls[k]
		local want = vals[k]
		if want == nil then want = ValDefaults[k] end
		if c and want ~= nil and c.get() ~= want then c.set(want) end
	end
	if vals.fpscap and setfps and Controls.fpscap then Controls.fpscap.set(vals.fpscap) end
end

local function applyPreset(name)
	applyProfile(Presets[name])
	if name == "restore" then
		osRestore(Lighting, "Brightness"); osRestore(Lighting, "ClockTime")
		Controls.brightness.set(Lighting.Brightness, true)
		for k in Touched do Touched[k] = nil end
		markDirty()
		notify("Glory Hub", L("Đã khôi phục về mặc định", "Settings restored to default"))
	end
end

-- ---------- Profile theo từng game ----------
-- Nhận diện bằng PlaceId; nếu không khớp thì so tên game (MarketplaceService) với từ khoá.
-- Profile chỉ đổi phần hiển thị trên máy bạn, không đụng tới âm thanh hay input.
local MarketplaceService = game:GetService("MarketplaceService")
local GameProfiles = {
	bloxfruits = {
		name = "Blox Fruits",
		ids = { 2753915549, 4442272183, 7449423635 }, -- Sea 1 / 2 / 3 (chưa kiểm chứng; đã có dự phòng theo tên)
		keywords = { "blox fruits" },
		note = L("Giữ hiệu ứng chiêu thức; giảm nước, mây, bóng, hậu kỳ và vật thể ở xa",
			"Keeps skill effects; trims water, clouds, shadows, post-FX and distant objects"),
		profile = {
			quality = 4, dist = 800,
			on = { "shadows", "fidelity", "postfx", "globalShadows", "envReflect", "water", "terrainDeco",
				"noClouds", "flatAtmo", "animThrottle", "nameDist", "chunkCull", "entityCull", "fogHide",
				"particlesLite", "softShadows", "accessories" },
			vals = { effectDist = 140, entityDist = 400, animDist = 160, nameDistance = 50, budget = 1000 },
		},
	},
	tsb = {
		name = "The Strongest Battlegrounds",
		ids = { 10449761463 },
		keywords = { "strongest battlegrounds" },
		note = L("Giảm tải GPU để frame time thấp; giữ nhân vật, hiệu ứng chiêu và nhịp đánh, FPS cap 240",
			"Cuts GPU load for low frame time; keeps characters, move effects and combat rhythm, FPS cap 240"),
		profile = {
			quality = 3, dist = 600,
			on = { "shadows", "fidelity", "postfx", "globalShadows", "envReflect", "water", "terrainDeco", "noClouds", "flatAtmo", "softShadows" },
			vals = { fpscap = 240 },
		},
	},
	jjs = {
		name = "Jujutsu Shenanigans",
		ids = { 9391468976 },
		keywords = { "jujutsu shenanigans" },
		note = L("Giảm tải GPU để frame time thấp; giữ nhân vật, hiệu ứng chiêu và nhịp đánh, FPS cap 240",
			"Cuts GPU load for low frame time; keeps characters, move effects and combat rhythm, FPS cap 240"),
		profile = {
			quality = 3, dist = 600,
			on = { "shadows", "fidelity", "postfx", "globalShadows", "envReflect", "water", "terrainDeco", "noClouds", "flatAtmo", "softShadows" },
			vals = { fpscap = 240 },
		},
	},
	brookhaven = {
		name = "Brookhaven",
		ids = { 4924922222 },
		keywords = { "brookhaven" },
		note = L("Giảm số lượng vật thể: culling theo chunk, ẩn người chơi xa, đóng băng animation ở xa",
			"Cuts object load: chunk culling, hides distant players, freezes distant animations"),
		profile = {
			quality = 3, dist = 450,
			on = { "shadows", "fidelity", "textures", "globalShadows", "envReflect", "water", "terrainDeco", "noClouds",
				"flatAtmo", "animThrottle", "nameDist", "chunkCull", "entityCull", "fogHide", "humanoidTrim", "adaptive",
				"lights", "accessories", "softShadows", "particlesLite" },
			vals = { effectDist = 110, entityDist = 220, animDist = 100, nameDistance = 30, budget = 1200 },
		},
	},
}

local Detected -- khoá trong GameProfiles, hoặc nil nếu game chưa có profile

local function detectGame()
	local pid = game.PlaceId
	if pid == 0 then return nil end
	for key, g in GameProfiles do
		if table.find(g.ids, pid) then return key end
	end
	local ok, info = pcall(function() return MarketplaceService:GetProductInfo(pid) end)
	local nm = ok and type(info) == "table" and type(info.Name) == "string" and string.lower(info.Name)
	if nm then
		for key, g in GameProfiles do
			for _, kw in g.keywords do
				if string.find(nm, kw, 1, true) then return key end
			end
		end
	end
	return nil
end

local function loadGameProfile(key)
	local g = GameProfiles[key]
	if not g then return end
	applyProfile(g.profile)
	notify("Glory Hub", tr(L("Đã nạp profile: ", "Profile loaded: ")) .. g.name)
	if Config.safeMode then
		notify("Glory Hub", L("Chế độ an toàn đang khoá một số mục của profile", "Safe mode is locking some profile options"), "warn")
	end
end

local detecting = true
local function refreshGameInfo()
	if not (UI.gameName and UI.gameNote) then return end
	local g = Detected and GameProfiles[Detected]
	if UI.sideGame then
		UI.sideGame.Text = detecting and "..." or (g and g.name or tr(L("Chưa có profile", "No profile")))
		UI.sideGame.TextColor3 = g and Theme.text or Theme.sub
	end
	if detecting then
		UI.gameName.Text = tr(L("Đang nhận diện game...", "Detecting game..."))
		UI.gameNote.Text = ""
	elseif g then
		UI.gameName.Text = tr(L("Đang chơi: ", "Detected: ")) .. g.name
		UI.gameNote.Text = tr(g.note)
	else
		UI.gameName.Text = tr(L("Game này chưa có profile riêng", "No dedicated profile for this game"))
		UI.gameNote.Text = tr(L("Chọn profile của game tương tự bên dưới, hoặc dùng Cân bằng", "Pick a similar game's profile below, or use Balanced"))
	end
end

-- ---------- Viền sáng nhân vật của bạn ----------
-- Highlight chỉ gắn lên nhân vật của chính bạn (AlwaysOnTop nên thấy xuyên tường). Không hiển thị gì về người khác.
local SelfHl = { on = false, fill = 0.7, obj = nil }

local function selfHlPaint()
	local h = SelfHl.obj
	if h then
		h.FillColor = Theme.accent
		h.OutlineColor = Theme.accent
		h.FillTransparency = SelfHl.fill
	end
end

local function selfHlSync()
	local ch = lp.Character
	local h = SelfHl.obj
	if not SelfHl.on or not ch then
		if h then h:Destroy() end
		SelfHl.obj = nil
		return
	end
	if not h or h.Parent ~= ch then
		if h then h:Destroy() end
		h = Instance.new("Highlight")
		h.Name = "HubFX_Self"
		h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		h.OutlineTransparency = 0
		h.Parent = ch
		SelfHl.obj = h
	end
	selfHlPaint()
end

lp.CharacterAdded:Connect(function()
	if SelfHl.on then task.defer(selfHlSync) end
end)
onAccent(selfHlPaint)

-- ---------- Hiệu năng ----------
do
	local p = Pages.perf
	local c = section(p, L("An toàn", "Safety"))
	local st = c:FindFirstChildOfClass("UIStroke")
	if st then st.Color = Color3.fromRGB(112, 80, 44) end
	toggle(c, "safeMode", L("Chế độ an toàn", "Safe mode"),
		L("Khoá các tối ưu chỉnh sửa vật thể và nhân vật của game", "Locks optimizations that edit the game's objects and characters"),
		function(v) applySafeMode(v) end)

	c = section(p, L("Profile theo game", "Game profile"))
	local gi = addRow(c, 58)
	UI.gameName = label(gi, {
		Text = "", Font = Fonts.med, TextSize = 15, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -32, 0, 20),
	})
	UI.gameNote = label(gi, {
		Text = "", TextSize = 13, TextColor3 = Theme.sub, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(16, 31), Size = UDim2.new(1, -32, 0, 18),
	})
	onLang(refreshGameInfo)
	toggle(c, "gameAuto", L("Tự nhận diện và nạp profile", "Auto-detect and load profile"),
		L("Chỉ ở lần đầu vào mỗi game; các lần sau giữ chỉnh sửa của bạn", "First visit to each game only; later visits keep your tweaks"),
		function(v) Config.gameAuto = v end)
	Controls.gameAuto.set(true, true)
	buttons(c, {
		{ text = L("Game này", "This game"), kind = "primary", cb = function()
			if Detected then
				loadGameProfile(Detected)
			else
				notify("Glory Hub", L("Game này chưa có profile riêng", "No dedicated profile for this game"), "warn")
			end
		end },
		{ text = "Blox Fruits", cb = function() loadGameProfile("bloxfruits") end },
		{ text = "TSB", cb = function() loadGameProfile("tsb") end },
	})
	buttons(c, {
		{ text = "Jujutsu Shenanigans", cb = function() loadGameProfile("jjs") end },
		{ text = "Brookhaven", cb = function() loadGameProfile("brookhaven") end },
	})

	c = section(p, L("Cấu hình nhanh", "Quick presets"))
	buttons(c, {
		{ text = L("Siêu nhẹ", "Lightest"), cb = function() applyPreset("potato") end },
		{ text = L("Cân bằng", "Balanced"), cb = function() applyPreset("balanced") end, kind = "primary" },
		{ text = "Potato", cb = function() applyPreset("spud") end, kind = "danger" },
		{ text = L("Đẹp", "Visual"), cb = function() applyPreset("pretty") end },
		{ text = L("Mặc định", "Reset"), cb = function() applyPreset("restore") end },
	})

	c = section(p, L("Render", "Rendering"))
	local cats = {
		{ "materials", L("Vật liệu đơn giản", "Simple materials"),
			L("Chuyển sang SmoothPlastic, giữ Neon và Glass", "Switches to SmoothPlastic, keeps Neon and Glass") },
		{ "shadows", L("Tắt bóng vật thể", "Disable object shadows"),
			L("Tắt CastShadow và bóng của đèn", "Turns off CastShadow and light shadows") },
		{ "fidelity", L("Mesh chi tiết thấp", "Low mesh detail"),
			L("RenderFidelity ở mức Performance", "RenderFidelity set to Performance") },
		{ "textures", L("Ẩn Decal và Texture", "Hide decals and textures"),
			L("Giảm tải VRAM, không đụng tới nhân vật", "Lowers VRAM use, characters unaffected") },
		{ "particles", L("Tắt hạt và hiệu ứng", "Disable particles and effects"),
			L("Lửa, khói, trail, beam, sparkles", "Fire, smoke, trails, beams, sparkles") },
		{ "particlesLite", L("Giảm 70% lượng hạt", "Cut particle count by 70%"),
			L("Giữ hiệu ứng chiêu nhưng bớt dày đặc", "Keeps effects visible but far less dense") },
		{ "vfxMisc", L("Tắt nổ, khiên và viền sáng", "Disable explosions, shields, highlights"),
			L("Explosion, ForceField, Highlight", "Explosion, ForceField, Highlight") },
		{ "lights", L("Tắt đèn", "Disable lights"),
			L("Tắt PointLight, SpotLight, SurfaceLight; map tối hơn", "Turns off point, spot and surface lights; maps get darker") },
		{ "billboards", L("Ẩn BillboardGui", "Hide BillboardGui"),
			L("Ẩn bảng tên, thanh máu, biểu tượng nổi của game", "Hides name tags, health bars and floating icons") },
		{ "accessories", L("Ẩn phụ kiện người khác", "Hide others' accessories"),
			L("Mũ, tóc, cánh của người chơi khác; của bạn giữ nguyên", "Hats, hair, wings of other players; yours stay visible") },
		{ "postfx", L("Tắt hậu kỳ", "Disable post-processing"),
			L("Bloom, Blur, DOF, SunRays, ColorCorrection", "Bloom, blur, depth of field, sun rays, color correction") },
	}
	for _, t in cats do
		toggle(c, t[1], t[2], t[3], function(v) setCategory(t[1], v) end)
	end

	c = section(p, L("Tốc độ khung hình", "Frame rate"))
	slider(c, "quality", L("Mức đồ họa Roblox", "Roblox graphics level"), 0, 10, 1, 0,
		function(v) return v == 0 and tr(L("Tự động", "Auto")) or tostring(v) end,
		function(v) setQuality(v) end)
	slider(c, "fpscap", L("Giới hạn FPS (cần executor)", "FPS cap (needs executor)"), 30, 360, 10, 60, "%d FPS",
		function(v)
			if setfps then
				setfps(v)
			else
				notify("Glory Hub", L("Môi trường này không hỗ trợ đổi giới hạn FPS", "This environment can't change the FPS cap"), "warn")
			end
		end)
	toggle(c, "auto", L("Tự động tối ưu", "Auto optimize"),
		L("Bật dần các tối ưu khi FPS xuống thấp", "Gradually enables optimizations when FPS drops"),
		function(v) Config.auto = v end)
	slider(c, "autoTarget", L("FPS mục tiêu", "Target FPS"), 20, 120, 5, 40, "%d FPS", function(v) Config.autoTarget = v end)
end

-- ---------- Đồ họa ----------
do
	local p = Pages.gfx
	local c = section(p, L("Ánh sáng và môi trường", "Lighting and environment"))
	toggle(c, "globalShadows", L("Tắt bóng toàn cục", "Disable global shadows"),
		L("Tắt toàn bộ bóng đổ động", "Turns off all dynamic shadows"),
		function(v) osToggle(v, Lighting, "GlobalShadows", false) end)
	toggle(c, "softShadows", L("Bóng cứng", "Hard shadows"),
		L("Bỏ làm mịn viền bóng (ShadowSoftness = 0)", "Removes shadow edge smoothing (ShadowSoftness = 0)"),
		function(v) osToggle(v, Lighting, "ShadowSoftness", 0) end)
	toggle(c, "envReflect", L("Giảm phản chiếu môi trường", "Reduce environment reflections"),
		L("Đưa phản chiếu và khuếch tán môi trường về 0", "Sets environment specular and diffuse scale to 0"),
		function(v)
			osToggle(v, Lighting, "EnvironmentSpecularScale", 0)
			osToggle(v, Lighting, "EnvironmentDiffuseScale", 0)
		end)
	toggle(c, "water", L("Nước phẳng", "Flat water"),
		L("Bỏ sóng và phản chiếu của nước", "Removes wave motion and reflections"), setWater)
	toggle(c, "terrainDeco", L("Tắt cỏ Terrain", "Disable terrain grass"),
		L("Ẩn cỏ và chi tiết trang trí của Terrain", "Hides terrain grass and decoration"),
		function(v) if Terrain then osToggle(v, Terrain, "Decoration", false) end end)
	if sethidden then
		toggle(c, "tech", L("Ánh sáng Compatibility", "Compatibility lighting"),
			L("Nhẹ nhất cho máy yếu, cần executor", "Lightest option for weak hardware, needs executor"),
			function(v)
				pcall(function()
					sethidden(Lighting, "Technology", v and Enum.Technology.Compatibility or Enum.Technology.ShadowMap)
				end)
			end)
	end
	slider(c, "brightness", L("Độ sáng", "Brightness"), 0, 5, 0.1, Lighting.Brightness, "%.1f",
		function(v) osSet(Lighting, "Brightness", v) end)

	c = section(p, L("Hiệu ứng thẩm mỹ", "Visual effects"))
	toggle(c, "bloom", L("Bloom nhẹ", "Soft bloom"),
		L("Ánh sáng mềm, rất nhẹ cho GPU", "Soft glow, very light on the GPU"),
		function(v)
			Config.bloom = v
			fx("Bloom", "BloomEffect", { Intensity = 0.35, Size = 22, Threshold = 0.95 }, v)
		end)
	toggle(c, "color", L("Chỉnh màu", "Color grading"),
		L("Tăng nhẹ độ bão hoà và tương phản", "Slightly raises saturation and contrast"),
		function(v) Config.color = v; updateColorFx() end)
	slider(c, "sat", L("Độ bão hoà", "Saturation"), -0.5, 0.6, 0.05, Config.saturation, "%.2f",
		function(v) Config.saturation = v; updateColorFx() end)
	toggle(c, "sunrays", L("Tia nắng", "Sun rays"),
		L("Tia sáng rất nhẹ quanh mặt trời", "A very light sun-ray effect"),
		function(v)
			Config.sunrays = v
			fx("Sun", "SunRaysEffect", { Intensity = 0.08, Spread = 0.6 }, v)
		end)
	toggle(c, "dof", L("Làm mờ phông xa", "Distance blur"),
		L("Làm mờ nhẹ ở khoảng xa", "A subtle blur at long distance"),
		function(v)
			Config.dof = v
			fx("DOF", "DepthOfFieldEffect", { FarIntensity = 0.12, NearIntensity = 0, FocusDistance = 80, InFocusRadius = 70 }, v)
		end)

	c = section(p, L("Nhân vật của bạn", "Your character"), L("Chỉ nhân vật của bạn", "Your character only"))
	toggle(c, "selfHighlight", L("Viền sáng xuyên tường", "See-through-walls outline"),
		L("Thấy mình giữa đám đông, kể cả khi bị che; theo màu chủ đạo", "Spot yourself in a crowd, even behind walls; follows the accent color"),
		function(v) SelfHl.on = v; selfHlSync() end)
	slider(c, "selfFill", L("Độ trong của màu nền", "Fill transparency"), 0, 1, 0.05, SelfHl.fill, "%.2f",
		function(v) SelfHl.fill = v; selfHlSync() end)
end

-- ---------- Bầu trời ----------
do
	local p = Pages.sky
	local c = section(p, L("Bầu trời", "Sky"))
	toggle(c, "noClouds", L("Tắt mây", "Disable clouds"),
		L("Giảm tải khi vẽ bầu trời", "Lowers sky rendering cost"), setNoClouds)
	toggle(c, "flatAtmo", L("Giảm Atmosphere", "Reduce atmosphere"),
		L("Bớt sương, haze và glare", "Less fog, haze and glare"), setFlatAtmo)
	slider(c, "stars", L("Số lượng sao", "Star count"), 0, 5000, 250, 3000, "%d", function(v)
		local s = Lighting:FindFirstChildOfClass("Sky")
		if s then osSet(s, "StarCount", v) end
	end)
	toggle(c, "noCelestial", L("Ẩn mặt trời và mặt trăng", "Hide sun and moon"),
		L("Không vẽ mặt trời và mặt trăng", "Stops drawing the sun and moon"),
		function(v)
			local s = Lighting:FindFirstChildOfClass("Sky")
			if s then osToggle(v, s, "CelestialBodiesShown", false) end
		end)

	c = section(p, L("Thời gian trong ngày", "Time of day"), L("Chỉ ảnh hưởng màn hình của bạn", "Only affects your view"))
	toggle(c, "lockTime", L("Khoá giờ", "Lock time"),
		L("Giữ bầu trời ở giờ bạn chọn", "Keeps the sky at the hour you choose"),
		function(v)
			Config.lockTime = v
			if not v then osRestore(Lighting, "ClockTime") end
		end)
	slider(c, "time", L("Giờ", "Hour"), 0, 24, 0.5, Config.time, "%.1f h", function(v) Config.time = v end)
end

-- ---------- Chuyển động ----------
do
	local p = Pages.motion
	local c = section(p, L("Animation", "Animation"))
	toggle(c, "animThrottle", L("Đóng băng animation ở xa", "Freeze distant animations"),
		L("Người chơi ở xa không tốn CPU cho animation", "Far players stop costing animation CPU time"),
		function(v)
			Config.animThrottle = v
			if not v then unfreezeAll() end
		end)
	slider(c, "animDist", L("Khoảng cách đóng băng", "Freeze distance"), 40, 400, 10, Config.animDist, "%d studs",
		function(v) Config.animDist = v end)
	toggle(c, "nameDist", L("Rút gọn bảng tên", "Shorten name tags"),
		L("Chỉ hiện tên và thanh máu khi ở gần", "Names and health bars only show when close"),
		function(v) Config.nameDist = v end)
	slider(c, "nameDistance", L("Tầm hiện tên", "Name tag range"), 10, 100, 5, Config.nameDistance, "%d studs",
		function(v) Config.nameDistance = v end)

	c = section(p, L("Camera", "Camera"))
	toggle(c, "fovOn", L("Tuỳ chỉnh FOV", "Custom FOV"),
		L("Giữ góc nhìn bạn chọn (60–100)", "Keeps the field of view you choose (60–100)"),
		function(v)
			local cam = Workspace.CurrentCamera
			if v and cam then Config.fovOrig = cam.FieldOfView end
			Config.fovOn = v
			if not v and cam then cam.FieldOfView = Config.fovOrig end
		end)
	slider(c, "fov", "FOV", 60, 100, 1, Config.fov, "%d°", function(v) Config.fov = v end)
end

-- ---------- Engine ----------
do
	local p = Pages.engine
	local c = section(p, L("Culling theo chunk", "Chunk culling"))
	toggle(c, "chunkCull", L("Culling theo chunk", "Chunk culling"),
		L("Ẩn chunk ở xa, tắt bóng, đèn và hạt ở tầm giữa", "Hides far chunks; mid range loses shadows, lights, particles"),
		setChunkCull)
	slider(c, "renderDist", L("Tầm render", "Render distance"), 150, 2000, 25, Engine.renderDist, "%d studs",
		function(v) Engine.renderDist = v; updateFog() end)
	slider(c, "effectDist", L("Tầm bóng và hiệu ứng", "Shadow and effect range"), 40, 600, 10, Engine.effectDist, "%d studs",
		function(v) Engine.effectDist = v end)
	slider(c, "chunkSize", L("Kích thước chunk", "Chunk size"), 48, 256, 16, Engine.chunkSize, "%d studs",
		function(v) Engine.chunkSize = v; restartCullDebounced() end)
	slider(c, "budget", L("Ngân sách mỗi frame", "Per-frame budget"), 100, 3000, 100, Engine.budget, "%d",
		function(v) Engine.budget = v end)
	toggle(c, "fogHide", L("Sương che pop-in", "Fog to hide pop-in"),
		L("Fog khớp tầm render để che chỗ vật thể biến mất", "Matches fog to render distance to hide pop-in"),
		function(v) Engine.fogHide = v; updateFog() end)
	toggle(c, "frustum", L("Frustum culling (thử nghiệm)", "Frustum culling (experimental)"),
		L("Ẩn chunk ngoài tầm nhìn, có thể mất bóng từ phía sau", "Hides chunks outside the view; rear shadows may vanish"),
		function(v) Engine.frustum = v end)
	slider(c, "margin", L("Biên frustum", "Frustum margin"), 15, 70, 5, Engine.margin, "%d°", function(v) Engine.margin = v end)
	toggle(c, "adaptive", L("Tầm render thích ứng", "Adaptive render distance"),
		L("Tự co giãn tầm render theo FPS mục tiêu", "Scales render distance to match your target FPS"),
		function(v) Engine.adaptive = v end)

	c = section(p, L("Nhân vật", "Characters"))
	toggle(c, "entityCull", L("Ẩn nhân vật ở xa", "Hide distant characters"),
		L("Chỉ ẩn trên màn hình của bạn, không ảnh hưởng gameplay", "Hidden on your screen only; gameplay is unaffected"),
		setEntityCull)
	slider(c, "entityDist", L("Tầm hiện nhân vật", "Character range"), 80, 1000, 20, Engine.entityDist, "%d studs",
		function(v) Engine.entityDist = v end)

	c = section(p, L("Giảm tải logic", "Logic load"))
	toggle(c, "humanoidTrim", L("Rút gọn state Humanoid", "Trim Humanoid states"),
		L("Tắt Climbing, Swimming, Ragdoll của người khác (cục bộ)", "Disables Climbing, Swimming, Ragdoll for others locally"),
		function(v) Engine.humanoidTrim = v; trimAll(v) end)
	toggle(c, "physicsThrottle", L("Giảm tần suất physics", "Throttle physics"),
		L("Bỏ bớt bước physics ở xa, nếu được phép", "Skips some distant physics steps, if allowed"),
		setPhysicsThrottle)
	toggle(c, "meshLod", L("Mesh LOD thấp", "Low mesh LOD"),
		L("MeshPartDetailLevel thấp nhất, nếu được phép", "Lowest MeshPartDetailLevel, if allowed"), setMeshLod)
end

-- ---------- Giao diện ----------
do
	local p = Pages.ui
	local c = section(p, L("Ngôn ngữ", "Language"))
	local f = addRow(c, 54)
	label(f, { Text = L("Ngôn ngữ hiển thị", "Display language"), Font = Fonts.med, TextSize = 15, Position = UDim2.fromOffset(16, 0), Size = UDim2.new(0.5, 0, 1, 0) })
	segmented(f, {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(200, 30),
	}, { { id = "vi", text = "Tiếng Việt" }, { id = "en", text = "English" } }, function() return Lang end, function(id) setLang(id) end)

	c = section(p, L("Giao diện", "Appearance"))
	swatches(c, L("Màu chủ đạo", "Accent color"), {
		Color3.fromRGB(244, 197, 66), Color3.fromRGB(96, 165, 250), Color3.fromRGB(74, 222, 160),
		Color3.fromRGB(251, 113, 133), Color3.fromRGB(167, 139, 250), Color3.fromRGB(251, 146, 60),
	})
	toggle(c, "rainbow", L("Màu cầu vồng", "Rainbow accent"),
		L("Màu chủ đạo đổi liên tục", "Accent color cycles continuously"),
		function(v)
			Config.rainbow = v
			if not v then setAccent(Theme.userAccent or Theme.default) end
		end)
	slider(c, "uiAlpha", L("Độ trong suốt cửa sổ", "Window transparency"), 0, 0.5, 0.05, Config.uiAlpha, "%.2f", function(v)
		Config.uiAlpha = v
		UI.main.BackgroundTransparency = v
		UI.side.BackgroundTransparency = v
		for _, card in UI.cards do card.BackgroundTransparency = v end
	end)
	toggle(c, "fpsOverlay", L("Bảng thông số", "Stats overlay"),
		L("FPS, frame time, ping, RAM và biểu đồ · phím F3", "FPS, frame time, ping, RAM and graph · F3 key"),
		function(v) UI.overlay.Visible = v end)
	toggle(c, "profileCard", L("Thẻ hồ sơ nhân vật", "Character profile card"),
		L("Ảnh đại diện, tên và tuổi tài khoản ở góc phải dưới", "Avatar, name and account age in the bottom-right corner"),
		function(v) Config.profileCard = v; UI.profile.Visible = v end)
	Controls.profileCard.set(Config.profileCard, true)

	c = section(p, L("Intro", "Intro"), L("Áp dụng ở lần chạy sau", "Applies next launch"))
	toggle(c, "introOn", L("Phát intro khi khởi động", "Play intro on startup"),
		L("Chạm hoặc nhấp để bỏ qua khi đang phát", "Tap or click to skip while it plays"),
		function(v) Config.introOn = v end)
	Controls.introOn.set(Config.introOn, true)
	local mf = addRow(c, 54)
	label(mf, { Text = L("Phiên bản intro", "Intro version"), Font = Fonts.med, TextSize = 15, Position = UDim2.fromOffset(16, 0), Size = UDim2.new(0.5, 0, 1, 0) })
	segmented(mf, {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(200, 30),
	}, { { id = "classic", text = "Classic" }, { id = "master", text = "Master" } },
		function() return Config.introMode end,
		function(id)
			Config.introMode = id
			setLang(Lang, true) -- làm mới trạng thái nút chọn
			markDirty()
		end)
	buttons(c, {
		{ text = L("Xem thử Classic", "Preview Classic"), cb = function() task.spawn(Intro.play, "classic") end },
		{ text = L("Xem thử Master", "Preview Master"), cb = function() task.spawn(Intro.play, "master") end, kind = "primary" },
	})

	c = section(p, L("Cấu hình", "Configuration"))
	toggle(c, "autoSave", L("Tự động lưu", "Auto save"),
		SaveSystem.canSave and L("Lưu sau mỗi thay đổi", "Saves after every change")
			or L("Cần executor hỗ trợ writefile và readfile", "Needs an executor with writefile and readfile"),
		function(v)
			SaveSystem.autoSave = v
			if v then SaveSystem.save(true) end
		end)
	Controls.autoSave.set(true, true)
	buttons(c, {
		{ text = L("Lưu", "Save"), cb = function() SaveSystem.save(false) end, kind = "primary" },
		{ text = L("Tải", "Load"), cb = function() SaveSystem.load(false) end },
		{ text = L("Xoá", "Delete"), cb = function() SaveSystem.delete() end, kind = "danger" },
	})
end

-- ---------- Thống kê ----------
do
	local p = Pages.info
	local grid = new("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = nextOrder(p),
	}, p)
	new("UIGridLayout", {
		CellSize = UDim2.new(1 / 3, -6, 0, 68), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder,
	}, grid)
	UI.tiles = {}
	local defs = {
		{ "fps", L("FPS hiện tại", "Current FPS") }, { "min", L("Thấp nhất", "Lowest") }, { "max", L("Cao nhất", "Highest") },
		{ "ping", "Ping" }, { "mem", L("Bộ nhớ", "Memory") }, { "opt", L("Đã tối ưu", "Optimized") },
	}
	for idx, t in defs do
		local tile = new("Frame", { BackgroundColor3 = Theme.card, BorderSizePixel = 0, LayoutOrder = idx }, grid)
		corner(tile, 10)
		stroke(tile, Theme.line)
		label(tile, { Text = t[2], TextSize = 12, TextColor3 = Theme.sub, Position = UDim2.fromOffset(14, 11), Size = UDim2.new(1, -28, 0, 14) })
		UI.tiles[t[1]] = new("TextLabel", {
			BackgroundTransparency = 1, Font = Fonts.bold, TextSize = 24, TextColor3 = Theme.text, Text = "-",
			TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(14, 30), Size = UDim2.new(1, -28, 0, 30),
		}, tile)
	end

	local c = section(p, L("Engine", "Engine"))
	local r = addRow(c, 62)
	UI.engineStats = new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.reg, TextSize = 14, TextColor3 = Theme.text, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
		Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -32, 1, 0),
	}, r)
	buttons(c, { { text = L("Đặt lại thấp nhất / cao nhất", "Reset lowest / highest"), cb = function() fpsMin, fpsMax = math.huge, 0 end } })

	c = section(p, L("Đo hiệu quả tối ưu", "Measure optimization impact"))
	r = addRow(c, 66)
	UI.statsDelta = new("TextLabel", {
		BackgroundTransparency = 1, Font = Fonts.med, TextSize = 15, TextColor3 = Theme.sub, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(16, 9), Size = UDim2.new(1, -32, 0, 20),
	}, r)
	label(r, {
		Text = L("1) Đặt mốc khi chưa tối ưu  2) Bật tối ưu  3) Đợi khoảng 5 giây rồi đọc chênh lệch",
			"1) Set a baseline before optimizing  2) Enable optimizations  3) Wait about 5 seconds, then read the difference"),
		TextSize = 12, TextColor3 = Theme.sub, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(16, 33), Size = UDim2.new(1, -32, 0, 30),
	})
	buttons(c, {
		{ text = L("Đặt mốc", "Set baseline"), cb = function() UI.hud.setBaseline() end, kind = "primary" },
		{ text = L("Xoá mốc", "Clear baseline"), cb = function() UI.hud.clearBaseline() end },
	})

	c = section(p, L("Giới thiệu", "About"))
	r = addRow(c, 82)
	label(r, {
		Text = L(
			"Glory Hub chỉ thay đổi những gì được vẽ trên màn hình của bạn và không can thiệp vào gameplay. Nhấn RightShift để ẩn hoặc hiện menu.",
			"Glory Hub only changes what is drawn on your screen and never touches gameplay. Press RightShift to show or hide the menu."),
		TextSize = 14, TextColor3 = Theme.sub, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Center,
		Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -32, 1, 0),
	})
end

--=====================================================================
--  6. VÒNG LẶP CHÍNH
--=====================================================================
local acc, frames, hue = 0, 0, 0

RunService.RenderStepped:Connect(function(dt)
	UI.hud.frame(dt)
	acc += dt; frames += 1
	if acc >= 0.5 then
		fps = math.floor(frames / acc + 0.5)
		frames, acc = 0, 0
		if fps < fpsMin then fpsMin = fps end
		if fps > fpsMax then fpsMax = fps end

		local ping, mem = 0, 0
		pcall(function() ping = math.floor(Stats.Network.ServerStatsItem["Data Ping"]:GetValue()) end)
		pcall(function() mem = math.floor(Stats:GetTotalMemoryUsageMb()) end)
		local col = fps >= 55 and COL_OK or (fps >= 30 and COL_MID or COL_BAD)

		UI.fpsText.Text = fps .. " FPS"
		UI.fpsDot.BackgroundColor3 = col
		local T = UI.tiles
		T.fps.Text = tostring(fps)
		T.fps.TextColor3 = col
		T.min.Text = (fpsMin == math.huge) and "-" or tostring(fpsMin)
		T.max.Text = tostring(fpsMax)
		T.ping.Text = ping .. " ms"
		T.mem.Text = mem .. " MB"
		T.opt.Text = tostring(Counter)
		UI.engineStats.Text = Engine.statsText()
	end

	local cam = Workspace.CurrentCamera
	if Config.fovOn and cam then cam.FieldOfView = Config.fov end
	if Config.lockTime then Lighting.ClockTime = Config.time end
	if Config.rainbow then
		hue = (hue + dt * 0.15) % 1
		setAccent(Color3.fromHSV(hue, 0.55, 1))
	end
end)

-- Tự động tối ưu theo FPS + tầm render thích ứng
task.spawn(function()
	local order = { "particlesLite", "particles", "vfxMisc", "shadows", "lights", "fidelity", "postfx", "textures", "accessories", "materials" }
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
					notify("Glory Hub", tr(L("FPS thấp, đã bật: ", "Low FPS, enabled: ")) .. key)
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
captureDefaults() -- ghi nhận giá trị mặc định của thanh trượt trước khi tải cấu hình
SaveSystem.load(true) -- tự tải cấu hình đã lưu (nếu có)
refreshGameInfo()
UI.introActive = Config.introOn -- ẩn dock và khoá phím tắt cho tới khi intro chạy xong
UI.relayoutDock()

-- Nhận diện game, rồi tự nạp profile ở lần vào đầu tiên (mỗi game một lần)
task.spawn(function()
	if not game:IsLoaded() then game.Loaded:Wait() end
	Detected = detectGame()
	detecting = false
	refreshGameInfo()
	if Detected and Config.gameAuto and not Config.profiled[Detected] then
		Config.profiled[Detected] = true
		task.wait(0.5)
		while UI.introActive do task.wait(0.3) end -- đợi intro xong rồi mới báo
		task.wait(0.6)
		loadGameProfile(Detected)
		markDirty()
	end
end)

--=====================================================================
--  8. INTRO (Classic / Master)
--=====================================================================
local GOLD = Color3.fromRGB(244, 197, 66)

local function tweenIO(o, t, props)
	TweenService:Create(o, TweenInfo.new(t, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut), props):Play()
end
-- ===== MASTER INTRO: kiểu edit TikTok =====

local MASTER_MUSIC = "" -- tuỳ chọn: dán "rbxassetid://ID" nhạc vào đây (nhớ chỉnh BPM bên dưới cho khớp)
local MASTER_BPM = 150  -- 1 beat = 60 / BPM giây; mọi cú cắt đều bám theo beat này

function Intro.playMaster()
	if Intro.running then return end
	Intro.running = true
	UI.introActive = true
	UI.relayoutDock()
	UI.setOpen(false)
	UI.launcher.Visible = false

	local made, skipped, alive = {}, false, true
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local BEAT = 60 / MASTER_BPM
	local GOLD = Color3.fromRGB(244, 197, 66)
	local BLACK, WHITE = Color3.fromRGB(6, 6, 10), Color3.fromRGB(250, 250, 252)
	local RED, CYAN = Color3.fromRGB(255, 40, 80), Color3.fromRGB(0, 235, 255)
	local ES = Enum.EasingStyle
	local rng = Random.new()
	local name = string.upper((lp.DisplayName ~= "" and lp.DisplayName) or lp.Name)
	local baseSize = math.clamp(math.floor(vp.Y * 0.16), 48, 150)
	local barH = math.floor(vp.Y * 0.09)

	local function mk(class, props)
		local o = new(class, props, Gui)
		made[#made + 1] = o
		return o
	end
	local function iwait(t)
		local e = 0
		while e < t and not skipped do e += task.wait(0.03) end
	end

	-- ===== nền + sân khấu (stage rung / zoom theo beat) =====
	local back = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BorderSizePixel = 0, ZIndex = 190 })
	local stage = mk("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = BLACK, BorderSizePixel = 0, ZIndex = 200, ClipsDescendants = true,
	})
	local stageScale = new("UIScale", { Scale = 1 }, stage)

	-- lớp phủ không bị rung: flash, thanh đen điện ảnh, nút bỏ qua
	local flashF = mk("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 300,
	})
	local barT = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 250 })
	local barB = mk("Frame", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 0),
		BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 250,
	})
	local skipBtn = mk("TextButton", {
		Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 400, AutoButtonColor = false,
	})
	skipBtn.Activated:Connect(function() skipped = true end)
	local hint = mk("TextLabel", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -barH - 8),
		Size = UDim2.fromOffset(300, 18), Font = Fonts.reg, TextSize = 13, TextColor3 = Color3.fromRGB(150, 150, 165),
		TextTransparency = 1, ZIndex = 260, Text = tr(L("Chạm hoặc nhấp để bỏ qua", "Tap or click to skip")),
	})
	task.delay(1.2, function() if hint.Parent then tween(hint, 0.5, { TextTransparency = 0.3 }) end end)

	-- ===== nhạc (nếu có) =====
	local music
	if MASTER_MUSIC ~= "" then
		pcall(function()
			music = Instance.new("Sound")
			music.SoundId = MASTER_MUSIC
			music.Volume = 1
			music.Parent = game:GetService("SoundService")
			music:Play()
		end)
	end

	-- ===== công cụ hiệu ứng =====
	local shakeAmp = 0
	local shakeConn = RunService.Heartbeat:Connect(function()
		if shakeAmp > 0.5 and stage.Parent then
			stage.Position = UDim2.new(0.5, rng:NextNumber(-1, 1) * shakeAmp, 0.5, rng:NextNumber(-1, 1) * shakeAmp)
			shakeAmp *= 0.86
		elseif stage.Parent then
			stage.Position = UDim2.fromScale(0.5, 0.5)
		end
	end)

	local function flash(col, a, dur)
		flashF.BackgroundColor3 = col or WHITE
		flashF.BackgroundTransparency = a or 0.3
		tween(flashF, dur or 0.25, { BackgroundTransparency = 1 }, ES.Quad)
	end
	local function pulse(a)
		stageScale.Scale = 1 + a
		tween(stageScale, BEAT * 0.9, { Scale = 1 }, ES.Quart)
	end
	local function hit(shk, pul, col, a)
		shakeAmp = shk
		pulse(pul)
		if col then flash(col, a or 0.7, 0.2) end
	end
	local function cut(bg) stage.BackgroundColor3 = bg end

	local function speedLines(n, col)
		for _ = 1, n do
			local y = rng:NextNumber()
			local f = new("Frame", {
				BackgroundColor3 = col or WHITE, BackgroundTransparency = rng:NextNumber(0.3, 0.7), BorderSizePixel = 0,
				Size = UDim2.fromOffset(rng:NextInteger(math.floor(vp.X * 0.2), math.floor(vp.X * 0.5)), rng:NextInteger(1, 3)),
				Position = UDim2.new(-0.4, 0, y, 0), ZIndex = 5,
			}, stage)
			local d = rng:NextNumber(0.18, 0.35)
			tween(f, d, { Position = UDim2.new(1.2, 0, y, 0) }, ES.Linear)
			task.delay(d + 0.05, function() f:Destroy() end)
		end
	end

	local function ring(col, delayT)
		task.delay(delayT or 0, function()
			if skipped or not alive or not stage.Parent then return end
			local r = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(40, 40),
				BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 4,
			}, stage)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, r)
			local st = new("UIStroke", { Color = col, Thickness = 4, Transparency = 0 }, r)
			local R = math.floor(math.max(vp.X, vp.Y) * 1.1)
			tween(r, 0.7, { Size = UDim2.fromOffset(R, R) }, ES.Quint)
			tween(st, 0.7, { Transparency = 1 }, ES.Quad)
			task.delay(0.8, function() r:Destroy() end)
		end)
	end

	local function sparks(n)
		for _ = 1, n do
			local s = rng:NextInteger(4, 9)
			local f = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(s, s),
				BackgroundColor3 = (rng:NextNumber() < 0.5) and GOLD or WHITE, BorderSizePixel = 0, ZIndex = 6,
				Rotation = rng:NextInteger(0, 90),
			}, stage)
			local ang = rng:NextNumber(0, math.pi * 2)
			local dist = rng:NextNumber(0.2, 0.75) * vp.X * 0.5
			local d = rng:NextNumber(0.5, 0.9)
			tween(f, d, {
				Position = UDim2.new(0.5, math.cos(ang) * dist, 0.5, math.sin(ang) * dist),
				Rotation = f.Rotation + rng:NextInteger(-200, 200),
				BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1),
			}, ES.Quart)
			task.delay(d + 0.05, function() f:Destroy() end)
		end
	end

	-- ===== chữ slam + tách màu RGB + glitch =====
	local cur = {}
	local function clear()
		for _, o in cur do
			if o.Parent then o:Destroy() end
		end
		cur = {}
	end

	-- o: size, color, font, rich (RichText cho lớp chính), glitch, from, to, drift (giây), y, noSplit
	local function slam(text, o)
		o = o or {}
		clear()
		local len = utf8.len(text) or #text
		local sz = math.min(o.size or baseSize, math.floor(vp.X * 0.92 / (math.max(len, 1) * 0.62)))
		local holder = new("Frame", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, o.y or 0),
			Size = UDim2.new(1, 0, 0, math.floor(sz * 1.5)), ZIndex = 10, Rotation = rng:NextNumber(-2.5, 2.5),
		}, stage)
		cur[#cur + 1] = holder
		local hs = new("UIScale", { Scale = o.from or 1.6 }, holder)

		local function layer(col, z, txt, rich, alpha)
			return new("TextLabel", {
				BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = o.font or Enum.Font.GothamBlack,
				TextSize = sz, TextColor3 = col, Text = txt, RichText = rich or false, TextTransparency = alpha or 0,
				ZIndex = z, TextWrapped = false,
			}, holder)
		end
		local red, cyan
		if not o.noSplit then
			red = layer(RED, 1, text, false, 0.25)
			cyan = layer(CYAN, 2, text, false, 0.25)
		end
		local main = layer(o.color or WHITE, 3, o.rich or text, o.rich ~= nil, 0)

		tween(hs, 0.14, { Scale = o.to or 1 }, ES.Quart)
		if o.drift then
			task.delay(0.15, function()
				if hs.Parent then tween(hs, o.drift, { Scale = (o.to or 1) * 1.08 }, ES.Linear) end
			end)
		end
		if red then
			task.spawn(function()
				local amp, t = o.glitch or 16, os.clock()
				while holder.Parent and os.clock() - t < 0.3 and not skipped do
					local a = math.floor(amp)
					local j = rng:NextInteger(-a, a)
					red.Position = UDim2.fromOffset(-j, rng:NextInteger(-3, 3))
					cyan.Position = UDim2.fromOffset(j, rng:NextInteger(-3, 3))
					main.Position = UDim2.fromOffset(rng:NextInteger(-3, 3), 0)
					amp *= 0.8
					task.wait(0.04)
				end
				if red.Parent then
					red.Position = UDim2.fromOffset(-3, 0)
					cyan.Position = UDim2.fromOffset(3, 0)
					main.Position = UDim2.new()
				end
			end)
		end
		return holder, sz
	end

	-- ===== kịch bản theo beat =====
	local events = {}
	local function ev(beat, fn) events[#events + 1] = { beat, fn } end

	ev(1, function()
		cut(BLACK); slam("YOU", { color = WHITE })
		hit(5, 0.04, WHITE, 0.8)
	end)
	ev(2, function()
		cut(GOLD); slam("NEED", { color = BLACK })
		hit(8, 0.05, GOLD, 0.6)
	end)
	ev(3, function()
		cut(WHITE); slam("US?", { color = BLACK, size = baseSize * 1.5, glitch = 22 })
		hit(14, 0.08)
		speedLines(10, BLACK)
	end)
	ev(4, function()
		cut(BLACK); slam("WELCOME", { color = WHITE, size = baseSize * 0.9 })
		hit(6, 0.04, WHITE, 0.75)
	end)
	ev(5, function()
		cut(BLACK); slam(name, { color = GOLD, font = Fonts.bold, size = baseSize * 1.1, drift = BEAT * 2 })
		hit(10, 0.06, GOLD, 0.6)
		ring(GOLD); sparks(10)
	end)
	ev(7, function()
		cut(BLACK); slam("DEVAN DE GLORY", { color = WHITE, size = baseSize * 0.6 })
		hit(4, 0.03, WHITE, 0.85)
	end)
	ev(8, function()
		slam("P R E S E N T S", { color = GOLD, size = baseSize * 0.45, font = Fonts.med, glitch = 8 })
		hit(3, 0.02)
		speedLines(6, GOLD)
	end)

	-- strobe tăng tốc (build-up trước drop)
	local strobe = {
		{ 9, "GLORY" }, { 9.5, "HUB" }, { 9.9, "GLORY" }, { 10.2, "HUB" },
		{ 10.45, "GLORY" }, { 10.65, "HUB" }, { 10.8, "GLORY" }, { 10.9, "HUB" },
	}
	for i, s in strobe do
		ev(s[1], function()
			local dark = (i % 2 == 0)
			cut(dark and BLACK or WHITE)
			slam(s[2], { color = dark and WHITE or BLACK, size = baseSize * 1.6, glitch = 10 + i * 2, from = 1.25 })
			hit(4 + i * 2, 0.03 + i * 0.006)
		end)
	end

	-- 0.5 beat im lặng rồi DROP
	ev(11, function()
		clear(); cut(BLACK); shakeAmp = 0
	end)
	ev(11.5, function()
		cut(BLACK)
		local _, sz = slam("GLORY HUB", {
			size = baseSize * 1.5, font = Enum.Font.GothamBlack, from = 2.2, glitch = 30,
			rich = '<font color="#F4C542">GLORY</font> HUB', drift = BEAT * 2.5,
		})
		hit(26, 0.14, WHITE, 0)
		ring(GOLD, 0); ring(WHITE, 0.12)
		sparks(28)
		speedLines(18, GOLD)
		local tag = new("TextLabel", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.5, math.floor(sz * 0.8)),
			Size = UDim2.fromOffset(400, 20), Font = Fonts.med, TextSize = 14, TextColor3 = GOLD,
			Text = "M A S T E R   E D I T I O N", TextTransparency = 1, ZIndex = 12,
		}, stage)
		task.delay(0.35, function() if tag.Parent then tween(tag, 0.4, { TextTransparency = 0 }) end end)
	end)

	-- cắt cứng sang menu: flash trắng + menu zoom-out
	local function reveal()
		Root.Visible = true
		ScaleObj.Scale = baseScale * 1.3
		tween(ScaleObj, 0.6, { Scale = baseScale }, ES.Quint)
		flash(WHITE, 0.05, 0.55)
		stage.Visible = false
		back.Visible = false
		hint.Visible = false
		tween(barT, 0.4, { Size = UDim2.new(1, 0, 0, 0) })
		tween(barB, 0.4, { Size = UDim2.new(1, 0, 0, 0) })
		iwait(0.6)
	end
	ev(13.5, reveal)

	-- ===== chạy =====
	local ok, err = pcall(function()
		tween(barT, 0.3, { Size = UDim2.new(1, 0, 0, barH) })
		tween(barB, 0.3, { Size = UDim2.new(1, 0, 0, barH) })
		local t0 = os.clock()
		for _, e in events do
			local target = t0 + e[1] * BEAT
			while not skipped and os.clock() < target do RunService.Heartbeat:Wait() end
			if skipped then break end
			e[2]()
		end
	end)
	if not ok then warn("[Glory Hub] master intro: " .. tostring(err)) end

	-- ===== dọn dẹp: luôn mở menu, kể cả khi bỏ qua hoặc lỗi =====
	alive = false
	shakeConn:Disconnect()
	Root.Visible = true
	ScaleObj.Scale = baseScale
	UI.launcher.Visible = false
	if music then
		tween(music, 0.5, { Volume = 0 }, ES.Linear)
		task.delay(0.6, function() music:Destroy() end)
	end
	if skipped then
		flash(WHITE, 0.3, 0.35)
		task.wait(0.05)
	end
	for _, o in made do
		if o.Parent then o:Destroy() end
	end
	Intro.running = false
	UI.introActive = false
	UI.relayoutDock()
	notify("Glory Hub", L("Đã tải xong", "Loaded"))
end

--[[ SỬA THÊM trong Intro.play (2 dòng): ngay sau dòng
	if variant ~= "classic" and variant ~= "master" then variant = Config.introMode end
	thêm:
	if variant == "master" then return Intro.playMaster() end

	và đưa dòng `Intro.running = true` của Intro.play xuống SAU 2 dòng trên
	(hiện nó đang nằm trước dòng `if variant ~= ...`), nếu không playMaster sẽ tưởng intro đang chạy và thoát luôn.
]]
-- variant: "classic" hoặc "master" (mặc định theo Config.introMode)
function Intro.play(variant)
	if Intro.running then return end
	Intro.running = true
	if variant ~= "classic" and variant ~= "master" then variant = Config.introMode end
	local master = (variant == "master")
	UI.introActive = true
	UI.relayoutDock()
	UI.setOpen(false)
	UI.launcher.Visible = false

	local made, skipped, alive = {}, false, true
	local backdrop
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local size = math.clamp(math.floor(vp.Y * 0.06), 22, 46)
	local BG = Color3.fromRGB(6, 6, 10)
	local WHITE = Color3.fromRGB(245, 245, 250)
	local ES = Enum.EasingStyle
	local name = (lp.DisplayName ~= "" and lp.DisplayName) or lp.Name

	local function mk(class, props)
		local o = new(class, props, Gui)
		made[#made + 1] = o
		return o
	end
	local function iwait(t)
		local e = 0
		while e < t and not skipped do e += task.wait(0.03) end
	end

	-- lớp nền đen, nút bỏ qua, dòng gợi ý
	backdrop = mk("Frame", {
		Name = "IntroBg", Size = UDim2.fromScale(1, 1), BackgroundColor3 = BG, BackgroundTransparency = 1,
		BorderSizePixel = 0, ZIndex = 50,
	})
	local skipBtn = mk("TextButton", {
		Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 300, AutoButtonColor = false,
	})
	skipBtn.Activated:Connect(function() skipped = true end)
	local hint = mk("TextLabel", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(300, 18), Font = Fonts.reg, TextSize = 13, TextColor3 = Theme.sub,
		TextTransparency = 1, ZIndex = 90, Text = tr(L("Chạm hoặc nhấp để bỏ qua", "Tap or click to skip")),
	})
	task.delay(1.2, function() if hint.Parent then tween(hint, 0.6, { TextTransparency = 0.35 }) end end)

	-- vạch vàng mảnh dưới mỗi dòng chữ
	local rule = mk("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, size), Size = UDim2.fromOffset(0, 2),
		BackgroundColor3 = GOLD, BorderSizePixel = 0, ZIndex = 80,
	})
	new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(1, 1),
		}),
	}, rule)

	-- mỗi chữ cái là một TextLabel để hiện lần lượt
	local function buildLine(segs, sz)
		local holder = mk("Frame", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(0, sz + 12), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 80,
		})
		local layout = new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 0),
		}, holder)
		local sc = new("UIScale", { Scale = 1 }, holder)
		local chars, grads, n = {}, {}, 0
		for _, seg in segs do
			local csz = math.floor(sz * (seg.k or 1))
			for _, cp in utf8.codes(seg.t) do
				local ch = utf8.char(cp)
				n += 1
				if ch == " " then
					new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(math.floor(csz * 0.32), 1), LayoutOrder = n }, holder)
				else
					local base = seg.c or WHITE
					local l = new("TextLabel", {
						BackgroundTransparency = 1, Font = seg.f or Fonts.bold, TextSize = csz,
						TextColor3 = master and Color3.new(1, 1, 1) or base, Text = ch, TextTransparency = 1,
						AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), LayoutOrder = n,
					}, holder)
					chars[#chars + 1] = l
					if master then
						-- Master: dải sáng chạy qua từng chữ (UIGradient tô cả màu chữ)
						local dim = (base == WHITE) and Color3.fromRGB(200, 200, 212) or base
						grads[#grads + 1] = new("UIGradient", {
							Color = ColorSequence.new({
								ColorSequenceKeypoint.new(0, dim), ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
								ColorSequenceKeypoint.new(1, dim),
							}),
							Offset = Vector2.new(-1, 0),
						}, l)
					end
				end
			end
		end
		return holder, layout, sc, chars, grads
	end

	-- extra(holder, sz, total): hiệu ứng thêm cho dòng (dùng ở "Glory Hub" của Master)
	local function playLine(segs, sz, stagger, hold, extra)
		if skipped then return end
		local holder, layout, sc, chars, grads = buildLine(segs, sz)
		local padEnd = math.floor(sz * 0.03)
		layout.Padding = UDim.new(0, padEnd)
		for _ = 1, 6 do
			RunService.Heartbeat:Wait()
			if holder.AbsoluteSize.X > 0 then break end
		end
		local w = holder.AbsoluteSize.X
		local fit = math.min(1, (vp.X * 0.92) / math.max(w, 1))
		sc.Scale = fit * 0.92
		if master then layout.Padding = UDim.new(0, math.floor(sz * 0.4)) end -- chữ giãn rộng rồi thu lại

		rule.Position = UDim2.new(0.5, 0, 0.5, math.floor(sz * 0.85))
		rule.Size = UDim2.fromOffset(0, 2)
		rule.BackgroundTransparency = 0

		local inDur = #chars * stagger + 0.5
		tween(sc, inDur + hold + 0.2, { Scale = fit }, ES.Quint)
		if master then tween(layout, inDur + 0.6, { Padding = UDim.new(0, padEnd) }, ES.Quint) end
		for i, l in chars do
			task.delay((i - 1) * stagger, function()
				if l.Parent then tween(l, 0.5, { TextTransparency = 0 }) end
			end)
		end
		tween(rule, 0.9, { Size = UDim2.fromOffset(math.min(w * fit * 0.7, vp.X * 0.6), 2) }, ES.Quint)
		if master then
			for i, g in grads do
				task.delay(inDur * 0.7 + (i - 1) * 0.045, function()
					if g.Parent then
						TweenService:Create(g, TweenInfo.new(0.8, ES.Sine, Enum.EasingDirection.InOut), { Offset = Vector2.new(1, 0) }):Play()
					end
				end)
			end
		end
		if extra then task.spawn(extra, holder, sz, inDur + hold) end

		iwait(inDur + hold)
		for _, l in chars do tween(l, 0.55, { TextTransparency = 1 }) end
		tween(sc, 0.65, { Scale = fit * 1.05 })
		tween(rule, 0.5, { BackgroundTransparency = 1 })
		iwait(0.65)
		holder:Destroy()
	end

	-- ===== chỉ Master: hạt vàng bay lên =====
	local function startParticles()
		for _ = 1, 34 do
			local sz = math.random(2, 4)
			local f = mk("Frame", {
				Size = UDim2.fromOffset(sz, sz), BackgroundColor3 = GOLD, BackgroundTransparency = 1,
				BorderSizePixel = 0, ZIndex = 55, Position = UDim2.fromScale(0.5, 1.1),
			})
			task.spawn(function()
				task.wait(math.random() * 3)
				while alive and not skipped and f.Parent do
					local x = math.random()
					local dur = 4 + math.random() * 5
					f.Position = UDim2.fromScale(x, 1.03)
					f.BackgroundTransparency = 1
					tween(f, 0.8, { BackgroundTransparency = 0.35 + math.random() * 0.4 }, ES.Linear)
					tween(f, dur, { Position = UDim2.fromScale(x + (math.random() - 0.5) * 0.12, -0.04) }, ES.Linear)
					task.delay(math.max(dur - 0.8, 0.1), function()
						if f.Parent then tween(f, 0.8, { BackgroundTransparency = 1 }, ES.Linear) end
					end)
					task.wait(dur)
				end
			end)
		end
	end

	-- ===== chỉ Master: thanh tiến trình (mang tính trình diễn, không phản ánh tải thật) =====
	local function bootStage()
		local W = math.min(360, math.floor(vp.X * 0.6))
		local function lbl(align)
			return mk("TextLabel", {
				BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, -18),
				Size = UDim2.fromOffset(W, 18), Font = Fonts.med, TextSize = 13, TextColor3 = GOLD, Text = "",
				TextXAlignment = align, TextTransparency = 1, ZIndex = 80,
			})
		end
		local title, pct = lbl(Enum.TextXAlignment.Left), lbl(Enum.TextXAlignment.Right)
		local track = mk("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 4), Size = UDim2.fromOffset(W, 4),
			BackgroundColor3 = Color3.fromRGB(32, 32, 42), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 80,
		})
		corner(track, 2)
		local fill = new("Frame", {
			Size = UDim2.fromScale(0, 1), BackgroundColor3 = GOLD, BackgroundTransparency = 1, BorderSizePixel = 0,
		}, track)
		corner(fill, 2)
		tween(title, 0.4, { TextTransparency = 0 }); tween(pct, 0.4, { TextTransparency = 0 })
		tween(track, 0.4, { BackgroundTransparency = 0 }); tween(fill, 0.4, { BackgroundTransparency = 0 })

		local stages = { { "Loading rendering core", 34 }, { "Reading game profiles", 71 }, { "Building interface", 100 } }
		local cur = 0
		for _, st in stages do
			title.Text = st[1]
			local from, to = cur, st[2]
			local d = 0.55 + math.random() * 0.25
			local t0 = os.clock()
			while not skipped do
				local a = math.clamp((os.clock() - t0) / d, 0, 1)
				local p = from + (to - from) * (1 - (1 - a) ^ 2)
				fill.Size = UDim2.fromScale(p / 100, 1)
				pct.Text = string.format("%d%%", math.floor(p))
				if a >= 1 then break end
				task.wait()
			end
			cur = to
		end
		iwait(0.25)
		tween(title, 0.5, { TextTransparency = 1 }); tween(pct, 0.5, { TextTransparency = 1 })
		tween(track, 0.5, { BackgroundTransparency = 1 }); tween(fill, 0.5, { BackgroundTransparency = 1 })
		iwait(0.55)
		title:Destroy(); pct:Destroy(); track:Destroy()
	end

	-- ===== chỉ Master: vòng sáng lan ra và dòng "MASTER EDITION" khi "Glory Hub" hiện =====
	local function ring(delayT)
		task.delay(delayT, function()
			if skipped then return end
			local r = mk("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(60, 60),
				BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 75,
			})
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, r)
			local st = new("UIStroke", { Color = GOLD, Thickness = 2, Transparency = 0.1 }, r)
			local R = math.floor(math.min(vp.X, vp.Y) * 0.9)
			tween(r, 1.6, { Size = UDim2.fromOffset(R, R) }, ES.Quint)
			tween(st, 1.6, { Transparency = 1 }, ES.Quad)
			task.delay(1.8, function() if r.Parent then r:Destroy() end end)
		end)
	end
	local function gloryExtra(_, sz, total)
		ring(0.1); ring(0.45)
		local tag = mk("TextLabel", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.5, math.floor(sz * 1.05)),
			Size = UDim2.fromOffset(400, 20), Font = Fonts.med, TextSize = 14, TextColor3 = GOLD,
			Text = "M A S T E R   E D I T I O N", TextTransparency = 1, ZIndex = 80,
		})
		task.delay(0.9, function() if tag.Parent then tween(tag, 0.8, { TextTransparency = 0 }) end end)
		task.delay(math.max(total - 0.1, 1), function() if tag.Parent then tween(tag, 0.6, { TextTransparency = 1 }) end end)
	end

	-- ===== vạch vàng tách đôi, menu lộ ra từ giữa =====
	local function revealStep()
		local boxW, boxH = 680 * baseScale, 440 * baseScale
		local box = mk("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(boxW, boxH),
			BackgroundTransparency = 1, ClipsDescendants = true, ZIndex = 70,
		})
		local top = new("Frame", { Size = UDim2.fromScale(1, 0.5), BackgroundColor3 = BG, BorderSizePixel = 0 }, box)
		local bot = new("Frame", { Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromScale(1, 0.5), BackgroundColor3 = BG, BorderSizePixel = 0 }, box)
		local topEdge = new("Frame", {
			AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = GOLD, BorderSizePixel = 0, Visible = false,
		}, top)
		local botEdge = new("Frame", { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = GOLD, BorderSizePixel = 0, Visible = false }, bot)
		local line = mk("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(0, 2),
			BackgroundColor3 = GOLD, BorderSizePixel = 0, ZIndex = 80,
		})
		Root.Visible = true -- nằm dưới hai nửa màn che nên chưa thấy
		ScaleObj.Scale = baseScale * 0.95

		tween(line, 0.8, { Size = UDim2.fromOffset(boxW, 2) }, ES.Quint)
		iwait(1.0)
		if skipped then return end

		-- vạch tách thành hai nửa: nửa trên đi lên, nửa dưới đi xuống, menu hiện ra ở giữa
		line.Visible = false
		topEdge.Visible = true
		botEdge.Visible = true
		tweenIO(top, 1.0, { Position = UDim2.fromScale(0, -0.5) })
		tweenIO(bot, 1.0, { Position = UDim2.fromScale(0, 1) })
		local edgeH = master and 4 or 3
		tween(topEdge, 1.0, { Size = UDim2.new(1, 0, 0, edgeH) }, ES.Quad)
		tween(botEdge, 1.0, { Size = UDim2.new(1, 0, 0, edgeH) }, ES.Quad)
		tween(ScaleObj, 1.1, { Scale = baseScale }, ES.Quint)
		if master then
			local fl = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 85 })
			tween(fl, 0.12, { BackgroundTransparency = 0.82 })
			task.delay(0.14, function() if fl.Parent then tween(fl, 0.6, { BackgroundTransparency = 1 }) end end)
		end
		iwait(1.15)
	end

	-- ===== kịch bản =====
	local steps = {}
	local function step(f) steps[#steps + 1] = f end
	step(function()
		tween(backdrop, 0.7, { BackgroundTransparency = 0 })
		if master then startParticles() end
		iwait(0.9)
	end)
	if master then step(bootStage) end
	step(function() playLine({ { t = "You need us?" } }, size, 0.05, master and 1.1 or 0.9) end)
	step(function() playLine({ { t = "You're welcome, " }, { t = name, c = GOLD } }, size, 0.035, 1.1) end)
	step(function()
		playLine({ { t = "Devan De Glory " }, { t = "Presents", c = Theme.sub, k = 0.75, f = Fonts.med } }, size, 0.035, 1.2)
	end)
	step(function()
		playLine({ { t = "Glory", c = GOLD }, { t = " Hub" } }, math.floor(size * 1.7), 0.07, master and 1.8 or 1.3,
			master and gloryExtra or nil)
	end)
	step(revealStep)

	local ok, err = pcall(function()
		for _, st in steps do
			if skipped then break end
			st()
		end
	end)
	if not ok then warn("[Glory Hub] intro: " .. tostring(err)) end

	-- dọn dẹp: luôn mở menu, kể cả khi bị bỏ qua hoặc lỗi giữa chừng
	alive = false
	Root.Visible = true
	ScaleObj.Scale = baseScale
	UI.launcher.Visible = false
	for _, o in made do
		if o ~= backdrop and o.Parent then o:Destroy() end
	end
	if backdrop and backdrop.Parent then
		tween(backdrop, skipped and 0.35 or 0.7, { BackgroundTransparency = 1 })
		task.wait(skipped and 0.4 or 0.75)
		backdrop:Destroy()
	end
	Intro.running = false
	UI.introActive = false
	UI.relayoutDock()
	notify("Glory Hub", L("Đã tải xong", "Loaded"))
end

task.spawn(function()
	if not game:IsLoaded() then game.Loaded:Wait() end
	task.wait(0.4) -- đợi mọi thứ khởi tạo xong rồi mới phát
	if Config.introOn then
		local ok, err = pcall(Intro.play)
		if not ok then
			warn("[Glory Hub] intro: " .. tostring(err))
			Intro.running = false
			UI.introActive = false
			UI.relayoutDock()
			UI.setOpen(true)
		end
	else
		UI.setOpen(true)
		notify("Glory Hub", L("Đã tải xong", "Loaded"))
	end
end)
