# Mission folders of the areas whose `stats.gpkg` contains the layer. `sdir` is
# the statistics folder, e.g. to read `results/stats_unfiltered`.
find_missions <- function(areas, layer, sdir = SDIR) {
  gpkgs <- Sys.glob(file.path(sdir, areas, "*", "stats.gpkg"))
  has_layer <- vapply(gpkgs, \(f) layer %in% sf::st_layers(f)$name, logical(1))
  if (!any(has_layer)) stop("No '", layer, "' layer found in ", sdir, call. = FALSE)
  dirname(gpkgs[has_layer])
}

# Columns read from `target_stats`. The fields copied from the ground reference
# layers are left out: their types differ between areas, so they cannot be bound.
TARGET_STATS_COLS <- c(
  "Code", "buffer_m", "ground_filter", "pnt_id", "n_pnts", "n_pnts_last",
  "n_pnts_last_incoherent", "intensity_avg", "thickness", "sum_errs_last",
  "sum_errs_last_sq", "rmse_last", "bias_last"
)

# Read one layer of all the missions of the areas. The area name is stored in
# the column `layer`.
read_stats <- function(areas, layer, sdir = SDIR) {
  lapply(find_missions(areas, layer, sdir), function(folder) {
    stats <- lidaynight::read_one_stats_folder(folder, layer)
    stats$layer <- basename(dirname(folder))
    if (layer == "target_stats") {
      # 15 significant digits: floating-point noise would break ties between
      # equal day/night differences in the Wilcoxon test
      stats <- stats[c("layer", "time", "height", TARGET_STATS_COLS)] |>
        dplyr::mutate(dplyr::across(dplyr::where(is.double), \(x) signif(x, 15)))
    }
    stats
  }) |>
    dplyr::bind_rows()
}

reshape_statistics_long_custom <- function(stats_wide) {
  # `pnt_id` identifies the physical ground-reference target a target-stats
  # row belongs to. It must stay a column (like layer/time/height/class)
  # rather than being melted into a "statistic" of its own, otherwise a
  # day/night pair for the same target can no longer be matched back
  # together (e.g. for a paired test) once the data is in long format.
  tidyr::pivot_longer(
    stats_wide,
    cols = -tidyselect::any_of(c("layer", "time", "height", "class", "buffer_m", "pnt_id")),
    names_to = "statistic",
    values_to = "value"
  )
}

# ROI stats in long format, with the ROI area (`area_m2`) of each mission. It is
# needed to turn a raw point count into a point density comparable across
# missions with differently sized ROIs.
load_global_stats <- function(areas) {
  stats_raw <- read_stats(areas, "roi_stats")
  stats <- lidaynight::select_stats_columns(stats_raw, "roi_stats")

  # Not included in `select_stats_columns()`. `n_pnts_clean` (points neither
  # duplicated nor below zero height) is needed by `normalize_points_by_area()`
  # for the point density.
  stats[c("n_pnts_clean", "layer")] <- stats_raw[c("n_pnts_clean", "layer")]

  reshape_statistics_long_custom(stats) |>
    dplyr::left_join(compute_roi_areas(areas), by = c("layer", "time", "height"))
}

# Area (m^2) of the ROI polygon in which the `roi_stats` of each mission were
# computed.
compute_roi_areas <- function(areas) {
  lapply(find_missions(areas, "roi_stats"), function(folder) {
    # Geodesic area (lon/lat, s2) instead of the area in the mission CRS:
    # some Encinacorba missions are stored in EPSG:32620 (UTM 20N) although
    # the site lies in UTM 30N, so their planar area is inflated by ~1.78x.
    roi <- file.path(folder, "stats.gpkg") |>
      sf::st_read(layer = "roi_stats", quiet = TRUE) |>
      sf::st_transform(4326)

    lidaynight::parse_folder_metadata(folder) |>
      dplyr::mutate(
        layer = basename(dirname(folder)),
        area_m2 = as.numeric(sum(sf::st_area(roi)))
      )
  }) |>
    dplyr::bind_rows()
}

