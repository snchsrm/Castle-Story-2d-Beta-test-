function love.load()

    local sw1 = love.graphics.getWidth()
    local sh1 = love.graphics.getHeight()

    myFont = love.graphics.newFont(32)

    player = { 
        x = sw1 / 2,
        y = sh1 / 2,
        speed = 500,
        radius  = 20,
    }
end

function love.update(dt)
    if love.keyboard.isDown("escape") then love.event.quit() end

    if love.keyboard.isDown("d") then player.x = player.x + player.speed * dt end
    if love.keyboard.isDown("a") then player.x = player.x - player.speed * dt end
    if love.keyboard.isDown("w") then player.y = player.y - player.speed * dt end
    if love.keyboard.isDown("s") then player.y = player.y + player.speed * dt end

    local sw2 = love.graphics.getWidth()
    local sh2 = love.graphics.getHeight()

    if player.x < player.radius then player.x = player.radius end
    if player.x > sw2 - player.radius then player.x = sw2 - player.radius end
    if player.y < player.radius then player.y = player.radius end
    if player.y > sh2 - player.radius then player.y = sh2 - player.radius end
end

function love.draw()

    love.graphics.setFont(myFont)

    love.graphics.setColor(1, 0.8, 0)
    love.graphics.circle("fill", player.x, player.y, player.radius, 100)

    love.graphics.setColor(1, 1, 1)
    love.graphics.circle("line", player.x, player.y, player.radius + 5, 100)
    
    love.graphics.setColor(1, 1, 1)
    local sw3 = love.graphics.getWidth()
    local sh3 = love.graphics.getHeight()
    love.graphics.print("Walk on WASD!", math.floor(sw3 * 0.02), math.floor(sh3 * 0.02))
end