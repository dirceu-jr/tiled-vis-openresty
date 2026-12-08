local cjson = require("cjson.safe")
local colormaps = require("tiled_vis.colormaps")
local handlers = require("tiled_vis.handlers")
local vegetation_index = require("tiled_vis.vegetation_index")
local vips_runtime = require("tiled_vis.vips_runtime")

local function assert_eq(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)))
    end
end

local function assert_true(cond, label)
    if not cond then
        error(string.format("%s: expected truthy value", label))
    end
end

local public_dir = "./public"

-- 1. Runtime & libvips initialization
local ver = vips_runtime.version_string()
assert_true(ver:match("^%d+%.%d+%.%d+$"), "vips_runtime.version_string")
print("[PASS] vips_runtime version:", ver)

-- 2. Path traversal protection
local _, bad_err = handlers.resolve_image_path(public_dir, "../conf/nginx.conf")
assert_true(bad_err ~= nil, "rejects path traversal")
print("[PASS] path traversal rejected")

-- 3. RdYlGn LUT dimensions and endpoints
local lut = colormaps.rdylgn_lut_image()
assert_eq(lut:width(), 1, "lut width")
assert_eq(lut:height(), 256, "lut height")
assert_eq(lut:bands(), 3, "lut bands")
assert_eq(lut:format(), "uchar", "lut format")
local r0, g0, b0 = lut(0, 0)
assert_eq(r0, 165, "lut[0] r")
assert_eq(g0, 0, "lut[0] g")
assert_eq(b0, 38, "lut[0] b")
local r255, g255, b255 = lut(0, 255)
assert_eq(r255, 0, "lut[255] r")
assert_eq(g255, 104, "lut[255] g")
assert_eq(b255, 55, "lut[255] b")
print("[PASS] RdYlGn LUT verified")

-- 4. Percentile and histogram helpers
assert_eq(vegetation_index.percentile({ 10, 20, 30, 40 }, 0.5), 25, "percentile 0.5")
assert_eq(vegetation_index.percentile({ 42 }, 0.97), 42, "percentile single element")
assert_true(vegetation_index.percentile({}, 0.5) == nil, "percentile empty")

