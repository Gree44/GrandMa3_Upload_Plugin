-- AudioImport Plugin for grandMA3
-- Search a user-defined folder for audio files and import them into the grandMA3 sounds library.

local AUDIO_EXT = { wav=true, mp3=true, ogg=true, aiff=true, aif=true, flac=true, m4a=true }
local PAGE_SIZE = 25

-- ───────────────────────────────────────────────────────────── helpers ──────

local function sep()
    return GetPathSeparator()
end

local function isAudioFile(name)
    local ext = name:match("%.([^%.]+)$")
    return ext ~= nil and AUDIO_EXT[ext:lower()] == true
end

local function basename(path)
    return path:match("[^/\\]+$") or path
end

local function trim(s)
    return s:match("^%s*(.-)%s*$")
end

-- ─────────────────────────────────────────────────────────── config I/O ────

local function configPath()
    return GetPath("shows") .. sep() .. ".audioimport_config"
end

local function loadConfig()
    local f = io.open(configPath(), "r")
    if not f then return nil end
    local v = trim(f:read("*all"))
    f:close()
    return v ~= "" and v or nil
end

local function saveConfig(path)
    local f = io.open(configPath(), "w")
    if not f then
        Printf("AudioImport: warning – could not save config to %s", configPath())
        return
    end
    f:write(path)
    f:close()
end

-- ──────────────────────────────────────────────────────────── file scan ─────

