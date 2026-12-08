var
  map = L.map('map', {
    attributionControl: false
  }),
  tile_layer,
  base_tile_url,
  current_bounds,
  current_opacity = 1,
  index_histogram_chart,
  statistics,
  clip = false,
  clipped_min,
  clipped_max,
  min_label,
  max_label,
  tiles_xhr,
  stats_xhr,
  ajax_loading = false,
  tiles_loading = false,
  histogram_width = 274,
  HISTOGRAM_HEIGHT = 160,
  resize_timer
;

var INDEX_METADATA = {
  vari: {
    name: "Visible Atmospherically Resistant Index",
    formula: "(G − R) / (G + R − B)",
    description: "Estimates green vegetation fraction from RGB imagery while reducing atmospheric effects."
  },
  gli: {
    name: "Green Leaf Index",
    formula: "(2G − R − B) / (2G + R + B)",
    description: "Highlights green foliage and separates live leaves from soil and non-living cover."
  },
  ior: {
    name: "Iron Oxide Ratio",
    formula: "R / B",
    description: "Emphasizes iron-oxide rich exposed soils versus vegetated areas."
  },
  ngri: {
    name: "Normalized Green-Red Index",
    formula: "(G − R) / (G + R)",
    description: "Measures relative greenness to distinguish healthy canopy from bare soil."
  },
  ndvi: {
    name: "Normalized Difference Vegetation Index",
    formula: "(NIR − R) / (NIR + R)",
    description: "Standard measure of vegetation vigor and chlorophyll density."
  },
  savi: {
    name: "Soil-Adjusted Vegetation Index",
    formula: "((NIR − R) / (NIR + R + 0.5)) × 1.5",
    description: "Minimizes soil brightness influence in areas with sparse canopy cover."
  },
  mnli: {
    name: "Modified Non-Linear Index",
    formula: "((NIR² − R) × 1.5) / (NIR² + R + 0.5)",
    description: "Accounts for non-linear relationships and soil background in dense canopies."
  },
  osavi: {
    name: "Optimized Soil-Adjusted Vegetation Index",
    formula: "((NIR − R) / (NIR + R + 0.16)) × 1.16",
    description: "Refined soil-adjusted index suited for agricultural crops with varying soil cover."
  },
  bai: {
    name: "Burn Area Index",
    formula: "1 / ((R − 0.1)² + (NIR − 0.06)²)",
    description: "Highlights charcoal and burned surfaces based on spectral distance in Red/NIR."
  },
  msr: {
    name: "Modified Simple Ratio",
    formula: "((NIR / R) − 1) / (√(NIR / R) + 1)",
    description: "Improves sensitivity to biophysical parameters in denser vegetation."
  },
  rdvi: {
    name: "Renormalized Difference Vegetation Index",
    formula: "(NIR − R) / √(NIR + R)",
    description: "Combines advantages of DVI and NDVI across low and high vegetation coverage."
  },
  tdvi: {
    name: "Transformed Difference Vegetation Index",
    formula: "1.5 × (NIR − R) / √(NIR² + R + 0.5)",
    description: "Reduces saturation in dense cover and mitigates soil background noise."
  },
  lai: {
    name: "Leaf Area Index (SAVI-derived)",
    formula: "−ln((0.69 − SAVI) / 0.59) / 0.91",
    description: "Estimates leaf surface area per unit ground area derived from SAVI."
  }
};

function updateLoadingIndicator(label) {
  var indicator = $("#loading_indicator");
  if (ajax_loading || tiles_loading) {
    $("#loading_text").text(label || (ajax_loading ? "Loading data..." : "Rendering tiles..."));
    indicator.prop("hidden", false);
  } else {
    indicator.prop("hidden", true);
  }
}

function showStatusError(message) {
  var el = $("#status_message");
  el.text(message).prop("hidden", false);
}

function clearStatusError() {
  var el = $("#status_message");
  el.text("").prop("hidden", true);
}

function abortRequest(xhr) {
  if (xhr && xhr.readyState !== 4) {
    xhr.abort();
  }
}

function clampValue(val, low, high) {
  return Math.max(low, Math.min(high, val));
}

function getActiveRange() {
  if (!statistics) {
    return null;
  }
  if (clip && clipped_min !== undefined && clipped_max !== undefined) {
    return { low: clipped_min, high: clipped_max };
  }
  return { low: statistics.min, high: statistics.max };
}

