local ffi = require("ffi")
local cjson = require("cjson.safe")
local colormaps = require("tiled_vis.colormaps")
local vips_runtime = require("tiled_vis.vips_runtime")

local _M = {}

_M.HISTOGRAM_BINS = 256
_M.HISTOGRAM_SMOOTH_SIGMA = 2.5
_M.HISTOGRAM_LOW_PERCENTILE = 0.005
_M.HISTOGRAM_HIGH_PERCENTILE = 0.995
_M.CLIP_LOW_PERCENTILE = 0.03
_M.CLIP_HIGH_PERCENTILE = 0.97

_M.INDICES_BY_TYPE = {
    rgb = { "vari", "gli", "ior", "ngri" },
    nir = { "ndvi", "savi", "mnli", "osavi", "bai", "msr", "rdvi", "tdvi", "lai" },
}

-- Anchor function to keep FFI cdata buffers alive across pointer iteration.
local function keep_alive(...)
    return ...
end

local function is_finite(v)
    return v == v and v ~= math.huge and v ~= -math.huge
end

local function file_exists(path)
    local f = io.open(path, "rb")
    if not f then
        return false
    end
    f:close()
    return true
end

local function round2(x)
    return math.floor(x * 100 + 0.5) / 100
end

local function normalize_index_name(name)
    if type(name) ~= "string" then
        return nil
    end
    return string.lower(name):gsub("%-", "_")
end

function _M.bandsplit(image, band_order)
    local bands = image:bandsplit()
    if #bands < 3 then
        error("image must have at least 3 bands")
    end
    if band_order == "GRN" then
        return bands[2], bands[1], bands[3], bands[4]
    end
    return bands[1], bands[2], bands[3], bands[4]
end

local INDICES = {}

function INDICES.vari(image, band_order)
    local r, g, b, alpha = _M.bandsplit(image, band_order)
    local index = (g - r) / (g + r - b)
    return alpha, index
end

