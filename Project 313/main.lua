local Camera = require "camera"

local TILE_SIZE    = 64
local MAP_COLS     = 50
local MAP_ROWS     = 50
local BUILD_SIZE   = 2
local MINE_TIME    = 4.0
local DEPOSIT_TIME = 1.5
local TOOLBAR_H    = 64
local MAX_STORED   = 20
local SPAWN_TIME   = 5.0
local UNIT_RADIUS  = 20

local cam, camSpeed
local grid      = {}
local units     = {}
local buildings = {}
local placing   = nil
local hoverRow, hoverCol, canPlace = nil, nil, false
local spawning  = {}

local GatherStrategy = {}
GatherStrategy.__index = GatherStrategy
function GatherStrategy:execute(u, buildings_ref)
    local crystal
    for _, b in ipairs(buildings_ref) do
        if b.type == "crystal" then crystal = b; break end
    end
    if crystal then
        local cx = (crystal.col - 1) * TILE_SIZE + crystal.size * TILE_SIZE * 0.5
        local cy = (crystal.row - 1) * TILE_SIZE + crystal.size * TILE_SIZE * 0.5
        u.targetX, u.targetY = cx, cy
        u.state = "idle"
        u.targetBuilding = nil
    end
end

local GoHomeStrategy = {}
GoHomeStrategy.__index = GoHomeStrategy
function GoHomeStrategy:execute(u, buildings_ref)
    u.targetBuilding = nil
    u.state = "idle"
    if u.home then
        local s  = u.home.size or 1
        local hx = (u.home.col - 1) * TILE_SIZE + s * TILE_SIZE * 0.5
        local hy = (u.home.row - 1) * TILE_SIZE + s * TILE_SIZE * 0.5
        u.targetX, u.targetY = hx, hy
    end
end

local WorkStrategy = {}
WorkStrategy.__index = WorkStrategy
function WorkStrategy:execute(u, buildings_ref)
    if u.state == "moving" or u.state == "mining" or
       u.state == "moving_deposit" or u.state == "depositing" then
        return
    end
    local mine
    for _, b in ipairs(buildings_ref) do
        if b.type == "mine" then mine = b; break end
    end
    local wh
    for _, b in ipairs(buildings_ref) do
        if b.type == "warehouse" and (b.stored or 0) < MAX_STORED then
            wh = b; break
        end
    end
    if mine and wh then
        local s  = mine.size or BUILD_SIZE
        local cx = (mine.col - 1) * TILE_SIZE + s * TILE_SIZE * 0.5
        local cy = (mine.row - 1) * TILE_SIZE + s * TILE_SIZE * 0.5
        u.targetX, u.targetY = cx, cy
        u.state = "moving"
        u.targetBuilding = mine
    end
end

local activeStrategy = nil

local orderFlash     = { timer = 0, index = 0 }
local FLASH_DURATION = 0.30

local function applyStrategyToAll()
    if not activeStrategy then return end
    for _, u in ipairs(units) do
        activeStrategy:execute(u, buildings)
    end
end

local ORDER_PANEL = {
    x = 10, y = 10,
    w = 178, h = 120,
    pad = 8,
    btnH = 28,
    buttons = {
        { label = "1  Gather at crystal", key = "gather" },
        { label = "2  Return home",        key = "gohome" },
        { label = "3  Get to work",        key = "work"   },
    }
}

local function orderPanelButtonRect(i)
    local p = ORDER_PANEL
    local x = p.x + p.pad
    local y = p.y + 22 + (i-1) * (p.btnH + 4)
    return x, y, p.w - p.pad*2, p.btnH
end

local function worldToGrid(wx, wy)
    return math.floor(wy / TILE_SIZE) + 1,
           math.floor(wx / TILE_SIZE) + 1
end

local function gridToWorld(row, col)
    return (col - 1) * TILE_SIZE, (row - 1) * TILE_SIZE
end

local function inMap(r, c)
    return r >= 1 and r <= MAP_ROWS and c >= 1 and c <= MAP_COLS
end