function initColorLegendBar() {
  var stops = [];
  var count = 16;
  for (var i = 0; i <= count; i++) {
    var t = i / count;
    stops.push(d3.interpolateRdYlGn(t) + " " + (t * 100).toFixed(1) + "%");
  }
  $("#color_legend_bar").css("background", "linear-gradient(to right, " + stops.join(", ") + ")");
}

function updateColorLegend(low, high) {
  var mid = (low + high) / 2;
  $("#legend_min").text(low.toFixed(2));
  $("#legend_mid").text(mid.toFixed(2));
  $("#legend_max").text(high.toFixed(2));
}

function updateRangeInputs(low, high) {
  $("#range_min").val(Number(low.toFixed(4)));
  $("#range_max").val(Number(high.toFixed(4)));
}

function renderIndexInfo(indexKey) {
  var meta = INDEX_METADATA[indexKey];
  if (meta) {
    $("#vi_full_name").text(meta.name);
    $("#vi_formula").text(meta.formula).show();
    $("#vi_description").text(meta.description).show();
  } else {
    $("#vi_full_name").text(indexKey.toUpperCase());
    $("#vi_formula").hide();
    $("#vi_description").hide();
  }
}

function addTileLayer(info) {

  // clear previous
  if (tile_layer) {
    tile_layer.off("loading load");
    map.removeLayer(tile_layer);
  }

  base_tile_url = info.tiles.join("");

  // get processing bounds
  current_bounds = L.latLngBounds(
    [info.bounds.slice(0, 2).reverse(), info.bounds.slice(2, 4).reverse()]
  );
  $("#fit_bounds_btn").prop("disabled", false);

  // set map view to processing bounds
  map.fitBounds(current_bounds);

  // add a layer with orthophoto tiles
  tile_layer = L.tileLayer(base_tile_url, {
    bounds: current_bounds,
    minZoom: info.minzoom,
    maxZoom: L.Browser.retina ? (info.maxzoom + 1) : info.maxzoom,
    maxNativeZoom: L.Browser.retina ? (info.maxzoom - 1) : info.maxzoom,
    tms: info.scheme === "tms",
    opacity: current_opacity,
    detectRetina: true
  });

  tile_layer.on("loading", function() {
    tiles_loading = true;
    updateLoadingIndicator("Rendering tiles...");
  });
  tile_layer.on("load", function() {
    tiles_loading = false;
    updateLoadingIndicator();
  });

  tile_layer.addTo(map);

}

function clearIndexHistogram() {
  if (index_histogram_chart) {
    index_histogram_chart.detach();
    index_histogram_chart = null;
  }

  min_label = null;
  max_label = null;
  $("#index_histogram").empty();
}

function resetVegetationIndexState() {
  abortRequest(stats_xhr);
  stats_xhr = null;
  ajax_loading = false;
  updateLoadingIndicator();
  clearStatusError();
  clearIndexHistogram();
  $("#vi_panel").prop("hidden", true);
  statistics = null;
  clip = false;
  clipped_min = undefined;
  clipped_max = undefined;
}

function indices_of_base(base) {

  // clear histogram and reset VI state
  resetVegetationIndexState();

  // updates tile
  get_tiles_info(base);

  var selects = [];

  if (base == "rgb") {
    selects = ["vari", "gli", "ior", "ngri"];
  } else if (base == "nir") {
    selects = ["ndvi", "savi", "mnli", "osavi", "bai", "msr", "rdvi", "tdvi", "lai"];
  }

  var html = ["<option value='none'>None</option>"];

  for (var i = 0; i < selects.length; i++) {
    html.push(
      "<option value='", selects[i], "'>", selects[i].toUpperCase(), "</option>"
    );
  }

  $("#vi").html(html.join(""));
}

function get_tiles_info(base) {
  abortRequest(tiles_xhr);
  clearStatusError();
  ajax_loading = true;
  updateLoadingIndicator("Loading orthophoto...");

  tiles_xhr = $.ajax("/" + base + "_orthophoto/tiles.json")
    .done(function(info) {
      tiles_xhr = null;
      ajax_loading = false;
      updateLoadingIndicator();
      addTileLayer(info);
    })
    .fail(function(_xhr, textStatus) {
      if (textStatus === "abort") {
        return;
      }
      tiles_xhr = null;
      ajax_loading = false;
      updateLoadingIndicator();
      showStatusError("Failed to load " + base.toUpperCase() + " orthophoto metadata.");
    });
}

