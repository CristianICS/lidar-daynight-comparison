#!/usr/bin/env Rscript
library(lidaynight)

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

# Optional flag to classify the ground after removing the isolated noise points
outlier_filter <- "--outlier-filter" %in% args
args <- args[args != "--outlier-filter"]

if (!length(args) %in% c(5, 6)) {
  stop(
    "Usage: Rscript compute_stats.R <point_clouds_dir> <time> <height> <area> <buffer_m> [epsg] [--folder=<name>] [--targets=<layer>] [--targets-only] [--outlier-filter]",
    "\nExample: Rscript <script>.R \"W/pclouds\" day 100 alfred 0.5",
    "\nExample: Rscript <script>.R \"W/pclouds\" night 100 encinacorba_hillside 0.5 32630",
    "\nExample: Rscript <script>.R \"W/pclouds\" day 100 alfred 0.5 --folder=custom_name",
    call. = FALSE
  )
}

# Mission properties
time <- args[[2]]
height <- args[[3]]
area <- args[[4]]

# Buffer radius to compute the target metrics
buffer_m <- as.numeric(args[[5]])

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

ROOT <- getwd()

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

# Folder to store the computed stats
STATSPATH <- openStatsFolder(ROOT, area, time, height)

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
if (outlier_filter) {
  fmpath_cls <- file.path(fmpath_retiled, "cls")
  backup <- file.path(fmpath_retiled, "cls_unfiltered")
  # Written when the classification ends. Without it, the classified files are
  # unfiltered or incomplete
  marker <- file.path(fmpath_cls, "outlier_filter_done.csv")

  if (!file.exists(marker)) {
    # Keep the classification without the filter
    if (dir.exists(fmpath_cls) && !dir.exists(backup)) {
      if (!file.rename(fmpath_cls, backup)) stop("Could not rename: ", fmpath_cls)
    }

    groundClassification(fmpath_retiled, overwrite = TRUE, outlier_filter = TRUE)

    count_points <- function(folder) {
      if (!dir.exists(folder)) return(NA_real_)
      sum(lidR::readLAScatalog(folder)@data$Number.of.point.records)
    }
    n_before <- count_points(backup)
    n_after <- count_points(fmpath_cls)
    utils::write.csv(
      data.frame(n_unfiltered = n_before, n_filtered = n_after, n_removed = n_before - n_after),
      marker,
      row.names = FALSE
    )
  } else {
    message("Using the existing filtered classification.")
  }

  file.copy(marker, file.path(STATSPATH, "outlier_filter.csv"), overwrite = TRUE)
} else {
  fmpath_cls <- groundClassification(fmpath_retiled, overwrite=FALSE)
}

# Compute ground reference statistics for each ground reference target
# ------------------------------------------------------------------------------
targetStats(
  fmpath_cls,
  GRPATH,
  "Height",
  "Code",
  targets_layer,
  buffer_m = buffer_m,
  out_folder = STATSPATH
)

# Same metrics with all the points. Only used to know which targets have data:
# a target without any point was not covered by the flight
targetStats(
  fmpath_cls,
  GRPATH,
  "Height",
  "Code",
  targets_layer,
  buffer_m = buffer_m,
  out_folder = STATSPATH,
  ground_filter = FALSE
)

# Remove all objects from the global environment and release unused memory
rm(list = ls(envir = .GlobalEnv), envir = .GlobalEnv)
gc()
