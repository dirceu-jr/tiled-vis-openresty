local vegetation_index = require("tiled_vis.vegetation_index")
local vips_runtime = require("tiled_vis.vips_runtime")

vips_runtime.init_worker()

local function run_one(type_of, orthophoto_path, band_order, output_dir)
    print(string.format("[statistics] processing %s (%s) band_order=%s -> %s",
        type_of, orthophoto_path, tostring(band_order), output_dir))
    local results, err = vegetation_index.generate_orthophoto_statistics(
        type_of,
        orthophoto_path,
        band_order,
        output_dir
    )
    if not results then
        io.stderr:write(string.format("[statistics] skipped %s: %s\n", type_of, tostring(err)))
        return false
    end

    local indices = vegetation_index.INDICES_BY_TYPE[string.lower(type_of)] or {}
    for _, vi in ipairs(indices) do
        local s = results[vi]
        print(string.format(
            "  %-6s min=%.4f max=%.4f clipped=[%.4f, %.4f] bins=%d",
            vi, s.min or 0, s.max or 0, s.clipped_min or 0, s.clipped_max or 0, #s.histogram_256
        ))
    end
    return true
end

local type_arg = arg[1]
if type_arg and type_arg ~= "" then
    local orthophoto_path = arg[2]
    if not orthophoto_path or orthophoto_path == "" then
        io.stderr:write("Usage: resty scripts/generate_statistics.lua <rgb|nir> <orthophoto_path> [band_order] [output_dir]\n")
        os.exit(1)
    end
    local default_band_order = (string.lower(type_arg) == "nir") and "RGN" or "RGB"
    local band_order = arg[3] or default_band_order
    local output_dir = arg[4] or "public/indices_statistics"
    if not run_one(type_arg, orthophoto_path, band_order, output_dir) then
        os.exit(1)
    end
else
    local output_dir = "public/indices_statistics"
    local any_ok = false
    if run_one("rgb", "public/rgb_orthophoto/odm_orthophoto.png", "RGB", output_dir) then
        any_ok = true
    end
    if run_one("nir", "public/nir_orthophoto/odm_orthophoto.png", "RGN", output_dir) then
        any_ok = true
    end
    if not any_ok then
        io.stderr:write("[statistics] no orthophotos found under public/rgb_orthophoto or public/nir_orthophoto\n")
        os.exit(1)
    end
end
