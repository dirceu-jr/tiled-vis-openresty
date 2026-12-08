local tile_service = require("tiled_vi.tile_service")
local vips_runtime = require("tiled_vi.vips_runtime")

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

local image_dir = "./images"

-- 1. Runtime & libvips initialization
local ver = vips_runtime.version_string()
assert_true(ver:match("^%d+%.%d+%.%d+$"), "vips_runtime.version_string")
print("[PASS] vips_runtime version:", ver)

-- 2. Path traversal protection
local _, bad_err = tile_service.resolve_image_path(image_dir, "../conf/nginx.conf")
assert_true(bad_err ~= nil, "rejects path traversal")
print("[PASS] path traversal rejected")

-- 3. Metadata lookup on sample.png (1024x768)
local info, info_status, info_err = tile_service.get_info(image_dir, "sample.png")
assert_eq(info_status, 200, "get_info status")
assert_true(info_err == nil, "get_info no error")
assert_eq(info.width, 1024, "sample width")
assert_eq(info.height, 768, "sample height")
assert_eq(info.tile_size, 256, "sample tile_size")
assert_eq(info.max_zoom, 2, "sample max_zoom")
print("[PASS] get_info metadata verified")

-- 4. Zoom 0 full-image tile (padded to 256x256)
local t0, t0_status, t0_err = tile_service.render_tile({
    image_dir = image_dir,
    name = "sample.png",
    z = 0,
    x = 0,
    y = 0,
    format = "webp",
})
assert_eq(t0_status, 200, "z0 tile status")
assert_true(t0_err == nil, "z0 tile no error")
assert_eq(t0.content_type, "image/webp", "z0 content_type")
assert_eq(t0.width, 256, "z0 padded width")
assert_eq(t0.height, 256, "z0 padded height")
assert_true(#t0.body > 0, "z0 non-empty body")
print("[PASS] zoom 0 webp tile rendered (" .. #t0.body .. " bytes)")

-- 5. Max zoom edge tile in JPEG
local t2, t2_status, t2_err = tile_service.render_tile({
    image_dir = image_dir,
    name = "sample.png",
    z = 2,
    x = 3,
    y = 2,
    format = "jpg",
})
assert_eq(t2_status, 200, "z2 edge tile status")
assert_true(t2_err == nil, "z2 edge tile no error")
assert_eq(t2.content_type, "image/jpeg", "z2 content_type")
assert_eq(t2.width, 256, "z2 width")
assert_eq(t2.height, 256, "z2 height")
print("[PASS] zoom 2 jpeg tile rendered (" .. #t2.body .. " bytes)")

-- 6. Out-of-bounds tile returns 404
local oob, oob_status = tile_service.render_tile({
    image_dir = image_dir,
    name = "sample.png",
    z = 2,
    x = 99,
    y = 0,
    format = "png",
})
assert_true(oob == nil, "oob tile nil")
assert_eq(oob_status, 404, "oob status 404")
print("[PASS] out-of-bounds tile returned 404")

-- 7. On-the-fly resize transform
local tr, tr_status, tr_err = tile_service.transform_image({
    image_dir = image_dir,
    name = "sample.png",
    width = 320,
    format = "png",
})
assert_eq(tr_status, 200, "transform status")
assert_true(tr_err == nil, "transform no error")
assert_eq(tr.width, 320, "transform width")
assert_eq(tr.height, 240, "transform aspect height")
print("[PASS] image transform 320x240 png rendered (" .. #tr.body .. " bytes)")

print("ALL TESTS PASSED")