function INDICES.ndvi(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    local index = (nir - r) / (nir + r)
    return alpha, index
end

function INDICES.bai(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    local index = (((r - 0.1) ^ 2) + ((nir - 0.06) ^ 2)) ^ -1
    return alpha, index
end

function INDICES.gli(image, band_order)
    local r, g, b, alpha = _M.bandsplit(image, band_order)
    local index = ((g * 2) - r - b) / ((g * 2) + r + b)
    return alpha, index
end

function INDICES.gndvi(image, band_order)
    local _, g, nir, alpha = _M.bandsplit(image, band_order)
    local index = (nir - g) / (nir + g)
    return alpha, index
end

function INDICES.ior(image, band_order)
    local r, _, b, alpha = _M.bandsplit(image, band_order)
    local index = r / b
    return alpha, index
end

function INDICES.savi(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    local l = 0.5
    local index = ((nir - r) / (nir + r + l)) * (1 + l)
    return alpha, index
end

function INDICES.mnli(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    local l = 0.5
    local index = (((nir ^ 2) - r) * (1 + l)) / ((nir ^ 2) + r + l)
    return alpha, index
end

function INDICES.msr(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    local ratio = nir / r
    local index = (ratio - 1) / ((ratio ^ 0.5) + 1)
    return alpha, index
end

function INDICES.rdvi(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    local index = (nir - r) / ((nir + r) ^ 0.5)
    return alpha, index
end

function INDICES.tdvi(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    local index = ((nir - r) * 1.5) / (((nir ^ 2) + r + 0.5) ^ 0.5)
    return alpha, index
end

function INDICES.osavi(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    local y = 0.16
    local index = ((nir - r) / (nir + r + y)) * (1 + y)
    return alpha, index
end

function INDICES.ngri(image, band_order)
    local r, g, _, alpha = _M.bandsplit(image, band_order)
    local index = (g - r) / (g + r)
    return alpha, index
end

function INDICES.lai(image, band_order)
    local r, _, nir, alpha = _M.bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    local l = 0.5
    local savi = ((nir - r) / (nir + r + l)) * (1 + l)
    local index = -(((-savi + 0.69) / 0.59):log()) / 0.91
    return alpha, index
end

function INDICES.evi(image, band_order)
    local r, b, nir, alpha = _M.bandsplit(image, band_order)
    r = r / 255.0
    b = b / 255.0
    nir = nir / 255.0

    local gc = 2.5
    local l = 1.0
    local c1 = 6.0
    local c2 = 7.5
    local index = ((nir - r) * gc) / (nir + (r * c1) - (b * c2) + l)
    return alpha, index
end

function INDICES.grvi(image, band_order)
    local _, g, nir, alpha = _M.bandsplit(image, band_order)
    local index = nir / g
    return alpha, index
end

function INDICES.ndwi(image, band_order)
    local _, g, nir, alpha = _M.bandsplit(image, band_order)
    local index = (g - nir) / (g + nir)
    return alpha, index
end

function INDICES.cvi(image, band_order)
    local r, g, nir, alpha = _M.bandsplit(image, band_order)
    local index = (nir * r) / (g ^ 2)
    return alpha, index
end

function INDICES.ci_g(image, band_order)
    local _, g, nir, alpha = _M.bandsplit(image, band_order)
    local index = (nir / g) - 1
    return alpha, index
end

_M.INDICES = INDICES

function _M.is_supported_index(index_name)
    local key = normalize_index_name(index_name)
    return key ~= nil and INDICES[key] ~= nil
end

function _M.rdylgn_lut_image()
    return colormaps.rdylgn_lut_image()
end

--- Extract finite pixel values from a single-band result image, excluding transparent pixels (alpha <= 0).
function _M.finite_values(result, alpha)
    local ptr, byte_size = result:cast("float"):write_to_memory_ptr()
    local n = math.floor(byte_size / 4)
    local vals = ffi.cast("const float *", ptr)

    local filtered = {}
    local count = 0

    if alpha == nil then
        for i = 0, n - 1 do
            local v = vals[i]
            if is_finite(v) then
                count = count + 1
                filtered[count] = v
            end
        end
        keep_alive(ptr)
        return filtered
    end

    local aptr, abytes = alpha:cast("float"):write_to_memory_ptr()
    local an = math.floor(abytes / 4)
    local avals = ffi.cast("const float *", aptr)
    local len = math.min(n, an)

    for i = 0, len - 1 do
        local v = vals[i]
        if avals[i] > 0 and is_finite(v) then
            count = count + 1
            filtered[count] = v
        end
    end

    keep_alive(ptr, aptr)
    return filtered
end

function _M.percentile(sorted_values, p)
    local len = #sorted_values
    if len == 0 then
        return nil
    end
    if len == 1 then
        return sorted_values[1]
    end

    local rank = p * (len - 1)
    local lower = math.floor(rank)
    local upper = math.ceil(rank)
    local weight = rank - lower
    local v_low = sorted_values[lower + 1]
    local v_high = sorted_values[upper + 1]
    return v_low + (v_high - v_low) * weight
end

function _M.smooth_histogram(freqs, sigma)
    sigma = sigma or _M.HISTOGRAM_SMOOTH_SIGMA
    local n = #freqs
    if n == 0 or sigma <= 0 then
        return freqs
    end

    local radius = math.ceil(sigma * 3)
    local weights = {}
    local two_sigma_sq = 2.0 * sigma * sigma
    for d = -radius, radius do
        weights[d] = math.exp(-(d * d) / two_sigma_sq)
    end

    local smoothed = {}
    for i = 1, n do
        local sum = 0.0
        local wsum = 0.0
        for d = -radius, radius do
            local j = i + d
            if j >= 1 and j <= n then
                local w = weights[d]
                sum = sum + freqs[j] * w
                wsum = wsum + w
            end
        end
        smoothed[i] = round2(sum / wsum)
    end

    return smoothed
end

function _M.build_histogram(values, min, max, bins)
    bins = bins or _M.HISTOGRAM_BINS
    local freqs = {}
    for i = 1, bins do
        freqs[i] = 0
    end
    if #values == 0 or min == nil or max == nil then
        return freqs
    end

    local span = max - min
    if span <= 0.0 then
        freqs[1] = #values
        return freqs
    end

    for i = 1, #values do
        local v = values[i]
        if v >= min and v <= max then
            local bin = math.floor(((v - min) / span) * bins)
            if bin >= bins then
                bin = bins - 1
            end
            freqs[bin + 1] = freqs[bin + 1] + 1
        end
    end

    return _M.smooth_histogram(freqs)
end

function _M.prepare_minmax(result, min, max, alpha)
    if min == nil or max == nil then
        local values = _M.finite_values(result, alpha)
        local result_min, result_max
        if #values > 0 then
            result_min = values[1]
            result_max = values[1]
            for i = 2, #values do
                local v = values[i]
                if v < result_min then result_min = v end
                if v > result_max then result_max = v end
            end
        end
        min = (min == nil) and (result_min or 0.0) or tonumber(min)
        max = (max == nil) and (result_max or 0.0) or tonumber(max)
    else
        min = tonumber(min)
        max = tonumber(max)
    end

    return min, max
end

--- Compute display range, clipped range, and smoothed 256-bin histogram for an image file.
function _M.index_statistics(index_name, filename, band_order)
    local key = normalize_index_name(index_name)
    local fn = key and INDICES[key]
    if not fn then
        error("unsupported vegetation index: " .. tostring(index_name))
    end

    local vips = vips_runtime.get_vips()
    local image = vips.Image.new_from_file(filename)
    local alpha, result = fn(image, band_order)

    local sorted_result = _M.finite_values(result, alpha)
    table.sort(sorted_result)

    local display_min = _M.percentile(sorted_result, _M.HISTOGRAM_LOW_PERCENTILE)
    local display_max = _M.percentile(sorted_result, _M.HISTOGRAM_HIGH_PERCENTILE)

    local clipped_min = _M.percentile(sorted_result, _M.CLIP_LOW_PERCENTILE)
    local clipped_max = _M.percentile(sorted_result, _M.CLIP_HIGH_PERCENTILE)

    if display_min ~= nil and display_max ~= nil and clipped_min ~= nil and clipped_max ~= nil then
        local clip_span = clipped_max - clipped_min
        if clip_span > 0 then
            local margin = clip_span * 0.35
            display_min = math.max(display_min, clipped_min - margin)
            display_max = math.min(display_max, clipped_max + margin)
        end
    end

    if display_min ~= nil and display_max ~= nil and display_min >= display_max then
        display_min = sorted_result[1]
        display_max = sorted_result[#sorted_result]
    end

    local freqs_256 = _M.build_histogram(sorted_result, display_min, display_max, _M.HISTOGRAM_BINS)

    return {
        min = display_min,
        max = display_max,
        clipped_min = clipped_min,
        clipped_max = clipped_max,
        histogram_256 = freqs_256,
    }
end

--- Apply a vegetation index and RdYlGn colormap to a vips Image or image file path.
function _M.apply_index(index_name, image, min, max, band_order)
    local key = normalize_index_name(index_name)
    local fn = key and INDICES[key]
    if not fn then
        error("unsupported vegetation index: " .. tostring(index_name))
    end

    local vips = vips_runtime.get_vips()
    if not vips.Image.is_Image(image) then
        image = vips.Image.new_from_file(image)
    end

    local alpha, result = fn(image, band_order)
    min, max = _M.prepare_minmax(result, min, max, alpha)

    local span = max - min
    if span == 0 then
        result = result:new_from_image(0):cast("uchar")
    else
        -- Scale index values into [0, 255]; values outside [min, max] clip via maplut.
        result = ((result - min) / span) * 255
    end

    local rgb = result:maplut(_M.rdylgn_lut_image())
    if alpha == nil then
        return rgb
    end
    return rgb:bandjoin(alpha)
end

--- Resize an orthophoto to 500px width (lanczos3) if the thumbnail does not already exist.
function _M.resize_image(filename, thumb_filename)
    if file_exists(thumb_filename) then
        return thumb_filename
    end

    local vips = vips_runtime.get_vips()
    local image = vips.Image.new_from_file(filename)
    local scale = 500.0 / image:width()
    local resized = image:resize(scale, { kernel = "lanczos3" })
    resized:write_to_file(thumb_filename)
    return thumb_filename
end

local function format_statistics_json(stats)
    local hist_parts = {}
    for i = 1, #stats.histogram_256 do
        hist_parts[i] = "    " .. cjson.encode(stats.histogram_256[i])
    end

    local lines = {
        "{",
        "  \"min\": " .. cjson.encode(stats.min) .. ",",
        "  \"max\": " .. cjson.encode(stats.max) .. ",",
        "  \"clipped_min\": " .. cjson.encode(stats.clipped_min) .. ",",
        "  \"clipped_max\": " .. cjson.encode(stats.clipped_max) .. ",",
        "  \"histogram_256\": [",
        table.concat(hist_parts, ",\n"),
        "  ]",
        "}",
    }
    return table.concat(lines, "\n") .. "\n"
end

function _M.run_and_store_indices_statistics(type_of, orthophoto_thumb, band_order, output_dir)
    local type_key = string.lower(tostring(type_of or ""))
    local to_run_indices = _M.INDICES_BY_TYPE[type_key] or {}
    local dir = (output_dir or "public/indices_statistics"):gsub("/+$", "")

    local results = {}
    for _, vi in ipairs(to_run_indices) do
        local stats = _M.index_statistics(vi, orthophoto_thumb, band_order)
        local index_file = dir .. "/" .. vi .. ".json"
        local f, err = io.open(index_file, "wb")
        if not f then
            error("failed to write " .. index_file .. ": " .. tostring(err))
        end
        f:write(format_statistics_json(stats))
        f:close()
        results[vi] = stats
    end

    return results
end

function _M.generate_orthophoto_statistics(type_of, orthophoto_path, band_order, output_dir)
    if not file_exists(orthophoto_path) then
        return nil, "orthophoto not found: " .. tostring(orthophoto_path)
    end

    local orthophoto_thumb, count = orthophoto_path:gsub("%.png$", "_thumb.png")
    if count == 0 then
        orthophoto_thumb = orthophoto_path .. "_thumb.png"
    end

    _M.resize_image(orthophoto_path, orthophoto_thumb)
    return _M.run_and_store_indices_statistics(type_of, orthophoto_thumb, band_order, output_dir), nil
end

return _M
