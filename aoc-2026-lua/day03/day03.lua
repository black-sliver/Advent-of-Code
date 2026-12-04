#!/usr/bin/env lua

local args = {...}
local input = "input.txt" -- assume in current working directory
if args[2] and args[2]:sub(-4):lower() == ".lua" then -- assume required
    input = args[2]:gsub("^(.*[\\/])(.*)$", "%1input.txt") -- input relative to lua file
end

local lines = {}

for line in io.lines(input) do
    lines[#lines + 1] = line
end

local width = #lines
assert(lines[1]:len() == width)

-- convert to list of tree positions for each row
local treeRows = {}
for i, line in ipairs(lines) do
    local treeRow = {}
    local x = 0
    while true do
        x = line:find('#', x + 1)
        if x == nil then
            break
        end
        treeRow[#treeRow + 1] = x
    end
    treeRows[i] = treeRow
end

-- part1

local part1 = function(lines, treeRows)
    local res = 0
    for y1 = 1, #lines do
        local row1 = treeRows[y1]
        for ix1, x1 in ipairs(row1) do
            for ix2 = ix1 + 1, #row1 do
                local x2 = row1[ix2]
                local y2 = y1 + (x2 - x1)
                if y2 > #lines then
                    break
                end
                if lines[y2]:sub(x1, x1) == '#' and lines[y2]:sub(x2, x2) == '#' then
                    res = res + 1
                end
            end
        end
    end
    return res
end

local result1 = part1(lines, treeRows)

print("Part1: " .. result1)

-- part 2

local part2 = function(lines, treeRows)
    local res = part1(lines, treeRows)
    -- NOTE: we rerun part1 for the case where y1=y2 for simplicity of part2
    for y1 = 1, #lines do
        local row1 = treeRows[y1]
        for ix1, x1 in ipairs(treeRows[y1]) do
            for y2 = y1 + 1, #lines do
                local row2 = treeRows[y2]
                for ix2 = #row2, 1, -1 do
                    local x2 = row2[ix2]
                    if x2 <= x1 then
                        break
                    end
                    -- calculate x3, y3, x4, y4 from x1, y1, x2, y2, check validity and check trees
                    -- NOTE: since we move x2 from right to left, we can't simply break out for y4 >= #lines
                    local x3 = x1 - y2 + y1;
                    if x3 <= 0 then
                        break
                    end
                    local y4 = y1 + x2 - x3;
                    if y4 <= #lines then
                        local y3 = y1 + x2 - x1;
                        local x4 = x2 - x1 + x3;
                        if lines[y3]:sub(x3, x3) == '#' and lines[y4]:sub(x4, x4) == '#' then
                            res = res + 1
                        end
                    end
                end
            end
        end
    end
    return res
end

local result2 = part2(lines, treeRows)

print("Part2: " .. result2)

