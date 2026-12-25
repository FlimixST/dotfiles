--!strict

local fs = require("@hati/fs")
local process = require("@hati/process")
local time = require("@hati/time")

local paths = require("../../lib/paths")
local text = require("../../lib/text")

local lens = {}

local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

function lens.base64_encode(data: string): string
    local len = #data
    if len == 0 then
        return ""
    end
    local out = table.create(math.ceil(len / 3))
    local idx = 1
    local i = 1
    while i <= len do
        local b1 = string.byte(data, i)
        local b2 = if i + 1 <= len then string.byte(data, i + 1) else 0
        local b3 = if i + 2 <= len then string.byte(data, i + 2) else 0
        local n = bit32.bor(bit32.lshift(b1, 16), bit32.lshift(b2, 8), b3)
        local c1 = bit32.band(bit32.rshift(n, 18), 0x3f) + 1
        local c2 = bit32.band(bit32.rshift(n, 12), 0x3f) + 1
        local c3 = bit32.band(bit32.rshift(n, 6), 0x3f) + 1
        local c4 = bit32.band(n, 0x3f) + 1
        if i + 2 <= len then
            out[idx] = B64_CHARS:sub(c1, c1)
                .. B64_CHARS:sub(c2, c2)
                .. B64_CHARS:sub(c3, c3)
                .. B64_CHARS:sub(c4, c4)
        elseif i + 1 <= len then
            out[idx] = B64_CHARS:sub(c1, c1)
                .. B64_CHARS:sub(c2, c2)
                .. B64_CHARS:sub(c3, c3)
                .. "="
        else
            out[idx] = B64_CHARS:sub(c1, c1)
                .. B64_CHARS:sub(c2, c2)
                .. "=="
        end
        idx += 1
        i += 3
    end
    return table.concat(out)
end

function lens.open(png_path: string)
    local raw = fs.read(png_path)
    pcall(fs.remove, png_path)
    if raw == nil or #raw == 0 then
        -- CLI: notify-send - report unreadable screenshot for Google Lens
        process.spawn({ "notify-send", "-a", "hati", "Google Lens", "Could not read screenshot" })
        return
    end

    local encoded = lens.base64_encode(raw)
    local page = paths.runtime
        .. "/hati-lens-"
        .. tostring(os.time())
        .. "-"
        .. tostring(math.random(1000, 9999))
        .. ".html"

    -- Submit from a local handoff page so Lens uses the active browser session.
    local html = '<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n'
        .. '<meta name="color-scheme" content="light dark">\n<title>Google Lens</title>\n</head>\n<body>\n'
        .. "<noscript>Google Lens requires JavaScript.</noscript>\n"
        .. '<form method="post" enctype="multipart/form-data" action="https://lens.google.com/v3/upload" hidden>\n'
        .. '    <input type="file" name="encoded_image">\n</form>\n'
        .. '<script id="crop" type="application/octet-stream">'
        .. encoded
        .. "</script>\n<script>\n"
        .. "if (!history.state?.submitted) {\n"
        .. "    try {\n"
        .. "        const decoded = atob(document.getElementById('crop').textContent);\n"
        .. "        const bytes = new Uint8Array(decoded.length);\n"
        .. "        for (let i = 0; i < bytes.length; i++) bytes[i] = decoded.charCodeAt(i);\n"
        .. "        const png = new DataView(bytes.buffer);\n"
        .. "        if (png.getUint32(0) !== 0x89504e47 || png.getUint32(4) !== 0x0d0a1a0a) throw new Error('Invalid PNG');\n"
        .. "        const transfer = new DataTransfer();\n"
        .. "        transfer.items.add(new File([bytes], 'screenshot.png', {type: 'image/png'}));\n"
        .. "        const form = document.querySelector('form');\n"
        .. "        form.elements.encoded_image.files = transfer.files;\n"
        .. "        const endpoint = new URL(form.action);\n"
        .. "        endpoint.search = new URLSearchParams({\n"
        .. "            ep: 'cntpubb', hl: navigator.language, st: Date.now(),\n"
        .. "            re: 'df', s: '4', vph: png.getUint32(20), vpw: png.getUint32(16),\n"
        .. "        });\n"
        .. "        form.action = endpoint.href;\n"
        .. "        history.replaceState({submitted: true}, '');\n"
        .. "        form.submit();\n"
        .. "    } catch {\n"
        .. "        document.body.textContent = 'Could not start Google Lens.';\n"
        .. "    }\n"
        .. "}\n</script>\n</body>\n</html>\n"

    local ok = pcall(fs.write, page, html)
    if not ok then
        -- CLI: notify-send - report failed handoff file creation
        process.spawn({ "notify-send", "-a", "hati", "Google Lens", "Could not create handoff page" })
        return
    end

    local quoted = text.shell_quote(page)
    local open_cmd = 'b=$(xdg-settings get default-web-browser 2>/dev/null); '
        .. 'if [ -n "$b" ] && gtk-launch -- "$b" '
        .. quoted
        .. ' 2>/dev/null; then exit 0; fi; '
        .. 'f=$(xdg-mime query default x-scheme-handler/https 2>/dev/null); '
        .. 'if [ -n "$f" ] && gtk-launch -- "$f" '
        .. quoted
        .. ' 2>/dev/null; then exit 0; fi; '
        .. "xdg-open "
        .. quoted
    -- CLI: gtk-launch, xdg-open - open Google Lens handoff page in default browser
    process.spawn({ "sh", "-c", open_cmd })

    time.after(120000, function()
        pcall(fs.remove, page)
    end)
end

return lens
