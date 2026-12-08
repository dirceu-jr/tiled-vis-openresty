# tiled-vis-openresty

Dynamic vegetation index tile server powered by **OpenResty** and **libvips** (`lua-vips` via LuaJIT FFI).

## Prerequisites

- [OpenResty](https://openresty.org/) (`openresty`, `resty`, `opm`)
- [libvips](https://www.libvips.org/) (`vips`)
- [LuaRocks](https://luarocks.org/)

## Project Structure

```text
conf/
  nginx.conf                  # OpenResty server & Lua routes
lua/
  tiled_vis/
    vips_runtime.lua          # Worker-safe libvips FFI loader & tuning
    colormaps.lua             # RdYlGn LUT data & cached libvips LUT image
    vegetation_index.lua      # Vegetation index formulas, statistics & LUT rendering
    handlers.lua              # HTTP endpoint handlers & path/format validation
scripts/
  generate_statistics.lua     # Preprocessing CLI to generate index statistics JSON
tests/
  run_tests.lua               # resty unit & rendering tests
public/                       # Static assets (HTML/CSS/JS/JSON) & source images
tiled-vis-openresty-dev-1.rockspec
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
make statistics     # Generate orthophoto thumbnails & public/indices_statistics/*.json
make test           # Run tests via resty
make start          # Start OpenResty on http://localhost:8080
make reload         # Reload config
make stop           # Stop OpenResty
```

## Endpoints

Place static assets (HTML, CSS, JS, JSON) and source images in `public/` (nested subdirectories are supported). The same directory is used for both direct NGINX static serving and dynamic `libvips` tile processing:

- `GET /health` — Server, worker PID, OpenResty, and libvips versions.
- `GET /<path>` — Static files in `public/` served directly by NGINX (`sendfile`), e.g. `/index.html`, `/indices_statistics/vari.json`, `/rgb_tiles/{z}/{x}/{y}.png`.
- `GET /vegetation_index?index=<vi>&tile=<path>&min=<num>&max=<num>` — Applies a vegetation index (`vari`, `gli`, `ior`, `ngri`, `ndvi`, `savi`, `mnli`, `osavi`, `bai`, `msr`, `rdvi`, `tdvi`, `lai`, `gndvi`, `evi`, `grvi`, `ndwi`, `cvi`, `ci_g`) and RdYlGn colormap to a tile under `public/` (optional `band_order=RGB|RGN|GRN`, `format=png|webp|jpg`, `q=85`).

## Screen Captures

### RGB-based VARI
![RGB-based VARI](public/VARI.png)

### NIR-based NDVI
![NIR-based NDVI](public/NDVI.png)
