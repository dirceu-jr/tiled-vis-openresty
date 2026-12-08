package = "tiled-vi-openresty"
version = "dev-1"

source = {
   url = "git+https://github.com/example/tiled-vi-openresty.git"
}

description = {
   summary = "Dynamic image and tile server built with OpenResty and lua-vips",
   license = "MIT"
}

dependencies = {
   "lua >= 5.1, < 5.5",
   "lua-vips >= 1.1"
}

build = {
   type = "builtin",
   modules = {
      ["tiled_vi.vips_runtime"] = "lua/tiled_vi/vips_runtime.lua",
      ["tiled_vi.colormaps"] = "lua/tiled_vi/colormaps.lua",
      ["tiled_vi.vegetation_index"] = "lua/tiled_vi/vegetation_index.lua",
      ["tiled_vi.handlers"] = "lua/tiled_vi/handlers.lua"
   }
}
