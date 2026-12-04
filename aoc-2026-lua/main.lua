#!/usr/bin/env lua

for day = 1, 12 do
    local dirName = string.format("day%02d", day)
    local fileName = dirName .. "/" .. dirName .. ".lua"
    local f = io.open(fileName)
    if f ~= nil then
        f:close()
        print(string.format("Day %02d", day))

        local modName = dirName .. "." .. dirName
        require(modName)

        print("")
    end
end
