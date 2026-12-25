# Human-readable site names, keyed by the `layer` values used throughout the
# stats tables (see `areas` in compute_graphics_internal.R). Shared across
# every plotting function below that facets by site.
site_labels <- c(
  alfred = "Alfred",
  alfred_loff = "Alfred LOff",
  quinces = "Quinces",
  encinacorba_hillside = "S1",
  encinacorba_scenery = "S2"
)

# Human-readable target class names, keyed by the `class` values used
# throughout the stats tables. Shared across every plotting function below
# that facets by class.
class_labels <- c(
  road = "Road",
  dense_treed = "Dense treed",
  open_treed = "Open treed",
  shrub = "Shrub"
)

# Day/night colours shared by every plotting function below: fills for bars,
# boxes and violins, and lines for outlines. The day line is a darker yellow
# than the day fill, which is too pale to read as a line on white.
time_fill_colors <- c(day = "#f9f0a1", night = "#867493")
time_line_colors <- c(day = "#d9bf2b", night = "#867493")

# Soft grey fill for facet panels without valid data, so the reader can tell
# "no data" apart from a panel of zeros. Panels are the full grid of the
# observed `rows` x `cols` combinations; those with no non-NA `value_col` get
# a borderless rectangle covering the whole panel (and its grid lines).
# `rows`/`cols` must match the variables passed to `facet_grid()`.
no_data_panels <- function(stats, rows, cols, value_col = "value", fill = "grey90") {
  with_data <- stats |>
    dplyr::filter(!is.na(.data[[value_col]])) |>
    dplyr::distinct(dplyr::across(dplyr::all_of(c(rows, cols))))

  empty_panels <- dplyr::cross_join(
    dplyr::distinct(stats, dplyr::across(dplyr::all_of(rows))),
    dplyr::distinct(stats, dplyr::across(dplyr::all_of(cols)))
  ) |>
    dplyr::anti_join(with_data, by = c(rows, cols))

  ggplot2::geom_rect(
    data = empty_panels,
    xmin = -Inf, xmax = Inf, ymin = -Inf, ymax = Inf,
    fill = fill,
    color = NA,
    inherit.aes = FALSE
  )
}

# Share of daytime targets without ground last returns (n_pnts_last == 0) per
# site, class and altitude, before and after removing the isolated noise points.
# `stats_long` is the long target table of both classifications, with a `filter`
# column ("without"/"with"). It should already be restricted to the targets
# inside the common AOI and covered by both missions of each pair, otherwise
# uncovered targets show up as missing ground.
make_missing_ground_filter_plot <- function(stats_long) {
  filter_labels <- c(without = "Without filter", with = "With filter")
  filter_fill_colors <- c(
    without = time_fill_colors[["day"]],
    with = time_line_colors[["day"]]
  )

  stats_plot <- stats_long |>
    dplyr::filter(statistic == "n_pnts_last", time == "day") |>
    dplyr::group_by(layer, height, class, filter) |>
    dplyr::summarise(
      n_targets = dplyr::n(),
      n_missing = sum(value == 0),
      percent_missing = 100 * n_missing / n_targets,
      .groups = "drop"
    ) |>
    dplyr::mutate(filter = factor(filter, levels = names(filter_labels)))

  ggplot2::ggplot(
    stats_plot,
    ggplot2::aes(x = factor(height), y = percent_missing, fill = filter)
  ) +
    no_data_panels(stats_plot, "class", "layer", "percent_missing") +
    ggplot2::geom_col(
      width = 0.7,
      position = ggplot2::position_dodge(width = 0.75),
      color = "black",
      linewidth = 0.3
    ) +
    # Missing/total count above each bar: groups range from 2 to 43 targets,
    # and the labels also show that the empty positions are zeros.
    ggplot2::geom_text(
      ggplot2::aes(label = paste0(n_missing, "/", n_targets)),
      position = ggplot2::position_dodge(width = 0.75),
      vjust = -0.4,
      size = 2.3
    ) +
    ggplot2::scale_y_continuous(limits = c(0, 115), breaks = seq(0, 100, 25)) +
    ggplot2::scale_fill_manual(values = filter_fill_colors, labels = filter_labels) +
    ggplot2::facet_grid(
      rows = ggplot2::vars(class),
      cols = ggplot2::vars(layer),
      scales = "free_x",
      space = "free_x",
      labeller = ggplot2::labeller(
        layer = ggplot2::as_labeller(site_labels),
        class = ggplot2::as_labeller(class_labels)
      )
    ) +
    ggplot2::labs(
      x = "Flight altitude (m)",
      y = "Daytime targets without ground returns (%)",
      fill = "Noise filter"
    ) +
    ggplot2::theme_linedraw(base_size = 12) +
    ggplot2::theme(
      panel.grid.major.x = ggplot2::element_blank(),
      strip.text = ggplot2::element_text(face = "bold"),
      legend.position = "bottom"
    )
}