local function tilesFree(r, c, size)
    size = size or BUILD_SIZE
    for dr = 0, size - 1 do
        for dc = 0, size - 1 do
            if not inMap(r+dr, c+dc) then return false end
            if grid[r+dr][c+dc].building then return false end
        end
    end
    return true
end

local function occupyTiles(r, c, b, size)
    size = size or BUILD_SIZE
    for dr = 0, size - 1 do
        for dc = 0, size - 1 do
            grid[r+dr][c+dc].building = b
        end
    end
end

local function bCenter(b)
    local s  = (b.size or BUILD_SIZE)
    local wx, wy = gridToWorld(b.row, b.col)
    return wx + s * TILE_SIZE * 0.5,
           wy + s * TILE_SIZE * 0.5
end

local function findBuilding(t)
    for _, b in ipairs(buildings) do
        if b.type == t then return b end
    end
end

local function findWarehouseWithSpace()
    for _, b in ipairs(buildings) do
        if b.type == "warehouse" and (b.stored or 0) < MAX_STORED then
            return b
        end
    end
end

local function findFreeHouse()
    for _, b in ipairs(buildings) do
        if b.type == "house" and not b.occupant then
            return b
        end
    end
end

local function countFreeHouses()
    local n = 0
    for _, b in ipairs(buildings) do
        if b.type == "house" and not b.occupant then n = n + 1 end
    end
    return n
end

local function dist(ax, ay, bx, by)
    return math.sqrt((bx-ax)^2 + (by-ay)^2)
end

local function inRect(px, py, rx, ry, rw, rh)
    return px >= rx and px <= rx+rw and py >= ry and py <= ry+rh
end

local function newUnit(x, y, house)
    return {
        x=x, y=y, targetX=x, targetY=y,
        selected=false, radius=UNIT_RADIUS, speed=250,
        state="idle", mineTimer=0, depositTimer=0,
        targetBuilding=nil,
        home=house,
    }
end

local function sendHome(u)
    u.targetBuilding = nil
    u.state = "idle"
    if u.home then
        local hx, hy = bCenter(u.home)
        u.targetX, u.targetY = hx, hy
    end
end

function love.load()
    cam      = Camera()
    camSpeed = 1000

    for r = 1, MAP_ROWS do
        grid[r] = {}
        for c = 1, MAP_COLS do
            grid[r][c] = { building = nil }
        end
    end
end

local function updateUnit(u, dt)
    local dx = u.targetX - u.x
    local dy = u.targetY - u.y
    local d  = math.sqrt(dx*dx + dy*dy)

    if d > 4 then
        u.x = u.x + (dx/d) * u.speed * dt
        u.y = u.y + (dy/d) * u.speed * dt
    end

    local arrived = d < 4

    if u.state == "moving" and arrived then
        u.state = "mining"; u.mineTimer = 0

    elseif u.state == "mining" then
        u.mineTimer = u.mineTimer + dt
        if u.mineTimer >= MINE_TIME then
            local wh = findWarehouseWithSpace()
            if wh then
                local cx, cy = bCenter(wh)
                u.targetX, u.targetY = cx, cy
                u.state = "moving_deposit"
            else
                sendHome(u)
            end
        end

    elseif u.state == "moving_deposit" and arrived then
        u.state = "depositing"; u.depositTimer = 0

    elseif u.state == "depositing" then
        u.depositTimer = u.depositTimer + dt
        if u.depositTimer >= DEPOSIT_TIME then
            local wh = findWarehouseWithSpace()
            if wh then
                wh.stored = math.min(wh.stored + 1, MAX_STORED)
            end
            local nextWh = findWarehouseWithSpace()
            local mine   = u.targetBuilding
            if nextWh and mine then
                local cx, cy = bCenter(mine)
                u.targetX, u.targetY = cx, cy
                u.state = "moving"
            else
                sendHome(u)
            end
        end
    end
end

