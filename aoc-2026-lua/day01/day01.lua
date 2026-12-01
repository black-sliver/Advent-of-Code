local io = require("io")
local table = require("table")

local map = {} -- {id: count}

for line in io.lines("input.txt") do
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