local hist = vegetation_index.build_histogram({ 0, 0.25, 0.5, 0.75, 1.0 }, 0.0, 1.0, 256)
assert_eq(#hist, 256, "histogram bin count")
print("[PASS] percentile and histogram verified")

-- 5. Band order GRN vs RGB/RGN
local vips = vips_runtime.get_vips()
local synth = vips.Image.new_from_array({ { 10, 20 }, { 30, 40 } }):cast("uchar")
    :bandjoin({
        vips.Image.new_from_array({ { 50, 60 }, { 70, 80 } }):cast("uchar"),
        vips.Image.new_from_array({ { 90, 100 }, { 110, 120 } }):cast("uchar"),
        vips.Image.new_from_array({ { 255, 255 }, { 255, 0 } }):cast("uchar"),
    })
local r_rgb, g_rgb, b_rgb, a_rgb = vegetation_index.bandsplit(synth, "RGB")
local r_grn, g_grn, b_grn, a_grn = vegetation_index.bandsplit(synth, "GRN")
assert_eq(r_rgb(0, 0), 10, "RGB band 1")
assert_eq(g_rgb(0, 0), 50, "RGB band 2")
assert_eq(b_rgb(0, 0), 90, "RGB band 3")
assert_eq(a_rgb(1, 1), 0, "RGB alpha")
assert_eq(r_grn(0, 0), 50, "GRN swapped band 1")
assert_eq(g_grn(0, 0), 10, "GRN swapped band 2")
assert_eq(b_grn(0, 0), 90, "GRN band 3")
assert_eq(a_grn(1, 1), 0, "GRN alpha")
print("[PASS] bandsplit RGB/GRN verified")

-- 6. All 19 vegetation indices run cleanly via apply_index (including hyphen normalization)
local all_indices = {
    "vari", "ndvi", "bai", "gli", "gndvi", "ior", "savi", "mnli", "msr",
    "rdvi", "tdvi", "osavi", "ngri", "lai", "evi", "grvi", "ndwi", "cvi",
    "ci_g", "ci-g",
}
for _, idx_name in ipairs(all_indices) do
    local out = vegetation_index.apply_index(idx_name, synth, nil, nil, "RGB")
    assert_eq(out:width(), 2, idx_name .. " width")
    assert_eq(out:height(), 2, idx_name .. " height")
    assert_eq(out:bands(), 4, idx_name .. " bands (RGBA)")
    assert_eq(out:format(), "uchar", idx_name .. " format")
    local _, _, _, out_alpha = out(1, 1)
    assert_eq(out_alpha, 0, idx_name .. " preserves transparent alpha")
end
print("[PASS] all 19 vegetation indices verified")

-- 7. Vegetation index tile endpoint rendering & error handling
local vi_rgb, vi_rgb_status, vi_rgb_err = handlers.render_vegetation_index_tile({
    image_dir = public_dir,
    tile = "rgb_tiles/12/1463/1768.png",
    index = "vari",
    min = "-0.1940",
    max = "0.0040",
    format = "png",
})
assert_eq(vi_rgb_status, 200, "vi rgb tile status")
assert_true(vi_rgb_err == nil, "vi rgb tile no error")
assert_eq(vi_rgb.content_type, "image/png", "vi rgb content_type")
assert_eq(vi_rgb.width, 256, "vi rgb width")
assert_eq(vi_rgb.height, 256, "vi rgb height")
assert_true(#vi_rgb.body > 0, "vi rgb non-empty body")
print("[PASS] RGB VARI tile rendered (" .. #vi_rgb.body .. " bytes)")

local vi_nir, vi_nir_status, vi_nir_err = handlers.render_vegetation_index_tile({
    image_dir = public_dir,
    tile = "nir_tiles/12/1463/1768.png",
    index = "ndvi",
    format = "png",
})
assert_eq(vi_nir_status, 200, "vi nir auto minmax status")
assert_true(vi_nir_err == nil, "vi nir auto minmax no error")
assert_eq(vi_nir.width, 256, "vi nir width")
assert_eq(vi_nir.height, 256, "vi nir height")
print("[PASS] NIR NDVI tile (auto min/max) rendered (" .. #vi_nir.body .. " bytes)")

local _, bad_idx_status = handlers.render_vegetation_index_tile({
    image_dir = public_dir,
    tile = "rgb_tiles/12/1463/1768.png",
    index = "not_a_real_index",
})
assert_eq(bad_idx_status, 400, "invalid index returns 400")

local _, bad_min_status = handlers.render_vegetation_index_tile({
    image_dir = public_dir,
    tile = "rgb_tiles/12/1463/1768.png",
    index = "vari",
    min = "abc",
})
assert_eq(bad_min_status, 400, "invalid min returns 400")

local _, trav_status = handlers.render_vegetation_index_tile({
    image_dir = public_dir,
    tile = "../conf/nginx.conf",
    index = "vari",
})
assert_eq(trav_status, 400, "path traversal returns 400")

local _, miss_status = handlers.render_vegetation_index_tile({
    image_dir = public_dir,
    tile = "rgb_tiles/12/999999/999999.png",
    index = "vari",
})
assert_eq(miss_status, 404, "missing tile returns 404")
print("[PASS] vegetation index error handling verified")

-- 8. Generated statistics JSON files match frontend expectations
for _, vi_name in ipairs({ "vari", "gli", "ior", "ngri", "ndvi", "savi", "mnli", "osavi", "bai", "msr", "rdvi", "tdvi", "lai" }) do
    local path = public_dir .. "/indices_statistics/" .. vi_name .. ".json"
    local f = assert(io.open(path, "rb"), "missing statistics file: " .. path)
    local raw = f:read("*a")
    f:close()
    local parsed = assert(cjson.decode(raw), "invalid JSON in " .. path)
    assert_true(type(parsed.min) == "number", vi_name .. " min is number")
    assert_true(type(parsed.max) == "number", vi_name .. " max is number")
    assert_true(type(parsed.clipped_min) == "number", vi_name .. " clipped_min is number")
    assert_true(type(parsed.clipped_max) == "number", vi_name .. " clipped_max is number")
    assert_true(type(parsed.histogram_256) == "table", vi_name .. " histogram_256 is array")
    assert_eq(#parsed.histogram_256, 256, vi_name .. " histogram_256 length")
end
print("[PASS] all 13 generated statistics JSON files verified")

print("ALL TESTS PASSED")
