#!/usr/bin/env Rscript
args <- commandArgs(trailingOnly = TRUE)

if (length(args) != 3) {
  stop(
    "Usage: Rscript common_aoi.R <point_clouds_dir> <area> <pnts_filter>",
    "\nExample: Rscript <script>.R W/pclouds alfred FALSE",
    call. = FALSE
  )
}

# Mission properties
point_clouds_dir <- args[[1]]
area <- args[[2]]
pnts_filter <- as.logical(args[[3]])


area_opts <- c(
  "alfred",
  "alfred_loff",
  "quinces",
  "artieda",
  "encinacorba_hillside",
  "encinacorba_scenery"
)

if (!area %in% area_opts) {
  stop(
    "\nInvalid <area> parameter '", area,
    "'.\n Available options are: ", paste(area_opts, collapse= ", "),
    call. = FALSE
  )
}

message(paste("Processing", area, sep=" "))

# Predefined missions
missions <- c(
  "night_100",
  "night_40",
  "day_100",
  "day_40"
)

# Shared folder containing metadata for all missions
data_folder <- file.path(getwd(), "data", "metadata")

# Final AOIs (read by the stats scripts) and intermediate products (figures)
aoi_path <- file.path(data_folder, "flights_common_aoi.gpkg")
steps_path <- file.path(data_folder, "flights_common_aoi_steps.gpkg")

# The common AOI is only valid if every mission is available
missing_missions <- missions[!dir.exists(file.path(point_clouds_dir, missions))]
if (length(missing_missions) > 0) {
  stop(
    "Missing mission folders in '", point_clouds_dir, "': ",
    paste(missing_missions, collapse = ", "),
    call. = FALSE
  )
}

# Keep only the polygonal parts of the geometries. sf::st_intersection() can
# also return lines and points where polygons merely touch.
keep_polygons <- function(x) {
  is_polygon <- sf::st_geometry_type(x) %in% c("POLYGON", "MULTIPOLYGON")
  if (!all(is_polygon)) {
    x <- suppressWarnings(sf::st_collection_extract(x, "POLYGON"))
  }
  x <- x[!sf::st_is_empty(x), ]
  sf::st_cast(x, "MULTIPOLYGON")
}

# Save one intermediate product
write_step <- function(x, step, crs) {
  sf::st_write(
    sf::st_transform(keep_polygons(x), crs),
    steps_path,
    layer = paste0(area, "_", step),
    delete_layer = TRUE,
    quiet = TRUE
  )
}

# Compute the gt4 AOI for one mission. Returns a list with the footprints, the
# polygons with their number of overlapping footprints, and the gt4 AOI.
extract_gt4_aoi <- function(mission_name, point_cloud_dir) {

  ctg <- lidR::readLAScatalog(file.path(point_cloud_dir, mission_name))

  # Footprints are the bounding boxes stored in the LAZ headers
  tiles <- sf::st_sf(
    mission = mission_name,
    tile_id = seq_len(nrow(ctg@data)),
    filename = basename(ctg@data$filename),
    geometry = ctg@data$geometry,
    crs = sf::st_crs(ctg)
  )

  tiles <- sf::st_make_valid(tiles)

  overlap_count <- sf::st_intersection(tiles) |>
    dplyr::select(mission, n_overlaps = n.overlaps, geometry)

  gt4 <- dplyr::filter(overlap_count, n_overlaps > 4)

  if (nrow(gt4) == 0) {
    stop("No gt4 polygons found for mission: ", mission_name, call. = FALSE)
  }

  # Dissolve gt4 polygons within the mission
  gt4_aoi <- sf::st_sf(
    mission = mission_name,
    geometry = sf::st_union(gt4),
    crs = sf::st_crs(gt4)
  )

  gt4_aoi <- sf::st_make_valid(gt4_aoi)

  list(footprints = tiles, overlap_count = overlap_count, aoi = gt4_aoi)
}

# Apply to all missions
mission_steps <- lapply(
  missions,
  extract_gt4_aoi,
  point_cloud_dir = point_clouds_dir
)

