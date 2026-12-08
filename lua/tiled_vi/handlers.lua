local cjson = require("cjson.safe")
local tile_service = require("tiled_vi.tile_service")
local vips_runtime = require("tiled_vi.vips_runtime")

local _M = {}

local function get_image_dir()
    local dir = ngx.var.tiled_vi_image_dir
    if dir and dir ~= "" then
        return dir
    end
    return ngx.config.prefix() .. "images"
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

--- GET /info/<image>
function _M.info()
    local args = ngx.req.get_uri_args()
    local name = ngx.var.image_name
    local tile_size = args.tile_size and tonumber(args.tile_size) or nil
    if args.tile_size and (not tile_size or tile_size < 16 or tile_size > 2048 or tile_size ~= math.floor(tile_size)) then
        return send_json(400, { error = "tile_size must be an integer between 16 and 2048" })
    end

    local info, status, err = tile_service.get_info(get_image_dir(), name, tile_size)
    if not info then
        return send_json(status, { error = err })
    end
    return send_json(200, info)
end

--- GET /tiles/<image>/<z>/<x>/<y>.<ext>
function _M.tile()
    local args = ngx.req.get_uri_args()
    local tile_size = args.tile_size and tonumber(args.tile_size) or nil
    if args.tile_size and (not tile_size or tile_size < 16 or tile_size > 2048 or tile_size ~= math.floor(tile_size)) then
        return send_json(400, { error = "tile_size must be an integer between 16 and 2048" })
    end

    local res, status, err = tile_service.render_tile({
        image_dir = get_image_dir(),
        name = ngx.var.image_name,
        z = ngx.var.tile_z,
        x = ngx.var.tile_x,
        y = ngx.var.tile_y,
        format = ngx.var.tile_ext,
        tile_size = tile_size,
        quality = args.q,
        pad = args.pad ~= "0" and args.pad ~= "false",
    })
    if not res then
        return send_json(status, { error = err })
    end
    return send_binary(200, res)
end

--- GET /images/<image>?w=&h=&fmt=&q=
function _M.transform()
    local args = ngx.req.get_uri_args()
    local name = ngx.var.image_name

    if not args.w and not args.h and not args.fmt and not args.q then
        local full_path, err = tile_service.resolve_image_path(get_image_dir(), name)
        if not full_path then
            return send_json(404, { error = err })
        end
        return ngx.exec("@raw_images")
    end

    local default_fmt = name and name:match("%.([%a%d]+)$") or "webp"

    local res, status, err = tile_service.transform_image({
        image_dir = get_image_dir(),
        name = name,
        width = args.w,
        height = args.h,
        format = args.fmt or default_fmt,
        quality = args.q,
    })
    if not res then
        return send_json(status, { error = err })
    end
    return send_binary(200, res)
end

return _M
