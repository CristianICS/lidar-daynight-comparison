#!/usr/bin/env Rscript
library(lidaynight)

ROOT <- getwd()
source(file.path(ROOT, "R", "utils", "classification.R"))

args <- commandArgs(trailingOnly = TRUE)

# Optional name of the point cloud folder inside <point_clouds_dir>.
# Defaults to <time>_<height>
folder_flag <- "^--folder="
is_folder <- grepl(folder_flag, args)
pc_folder <- if (any(is_folder)) sub(folder_flag, "", args[is_folder][1]) else NULL
if (identical(pc_folder, "")) stop("Empty --folder value.", call. = FALSE)
args <- args[!is_folder]

# Optional layer with the ground reference targets. Defaults to <area>.
# Needed when the point cloud and the targets are in different reference frames
targets_flag <- "^--targets="
is_targets <- grepl(targets_flag, args)
targets_layer <- if (any(is_targets)) sub(targets_flag, "", args[is_targets][1]) else NULL
if (identical(targets_layer, "")) stop("Empty --targets value.", call. = FALSE)
args <- args[!is_targets]

# Optional flag to skip the global statistics
targets_only <- "--targets-only" %in% args
args <- args[args != "--targets-only"]

# The options left are unknown (e.g. removed ones, as --outlier-filter)
if (!length(args) %in% c(5, 6) || any(grepl("^--", args))) {
  stop(
    "Usage: Rscript compute_stats.R <point_clouds_dir> <time> <height> <area> <buffer_m>[,<buffer_m>...] [epsg] [--folder=<name>] [--targets=<layer>] [--targets-only]",
    "\nExample: Rscript <script>.R \"W/pclouds\" day 100 alfred 0.5",
    "\nExample: Rscript <script>.R \"W/pclouds\" day 100 alfred \"0.25,0.5,0.75,1\"",
    "\nExample: Rscript <script>.R \"W/pclouds\" night 100 encinacorba_hillside 0.5 32630",
    "\nExample: Rscript <script>.R \"W/pclouds\" day 100 alfred 0.5 --folder=custom_name",
    call. = FALSE
  )
}

# Mission properties
time <- args[[2]]
height <- args[[3]]
area <- args[[4]]

# Buffer radii to compute the target metrics, separated by commas
buffers_m <- suppressWarnings(as.numeric(strsplit(args[[5]], ",")[[1]]))
if (length(buffers_m) == 0 || anyNA(buffers_m) || any(buffers_m <= 0)) {
  stop("\nInvalid <buffer_m> parameter '", args[[5]], "'.", call. = FALSE)
}

point_clouds_dir <- args[[1]]

# Optional CRS (EPSG code) to compute the stats in. Needed when a mission is
# stored in a CRS whose map units are not ground meters at the site (e.g.
# Encinacorba missions stored in UTM 20N instead of UTM 30N)
epsg <- if (length(args) == 6) as.numeric(args[[6]]) else NULL

if (!is.null(epsg) && is.na(epsg)) {
  stop("\nInvalid <epsg> parameter '", args[[6]], "'.", call. = FALSE)
}

time_opts <- c("day", "night")
if (!time %in% time_opts) {
  stop(
    "\nInvalid <time> parameter '", time,
    "'.\n Available options are: ", paste(time_opts, collapse= ", "),
    call. = FALSE
  )
}

height_opts <- c(100, 75, 40)
if (!height %in% height_opts) {
  stop(
    "\nInvalid <height> parameter '", height,
    "'.\n Available options are: ", paste(height_opts, collapse=", "),
    call. = FALSE
  )
}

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

message(paste("Processing", area, time, height, sep=" "))

# Process the operations in parallel
n_workers <- max(1, parallel::detectCores() - 10)

# Select the current flight mission path
mission_folder <- paste(time, height, sep="_")
if (is.null(pc_folder)) pc_folder <- mission_folder
FMPATH <- file.path(point_clouds_dir, pc_folder)