# Mission AOIs in their original CRS
mission_aoi_list <- lapply(mission_steps, `[[`, "aoi")
mission_gt4_list <- mission_aoi_list

# Check CRS for all the missions
# Encinacorba hillside mission contains two different CRS
get_crs <- function(x) {paste0(sf::st_crs(x)$epsg, " ")}
crs_list <- lapply(mission_gt4_list, get_crs)
message(paste0("AOI CRSs: ", crs_list))
if (area %in% c("encinacorba_hillside", "artieda")) {
  mission_gt4_list <- lapply(mission_gt4_list, sf::st_transform, crs=32630)
}

mission_gt4_aoi <- dplyr::bind_rows(mission_gt4_list)

# Count how many mission-level gt4 AOIs overlap each output polygon
mission_overlap_count <- sf::st_intersection(mission_gt4_aoi)

mission_overlap_count <- mission_overlap_count |>
  dplyr::mutate(n_mission_overlaps = lengths(origins)) |>
  dplyr::select(n_mission_overlaps, geometry)

# Keep areas shared by all missions
common_gt4_aoi <- mission_overlap_count |>
  dplyr::filter(n_mission_overlaps == length(missions))

common_gt4_aoi <- sf::st_make_valid(common_gt4_aoi)

if (nrow(common_gt4_aoi) == 0) {
  stop("No common gt4 AOI was found across all missions.")
}

# Common AOI before the optional target points filter
common_gt4_aoi_unfiltered <- sf::st_sf(
  layer = "common_gt4_aoi",
  geometry = sf::st_union(common_gt4_aoi),
  crs = sf::st_crs(common_gt4_aoi)
)

# Keep only common AOI polygons containing target points
if (pnts_filter) {
  pnts_path <- file.path(data_folder, "ground_reference_targets.gpkg")
  pnts_sf <- sf::st_read(pnts_path, area, quiet=TRUE)

  pnts_sf <- sf::st_transform(pnts_sf, sf::st_crs(common_gt4_aoi))

  common_gt4_aoi_with_points <- common_gt4_aoi[
    lengths(sf::st_intersects(common_gt4_aoi, pnts_sf)) > 0,
  ]

  if (nrow(common_gt4_aoi_with_points) == 0) {
    stop("No common gt4 AOI polygons intersect the target points.")
  }

  common_gt4_aoi <- common_gt4_aoi_with_points
}

# Dissolve final result
common_gt4_aoi_dissolved <- sf::st_sf(
  layer = "common_gt4_aoi",
  geometry = sf::st_union(common_gt4_aoi),
  crs = sf::st_crs(common_gt4_aoi)
)

common_gt4_aoi_dissolved <- sf::st_make_valid(common_gt4_aoi_dissolved)

# Save intermediate products, all in the CRS of the common AOI
aoi_crs <- sf::st_crs(common_gt4_aoi)

# Missions of the same area can have different CRSs: transform before binding
bind_step <- function(name) {
  mission_steps |>
    lapply(`[[`, name) |>
    lapply(sf::st_transform, crs = aoi_crs) |>
    dplyr::bind_rows()
}

write_step(bind_step("footprints"), "1_footprints", aoi_crs)
write_step(bind_step("overlap_count"), "2_overlap_count", aoi_crs)
write_step(mission_gt4_aoi, "3_mission_aoi", aoi_crs)
write_step(mission_overlap_count, "4_mission_overlap", aoi_crs)
write_step(common_gt4_aoi_unfiltered, "5_common", aoi_crs)

# Save mission AOIs
for (i in seq_along(missions)) {
  sf::st_write(
    mission_aoi_list[[i]],
    aoi_path,
    layer = paste0(area, "_", missions[[i]]),
    delete_layer = TRUE,
    quiet = TRUE
  )
}

# Save output
sf::st_write(
  common_gt4_aoi_dissolved,
  aoi_path,
  layer = paste0(area, "_common"),
  delete_layer = TRUE
)
