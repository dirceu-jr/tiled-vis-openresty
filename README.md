# tiled-vi-openresty

Dynamic image and pyramid tile server powered by **OpenResty** and **libvips** (`lua-vips` via LuaJIT FFI).

## Prerequisites

- [OpenResty](https://openresty.org/) (`openresty`, `resty`, `opm`)
- [libvips](https://www.libvips.org/) (`vips`)
- [LuaRocks](https://luarocks.org/)

## Project Structure

```text
conf/
  nginx.conf                  # OpenResty server & Lua routes
lua/
  tiled_vi/
    vips_runtime.lua          # Worker-safe libvips FFI loader & tuning
    tile_service.lua          # Pyramid tiling, resize/format transforms, path safety
    handlers.lua              # HTTP endpoint handlers
tests/
  run_tests.lua               # resty unit & rendering tests
images/                       # Source images served by the tile server
tiled-vi-openresty-dev-1.rockspec
dist.ini                      # opm package manifest
Makefile
```

## Dependency Management

LuaRocks packages install locally into `./lua_modules` targeting OpenResty's LuaJIT (`lua >= 5.1`):

```sh
make deps
```

OpenResty `opm` packages install locally into `./resty_modules` (already on `lua_package_path` / `lua_package_cpath`):

```sh
make opm-get PKG=openresty/lua-resty-lrucache
```

## Running & Testing

```sh
make check          # Validate nginx.conf
make sample-image   # Generate images/sample.png (1024x768)
make test           # Run tests via resty
make start          # Start OpenResty on http://localhost:8080
make reload         # Reload config
make stop           # Stop OpenResty
```

## Endpoints

Place source images in `images/` (nested subdirectories are supported). The same directory is used for both raw NGINX static serving and dynamic `libvips` processing:

- `GET /health` — Server, worker PID, OpenResty, and libvips versions.
- `GET /static/<image>` — Raw file served directly by NGINX (`sendfile`).
- `GET /info/<image>?tile_size=256` — Image dimensions, bands, and `max_zoom`.
- `GET /tiles/<image>/<z>/<x>/<y>.<ext>` — Pyramid tile (`webp`, `png`, `jpg`, `jpeg`; optional `?q=85&tile_size=256&pad=1`).
- `GET /images/<image>` — Raw file served directly by NGINX when no transform params are passed; resized/converted dynamically when `?w=&h=&fmt=&q=` are provided.