# Convert the raw "Total number of points" count into a point density
# (points / m^2) using the `area_m2` column added by `load_global_stats()`,
# so the global ROI barplot compares acquisitions with differently sized
# ROIs fairly. The density uses the clean point count (`clean_statistic`,
# i.e. without duplicated points and points with negative heights) instead
# of the raw total. Otherwise it would be inflated by the very artifacts
# reported in the duplicate and negative-height metrics. The clean count row
# is dropped afterwards so it isn't plotted as a statistic of its own. Left
# untouched (including keeping `area_m2` out of the result) when `area_m2`
# isn't present, e.g. if statistics other than roi_stats are ever passed
# in.
normalize_points_by_area <- function(
    stats_long,
    statistic_name = "Total number of points",
    clean_statistic = "n_pnts_clean"
) {
  if (!"area_m2" %in% names(stats_long)) {
    return(stats_long)
  }

  stats_long |>
    dplyr::group_by(layer, time, height) |>
    dplyr::mutate(
      n_clean = {
        if (sum(statistic == clean_statistic) != 1L) {
          stop(
            "Expected one '", clean_statistic, "' value to compute the ",
            "point density for ", paste(dplyr::cur_group(), collapse = " "),
            call. = FALSE
          )
        }
        value[statistic == clean_statistic]
      },
      value = dplyr::if_else(
        statistic == statistic_name,
        n_clean / area_m2,
        value
      )
    ) |>
    dplyr::ungroup() |>
    dplyr::filter(statistic != clean_statistic) |>
    dplyr::select(-area_m2, -n_clean)
}

load_target_stats_wide <- function(areas, sdir = SDIR) {
  target_stats <- read_stats(areas, "target_stats", sdir) |>
    dplyr::filter(ground_filter) |>
    dplyr::select(-ground_filter) |>
    dplyr::rename(class = Code)

  # `targetStats()` reports counts as 0 (not NA) when no ground last return
  # fell in the buffer, so `n_pnts_last_incoherent == 0` can mean either
  # "clean target" or "nothing measured". The proportion of incoherent last
  # returns is only defined for detected targets (NA otherwise), and unlike
  # the raw count it is not inflated by a mission simply having more points.
  target_stats$prop_last_incoherent <- ifelse(
    target_stats$n_pnts_last > 0,
    target_stats$n_pnts_last_incoherent / target_stats$n_pnts_last,
    NA_real_
  )

  target_stats
}

load_target_stats <- function(areas, target_buffer_m = 0.5, sdir = SDIR) {
  target_stats <- load_target_stats_wide(areas, sdir)

  # Some sites (e.g. quinces) were run with several buffer radii as part of
  # a buffer sensitivity test, so more than one `buffer_m` value can be
  # present per site/class/time/height. Restrict to a single canonical
  # buffer for the standard day/night comparison plots, otherwise those
  # extra rows get silently pooled together with the rest. Pass
  # `target_buffer_m = NULL` to keep every buffer (e.g. for a dedicated
  # buffer-sensitivity plot).
  if (!is.null(target_buffer_m)) {
    target_stats <- target_stats[
      abs(target_stats$buffer_m - target_buffer_m) < 1e-6,
    ]
  }

  target_stats_long <- reshape_statistics_long_custom(target_stats)
  target_stats_long
}

# Ground-reference targets located outside a site's common AOI (the area
# covered by every compared mission, see R/common_aoi.R) can never
# intersect a LAS point regardless of buffer radius. Their `pnt_id` is reproduced
# here exactly as
# `lidaynight::targetStats()` assigns it: sequential row order after
# filtering the area's ground-reference layer to the target classes.
# Returns both the full re-derived id set (`all_ids`) and the subset
# inside the AOI (`inside_ids`); `all_ids` lets callers sanity-check that
# this re-derivation actually matches the ids used in the stats.
# Areas without their own AOI and ground-reference layers reuse another
# area's: alfred_loff covers the same area as alfred, so it uses the
# `alfred_common` AOI and the `alfred` ground-reference targets (no
# `alfred_loff_common` or `alfred_loff` layers exist).
AREA_LAYER_ALIASES <- c(alfred_loff = "alfred")