// render index histogram data as a graph
function renderIndexHistogram() {

  var
    holder = $("#index_histogram"),
    histogram_data = statistics.histogram_256
  ;

  clearIndexHistogram();

  histogram_width = Math.max(200, Math.floor(holder[0].clientWidth) || 274);

  var
    data = {
      labels: [statistics.min.toFixed(2), statistics.max.toFixed(2)],
      series: [
        histogram_data
      ]
    },
    options = {
      width: histogram_width,
      height: HISTOGRAM_HEIGHT,
      axisX: {
        offset: 15,
        showGrid: false
      },
      axisY: {
        showLabel: false,
        showGrid: false,
        offset: -2
      }
    },
    color_map = generateColorMap(256)
  ;

  // use Chartist library to draw a chart
  index_histogram_chart = new Chartist.BarChart(holder[0], data, options);

  // on chart mount
  index_histogram_chart.on("mount", function() {
    // apply a different color in each bar using pre-defined "color_map"
    $("#index_histogram svg .ct-series line").each(function(i) {
      this.style.strokeWidth = "1px";
      this.style.stroke = color_map[i % color_map.length];
    });

    // adjust labels position
    min_label = $(".ct-labels > foreignObject:eq(0)");
    max_label = $(".ct-labels > foreignObject:eq(1)");

    var active = getActiveRange();
    if (active) {
      updateMinMaxLabels(active.low, active.high);
      updateColorLegend(active.low, active.high);
      updateRangeInputs(active.low, active.high);
    }

    renderRangeInput(holder);
    reColorizeIndexHistogram();
  });
}

// Remaps value (that has an expected range of in_low to in_high) into a target range of to_low to to_high
function math_map_value(value, in_low, in_high, to_low, to_high) {
  if (in_high === in_low) {
    return to_low;
  }
  return to_low + (value - in_low) * (to_high - to_low) / (in_high - in_low);
}

// Generate a colormap using d3-scale-chromatic
function generateColorMap(nshades) {
  if (nshades <= 1) {
    return [d3.interpolateRdYlGn(0.5)];
  }

  var
    step = 1/(nshades-1),
    result = []
  ;
  for (var i = 0; i <= (nshades-1); i++) {
    var color = d3.interpolateRdYlGn(i * step);
    result.push(color);
  }

  return result;
}

function syncSliderThumbs(low, high) {
  var slider = $("#range_selector input.original")[0];
  if (!slider || !statistics) {
    return;
  }
  var sliderLow = clampValue(low, statistics.min, statistics.max);
  var sliderHigh = clampValue(high, statistics.min, statistics.max);
  slider.valueLow = sliderLow;
  slider.valueHigh = sliderHigh;
}

function applyCustomRange(low, high, isClipped) {
  if (!statistics) {
    return;
  }
  clearStatusError();
  clip = isClipped;
  clipped_min = low;
  clipped_max = high;

  syncSliderThumbs(low, high);
  updateMinMaxLabels(low, high);
  updateColorLegend(low, high);
  updateRangeInputs(low, high);
  reColorizeIndexHistogram(low, high);
  changeTileLayer();
}

// clear previous added and add multirange slider
function renderRangeInput(holder) {

  // clear previous added
  var range_holder = $("#range_selector");
  if (range_holder[0]) {
    range_holder.remove();
  }

  // verify if clip option is enabled
  var value;
  if (clip) {
    // use clipped calculated values
    value = clampValue(clipped_min, statistics.min, statistics.max) + "," + clampValue(clipped_max, statistics.min, statistics.max);
    updateMinMaxLabels(clipped_min, clipped_max);
  } else {
    value = statistics.min + "," + statistics.max;
  }

  // add input with type=range
  var step = (statistics.max - statistics.min) / 1000 || 0.0001;
  var sliderWidth = Math.max(192, histogram_width - 8);
  var range = $("<div id='range_selector'><input type='range' multiple min='" + statistics.min + "' max='" + statistics.max + "' value='" + value + "' step='" + step + "' style='width: " + sliderWidth + "px' /></div>");
  holder.append(range);

  // initialize "multirange" library
  multirange.init();

  // add accessible labels to the dual-range inputs
  $("#range_selector input.original").attr("aria-label", "Minimum index threshold slider");
  $("#range_selector input.ghost").attr("aria-label", "Maximum index threshold slider");

  // when user end dragging the range selector
  $("#range_selector input").on("change", function() {

    // set clip mode on when change range
    clip = true;

    // set min/max used by Tile rendering and re-load Tiles
    clipped_min = this.valueLow;
    clipped_max = this.valueHigh;
    clearStatusError();
    updateColorLegend(clipped_min, clipped_max);
    updateRangeInputs(clipped_min, clipped_max);
    changeTileLayer();

    // re-render Index Histogram chart to it use clipped_min & clipped_max
    reColorizeIndexHistogram();

  });

  // when value of range selector changes
  $("#range_selector input").on("input", function() {
    updateMinMaxLabels(this.valueLow, this.valueHigh);
    updateColorLegend(this.valueLow, this.valueHigh);
    updateRangeInputs(this.valueLow, this.valueHigh);
    reColorizeIndexHistogram(this.valueLow, this.valueHigh);
  });
}

