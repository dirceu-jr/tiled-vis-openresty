var
  map = L.map('map', {
    attributionControl: false
  }),
  tile_layer,
  base_tile_url,
  index_histogram_chart,
  statistics,
  clip = false,
  clipped_min,
  clipped_max,
  min_label,
  max_label,
  tiles_xhr,
  stats_xhr,
  HISTOGRAM_WIDTH = 279,
  HISTOGRAM_HEIGHT = 160
;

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

function addTileLayer(info) {

  // clear previous
  if (tile_layer) {
    map.removeLayer(tile_layer);
  }

  base_tile_url = info.tiles.join("");

  // get processing bounds
  var bounds = L.latLngBounds(
    [info.bounds.slice(0, 2).reverse(), info.bounds.slice(2, 4).reverse()]
  );
  // set map view to processing bounds
  map.fitBounds(bounds);

  // add a layer with orthophoto tiles
  tile_layer = L.tileLayer(base_tile_url, {
    bounds: bounds,
    minZoom: info.minzoom,
    maxZoom: L.Browser.retina ? (info.maxzoom + 1) : info.maxzoom,
    maxNativeZoom: L.Browser.retina ? (info.maxzoom - 1) : info.maxzoom,
    tms: info.scheme === "tms",
    opacity: 1,
    detectRetina: true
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
  clearStatusError();
  clearIndexHistogram();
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

  tiles_xhr = $.ajax("/" + base + "_orthophoto/tiles.json")
    .done(function(info) {
      tiles_xhr = null;
      addTileLayer(info);
    })
    .fail(function(_xhr, textStatus) {
      if (textStatus === "abort") {
        return;
      }
      tiles_xhr = null;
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

  var
    data = {
      labels: [statistics.min.toFixed(2), statistics.max.toFixed(2)],
      series: [
        histogram_data
      ]
    },
    options = {
      width: HISTOGRAM_WIDTH,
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

    if (min_label[0] && max_label[0]) {
      updateMinMaxLabels(
        clip ? clipped_min : statistics.min,
        clip ? clipped_max : statistics.max
      );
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
    value = clipped_min + "," + clipped_max;

    updateMinMaxLabels(clipped_min, clipped_max);
  } else {
    value = statistics.min + "," + statistics.max;
  }

  // add input with type=range
  var step = (statistics.max - statistics.min) / 1000 || 0.0001;
  var range = $("<div id='range_selector'><input type='range' multiple min='" + statistics.min + "' max='" + statistics.max + "' value='" + value + "' step='" + step + "' style='width: 271px' /></div>");
  holder.append(range);

  // initialize "multirange" library
  multirange.init();

  // when user end dragging the range selector
  $("#range_selector input").on("change", function() {

    // set clip mode on when change range
    clip = true;

    // set min/max used by Tile rendering and re-load Tiles
    clipped_min = this.valueLow;
    clipped_max = this.valueHigh;
    changeTileLayer();

    // re-render Index Histogram chart to it use clipped_min & clipped_max
    reColorizeIndexHistogram();

  });

  // when value of range selector changes
  $("#range_selector input").on("input", function() {
    updateMinMaxLabels(this.valueLow, this.valueHigh);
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

  var pad = 4;
  var gap = 6;
  var centerLow = math_map_value(valueLow, statistics.min, statistics.max, pad + lowW / 2, HISTOGRAM_WIDTH - pad - lowW / 2);
  var centerHigh = math_map_value(valueHigh, statistics.min, statistics.max, pad + highW / 2, HISTOGRAM_WIDTH - pad - highW / 2);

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
  if (xHigh + highW > HISTOGRAM_WIDTH - pad) {
    xHigh = HISTOGRAM_WIDTH - pad - highW;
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

    stats_xhr = $.ajax("/indices_statistics/" + val + ".json")
      .done(function(data) {
        stats_xhr = null;

        // updated global statistics
        window.statistics = data;

        clipped_min = data.clipped_min;
        clipped_max = data.clipped_max;
        clip = true;

        // is VI so renders histogram
        renderIndexHistogram();

        changeTileLayer();

      })
      .fail(function(_xhr, textStatus) {
        if (textStatus === "abort") {
          return;
        }
        stats_xhr = null;
        clearIndexHistogram();
        showStatusError("Failed to load statistics for " + val.toUpperCase() + ".");
      });

  }

});

indices_of_base("rgb");