get_inside_aoi_pnt_ids <- function(area_name, aoi_path, gr_path, target_classes) {
  layer_area <- if (area_name %in% names(AREA_LAYER_ALIASES)) {
    AREA_LAYER_ALIASES[[area_name]]
  } else {
    area_name
  }
  aoi <- sf::st_read(aoi_path, layer = paste0(layer_area, "_common"), quiet = TRUE)
  pnts <- sf::st_read(gr_path, layer = layer_area, quiet = TRUE)
  pnts <- pnts[pnts$Code %in% target_classes, ]
  pnts$pnt_id <- seq_len(nrow(pnts))
  pnts <- sf::st_transform(pnts, sf::st_crs(aoi))

  list(
    all_ids = pnts$pnt_id,
    inside_ids = pnts$pnt_id[lengths(sf::st_intersects(pnts, aoi)) > 0]
  )
}

# Drop target stats rows (any buffer radius) whose ground-reference point
# falls outside its site's common AOI.
filter_target_stats_within_aoi <- function(
  target_stats,
  areas,
  aoi_path,
  gr_path,
  target_classes
) {
  aoi_pnt_ids <- lapply(
    stats::setNames(areas, areas),
    get_inside_aoi_pnt_ids,
    aoi_path = aoi_path,
    gr_path = gr_path,
    target_classes = target_classes
  )

  # Sanity check: every pnt_id present in the stats must be one of the ids
  # re-derived above. Since those ids are reconstructed from
  # ground_reference_targets.gpkg rather than read off the stats' own
  # geometry, a mismatch would mean the re-derivation no longer matches
  # what `lidaynight::targetStats()` actually assigned, and the AOI
  # filter below would silently keep or drop the wrong targets.
  for (area_name in areas) {
    stats_ids <- unique(target_stats$pnt_id[target_stats$layer == area_name])
    unknown_ids <- setdiff(stats_ids, aoi_pnt_ids[[area_name]]$all_ids)

    if (length(unknown_ids) > 0L) {
      stop(
        "Target stats for '", area_name, "' contain pnt_id(s) not found ",
        "among its re-derived ground-reference targets: ",
        paste(unknown_ids, collapse = ", "),
        ". The `pnt_id` order assumed by `get_inside_aoi_pnt_ids()` no ",
        "longer matches `lidaynight::targetStats()`.",
        call. = FALSE
      )
    }
  }

  inside_df <- dplyr::bind_rows(lapply(areas, function(area_name) {
    data.frame(layer = area_name, pnt_id = aoi_pnt_ids[[area_name]]$inside_ids)
  }))

  dplyr::semi_join(target_stats, inside_df, by = c("layer", "pnt_id"))
}

# Drop the targets without any point (of any class) inside the buffer in the day
# or night mission of a site and height. They are gaps in the flight coverage,
# so counting them as non-detections would be wrong. The target is removed from
# both missions. Coverage is read from the rows computed with all the points
# (`targetStats(ground_filter = FALSE)`).
filter_covered_pairs <- function(target_stats, areas, buffer_m = 0.5) {
  all_points <- read_stats(areas, "target_stats") |>
    dplyr::filter(!ground_filter, abs(buffer_m - !!buffer_m) < 1e-6)

  mission <- function(d) unique(paste(d$layer, d$time, d$height))
  no_coverage <- setdiff(mission(target_stats), mission(all_points))
  if (length(no_coverage) > 0L) {
    stop(
      "Missing all-points target stats in: ", paste(no_coverage, collapse = ", "),
      ". Rerun R/compute_stats.R for these missions.",
      call. = FALSE
    )
  }

  gaps <- dplyr::filter(all_points, n_pnts == 0)

  key <- function(d) paste(d$layer, d$height, d$pnt_id)
  is_gap <- key(target_stats) %in% key(gaps)

  if (any(is_gap)) {
    dropped <- unique(data.frame(
      layer = target_stats$layer[is_gap],
      height = as.character(target_stats$height[is_gap]),
      pnt_id = target_stats$pnt_id[is_gap]
    ))
    message("Targets without coverage in one of the paired missions (excluded):")
    message(paste(utils::capture.output(print(dropped, row.names = FALSE)), collapse = "\n"))
  }

  target_stats[!is_gap, ]
}
