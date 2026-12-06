#!/usr/bin/env lua

local args = {...}
local input = "input.txt" -- assume in current working directory
if args[2] and args[2]:sub(-4):lower() == ".lua" then -- assume required
    input = args[2]:gsub("^(.*[\\/])(.*)$", "%1input.txt") -- input relative to lua file
end

local parseButtons = function(line)
    local buttons = {}

    for s in line:gmatch("%[([%a%d%->/%*]+)%]") do
        if s:sub(1, 1) == "*" then
            assert(#s == 2)
            local v = tonumber(s:sub(2, 2))
            buttons[#buttons + 1] = function(num)
                local res = num * v
                if res < 10000 then
                    return res
                end
                return num
            end
        elseif s:sub(1, 1) == "/" then
            assert(#s == 2)
            local v = tonumber(s:sub(2, 2))
            buttons[#buttons + 1] = function(num)
                return num // v
            end
        elseif s:sub(2, 3) == "->" then
            assert(#s == 4)
            local from = s:sub(1, 1)
            local to = s:sub(4, 4)
            buttons[#buttons + 1] = function(num)
                return tonumber(tostring(num):gsub(from, to), 10)
            end
        elseif s == "bksp" then
            buttons[#buttons + 1] = function(num)
                return num // 10
            end
        elseif s == "oct" then
            buttons[#buttons + 1] = function(num)
                if num > 0 and num < 4096 then
                    -- This one is bad. Lua does not have octal formatting.
                    local tmp = ""
                    while num > 0 do
                        local remainder = num % 8
                        num = num // 8
                        tmp = tostring(remainder) .. tmp
                    end
                    return tonumber(tmp, 10)
                end
                return num
            end
        else
            assert(#s == 1)
            local v = tonumber(s)
            buttons[#buttons + 1] = function(num)
                if num <= 999 then
                    return num * 10 + v
                end
                return num
            end
        end
    end

    return buttons
end

local part1 = function(buttons)
    local numbers = {}
    for _, button1 in ipairs(buttons) do
        local num1 = button1(0)
        numbers[num1] = true
        for _, button2 in ipairs(buttons) do
            local num2 = button2(num1)
            numbers[num2] = true
            for _, button3 in ipairs(buttons) do
                local num3 = button3(num2)
                numbers[num3] = true
            end
        end
    end
    local res = 0
    for k, _ in pairs(numbers) do
        res = res + k
    end
    return res
end

local part2 = function(buttons)
    local numbers = {}
    numbers[0] = true
    local newNumbers = {}
    newNumbers[1] = 0

    local res = 0
    while #newNumbers > 0 do
        local num = newNumbers[#newNumbers]
        newNumbers[#newNumbers] = nil
        for _, button in ipairs(buttons) do
            local new = button(num)
            -- assert(new >= 0 and new <= 9999)
            if numbers[new] ~= true then
                numbers[new] = true
                res = res + new
                newNumbers[#newNumbers + 1] = new
            end
        end
    end
    return res
end

local test1 = function()
    assert(part1(parseButtons("[9] [*9] [/2] [1->9] [oct] [bksp]")) == 4268)
end

local test2 = function()
    assert(part2(parseButtons("[9] [*9] [/2] [1->9] [oct] [bksp]")) == 35332647)
end

-- test1()
-- test2()

local line = io.lines(input)()
local buttons = parseButtons(line)
print("Part1: " .. tostring(part1(buttons)))
print("Part2: " .. tostring(part2(buttons)))