function measureLabelWidth(foreignObj, text) {
  var span = foreignObj.firstElementChild;
  if (span) {
    // Reset foreignObject width briefly so span can report its natural width
    span.style.display = "inline-block";
    span.style.width = "auto";
    var w = span.getBoundingClientRect().width;
    if (w > 0) {
      return Math.ceil(w);
    }
  }
  return Math.max(28, text.length * 7);
}

// update Index histogram chart labels without clipping or overlapping
function updateMinMaxLabels(valueLow, valueHigh) {
  if (!min_label || !min_label[0] || !max_label || !max_label[0]) {
    return;
  }

  var lowText = valueLow.toFixed(2);
  var highText = valueHigh.toFixed(2);

  min_label[0].childNodes[0].innerText = lowText;
  max_label[0].childNodes[0].innerText = highText;

  var lowW = measureLabelWidth(min_label[0], lowText);
  var highW = measureLabelWidth(max_label[0], highText);

  min_label[0].setAttribute("width", String(lowW));
  max_label[0].setAttribute("width", String(highW));

  var clampedLow = clampValue(valueLow, statistics.min, statistics.max);
  var clampedHigh = clampValue(valueHigh, statistics.min, statistics.max);

  var pad = 4;
  var gap = 6;
  var centerLow = math_map_value(clampedLow, statistics.min, statistics.max, pad + lowW / 2, histogram_width - pad - lowW / 2);
  var centerHigh = math_map_value(clampedHigh, statistics.min, statistics.max, pad + highW / 2, histogram_width - pad - highW / 2);

  var xLow = centerLow - lowW / 2;
  var xHigh = centerHigh - highW / 2;

  // Prevent overlap when thumbs are close together
  var overlap = (xLow + lowW + gap) - xHigh;
  if (overlap > 0) {
    xLow -= overlap / 2;
    xHigh += overlap / 2;
  }

  // Clamp within SVG bounds while preserving minimum gap
  if (xLow < pad) {
    xLow = pad;
    xHigh = Math.max(xHigh, xLow + lowW + gap);
  }
  if (xHigh + highW > histogram_width - pad) {
    xHigh = histogram_width - pad - highW;
    xLow = Math.min(xLow, xHigh - lowW - gap);
    if (xLow < pad) {
      xLow = pad;
    }
  }

  min_label[0].setAttribute("x", xLow.toFixed(1));
  max_label[0].setAttribute("x", xHigh.toFixed(1));
}

// when user select a custom range of min/max we re-colorize Histogram Graph considering select range
function reColorizeIndexHistogram(minVal, maxVal) {
  var hasExplicitRange = minVal !== undefined && maxVal !== undefined;
  if (!clip && !hasExplicitRange) {
    return;
  }

  var low = hasExplicitRange ? minVal : clipped_min;
  var high = hasExplicitRange ? maxVal : clipped_max;

  var
    counter_min = Math.max(0, Math.min(255, Math.round(math_map_value(low, statistics.min, statistics.max, 0, 255)))),
    counter_max = Math.max(counter_min, Math.min(255, Math.round(math_map_value(high, statistics.min, statistics.max, 0, 255)))),
    colors_needed = (counter_max - counter_min) + 1,
    color_map = generateColorMap(colors_needed)
  ;

  var bars = $("#index_histogram svg .ct-series line");
  bars.each(function(i) {
    var color;
    if (i <= counter_min) {
      color = color_map[0];
    } else if (i >= counter_max) {
      color = color_map[color_map.length - 1];
    } else {
      color = color_map[i - counter_min];
    }
    this.style.stroke = color;
  });
}

function changeTileLayer() {
  if (!tile_layer) {
    return;
  }

  var
    min = statistics.min,
    max = statistics.max
  ;

  if (clip) {
    min = clipped_min;
    max = clipped_max;
  }

  var
    base = $("#base").val(),
    val = $("#vi").val(),
    tile_url = ["/vegetation_index?index=", val, "&min=", min, "&max=", max, "&tile=", base, "_tiles/{z}/{x}/{y}.png"]
  ;

  tile_layer.setUrl(tile_url.join(""));
}

