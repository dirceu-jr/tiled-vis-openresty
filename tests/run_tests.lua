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

local public_dir = "./public"

-- 1. Runtime & libvips initialization
local ver = vips_runtime.version_string()
assert_true(ver:match("^%d+%.%d+%.%d+$"), "vips_runtime.version_string")
print("[PASS] vips_runtime version:", ver)

-- 2. Path traversal protection
local _, bad_err = tile_service.resolve_image_path(public_dir, "../conf/nginx.conf")
assert_true(bad_err ~= nil, "rejects path traversal")
print("[PASS] path traversal rejected")

-- 3. Pyramid calculation for 1024x768 at tile_size=256
local pyramid = tile_service.compute_pyramid(1024, 768, 256)
assert_eq(pyramid.tile_size, 256, "pyramid tile_size")
assert_eq(pyramid.max_zoom, 2, "pyramid max_zoom")
print("[PASS] compute_pyramid verified")

-- 4. Zoom 0 full-image tile (padded to 256x256)
local t0, t0_status, t0_err = tile_service.render_tile({
    image_dir = public_dir,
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
    image_dir = public_dir,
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
    image_dir = public_dir,
    name = "sample.png",
    z = 2,
    x = 99,
    y = 0,
    format = "png",
})
assert_true(oob == nil, "oob tile nil")
assert_eq(oob_status, 404, "oob status 404")
print("[PASS] out-of-bounds tile returned 404")

print("ALL TESTS PASSED")
