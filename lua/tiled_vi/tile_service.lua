local vips_runtime = require("tiled_vi.vips_runtime")

local _M = {}

local DEFAULT_TILE_SIZE = 256
local DEFAULT_QUALITY = 85
local MAX_OUTPUT_DIMENSION = 4096

local FORMAT_META = {
    webp = { ext = ".webp", content_type = "image/webp", has_alpha = true },
    png  = { ext = ".png",  content_type = "image/png",  has_alpha = true },
    jpg  = { ext = ".jpg",  content_type = "image/jpeg", has_alpha = false },
    jpeg = { ext = ".jpg",  content_type = "image/jpeg", has_alpha = false },
}

local function log2(x)
    return math.log(x) / math.log(2)
end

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

--- Resolve and validate an image filename under image_dir (blocks path traversal).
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
    local key = string.lower(tostring(fmt or "webp"))
    local meta = FORMAT_META[key]
    if not meta then
        return nil, "unsupported format; expected webp, png, jpg, or jpeg"
    end
    return meta, nil
end

--- Compute pyramid zoom bounds for an image.
function _M.compute_pyramid(width, height, tile_size)
    tile_size = tile_size or DEFAULT_TILE_SIZE
    local max_dim = math.max(width, height)
    if max_dim <= tile_size then
        return {
            tile_size = tile_size,
            max_zoom = 0,
        }
    end
    return {
        tile_size = tile_size,
        max_zoom = math.ceil(log2(max_dim / tile_size)),
    }
end

local function encode_image(img, meta, quality)
    local opts = { strip = true }
    if meta.ext ~= ".png" then
        opts.Q = clamp(tonumber(quality) or DEFAULT_QUALITY, 1, 100)
    end
    return img:write_to_buffer(meta.ext, opts)
end

--- Inspect image dimensions and tile pyramid metadata.
function _M.get_info(image_dir, name, tile_size)
    local full_path, err = _M.resolve_image_path(image_dir, name)
    if not full_path then
        return nil, 404, err
    end

    local vips = vips_runtime.get_vips()
    local ok, img = pcall(vips.Image.new_from_file, full_path, { access = "sequential" })
    if not ok then
        return nil, 500, "failed to open image: " .. tostring(img)
    end

    local w, h = img:size()
    local pyramid = _M.compute_pyramid(w, h, tile_size)

    return {
        name = name,
        width = w,
        height = h,
        bands = img:bands(),
        tile_size = pyramid.tile_size,
        max_zoom = pyramid.max_zoom,
    }, 200, nil
end

--- Render a pyramid tile (z/x/y) at tile_size, padding edge tiles to tile_size when pad=true.
function _M.render_tile(opts)
    local full_path, path_err = _M.resolve_image_path(opts.image_dir, opts.name)
    if not full_path then
        return nil, 404, path_err
    end

    local meta, fmt_err = _M.parse_format(opts.format)
    if not meta then
        return nil, 400, fmt_err
    end

    local z = tonumber(opts.z)
    local x = tonumber(opts.x)
    local y = tonumber(opts.y)
    if not z or not x or not y or z < 0 or x < 0 or y < 0
        or z ~= math.floor(z) or x ~= math.floor(x) or y ~= math.floor(y) then
        return nil, 400, "tile coordinates z, x, y must be non-negative integers"
    end

    local tile_size = opts.tile_size or DEFAULT_TILE_SIZE
    local vips = vips_runtime.get_vips()

    local load_ok, src = pcall(vips.Image.new_from_file, full_path)
    if not load_ok then
        return nil, 500, "failed to load image: " .. tostring(src)
    end

    local src_w, src_h = src:size()
    local pyramid = _M.compute_pyramid(src_w, src_h, tile_size)
    if z > pyramid.max_zoom then
        return nil, 404, "zoom level exceeds max_zoom"
    end

    local scale = 2 ^ (z - pyramid.max_zoom)
    local level_img = src
    if scale < 1 then
        level_img = src:resize(scale)
    end

    local lw, lh = level_img:size()
    local left = x * tile_size
    local top = y * tile_size
    if left >= lw or top >= lh then
        return nil, 404, "tile coordinates out of bounds"
    end

    local crop_w = math.min(tile_size, lw - left)
    local crop_h = math.min(tile_size, lh - top)
    local tile = level_img:extract_area(left, top, crop_w, crop_h)

    if opts.pad ~= false and (crop_w < tile_size or crop_h < tile_size) then
        if meta.has_alpha and not tile:hasalpha() then
            tile = tile:bandjoin(255)
        end
        local bg = meta.has_alpha and 0 or 255
        tile = tile:embed(0, 0, tile_size, tile_size, {
            extend = "background",
            background = bg,
        })
    end

    local enc_ok, buf = pcall(encode_image, tile, meta, opts.quality)
    if not enc_ok then
        return nil, 500, "failed to encode tile: " .. tostring(buf)
    end

    return {
        body = buf,
        content_type = meta.content_type,
        width = tile:width(),
        height = tile:height(),
    }, 200, nil
end

--- Resize/convert a full image on the fly.
function _M.transform_image(opts)
    local full_path, path_err = _M.resolve_image_path(opts.image_dir, opts.name)
    if not full_path then
        return nil, 404, path_err
    end

    local meta, fmt_err = _M.parse_format(opts.format)
    if not meta then
        return nil, 400, fmt_err
    end

    local w = opts.width and tonumber(opts.width) or nil
    local h = opts.height and tonumber(opts.height) or nil
    if (opts.width and (not w or w <= 0 or w > MAX_OUTPUT_DIMENSION))
        or (opts.height and (not h or h <= 0 or h > MAX_OUTPUT_DIMENSION)) then
        return nil, 400, "w and h must be positive integers up to " .. MAX_OUTPUT_DIMENSION
    end

    local vips = vips_runtime.get_vips()
    local load_ok, img = pcall(vips.Image.new_from_file, full_path, { access = "sequential" })
    if not load_ok then
        return nil, 500, "failed to load image: " .. tostring(img)
    end

    if w or h then
        local target_w = w and math.floor(w) or MAX_OUTPUT_DIMENSION
        local thumb_opts = {}
        if h then
            thumb_opts.height = math.floor(h)
        end
        img = img:thumbnail_image(target_w, thumb_opts)
    end

    local enc_ok, buf = pcall(encode_image, img, meta, opts.quality)
    if not enc_ok then
        return nil, 500, "failed to encode image: " .. tostring(buf)
    end

    return {
        body = buf,
        content_type = meta.content_type,
        width = img:width(),
        height = img:height(),
    }, 200, nil
end

return _M
