local ffi = require("ffi")

local _M = {}

local vips_mod
local patched_ffi_load = false

local CANDIDATE_MAC_LIBS = {
    "/opt/homebrew/lib/libvips.dylib",
    "/usr/local/lib/libvips.dylib",
}

local function patch_ffi_load_for_vips()
    if patched_ffi_load then
        return
    end

    local orig_load = ffi.load
    local ok = pcall(orig_load, "vips")
    if ok then
        patched_ffi_load = true
        return
    end

    local candidates = {}
    local env_path = os.getenv("VIPS_LIB_PATH")
    if env_path and env_path ~= "" then
        candidates[#candidates + 1] = env_path
    end
    for _, path in ipairs(CANDIDATE_MAC_LIBS) do
        candidates[#candidates + 1] = path
    end

    for _, path in ipairs(candidates) do
        local loaded_ok, lib = pcall(orig_load, path)
        if loaded_ok then
            ffi.load = function(name, global)
                if name == "vips" then
                    return lib
                end
                return orig_load(name, global)
            end
            patched_ffi_load = true
            return
        end
    end

    error("failed to load libvips shared library; set VIPS_LIB_PATH or ensure libvips is in library search path")
end

--- Initialize libvips inside the current worker process.
function _M.init_worker(opts)
    if vips_mod then
        return vips_mod
    end

    opts = opts or {}
    patch_ffi_load_for_vips()

    local vips = require("vips")
    -- Keep per-worker thread count low so multiple nginx workers do not oversubscribe CPU.
    vips.concurrency_set(opts.concurrency or 1)
    vips.cache_set_max(opts.cache_max_ops or 100)
    vips.cache_set_max_mem(opts.cache_max_mem or (64 * 1024 * 1024))

    vips_mod = vips
    return vips_mod
end

--- Return the initialized lua-vips module (lazy-initializing if needed).
function _M.get_vips()
    if not vips_mod then
        return _M.init_worker()
    end
    return vips_mod
end

--- Return formatted libvips version string.
function _M.version_string()
    local vips = _M.get_vips()
    return string.format("%d.%d.%d", vips.version.major, vips.version.minor, vips.version.micro)
end

return _M
