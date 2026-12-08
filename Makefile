OPENRESTY ?= openresty
RESTY ?= resty
OPM ?= opm
LUAROCKS ?= luarocks
LUA_DIR ?= /opt/homebrew/opt/openresty/luajit
LUA_MODULES ?= $(CURDIR)/lua_modules
OPM_DIR ?= $(CURDIR)/resty_modules
PREFIX ?= $(CURDIR)

.PHONY: deps opm-get dirs check start stop reload logs sample-image test

dirs:
	@mkdir -p $(PREFIX)/logs $(PREFIX)/temp $(PREFIX)/public

deps: dirs
	$(LUAROCKS) --lua-dir=$(LUA_DIR) --tree=$(LUA_MODULES) install --nodeps lua-vips 1.1-12
	@echo "Installed LuaRocks dependencies into $(LUA_MODULES)"

opm-get: dirs
	@test -n "$(PKG)" || (echo "Usage: make opm-get PKG=openresty/lua-resty-lrucache" && exit 1)
	$(OPM) --install-dir=$(OPM_DIR) get $(PKG)

check: dirs
	$(OPENRESTY) -p $(PREFIX) -c conf/nginx.conf -t

start: check
	$(OPENRESTY) -p $(PREFIX) -c conf/nginx.conf

stop:
	@test -f $(PREFIX)/logs/nginx.pid && $(OPENRESTY) -p $(PREFIX) -c conf/nginx.conf -s quit || echo "OpenResty is not running"

reload: check
	$(OPENRESTY) -p $(PREFIX) -c conf/nginx.conf -s reload

logs:
	tail -n 50 -f $(PREFIX)/logs/error.log

sample-image: dirs
	@$(RESTY) -I $(PREFIX)/lua -I $(LUA_MODULES)/share/lua/5.1 -e '\
		local vips = require("tiled_vi.vips_runtime").get_vips(); \
		local img = vips.Image.zone(1024, 768):add(1):multiply(127.5):cast("uchar"):falsecolour(); \
		img:write_to_file("$(PREFIX)/public/sample.png")'

test: dirs sample-image
	$(RESTY) -I $(PREFIX)/lua -I $(LUA_MODULES)/share/lua/5.1 $(PREFIX)/tests/run_tests.lua