// initialize base layers
var basemaps = {
  'Google Maps Hybrid': L.tileLayer('//{s}.google.com/vt/lyrs=s,h&x={x}&y={y}&z={z}', {
    subdomains: ['mt0','mt1','mt2','mt3'],
    maxZoom: 21,
    minZoom: 0
    // detectRetina: true
  }).addTo(map),
  'Google Maps Terrain': L.tileLayer('//{s}.google.com/vt/lyrs=p&x={x}&y={y}&z={z}', {
    subdomains: ['mt0','mt1','mt2','mt3'],
    maxZoom: 21,
    minZoom: 0
  }),
  'No Map': L.layerGroup()
};

L.control.layers(basemaps).addTo(map);
L.control.scale({ metric: true, imperial: false, position: 'bottomleft' }).addTo(map);

initColorLegendBar();

// Opacity slider
$("#opacity_slider").on("input", function() {
  var pct = Number(this.value);
  current_opacity = pct / 100;
  $("#opacity_value").text(pct + "%");
  if (tile_layer) {
    tile_layer.setOpacity(current_opacity);
  }
});

// Fit map to orthophoto bounds
$("#fit_bounds_btn").on("click", function() {
  if (current_bounds) {
    map.fitBounds(current_bounds);
  }
});

// Collapsible sidebar toggle
$("#sidebar_toggle").on("click", function() {
  var collapsed = $("body").toggleClass("sidebar-collapsed").hasClass("sidebar-collapsed");
  $(this)
    .attr("aria-expanded", String(!collapsed))
    .find(".toggle-icon")
    .html(collapsed ? "&#9654;" : "&#9664;");
  map.invalidateSize();
});

// Keep map and histogram sized cleanly across viewport/orientation changes
$(window).on("resize", function() {
  clearTimeout(resize_timer);
  resize_timer = setTimeout(function() {
    map.invalidateSize();
    if (statistics && !$("#vi_panel").prop("hidden")) {
      var nextWidth = Math.max(200, Math.floor($("#index_histogram")[0].clientWidth) || 274);
      if (Math.abs(nextWidth - histogram_width) > 2) {
        renderIndexHistogram();
      }
    }
  }, 150);
});

// Exact numeric Min/Max inputs
$("#range_min, #range_max").on("change", function() {
  if (!statistics) {
    return;
  }
  var low = parseFloat($("#range_min").val());
  var high = parseFloat($("#range_max").val());

  if (!isFinite(low) || !isFinite(high)) {
    showStatusError("Min and Max must be valid numbers.");
    return;
  }
  if (low >= high) {
    showStatusError("Min must be strictly less than Max.");
    return;
  }

  applyCustomRange(low, high, true);
});

// Reset to default 3-97% clipped range
$("#reset_clip_btn").on("click", function() {
  if (!statistics) {
    return;
  }
  applyCustomRange(statistics.clipped_min, statistics.clipped_max, true);
});

// Expand to full 0.5-99.5% histogram range
$("#full_range_btn").on("click", function() {
  if (!statistics) {
    return;
  }
  applyCustomRange(statistics.min, statistics.max, false);
});

$("#base").change(function() {
  var val = $(this).val();

  indices_of_base(val);
});

$("#vi").change(function() {
  var
    val = $(this).val(),
    base = $("#base").val()
  ;

  if (val == "none") {

    resetVegetationIndexState();
    if (tile_layer && base_tile_url) {
      tile_layer.setUrl(base_tile_url);
    } else {
      get_tiles_info(base);
    }

  } else {

    abortRequest(stats_xhr);
    clearStatusError();
    ajax_loading = true;
    updateLoadingIndicator("Loading " + val.toUpperCase() + " statistics...");

    stats_xhr = $.ajax("/indices_statistics/" + val + ".json")
      .done(function(data) {
        stats_xhr = null;
        ajax_loading = false;
        updateLoadingIndicator();

        // updated global statistics
        window.statistics = data;

        clipped_min = data.clipped_min;
        clipped_max = data.clipped_max;
        clip = true;

        renderIndexInfo(val);
        $("#vi_panel").prop("hidden", false);

        // is VI so renders histogram
        renderIndexHistogram();

        changeTileLayer();

      })
      .fail(function(_xhr, textStatus) {
        if (textStatus === "abort") {
          return;
        }
        stats_xhr = null;
        ajax_loading = false;
        updateLoadingIndicator();
        clearIndexHistogram();
        $("#vi_panel").prop("hidden", true);
        showStatusError("Failed to load statistics for " + val.toUpperCase() + ".");
      });

  }

});

indices_of_base("rgb");