make_dodged_barplot_custom <- function(stats_long, target_statistics = "All", y_label = "Value") {

  # Convert the raw point count into a point density (pnts/m^2), excluding
  # duplicated and negative-height points, when ROI area is available (see
  # `add_roi_area_m2()`), so sites/missions with differently sized ROIs
  # remain comparable.
  stats_long <- normalize_points_by_area(stats_long)

  statistic_labels <- c(
    `Total number of points` = "Point density",
    `Duplicated points (%)` = "Duplicate points (%)",
    `Points with negative heights (%)` = "Negative points (%)",
    `First returns (%)` = "1st",
    `Second returns (%)` = "2nd",
    `Third returns (%)` = "3rd",
    `Points with only single returns (%)` = "Single",
    `Points with more than one return (%)` = "> 1",
    `Outliers` = "Outliers"
  )

  # Collapse the below-1st-quantile and above-99th-quantile outlier counts
  # into a single "Outliers" statistic (sum of both) before anything else
  # (filtering, labelling) operates on `statistic`.
  outlier_stats <- c(
    "Outliers below height 1st quantile",
    "Outliers above height 99th quantile"
  )

  stats_long <- stats_long |>
    dplyr::mutate(
      statistic = dplyr::if_else(statistic %in% outlier_stats, "Outliers", statistic)
    ) |>
    dplyr::group_by(dplyr::across(-value)) |>
    dplyr::summarise(value = sum(value), .groups = "drop")

  available_stats <- unique(stats_long$statistic)

  if (
    length(target_statistics) == 1L &&
    identical(target_statistics, "All")
  ) {
    selected_stats <- available_stats
  } else {
    unknown_stats <- setdiff(target_statistics, available_stats)

    if (length(unknown_stats) > 0L) {
      stop(
        "Unknown statistic(s): ",
        paste(unknown_stats, collapse = ", "),
        call. = FALSE
      )
    }

    selected_stats <- target_statistics
  }

  stats <- stats_long |>
    dplyr::filter(statistic %in% selected_stats) |>
    dplyr::mutate(
      time = factor(time, levels = c("day", "night")),
      statistic = factor(statistic, levels = names(statistic_labels))
    )

  ggplot2::ggplot(
    stats,
    ggplot2::aes(x = factor(height), y = value, fill = time)
  ) +
    no_data_panels(stats, "statistic", "layer") +
    ggplot2::geom_col(
      width = 0.7,
      position = ggplot2::position_dodge(width = 0.75),
      color = "black",
      linewidth = 0.3
    ) +
    ggplot2::scale_fill_manual(values = time_fill_colors) +
    ggplot2::facet_grid(
      rows = ggplot2::vars(statistic),
      cols = ggplot2::vars(layer),
      scales = "free",
      space = "free_x",
      labeller = ggplot2::labeller(
        statistic = ggplot2::as_labeller(statistic_labels),
        layer = ggplot2::as_labeller(site_labels)
      )
    ) +
    ggplot2::labs(
      x = "Flight altitude (m)",
      y = y_label,
      fill = "Time"
    ) +
    ggplot2::theme_linedraw(base_size = 12) +
    ggplot2::theme(
      panel.grid.major.x = ggplot2::element_blank(),
      strip.text.x = ggplot2::element_text(face = "bold"),
      strip.text.y = ggplot2::element_text(face = "bold", angle = -90),
      legend.position = "bottom"
    )
}

