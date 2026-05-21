local Camera = require "camera"

function love.load()
    cam = Camera()
    camSpeed = 1000

    units = { 
        { x = 100, y = 100, targetX = 100, targetY = 100, selected = false, radius = 20, speed = 250 }, 
        { x = 200, y = 100, targetX = 200, targetY = 100, selected = false, radius = 20, speed = 250 }, 
        { x = 300, y = 100, targetX = 300, targetY = 100, selected = false, radius = 20, speed = 250 } 
    } 
end 

function love.update(dt) 
    if love.keyboard.isDown("escape") then love.event.quit() end 

    if love.keyboard.isDown("w") then cam:move(0, -camSpeed * dt) end
    if love.keyboard.isDown("s") then cam:move(0, camSpeed * dt) end
    if love.keyboard.isDown("a") then cam:move(-camSpeed * dt, 0) end
    if love.keyboard.isDown("d") then cam:move(camSpeed * dt, 0) end

    for _, u in ipairs(units) do 
        local dx = u.targetX - u.x 
        local dy = u.targetY - u.y 
        local distance = math.sqrt(dx*dx + dy*dy) 

        if distance > 2 then 
            u.x = u.x + (dx / distance) * u.speed * dt 
            u.y = u.y + (dy / distance) * u.speed * dt 
        end 
    end 
end 

function love.mousepressed(x, y, button) 
    local wx, wy = cam:worldCoords(x, y)

    if button == 1 then 
        for _, u in ipairs(units) do u.selected = false end 
        for _, u in ipairs(units) do 
            local dist = math.sqrt((wx - u.x)^2 + (wy - u.y)^2) 
            if dist < u.radius then 
                u.selected = true 
                break 
            end 
        end 
    end 
    
    if button == 2 then 
        for _, u in ipairs(units) do 
            if u.selected == true then 
                u.targetX = wx 
                u.targetY = wy 
            end 
        end 
    end 
end 

function love.draw() 
    cam:attach()

    for _, u in ipairs(units) do 
        if u.selected then 
            love.graphics.setColor(1, 0.8, 0) 
            love.graphics.circle("fill", u.x, u.y, u.radius) 
            love.graphics.setColor(1, 1, 1) 
            love.graphics.circle("line", u.x, u.y, u.radius + 5) 
        else 
            love.graphics.setColor(1, 0.8, 0) 
            love.graphics.circle("fill", u.x, u.y, u.radius) 
        end 
    end 

    for _, u in ipairs(units) do 
        if u.selected then 
            local dx = u.targetX - u.x 
            local dy = u.targetY - u.y 
            local distance = math.sqrt(dx*dx + dy*dy) 
            if distance > 5 then 
                love.graphics.setColor(1, 0.8, 0) 
                love.graphics.line(u.x, u.y, u.targetX, u.targetY) 
                love.graphics.circle("line", u.targetX, u.targetY, 20) 
            end 
        end 
    end 

    cam:detach()
end

function love.wheelmoved(x, y)
    if y > 0 then cam:zoom(1.1) end
    if y < 0 then cam:zoom(0.9) end
end