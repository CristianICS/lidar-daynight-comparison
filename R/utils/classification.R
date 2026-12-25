# Ground classification without isolated noise points

# Written when the classification ends. A folder without it is incomplete
CLS_MARKER <- "outlier_filter_done.csv"

# Folder with the filtered classification, inside the `retiled` one: the newest
# complete version (`cls_filtered`, `cls_filtered_2`...). If there is none, the
# next unused name, because the files of an interrupted run cannot be
# overwritten on the network drives.
find_cls_folder <- function(retiled_path) {
  folders <- list.dirs(retiled_path, full.names = FALSE, recursive = FALSE)
  folders <- folders[grepl("^cls_filtered(_[0-9]+)?$", folders)]
  versions <- rep(1, length(folders))
  numbered <- folders != "cls_filtered"
  versions[numbered] <- as.numeric(sub("^cls_filtered_", "", folders[numbered]))

  complete <- file.exists(file.path(retiled_path, folders, CLS_MARKER))
  if (any(complete)) {
    newest <- folders[complete][which.max(versions[complete])]
    return(file.path(retiled_path, newest))
  }
  if (length(folders) == 0) return(file.path(retiled_path, "cls_filtered"))
  file.path(retiled_path, paste0("cls_filtered_", max(versions) + 1))
}

# Remove the isolated noise points of each tile, classify the ground and write
# the result in `cls_path`. The marker, with the number of points before and
# after the filter, is written at the end.
#
# The chunks are processed in a loop because `lidR::catalog_apply()` returns a
# partial output, without an error, when a chunk fails. Here any error, or a tile
# that cannot be read completely, stops the run before writing the marker.
classify_filtered_ground <- function(retiled_path, cls_path) {
  dir.create(cls_path, showWarnings = FALSE)
  if (!dir.exists(cls_path)) stop("Could not create: ", cls_path, call. = FALSE)

  ctg <- lidaynight::openCatalog(retiled_path)
  lidR::opt_output_files(ctg) <- file.path(cls_path, "{*}_ground")
  lidR::opt_chunk_size(ctg) <- 0
  lidR::opt_chunk_buffer(ctg) <- 10
  chunks <- lidR::engine_chunks(ctg, plot = FALSE)

  n_unfiltered <- 0
  n_filtered <- 0
  for (i in seq_along(chunks)) {
    message("Classifying tile ", i, " of ", length(chunks))
    las <- lidR::readLAS(chunks[[i]])
    # A truncated file is read without an R error: compare with its header
    box <- ctg@data[i, ]
    n_read <- sum(
      las$X >= box$Min.X - 1e-4 & las$X <= box$Max.X + 1e-4 &
        las$Y >= box$Min.Y - 1e-4 & las$Y <= box$Max.Y + 1e-4
    )
    if (n_read < box$Number.of.point.records) {
      stop(
        "Only ", n_read, " of ", box$Number.of.point.records,
        " points could be read from ", box$filename,
        call. = FALSE
      )
    }
    if (lidR::is.empty(las)) next
    # Count inside the tile only. lidR takes the points on its maximum X and Y as
    # buffer, so they are never written and must not be counted as noise
    n_unfiltered <- n_unfiltered + sum(las$buffer == 0)

    las <- lidR::classify_noise(las, lidR::ivf(res = 5, n = 2))
    las <- lidR::filter_poi(las, Classification != lidR::LASNOISE)
    n_tile <- sum(las$buffer == 0)
    # Sparse edge tiles can be all noise: skip them
    if (n_tile == 0) next

    las <- lidR::classify_ground(las, lidR::ptd(res = 20))
    las <- lidR::filter_poi(las, buffer == 0)
    lidR::writeLAS(las, paste0(chunks[[i]]@save, ".laz"))
    n_filtered <- n_filtered + n_tile
  }
  if (n_filtered == 0) stop("No points to classify in: ", retiled_path, call. = FALSE)

  utils::write.csv(
    data.frame(
      n_unfiltered = n_unfiltered,
      n_filtered = n_filtered,
      n_removed = n_unfiltered - n_filtered
    ),
    file.path(cls_path, CLS_MARKER),
    row.names = FALSE
  )
  invisible(cls_path)
}