function love.update(dt)
    if love.keyboard.isDown("escape") then love.event.quit() end
    if love.keyboard.isDown("w") then cam:move(0, -camSpeed*dt) end
    if love.keyboard.isDown("s") then cam:move(0,  camSpeed*dt) end
    if love.keyboard.isDown("a") then cam:move(-camSpeed*dt, 0) end
    if love.keyboard.isDown("d") then cam:move( camSpeed*dt, 0) end

    for _, u in ipairs(units) do updateUnit(u, dt) end

    local i = 1
    while i <= #spawning do
        local s = spawning[i]
        s.timer = s.timer + dt
        if s.timer >= SPAWN_TIME then
            local u = newUnit(s.x, s.y, s.house)
            table.insert(units, u)
            if activeStrategy then
                activeStrategy:execute(u, buildings)
            end
            table.remove(spawning, i)
        else
            i = i + 1
        end
    end

    if orderFlash.timer > 0 then
        orderFlash.timer = orderFlash.timer - dt
        if orderFlash.timer < 0 then orderFlash.timer = 0 end
    end

    if placing then
        local mx, my = love.mouse.getPosition()
        local sw, sh = love.graphics.getDimensions()
        if my < sh - TOOLBAR_H then
            local wx, wy = cam:worldCoords(mx, my)
            hoverRow, hoverCol = worldToGrid(wx, wy)
            local sz = (placing == "house") and 1 or BUILD_SIZE
            canPlace = tilesFree(hoverRow, hoverCol, sz)
        else
            hoverRow, hoverCol = nil, nil
        end
    end
end

local BUILD_BUTTONS = {
    { type = "crystal"   },
    { type = "mine"      },
    { type = "warehouse" },
    { type = "house"     },
}
local BTN_W, BTN_H, BTN_PAD = 48, 48, 8

local function buildingButtonRect(i)
    local sw, sh = love.graphics.getDimensions()
    local halfW  = sw / 2
    local totalW = #BUILD_BUTTONS * (BTN_W + BTN_PAD) - BTN_PAD
    local startX = (halfW - totalW) / 2
    local x = startX + (i-1) * (BTN_W + BTN_PAD)
    local y = sh - TOOLBAR_H + (TOOLBAR_H - BTN_H) / 2
    return x, y, BTN_W, BTN_H
end

local function spawnButtonRect()
    local sw, sh = love.graphics.getDimensions()
    local cx = sw * 3 / 4
    local y  = sh - TOOLBAR_H + (TOOLBAR_H - BTN_H) / 2
    return cx - BTN_W/2, y, BTN_W, BTN_H
end

local function issueOrder(index)
    local key = ORDER_PANEL.buttons[index].key
    if key == "gather" then
        activeStrategy = GatherStrategy
    elseif key == "gohome" then
        activeStrategy = GoHomeStrategy
    elseif key == "work" then
        activeStrategy = WorkStrategy
    end
    applyStrategyToAll()
    orderFlash.index = index
    orderFlash.timer = FLASH_DURATION
end

function love.mousepressed(x, y, button)
    local sw, sh = love.graphics.getDimensions()

    -- Order panel click
    if button == 1 then
        for i = 1, #ORDER_PANEL.buttons do
            local bx, by, bw, bh = orderPanelButtonRect(i)
            if inRect(x, y, bx, by, bw, bh) then
                issueOrder(i)
                return
            end
        end
    end

    if button == 1 and y >= sh - TOOLBAR_H then
        for i, btn in ipairs(BUILD_BUTTONS) do
            local bx, by, bw, bh = buildingButtonRect(i)
            if inRect(x, y, bx, by, bw, bh) then
                placing = (placing == btn.type) and nil or btn.type
                return
            end
        end
        local sx, sy, sbw, sbh = spawnButtonRect()
        if inRect(x, y, sx, sy, sbw, sbh) then
            local crystal = findBuilding("crystal")
            local house   = findFreeHouse()
            if crystal and house then
                local cx, cy = bCenter(crystal)
                local ox = (math.random() - 0.5) * TILE_SIZE
                local oy = (math.random() - 0.5) * TILE_SIZE
                house.occupant = true
                table.insert(spawning, { x=cx+ox, y=cy+oy, timer=0, house=house })
            end
            return
        end
        return
    end

    local wx, wy = cam:worldCoords(x, y)

    if button == 2 and placing then placing = nil; return end

    if button == 1 and placing and hoverRow and canPlace then
        local sz = (placing == "house") and 1 or BUILD_SIZE
        local b  = { type=placing, row=hoverRow, col=hoverCol,
                     stored=0, size=sz, occupant=nil }
        table.insert(buildings, b)
        occupyTiles(hoverRow, hoverCol, b, sz)
        placing = nil
        return
    end

    if button == 1 and not placing then
        for _, u in ipairs(units) do u.selected = false end
        for _, u in ipairs(units) do
            if dist(wx, wy, u.x, u.y) < u.radius then
                u.selected = true; break
            end
        end
    end

    if button == 2 and not placing then
        activeStrategy = nil
        for _, b in ipairs(buildings) do
            if b.type == "mine" then
                local cx, cy = bCenter(b)
                if dist(wx, wy, cx, cy) < BUILD_SIZE * TILE_SIZE * 0.6 then
                    for _, u in ipairs(units) do
                        if u.selected then
                            u.targetX, u.targetY = cx, cy
                            u.state = "moving"
                            u.targetBuilding = b
                        end
                    end
                    return
                end
            end
        end
        for _, u in ipairs(units) do
            if u.selected then
                u.targetX, u.targetY = wx, wy
                u.state = "idle"; u.targetBuilding = nil
            end
        end
    end
