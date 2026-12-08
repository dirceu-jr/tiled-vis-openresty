package = "tiled-vis-openresty"
version = "dev-1"

source = {
   url = "git+https://github.com/dirceu-jr/tiled-vis-openresty.git"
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
      ["tiled_vis.vips_runtime"] = "lua/tiled_vis/vips_runtime.lua",
      ["tiled_vis.colormaps"] = "lua/tiled_vis/colormaps.lua",
      ["tiled_vis.vegetation_index"] = "lua/tiled_vis/vegetation_index.lua",
      ["tiled_vis.handlers"] = "lua/tiled_vis/handlers.lua"
   }
}