make_violin_plot_custom <- function(stats_long, target_statistics = "All") {

  statistic_labels <- c(
    "n_pnts_last" = "N pnts.",
    "n_pnts_last_incoherent" = "N last inch. pnts.",
    "intensity_avg" = "Intensity",
    "thickness" = "Thick. (m)",
    "rmse_last" = "RMSE (m)"
  )

  available_stats <- names(statistic_labels)

  if (
    length(target_statistics) == 1L &&
    identical(target_statistics, "All")
  ) {
    selected_stats <- available_stats
  } else {
    unknown_stats <- setdiff(target_statistics, available_stats)

    if (length(unknown_stats) > 0L) {
      stop(
        "Unknown statistic(s): ",
        paste(unknown_stats, collapse = ", "),
        call. = FALSE
      )
    }

    selected_stats <- target_statistics
  }

  stats <- stats_long |>
    dplyr::filter(statistic %in% selected_stats) |>
    dplyr::mutate(
      time = factor(time, levels = c("day", "night")),
      statistic = factor(statistic, levels = names(statistic_labels))
    )

  ggplot2::ggplot(
    stats,
    ggplot2::aes(x = factor(height), y = value, fill = time)
  ) +
    ggplot2::geom_violin(
      trim = TRUE,
      alpha = 0.75,
      color = "black",
      linewidth = 0.3
    ) +
    ggplot2::scale_fill_manual(values = time_fill_colors) +
    ggplot2::facet_grid(
      rows = ggplot2::vars(statistic),
      cols = ggplot2::vars(layer),
      scales = "free",
      space = "free_x",
      labeller = ggplot2::labeller(
        statistic = ggplot2::as_labeller(statistic_labels),
        layer = ggplot2::as_labeller(site_labels)
      )
    ) +
    ggplot2::labs(
      x = "Flight altitude (m)",
      y = "Value",
      fill = "Time"
    ) +
    ggplot2::theme_minimal(base_size = 12) +
    ggplot2::theme(
      panel.grid.major.x = ggplot2::element_blank(),
      strip.text.x = ggplot2::element_text(face = "bold"),
      strip.text.y = ggplot2::element_text(face = "bold", angle = -90),
      legend.position = "bottom"
    )
}