if (!dir.exists(FMPATH)) {
    stop("Mission folder does not exists: ", FMPATH)
}
message("Mission folder: ", FMPATH)

# Area of interest
aoi_layer <- paste0(area, "_common")
AOIPATH <- file.path(ROOT, "data/metadata/flights_common_aoi.gpkg")

# Ground reference path
gr_fname <- "ground_reference_targets.gpkg"
GRPATH <- file.path(ROOT, "data/metadata", gr_fname)
if (is.null(targets_layer)) targets_layer <- area
# `openSpatial()` falls back to the first layer if the name does not exist
if (!targets_layer %in% sf::st_layers(GRPATH)$name) {
  stop("Targets layer '", targets_layer, "' not found in ", GRPATH, call. = FALSE)
}
message("Targets layer: ", targets_layer)

# GeoPackage to store the computed stats, one layer per kind of statistics
STATSPATH <- file.path(openStatsFolder(ROOT, area, time, height), "stats.gpkg")

# Retile mission laz files
# ------------------------------------------------------------------------------
grids_folder <- file.path(ROOT, "results", "grids", area, mission_folder)
grid_params_path  <- file.path(grids_folder, "retile_chunk_params.rds")
grid_params <- readRDS(grid_params_path)

fmpath_retiled <- retileCatalog(FMPATH, grid_params, n_workers = n_workers)

compressLasFolder(fmpath_retiled)

# Reproject the retiled catalog in place (after retiling, so the stored grid
# params, defined in the original CRS, still apply)
# ------------------------------------------------------------------------------
if (!is.null(epsg)) {
  reprojectCatalog(fmpath_retiled, epsg, n_workers = n_workers)
}

# Compute global statistics within the AOI region
# ------------------------------------------------------------------------------
if (!targets_only) {
  globalStats(fmpath_retiled, AOIPATH, STATSPATH, layer_name = aoi_layer)
}

# Ground classification
# ------------------------------------------------------------------------------
fmpath_cls <- find_cls_folder(fmpath_retiled)
marker <- file.path(fmpath_cls, CLS_MARKER)
message("Filtered classification folder: ", fmpath_cls)

# Finished classifications are reused: PTD does not give exactly the same ground
# points in every run
is_new <- !file.exists(marker)
if (is_new) classify_filtered_ground(fmpath_retiled, fmpath_cls)

# Do not overwrite existing counts with an old marker: the one of Alfred day 40 m
# also counts the points on the tile edges
has_counts <- file.exists(STATSPATH) &&
  "outlier_filter" %in% sf::st_layers(STATSPATH)$name
if (is_new || !has_counts) {
  sf::st_write(
    utils::read.csv(marker), STATSPATH, "outlier_filter",
    delete_layer = TRUE, quiet = TRUE
  )
}

# Compute ground reference statistics for each ground reference target
# ------------------------------------------------------------------------------
target_stats <- function(buffer_m, ground_filter) {
  targetStats(
    fmpath_cls,
    GRPATH,
    "Height",
    "Code",
    targets_layer,
    buffer_m = buffer_m,
    ground_filter = ground_filter
  )
}

ground_stats <- lapply(buffers_m, target_stats, ground_filter = TRUE)

# Same metrics with all the points. Only used to know which targets have data:
# a target without any point was not covered by the flight. The coverage is
# always read at 0.5 m (`filter_covered_pairs()`)
all_points_stats <- target_stats(0.5, ground_filter = FALSE)

# The whole layer is replaced: buffers not computed in this run are removed
sf::st_write(
  do.call(rbind, c(ground_stats, list(all_points_stats))),
  STATSPATH, "target_stats",
  delete_layer = TRUE, quiet = TRUE
)

# Remove all objects from the global environment and release unused memory
rm(list = ls(envir = .GlobalEnv), envir = .GlobalEnv)
gc()
