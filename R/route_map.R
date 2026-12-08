# Shared by the site build and release checks. Route rows are sorted once, so
# both the map and the browser's lists use the same deterministic ranking.
route_map_data <- function(scope = "annual") {
  source <- file.path("outputs", scope, "route_carrier_month_counts.csv.gz")
  counts <- readr::read_csv(source, show_col_types = FALSE)
  airports <- readr::read_csv("data/reference/airports-2025.csv", show_col_types = FALSE)
  stopifnot(!anyDuplicated(airports$id), !anyDuplicated(airports$code),
            all(is.finite(airports$lat) & abs(airports$lat) <= 90),
            all(is.finite(airports$lon) & abs(airports$lon) <= 180))
  routes <- counts |>
    dplyr::mutate(period = departure_period(hour)) |>
    dplyr::summarise(scheduled = sum(n_eligible),
      morning_valid = sum(n_arrival_valid[period == "morning"]),
      morning_late = sum(n_late15[period == "morning"]),
      later_valid = sum(n_arrival_valid[period == "later"]),
      later_late = sum(n_late15[period == "later"]), .by = c(origin_id, dest_id)) |>
    dplyr::arrange(dplyr::desc(scheduled), origin_id, dest_id)
  stopifnot(any(routes$scheduled > 0), all(routes$scheduled > 0),
            all(routes$morning_late <= routes$morning_valid),
            all(routes$later_late <= routes$later_valid),
            all(routes$morning_valid + routes$later_valid <= routes$scheduled))
  ids <- sort(unique(c(routes$origin_id, routes$dest_id)))
  missing <- setdiff(ids, airports$id)
  if (length(missing)) stop("Airport coordinate snapshot is missing BTS IDs: ",
                            paste(missing, collapse = ", "), call. = FALSE)
  mapped <- routes$origin_id != routes$dest_id
  routes$map <- mapped
  airports <- dplyr::filter(airports, id %in% ids)
  message(sum(ids %in% airports$id), "/", length(ids), " airport IDs have coordinates. ",
          sum(mapped), "/", nrow(routes), " directional pairs are drawable (",
          sprintf("%.3f%%", 100 * sum(routes$scheduled[mapped]) / sum(routes$scheduled)),
          " of scheduled flights).")
  list(airports = airports, routes = routes,
       minimum = 30L, scope = scope, center = c(lat = 37, lng = -100, altitude = 1.68))
}

write_route_json <- function(map, destination) {
  airports <- map$airports |>
    dplyr::transmute(id, code, name, city, lat = round(lat, 5), lng = round(lon, 5))
  origins <- split(map$routes[, -1L], map$routes$origin_id)
  # Positional rows are documented in the payload. IDs are kept out of the
  # repeated airport metadata and routes are grouped by origin.
  rows <- lapply(origins, function(x) unname(as.matrix(x)))
  jsonlite::write_json(list(
    fields = names(map$routes)[-1L], minimum = map$minimum,
    center = as.list(map$center), scope = map$scope, airports = airports, routes = rows
  ), destination, auto_unbox = TRUE, digits = 6, na = "null")
}

# Project the same North America view as the interactive camera. The sphere
# image supplies the static terrain. Lift each great-circle arc above it.
write_route_overview <- function(map, destination) {
  radians <- function(x) x * pi / 180
  unit <- function(lat, lon) {
    lat <- radians(lat)
    lon <- radians(lon)
    cbind(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
  }
  center <- map$center
  eye <- drop(unit(center[["lat"]], center[["lng"]]))
  east <- drop(unit(0, center[["lng"]] + 90))
  north <- drop(unit(center[["lat"]] + 90, center[["lng"]]))
  distance <- 1 + center[["altitude"]]
  projection <- function(points) {
    z <- drop(points %*% eye)
    perspective <- (distance - z) * tan(radians(25))
    xy <- cbind(points %*% east, points %*% north) / perspective
    # Hide points whose line of sight intersects the globe surface.
    sight <- sweep(points, 2L, distance * eye)
    closest <- -drop(sight %*% (distance * eye)) / rowSums(sight^2)
    hidden <- closest < .99999 & rowSums(sweep(sight * closest, 2L, -distance * eye)^2) < .99999
    xy[hidden, ] <- NA_real_
    xy
  }
  ports <- map$airports
  ranked <- map$routes[map$routes$map, ]
  volume <- sqrt(ranked$scheduled / max(ranked$scheduled))
  widths <- .13 + .50 * volume
  colors <- grDevices::rgb(.51, .83, .75, alpha = .028 + .38 * volume)
  t <- seq(0, 1, length.out = 25)
  texture <- png::readPNG("data/reference/earth-north-america.png")
  ragg::agg_png(destination, width = dim(texture)[2], height = dim(texture)[1],
                units = "px", background = "transparent", res = 96)
  on.exit(grDevices::dev.off())
  graphics::par(mar = rep(0, 4), xaxs = "i", yaxs = "i")
  graphics::plot.new()
  graphics::plot.window(xlim = c(-1, 1), ylim = c(-1, 1))
  graphics::rasterImage(texture, -1, -1, 1, 1)
  for (i in rev(seq_len(nrow(ranked)))) {
    row <- ranked[i, ]
    pair <- ports[match(c(row$origin_id, row$dest_id), ports$id), ]
    ends <- unit(pair$lat, pair$lon)
    angle <- acos(pmax(-1, pmin(1, sum(ends[1, ] * ends[2, ]))))
    if (angle < 1e-6) next
    vector <- (outer(sin((1 - t) * angle), ends[1, ]) +
               outer(sin(t * angle), ends[2, ])) / sin(angle)
    height <- if (row$origin_id < row$dest_id) .33 else .44
    xy <- projection(vector * (1 + sin(pi * t) * angle * height))
    graphics::lines(xy, col = colors[i], lwd = widths[i])
  }
  endpoints <- ports[ports$id %in% c(ranked$origin_id, ranked$dest_id), ]
  xy <- projection(unit(endpoints$lat, endpoints$lon))
  graphics::points(xy, pch = 16, cex = .23, col = "#d5f5e8")
  invisible(NULL)
}