# Share of targets without ground last returns per buffer radius, laid out
# like `make_missing_ground_filter_plot()` (class x site panels, altitude on x,
# day/night side by side). A larger buffer contains every smaller one, so the
# missing share can only drop as the radius grows; each bar therefore stacks
# the radii, and the top edge of each shade marks the share still missing at
# that radius (top of the bar = smallest radius in white, largest in black).
# Day/night is shown only by the bar outline colour. The label gives
# missing/total targets at the smallest radius.
make_target_na_by_buffer_plot <- function(na_stats) {
  bar_width <- 0.35
  time_offsets <- c(day = -0.1875, night = 0.1875)

  # Discrete x positions are assigned per site, matching the `free_x` facet
  # scale, so the stacked rectangles line up with the altitude labels.
  stats_plot <- na_stats |>
    dplyr::mutate(buffer_cm = round(buffer_m * 100)) |>
    dplyr::group_by(layer) |>
    dplyr::mutate(x_mid = match(height, sort(unique(height)))) |>
    dplyr::group_by(layer, time, height, class) |>
    dplyr::arrange(buffer_cm, .by_group = TRUE) |>
    dplyr::mutate(
      x_mid = x_mid + unname(time_offsets[time]),
      ymax = percent_na,
      ymin = dplyr::lead(percent_na, default = 0)
    ) |>
    dplyr::ungroup()

  bars <- stats_plot |>
    dplyr::group_by(layer, time, height, class) |>
    dplyr::slice_min(buffer_cm, n = 1) |>
    dplyr::ungroup()

  stats_plot <- dplyr::mutate(
    stats_plot,
    time = factor(time, levels = c("day", "night")),
    buffer_cm = factor(buffer_cm)
  )

  ggplot2::ggplot(stats_plot) +
    no_data_panels(stats_plot, "class", "layer", "percent_na") +
    ggplot2::geom_blank(ggplot2::aes(x = factor(height))) +
    ggplot2::geom_rect(
      ggplot2::aes(
        xmin = x_mid - bar_width / 2, xmax = x_mid + bar_width / 2,
        ymin = ymin, ymax = ymax,
        fill = buffer_cm, color = time
      ),
      linewidth = 0.7
    ) +
    ggplot2::geom_text(
      data = bars,
      ggplot2::aes(
        x = x_mid, y = percent_na,
        label = paste0(count_na, "/", total_values)
      ),
      vjust = -0.4,
      size = 2.3
    ) +
    ggplot2::scale_y_continuous(limits = c(0, 115), breaks = seq(0, 100, 25)) +
    ggplot2::scale_color_manual(values = time_line_colors) +
    ggplot2::scale_fill_manual(
      values = grDevices::gray.colors(4, start = 1, end = 0, gamma = 1)
    ) +
    ggplot2::guides(
      color = ggplot2::guide_legend(order = 1, override.aes = list(fill = "white")),
      fill = ggplot2::guide_legend(order = 2, override.aes = list(color = "black"))
    ) +
    ggplot2::facet_grid(
      rows = ggplot2::vars(class),
      cols = ggplot2::vars(layer),
      scales = "free_x",
      space = "free_x",
      labeller = ggplot2::labeller(
        layer = ggplot2::as_labeller(site_labels),
        class = ggplot2::as_labeller(class_labels)
      )
    ) +
    ggplot2::labs(
      x = "Flight altitude (m)",
      y = "Targets without ground returns (%)",
      color = "Time",
      fill = "Buffer radius (cm)"
    ) +
    ggplot2::theme_linedraw(base_size = 12) +
    ggplot2::theme(
      panel.grid.major.x = ggplot2::element_blank(),
      strip.text = ggplot2::element_text(face = "bold"),
      legend.position = "bottom"
    )
}

make_target_boxplot_by_class <- function(stats_long, target_statistic, y_label = target_statistic) {

  available_stats <- unique(stats_long$statistic)

  if (!target_statistic %in% available_stats) {
    stop("Unknown statistic: ", target_statistic, call. = FALSE)
  }

  stats <- stats_long |>
    dplyr::filter(statistic == target_statistic) |>
    dplyr::mutate(time = factor(time, levels = c("day", "night")))

  ggplot2::ggplot(
    stats,
    ggplot2::aes(x = factor(height), y = value, fill = time)
  ) +
    no_data_panels(stats, "class", "layer") +
    ggplot2::geom_boxplot(
      notch = FALSE,
      alpha = 0.75,
      color = "black",
      linewidth = 0.3,
      outlier.shape = NA,
      position = ggplot2::position_dodge(width = 0.8)
    ) +
    ggplot2::geom_point(
      position = ggplot2::position_jitterdodge(jitter.width = 0.1, dodge.width = 0.8),
      size = 0.8,
      alpha = 0.5,
      show.legend = FALSE
    ) +
    ggplot2::scale_fill_manual(values = time_fill_colors) +
    ggplot2::facet_grid(
      rows = ggplot2::vars(class),
      cols = ggplot2::vars(layer),
      scales = "free_x",
      space = "free_x",
      labeller = ggplot2::labeller(
        layer = ggplot2::as_labeller(site_labels),
        class = ggplot2::as_labeller(class_labels)
      )
    ) +
    ggplot2::labs(
      x = "Flight altitude (m)",
      y = y_label,
      fill = "Time"
    ) +
    ggplot2::theme_linedraw(base_size = 12) +
    ggplot2::theme(
      panel.grid.major.x = ggplot2::element_blank(),
      strip.text = ggplot2::element_text(face = "bold"),
      legend.position = "bottom"
    )
}

save_custom_plot <- function(plot_obj, out_path, width = 10, height = 5, units = "in") {
  ggplot2::ggsave(
    filename = out_path,
    plot = plot_obj,
    device = tools::file_ext(out_path),
    width = width,
    height = height,
    units = units
  )
}