end

function love.keypressed(key)
    if     key == "1" then issueOrder(1)
    elseif key == "2" then issueOrder(2)
    elseif key == "3" then issueOrder(3)
    end
end

function love.draw()
    cam:attach()

    local mapW = MAP_COLS * TILE_SIZE
    local mapH = MAP_ROWS * TILE_SIZE
    love.graphics.setColor(0, 0, 0)
    love.graphics.rectangle("fill", 0, 0, mapW, mapH)
    love.graphics.setColor(1, 1, 1, 0.05)
    love.graphics.setLineWidth(1)
    for c = 0, MAP_COLS do
        love.graphics.line(c*TILE_SIZE, 0, c*TILE_SIZE, mapH)
    end
    for r = 0, MAP_ROWS do
        love.graphics.line(0, r*TILE_SIZE, mapW, r*TILE_SIZE)
    end

    if placing and hoverRow and hoverCol then
        local sz = (placing == "house") and 1 or BUILD_SIZE
        local gx, gy = gridToWorld(hoverRow, hoverCol)
        local s = sz * TILE_SIZE
        if canPlace then
            love.graphics.setColor(0.3, 1, 0.4, 0.20)
        else
            love.graphics.setColor(1, 0.3, 0.3, 0.20)
        end
        love.graphics.rectangle("fill", gx, gy, s, s)
        if canPlace then
            love.graphics.setColor(0.3, 1, 0.4, 0.65)
        else
            love.graphics.setColor(1, 0.3, 0.3, 0.65)
        end
        love.graphics.rectangle("line", gx, gy, s, s)
    end

    for _, b in ipairs(buildings) do
        local bx, by = gridToWorld(b.row, b.col)
        local s = (b.size or BUILD_SIZE) * TILE_SIZE

        if b.type == "crystal" then
            love.graphics.setColor(0.20, 0.45, 0.90, 0.25)
            love.graphics.rectangle("fill", bx-4, by-4, s+8, s+8, 6)
            love.graphics.setColor(0.25, 0.55, 1.00)
            love.graphics.rectangle("fill", bx, by, s, s, 4)
            love.graphics.setColor(0.55, 0.80, 1.00, 0.5)
            love.graphics.rectangle("fill", bx+s*0.25, by+s*0.25, s*0.5, s*0.5, 3)
            love.graphics.setColor(0.50, 0.80, 1.00)
            love.graphics.rectangle("line", bx, by, s, s, 4)

        elseif b.type == "mine" then
            love.graphics.setColor(0.28, 0.28, 0.28)
            love.graphics.rectangle("fill", bx, by, s, s)
            love.graphics.setColor(0.40, 0.40, 0.40)
            love.graphics.rectangle("line", bx, by, s, s)

        elseif b.type == "warehouse" then
            love.graphics.setColor(0.55, 0.55, 0.55)
            love.graphics.rectangle("fill", bx, by, s, s)
            love.graphics.setColor(0.35, 0.35, 0.35)
            love.graphics.rectangle("line", bx, by, s, s)
            local pad = 6
            local iW, iH = s-pad*2, s-pad*2
            local filledH = iH * ((b.stored or 0) / MAX_STORED)
            love.graphics.setColor(0.25, 0.25, 0.25)
            love.graphics.rectangle("fill", bx+pad, by+pad, iW, iH, 2)
            if filledH > 0 then
                love.graphics.setColor(0.70, 0.60, 0.40)
                love.graphics.rectangle("fill", bx+pad, by+pad+iH-filledH, iW, filledH, 2)
            end
            love.graphics.setColor(0.40, 0.40, 0.40)
            love.graphics.rectangle("line", bx+pad, by+pad, iW, iH, 2)

        elseif b.type == "house" then
            love.graphics.setColor(0.72, 0.58, 0.38)
            love.graphics.rectangle("fill", bx+2, by+2, s-4, s-4)
            if b.occupant then
                love.graphics.setColor(0.50, 0.38, 0.22)
            else
                love.graphics.setColor(0.85, 0.72, 0.50)
            end
            love.graphics.rectangle("line", bx+2, by+2, s-4, s-4)
        end
    end

    for _, s in ipairs(spawning) do
        local prog   = s.timer / SPAWN_TIME
        local radius = prog * UNIT_RADIUS
        love.graphics.setColor(1, 0.9, 0.2, (1-prog)*0.4)
        love.graphics.circle("line", s.x, s.y, radius + 8)
        love.graphics.setColor(1, 0.8, 0, 0.4 + 0.6*prog)
        love.graphics.circle("fill", s.x, s.y, math.max(radius, 1))
    end

    for _, u in ipairs(units) do
        if u.selected then
            local dx = u.targetX - u.x
            local dy = u.targetY - u.y
            if math.sqrt(dx*dx+dy*dy) > 5 then
                love.graphics.setColor(1, 0.8, 0, 0.45)
                love.graphics.line(u.x, u.y, u.targetX, u.targetY)
                love.graphics.circle("line", u.targetX, u.targetY, 14)
            end
        end
        love.graphics.setColor(1, 0.8, 0)
        love.graphics.circle("fill", u.x, u.y, u.radius)
        if u.selected then
            love.graphics.setColor(1, 1, 1)
            love.graphics.circle("line", u.x, u.y, u.radius + 5)
        end
        if u.state == "mining" or u.state == "depositing" then
            local prog = u.state == "mining"
                and u.mineTimer / MINE_TIME
                or  u.depositTimer / DEPOSIT_TIME
            local bw, bh = 44, 6
            local px, py = u.x - bw/2, u.y - u.radius - 12
            love.graphics.setColor(0.15, 0.15, 0.15)
            love.graphics.rectangle("fill", px, py, bw, bh)
            love.graphics.setColor(1, 0.85, 0.1)
            love.graphics.rectangle("fill", px, py, bw*prog, bh)
            love.graphics.setColor(0.5, 0.5, 0.5)
            love.graphics.rectangle("line", px, py, bw, bh)
        end
    end

    cam:detach()

    local sw, sh = love.graphics.getDimensions()
    love.graphics.setColor(0.07, 0.07, 0.07)
    love.graphics.rectangle("fill", 0, sh-TOOLBAR_H, sw, TOOLBAR_H)
    love.graphics.setColor(0.20, 0.20, 0.20)
    love.graphics.setLineWidth(1)
    love.graphics.line(0, sh-TOOLBAR_H, sw, sh-TOOLBAR_H)
    love.graphics.setColor(0.22, 0.22, 0.22)
    love.graphics.line(sw/2, sh-TOOLBAR_H+8, sw/2, sh-8)

    for i, btn in ipairs(BUILD_BUTTONS) do
        local bx, by, bw, bh = buildingButtonRect(i)
        local active = (placing == btn.type)
        if active then
            love.graphics.setColor(0.20, 0.32, 0.20)
        else
            love.graphics.setColor(0.14, 0.14, 0.14)
        end
        love.graphics.rectangle("fill", bx, by, bw, bh, 3)

        local pad = 10
        if btn.type == "crystal" then
            love.graphics.setColor(0.25, 0.55, 1.00)
        elseif btn.type == "mine" then
            love.graphics.setColor(0.30, 0.30, 0.30)
        elseif btn.type == "warehouse" then
            love.graphics.setColor(0.60, 0.60, 0.60)
        elseif btn.type == "house" then
            love.graphics.setColor(0.72, 0.58, 0.38)
        end
        love.graphics.rectangle("fill", bx+pad, by+pad, bw-pad*2, bh-pad*2, 2)

        if active then
            love.graphics.setColor(0.45, 0.80, 0.45)
        else
            love.graphics.setColor(0.28, 0.28, 0.28)
        end
        love.graphics.rectangle("line", bx, by, bw, bh, 3)
    end

    local sx, sy, sbw, sbh = spawnButtonRect()
    local hasCrystal   = findBuilding("crystal") ~= nil
    local hasFreeHouse = countFreeHouses() > 0
    local canSpawn     = hasCrystal and hasFreeHouse

    if canSpawn then
        love.graphics.setColor(0.18, 0.18, 0.12)
    else
        love.graphics.setColor(0.12, 0.12, 0.12)
    end
    love.graphics.rectangle("fill", sx, sy, sbw, sbh, 3)

    local cx2 = sx + sbw/2
    local cy2 = sy + sbh/2
    local cr  = sbw * 0.28
    if canSpawn then
        love.graphics.setColor(1, 0.82, 0.1)
    else
        love.graphics.setColor(0.35, 0.35, 0.20)
    end
    love.graphics.circle("fill", cx2, cy2, cr)

    if canSpawn then
        love.graphics.setColor(0.70, 0.65, 0.20)
    else
        love.graphics.setColor(0.25, 0.25, 0.25)
    end
    love.graphics.rectangle("line", sx, sy, sbw, sbh, 3)

    local p = ORDER_PANEL
    love.graphics.setColor(0.07, 0.07, 0.07, 0.92)
    love.graphics.rectangle("fill", p.x, p.y, p.w, p.h, 5)
    love.graphics.setColor(0.22, 0.22, 0.22)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", p.x, p.y, p.w, p.h, 5)

    love.graphics.setColor(0.40, 0.40, 0.40)
    love.graphics.setFont(love.graphics.newFont(10))
    love.graphics.print("ORDERS", p.x + p.pad, p.y + 7)

    love.graphics.setColor(0.20, 0.20, 0.20)
    love.graphics.line(p.x + 4, p.y + 20, p.x + p.w - 4, p.y + 20)

    for i, btn in ipairs(p.buttons) do
        local bx, by, bw, bh = orderPanelButtonRect(i)

        local flash = 0
        if orderFlash.index == i and orderFlash.timer > 0 then
            flash = orderFlash.timer / FLASH_DURATION
        end

        love.graphics.setColor(
            0.12 + flash * (0.45 - 0.12),
            0.12 + flash * (0.35 - 0.12),
            0.12 + flash * (0.05 - 0.12)
        )
        love.graphics.rectangle("fill", bx, by, bw, bh, 3)

        love.graphics.setColor(
            0.30 + flash * (1.00 - 0.30),
            0.30 + flash * (0.82 - 0.30),
            0.30 + flash * (0.10 - 0.30)
        )
        love.graphics.circle("fill", bx + 10, by + bh/2, 5)

        local v = 0.50 + flash * 0.50
        love.graphics.setColor(v, v * 0.92, v * 0.70)
        love.graphics.setFont(love.graphics.newFont(11))
        love.graphics.print(btn.label, bx + 22, by + bh/2 - 6)

        love.graphics.setColor(
            0.22 + flash * (0.90 - 0.22),
            0.22 + flash * (0.70 - 0.22),
            0.22 + flash * (0.10 - 0.22)
        )
        love.graphics.setLineWidth(flash > 0.05 and 1.5 or 1.0)
        love.graphics.rectangle("line", bx, by, bw, bh, 3)
    end
    love.graphics.setLineWidth(1)
end

function love.wheelmoved(x, y)
    if y > 0 then cam:zoom(1.1) end
    if y < 0 then cam:zoom(0.9) end
end