-- Recursive scan using io.popen (fast, handles large trees).
local function scanViaPopen(searchPath)
    local results = {}
    local isWin = HostOS() == "windows"
    local cmd
    if isWin then
        cmd = 'dir /b /s /a:-d "' .. searchPath .. '" 2>nul'
    else
        local escaped = searchPath:gsub('"', '\\"')
        cmd = 'find "' .. escaped .. '" -type f 2>/dev/null'
    end
    local handle = io.popen(cmd)
    if not handle then error("popen unavailable") end
    for line in handle:lines() do
        line = trim(line)
        if line ~= "" and isAudioFile(line) then
            results[#results + 1] = line
        end
    end
    handle:close()
    return results
end

-- Recursive scan using DirList (fallback when popen is sandboxed).
local function scanViaDirList(path, results, depth)
    if depth > 12 then return end
    local entries = DirList(path)
    if not entries then return end
    local s = sep()
    for _, e in pairs(entries) do
        if e.name ~= "." and e.name ~= ".." then
            local full = path .. s .. e.name
            if isAudioFile(e.name) then
                results[#results + 1] = full
            else
                -- Attempt descent; DirList returns nil for regular files.
                local sub = DirList(full)
                if sub then
                    scanViaDirList(full, results, depth + 1)
                end
            end
        end
    end
end

local function scanFiles(searchPath)
    local ok, result = pcall(scanViaPopen, searchPath)
    if ok then return result end
    -- popen failed or is not available – fall back to DirList
    local results = {}
    scanViaDirList(searchPath, results, 0)
    return results
end

-- ──────────────────────────────────────────────────────── sounds folder ─────

local function findGma3Dir(maBase)
    local s = sep()
    local entries = DirList(maBase .. s .. "MALightingTechnology")
    if not entries then return nil end
    local best
    for _, e in pairs(entries) do
        if e.name:match("^gma3") then
            if not best or e.name > best then best = e.name end
        end
    end
    if not best then return nil end
    return maBase .. s .. "MALightingTechnology" .. s .. best
end

local function getSoundsPath()
    local s = sep()
    -- Try the built-in GetPath first – MA may expose this directly.
    for _, key in ipairs({ "sounds", "media" }) do
        local p = GetPath(key)
        -- GetPath returns the key itself when unknown, so check it looks like a real path.
        if p and p ~= key and p ~= "" then
            if key == "media" then p = p .. s .. "sounds" end
            return p
        end
    end
    -- Derive from OS environment.
    local base
    if HostOS() == "windows" then
        base = os.getenv("PROGRAMDATA") or "C:\\ProgramData"
    else
        base = os.getenv("HOME") or ""
    end
    local gma3Dir = findGma3Dir(base)
    if not gma3Dir then return nil end
    return gma3Dir .. s .. "shared" .. s .. "media" .. s .. "sounds"
end

-- ──────────────────────────────────────────────────────────── file copy ─────

local function copyFile(srcPath, dstDir, filename)
    local dstPath = dstDir .. sep() .. filename
    if FileExists(dstPath) then
        local res = MessageBox({
            title   = "File Already Exists",
            message = '"' .. filename .. '" is already in the sounds library.\n\nOverwrite?',
            commands = {
                { value = 1, name = "Overwrite" },
                { value = 0, name = "Cancel"    },
            },
        })
        if not res.success or res.result ~= 1 then
            return false, "cancelled"
        end
    end
    local src = io.open(srcPath, "rb")
    if not src then return false, "Cannot read source:\n" .. srcPath end
    local data = src:read("*all")
    src:close()
    local dst = io.open(dstPath, "wb")
    if not dst then return false, "Cannot write to sounds folder:\n" .. dstPath end
    dst:write(data)
    dst:close()
    return true
end

-- ──────────────────────────────────────────────────────────────── UI ────────

local function filterFiles(files, query)
    if not query or query == "" then return files end
    local q = query:lower()
    local out = {}
    for _, path in ipairs(files) do
        if basename(path):lower():find(q, 1, true) then
            out[#out + 1] = path
        end
    end
    return out
end

-- Returns "import" | "changeFolder" | "newSearch" | nil (cancel)
local function showChooser(files, query)
    local filtered = filterFiles(files, query)
    local totalPages = math.max(1, math.ceil(#filtered / PAGE_SIZE))
    local page = 1

    while true do
        -- Build the file list for this page.
        local offset = (page - 1) * PAGE_SIZE
        local pageFiles = {}
        for i = 1 + offset, math.min(#filtered, PAGE_SIZE + offset) do
            pageFiles[#pageFiles + 1] = filtered[i]
        end

        -- Selector values.
        local selValues = {}
        for i, path in ipairs(pageFiles) do
            selValues[#selValues + 1] = { name = basename(path), value = i }
        end

        -- Status line.
        local status
        if #filtered == 0 then
            status = "No audio files found"
            if query and query ~= "" then
                status = status .. ' matching "' .. query .. '"'
            end
        else
            local suffix = (query and query ~= "") and (' matching "' .. query .. '"') or ""
            status = string.format("%d file(s) found%s  |  Page %d / %d", #filtered, suffix, page, totalPages)
        end

        -- Build command buttons.
        local cmds = {}
        if #filtered > 0 then
            cmds[#cmds + 1] = { value = 1, name = "Import Selected" }
        end
        cmds[#cmds + 1] = { value = 5, name = "New Search" }
        if page < totalPages then cmds[#cmds + 1] = { value = 2, name = "Next Page"  } end
        if page > 1          then cmds[#cmds + 1] = { value = 3, name = "Prev Page"  } end
        cmds[#cmds + 1] = { value = 4, name = "Change Folder" }
        cmds[#cmds + 1] = { value = 0, name = "Cancel"        }

        local dlg = {
            title    = "AudioImport – Select a File",
            message  = status,
            commands = cmds,
        }
        if #selValues > 0 then
            dlg.selectors = {{
                name          = "File",
                selectedValue = 1,
                type          = 1,  -- radio
                values        = selValues,
            }}
        end

        local res = MessageBox(dlg)

        if not res.success or res.result == 0 then
            return nil  -- cancel
        elseif res.result == 2 then
            page = page + 1
        elseif res.result == 3 then
            page = page - 1
        elseif res.result == 4 then
            return "changeFolder"
        elseif res.result == 5 then
            return "newSearch"
        elseif res.result == 1 then
            local idx = res.selectors and res.selectors["File"]
            if not idx then
                MessageBox({ title="No Selection", message="Please select a file first.", commands={{value=1,name="OK"}} })
                -- stay in loop
            else
                local selectedPath = pageFiles[idx]
                local filename     = basename(selectedPath)
                local soundsPath   = getSoundsPath()

                if not soundsPath then
                    MessageBox({
                        title   = "Destination Not Found",
                        message = "Could not locate the grandMA3 sounds folder automatically.\n\nPlease copy the file manually to:\n<gma3_library>/shared/media/sounds",
                        commands = {{ value=1, name="OK" }},
                    })
                    return nil
                end

                local ok, err = copyFile(selectedPath, soundsPath, filename)
                if ok then
                    MessageBox({
                        title   = "Import Successful",
                        message = '"' .. filename .. '" has been added to the sounds library.\n\nFolder:\n' .. soundsPath,
                        commands = {{ value=1, name="OK" }},
                    })
                else
                    MessageBox({
                        title   = "Import Failed",
                        message = "Could not import the file:\n\n" .. (err or "Unknown error"),
                        commands = {{ value=1, name="OK" }},
                    })
                end
                return "done"
            end
        end
    end
end

-- ─────────────────────────────────────────────────────────── entry point ────

local searchPath = loadConfig()

::mainLoop::
-- ── Step 1: ask for search folder if not set ──────────────────────────────
if not searchPath then
    local input = TextInput("Audio Search Folder", searchPath or "")
    if input == nil or trim(input) == "" then
        Printf("AudioImport: cancelled.")
        return
    end
    searchPath = trim(input)

    -- Validate the path.
    local entries = DirList(searchPath)
    if not entries then
        MessageBox({
            title   = "Invalid Folder",
            message = "The folder could not be accessed:\n" .. searchPath .. "\n\nPlease check the path and try again.",
            commands = {{ value=1, name="OK" }},
        })
        searchPath = nil
        goto mainLoop
    end
    saveConfig(searchPath)
end

-- ── Step 2: search query ──────────────────────────────────────────────────
local query = TextInput("Search audio files (empty = show all)", "")
if query == nil then
    Printf("AudioImport: cancelled.")
    return
end
query = trim(query)

-- ── Step 3: scan ──────────────────────────────────────────────────────────
local allFiles = scanFiles(searchPath)

-- ── Step 4: choose & import ───────────────────────────────────────────────
local action = showChooser(allFiles, query)

if action == "changeFolder" then
    searchPath = nil
    saveConfig("")
    goto mainLoop
elseif action == "newSearch" then
    -- keep searchPath, go back to query step
    goto mainLoop
end
-- "done" or nil (cancel) → fall through and exit
