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

# Optional folder (inside `retiled`) for the filtered classification. Used to
# classify again when the existing folder is wrong and cannot be deleted.
# Defaults to the newest complete `cls_filtered*` folder, or `cls_filtered`
cls_flag <- "^--cls-folder="
is_cls <- grepl(cls_flag, args)
cls_folder <- if (any(is_cls)) sub(cls_flag, "", args[is_cls][1]) else NULL
if (identical(cls_folder, "")) stop("Empty --cls-folder value.", call. = FALSE)
if (!is.null(cls_folder) && !outlier_filter) {
  stop("--cls-folder needs --outlier-filter.", call. = FALSE)
}
args <- args[!is_cls]

# Optional folder for the statistics, relative to the project. Defaults to
# results/stats
stats_flag <- "^--stats-dir="
is_stats <- grepl(stats_flag, args)
stats_dir <- if (any(is_stats)) sub(stats_flag, "", args[is_stats][1]) else NULL
if (identical(stats_dir, "")) stop("Empty --stats-dir value.", call. = FALSE)
args <- args[!is_stats]

if (!length(args) %in% c(5, 6)) {
  stop(
    "Usage: Rscript compute_stats.R <point_clouds_dir> <time> <height> <area> <buffer_m> [epsg] [--folder=<name>] [--targets=<layer>] [--targets-only] [--outlier-filter] [--cls-folder=<name>] [--stats-dir=<dir>]",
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
if (is.null(stats_dir)) {
  STATSPATH <- openStatsFolder(ROOT, area, time, height)
} else {
  STATSPATH <- file.path(ROOT, stats_dir, area, mission_folder)
  dir.create(STATSPATH, recursive = TRUE, showWarnings = FALSE)
  if (!dir.exists(STATSPATH)) stop("Could not create: ", STATSPATH, call. = FALSE)
}
message("Stats folder: ", STATSPATH)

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
count_points <- function(folder) {
  if (length(list.files(folder, "\\.la[sz]$")) == 0) return(NA_real_)
  sum(lidR::readLAScatalog(folder)@data$Number.of.point.records)
}

if (outlier_filter) {
  # The filtered classification is written in its own folder. Nothing is renamed
  # or deleted, because the network drives may only allow creating files
  # Written when the classification ends. Without it, the classified files are
  # incomplete
  marker_name <- "outlier_filter_done.csv"

  if (is.null(cls_folder)) {
    # The newest complete folder: `cls` (previous layout, filtered files in `cls`
    # and unfiltered ones in `cls_unfiltered`), `cls_filtered`, `cls_filtered_2`...
    found <- list.dirs(fmpath_retiled, full.names = FALSE, recursive = FALSE)
    found <- found[grepl("^cls_filtered(_[0-9]+)?$", found)]
    rank <- suppressWarnings(as.numeric(sub("^cls_filtered_?", "", found)))
    found <- found[order(ifelse(is.na(rank), 1, rank))]
    done <- c("cls", found)
    done <- done[file.exists(file.path(fmpath_retiled, done, marker_name))]
    cls_folder <- if (length(done) > 0) tail(done, 1) else "cls_filtered"
  }
  fmpath_cls <- file.path(fmpath_retiled, cls_folder)
  marker <- file.path(fmpath_cls, marker_name)
  message("Filtered classification folder: ", fmpath_cls)

  if (!file.exists(marker)) {
    dir.create(fmpath_cls, showWarnings = FALSE)
    if (!dir.exists(fmpath_cls)) stop("Could not create: ", fmpath_cls)

    # Same steps as `groundClassification(outlier_filter = TRUE)`, which can only
    # write in `cls`. Files from an interrupted run are overwritten
    ctg <- openCatalog(fmpath_retiled)
    lidR::opt_output_files(ctg) <- file.path(fmpath_cls, "{*}_ground")
    lidR::opt_chunk_size(ctg) <- 0
    lidR::opt_chunk_buffer(ctg) <- 10
    lidR::opt_laz_compression(ctg) <- TRUE

    classify_chunk <- function(chunk) {
      las <- lidR::readLAS(chunk)
      if (lidR::is.empty(las)) return(NULL)
      las <- lidR::classify_noise(las, lidR::ivf(res = 5, n = 2))
      las <- lidR::filter_poi(las, Classification != 18L)
      # Sparse edge tiles can be all noise: skip them
      if (lidR::is.empty(las)) return(NULL)
      las <- lidR::classify_ground(las, lidR::ptd(res = 20))
      # Drop the buffer points
      las <- lidR::filter_poi(las, buffer == 0)
      if (lidR::is.empty(las)) return(NULL)
      las
    }
    message("Starting filtered ground classification...")
    # When a chunk fails (except the first one), lidR only prints a message and
    # returns the partial output. Catch it, so the marker is not written
    chunk_failed <- FALSE
    withCallingHandlers(
      lidR::catalog_apply(
        ctg,
        classify_chunk,
        .options = list(need_buffer = TRUE, automerge = TRUE)
      ),
      message = function(m) {
        if (grepl("error occurred when processing the chunk", conditionMessage(m))) {
          chunk_failed <<- TRUE
        }
      }
    )
    if (chunk_failed) {
      stop(
        "A chunk failed: the filtered classification is incomplete. It is in ",
        fmpath_cls, ". Classify again into a new folder (--cls-folder).",
        call. = FALSE
      )
    }

    # The filter reads the retiled files, so they are the reference count
    n_before <- count_points(fmpath_retiled)
    n_after <- count_points(fmpath_cls)
    # The filter removes isolated points only (below 0.01 % in every complete
    # mission): stop when more than 1 % is missing
    if (is.na(n_after) || n_after > n_before || (n_before - n_after) / n_before > 0.01) {
      stop(
        "The filtered classification has ", n_after, " of ", n_before,
        " points: it is incomplete. It is in ", fmpath_cls,
        ". Classify again into a new folder (--cls-folder).",
        call. = FALSE
      )
    }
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
  # lidR drops the points on the maximum X and Y of each tile (it takes them as
  # buffer), so a complete classification has slightly fewer points (0.0017 % in
  # S1 night 40 m). A larger difference means that it was interrupted, or that
  # lidR returned a partial output
  n_retiled <- count_points(fmpath_retiled)
  n_cls <- count_points(fmpath_cls)
  if (is.na(n_cls) || n_cls > n_retiled || (n_retiled - n_cls) / n_retiled > 1e-4) {
    stop(
      "The classification in ", fmpath_cls, " has ", n_cls, " points, but the ",
      "retiled files have ", n_retiled, ". It is incomplete, or it comes from ",
      "other files.",
      call. = FALSE
    )
  }
  message("Classified points: ", n_cls, " of ", n_retiled)

  # Tiles without a classified file, too small to exceed the tolerance
  tiles <- sub("\\.la[sz]$", "", list.files(fmpath_retiled, "\\.la[sz]$"))
  cls_tiles <- sub("_ground\\.la[sz]$", "", list.files(fmpath_cls, "\\.la[sz]$"))
  missing_tiles <- setdiff(tiles, cls_tiles)
  if (length(missing_tiles) > 0) {
    message("Tiles without classified file: ", paste(missing_tiles, collapse = ", "))
  }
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
