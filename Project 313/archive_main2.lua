function love.load()
    units = {
        { x = 100, y = 100, targetX = 100, targetY = 100, selected = false, radius = 20, speed = 250 },
        { x = 200, y = 100, targetX = 200, targetY = 100, selected = false, radius = 20, speed = 250 },
        { x = 300, y = 100, targetX = 300, targetY = 100, selected = false, radius = 20, speed = 250 }
    }
end

function love.update(dt)
    if love.keyboard.isDown("escape") then love.event.quit() end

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
    if button == 1 then
        for _, u in ipairs(units) do
            u.selected = false
        end

        for _, u in ipairs(units) do
            local dist = math.sqrt((x - u.x)^2 + (y - u.y)^2)
            if dist < u.radius then
                u.selected = true
                break 
            end
        end
    end

    if button == 2 then
        for _, u in ipairs(units) do
            if u.selected == true then
                u.targetX = x
                u.targetY = y
            end
        end
    end
end

function love.draw()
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
end