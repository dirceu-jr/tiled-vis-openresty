local cjson = require("cjson.safe")
local vegetation_index = require("tiled_vis.vegetation_index")
local vips_runtime = require("tiled_vis.vips_runtime")

local _M = {}

local DEFAULT_QUALITY = 85

local FORMAT_META = {
    png  = { ext = ".png",  content_type = "image/png" },
    webp = { ext = ".webp", content_type = "image/webp" },
    jpg  = { ext = ".jpg",  content_type = "image/jpeg" },
    jpeg = { ext = ".jpg",  content_type = "image/jpeg" },
}

local function clamp(val, min_v, max_v)
    if val < min_v then return min_v end
    if val > max_v then return max_v end
    return val
end

local function file_exists(path)
    local f = io.open(path, "rb")
    if not f then
        return false
    end
    f:close()
    return true
end

local function first_arg(val)
    if type(val) == "table" then
        val = val[1]
    end
    if val == "" then
        return nil
    end
    return val
end

local function parse_optional_finite_number(val, label)
    if val == nil or val == "" then
        return nil, nil
    end
    local num = tonumber(val)
    if not num or num ~= num or num == math.huge or num == -math.huge then
        return nil, label .. " must be a finite number"
    end
    return num, nil
end

local function get_public_dir()
    local dir = ngx.var.tiled_vis_public_dir
    if dir and dir ~= "" then
        return dir
    end
    return ngx.config.prefix() .. "public"
end

local function send_json(status, payload)
    ngx.status = status
    ngx.header["Content-Type"] = "application/json; charset=utf-8"
    ngx.say(cjson.encode(payload))
    return ngx.exit(status)
end

local function send_binary(status, res)
    ngx.status = status
    ngx.header["Content-Type"] = res.content_type
    ngx.header["Cache-Control"] = "public, max-age=3600"
    ngx.header["X-Image-Width"] = tostring(res.width)
    ngx.header["X-Image-Height"] = tostring(res.height)
    ngx.print(res.body)
    return ngx.exit(status)
end

--- Resolve and validate a relative tile path under image_dir (blocks path traversal).
function _M.resolve_image_path(image_dir, name)
    if type(name) ~= "string" or name == "" then
        return nil, "missing image name"
    end
    if name:find("..", 1, true) or name:find("\\", 1, true) or name:sub(1, 1) == "/" then
        return nil, "invalid image name"
    end
    if not name:match("^[%w%._/%-]+$") then
        return nil, "unsupported characters in image name"
    end

    local base = image_dir:gsub("/+$", "")
    local full_path = base .. "/" .. name
    if not file_exists(full_path) then
        return nil, "image not found"
    end
    return full_path, nil
end

--- Validate output format and return format metadata.
function _M.parse_format(fmt)
    local key = string.lower(tostring(fmt or "png"))
    local meta = FORMAT_META[key]
    if not meta then
        return nil, "unsupported format; expected png, webp, jpg, or jpeg"
    end
    return meta, nil
end

--- Apply a vegetation index and RdYlGn colormap to a tile image under image_dir.
function _M.render_vegetation_index_tile(opts)
    if not vegetation_index.is_supported_index(opts.index) then
        return nil, 400, "unsupported or missing vegetation index"
    end

    local full_path, path_err = _M.resolve_image_path(opts.image_dir, opts.tile)
    if not full_path then
        local status = (path_err == "image not found") and 404 or 400
        return nil, status, path_err
    end

    local meta, fmt_err = _M.parse_format(opts.format or "png")
    if not meta then
        return nil, 400, fmt_err
    end

    local min_val, min_err = parse_optional_finite_number(opts.min, "min")
    if min_err then
        return nil, 400, min_err
    end

    local max_val, max_err = parse_optional_finite_number(opts.max, "max")
    if max_err then
        return nil, 400, max_err
    end

    local ok, rendered = pcall(
        vegetation_index.apply_index,
        opts.index,
        full_path,
        min_val,
        max_val,
        opts.band_order
    )
    if not ok then
        return nil, 500, "failed to apply vegetation index: " .. tostring(rendered)
    end

    local save_opts = { strip = true }
    if meta.ext ~= ".png" then
        save_opts.Q = clamp(tonumber(opts.quality) or DEFAULT_QUALITY, 1, 100)
    end

    local enc_ok, buf = pcall(rendered.write_to_buffer, rendered, meta.ext, save_opts)
    if not enc_ok then
        return nil, 500, "failed to encode vegetation index tile: " .. tostring(buf)
    end

    return {
        body = buf,
        content_type = meta.content_type,
        width = rendered:width(),
        height = rendered:height(),
    }, 200, nil
end

--- GET /health
function _M.health()
    local ok, vips_ver = pcall(vips_runtime.version_string)
    if not ok then
        return send_json(500, {
            status = "error",
            error = tostring(vips_ver),
        })
    end

    return send_json(200, {
        status = "ok",
        openresty_version = ngx.config.nginx_version,
        ngx_lua_version = ngx.config.ngx_lua_version,
        vips_version = vips_ver,
        worker_pid = ngx.worker.pid(),
    })
end

--- GET /vegetation_index?index=<vi>&tile=<path>[&min=<num>&max=<num>&band_order=<RGB|RGN|GRN>&format=<png|webp|jpg>&q=<1-100>]
function _M.vegetation_index()
    local args = ngx.req.get_uri_args()
    local res, status, err = _M.render_vegetation_index_tile({
        image_dir = get_public_dir(),
        tile = first_arg(args.tile),
        index = first_arg(args.index),
        min = first_arg(args.min),
        max = first_arg(args.max),
        band_order = first_arg(args.band_order),
        format = first_arg(args.format) or "png",
        quality = first_arg(args.q),
    })
    if not res then
        return send_json(status, { error = err })
    end
    return send_binary(200, res)
end

return _M
