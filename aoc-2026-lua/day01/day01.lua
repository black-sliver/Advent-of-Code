#!/usr/bin/env lua

local args = {...}
local input = "input.txt" -- assume in current working directory
if args[2] and args[2]:sub(-4):lower() == ".lua" then -- assume required
    input = args[2]:gsub("^(.*[\\/])(.*)$", "%1input.txt") -- input relative to lua file
end

local map = {} -- {id: count}

for line in io.lines(input) do
    local id = tonumber(line)
    map[id] = (map[id] or 0) + 1
end

local items = {} -- {{count, id}}

for k, v in pairs(map) do
    items[#items + 1] = {v, k}
end
table.sort(items, function(a, b) return a[1] > b[1] end)

print("Part1: " .. items[1][2] * items[2][2] * items[3][2])
n = #items
print("Part2: " .. items[n][2] * items[n - 1][2] * items[n - 2][2])
