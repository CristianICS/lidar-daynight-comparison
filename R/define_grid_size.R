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

if (length(args) != 5) {
  stop(
    "Usage: Rscript define_grid_size.R <point_clouds_dir> <time> <height> <area> <chunk_size> [--folder=<name>]",
    "\nExample: Rscript define_grid_size.R W/pclouds day 100 alfred 75",
    "\nExample: Rscript define_grid_size.R W/pclouds night 40 quinces 150 --folder=custom_name",
    call. = FALSE
  )
}

# Mission properties
time <- args[[2]]
height <- args[[3]]
area <- args[[4]]
requested_size <- as.numeric(args[[5]])

point_clouds_dir <- args[[1]]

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

# Select the current flight mission path
mission_folder <- paste(time, height, sep="_")
if (is.null(pc_folder)) pc_folder <- mission_folder
FMPATH <- file.path(point_clouds_dir, pc_folder)

# Store the grid params inside the result folder
results_folder <- file.path(getwd(), "results", "grids", area, mission_folder)
if (!dir.exists(results_folder)) {
  dir.create(results_folder, recursive = TRUE)
}

checkTileGrid(FMPATH, results_folder, chunk_size=requested_size)
