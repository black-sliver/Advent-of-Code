#!/usr/bin/env lua

local args = {...}
local input = "input.txt" -- assume in current working directory
if args[2] and args[2]:sub(-4):lower() == ".lua" then -- assume required
    input = args[2]:gsub("^(.*[\\/])(.*)$", "%1input.txt") -- input relative to lua file
end

local tryMatch = function(barcode, len)
    for i = 1, len do
        local c = barcode:sub(i, i)
        local j = i + len
        while j <= #barcode do
            local d = barcode:sub(j, j)
            if c == '?' then
                c = d
            elseif d ~= '?' and d ~= c then
                return false
            end
            j = j + len
        end
    end
    return true;
end

local getShortestInstruction = function(barcode)
    if #barcode == 0 then
        return 0
    end
    for i = 1, #barcode - 1 do
        if tryMatch(barcode, i) then
            return i
        end
    end
    return #barcode
end


-- part 1

local result1 = 0

for line in io.lines(input) do
    result1 = result1 + getShortestInstruction(line)
end

print("Part1: " .. result1)

-- part2

local f = io.open(input, "r")
local input2 = f:read("*all"):gsub("\n", ""):gsub("\r", "")
f:close()
result2 = getShortestInstruction(input2)

print("Part2: " .. result2)
