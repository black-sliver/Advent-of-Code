#!/usr/bin/env lua

local args = {...}
local input = "input.txt" -- assume in current working directory
if args[2] and args[2]:sub(-4):lower() == ".lua" then -- assume required
    input = args[2]:gsub("^(.*[\\/])(.*)$", "%1input.txt") -- input relative to lua file
end

local line = io.lines(input)()

local waypoints = "roygbvroygbv"
local n = #waypoints / 2

local part1 = function(program)
    local sum = 0
    local lastChar = 'r'
    local lastPos = 1 -- r
    for i = 1, #program do
        local newChar = program:sub(i, i)
        local newPos = waypoints:find(newChar, lastPos + 1)
        sum = sum + (newPos - lastPos)
        lastChar = newChar
        lastPos = newPos
        if lastPos > n then
            lastPos = lastPos - n
        end
    end
    return sum
end

local part2 = function(program)
    local bestOrder = {'r', 'v', 'b', 'g', 'y', 'o'} -- reverse order of waypoints, starting at 'r'
    local sum = 0
    local lastChar = 'r'
    local lastPos = 1 -- r
    local counts = {}
    for i = 1, #program do
        local newChar = program:sub(i, i)
        counts[newChar] = (counts[newChar] or 0) + 1
    end    
    for _, newChar in ipairs(bestOrder) do
        local count = counts[newChar] or 0;
        if count > 0 then
            local newPos = waypoints:find(newChar, lastPos + 1)
            local dist = newPos - lastPos -- same as in part1
            sum = sum + dist + (count - 1) * n; -- full distance for the rest
            lastChar = newChar
            lastPos = newPos
            if lastPos > n then
                lastPos = lastPos - n
            end
        end
    end
    return sum
end

print(string.format("Part1: %d", part1(line)))
print(string.format("Part2: %d", part2(line)))
