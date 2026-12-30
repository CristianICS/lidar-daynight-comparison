"""
Dumbbell (paired dot) plot of the meteorological conditions per flight.

One panel per variable shared by all sites (wind speed, air temperature
and relative humidity), sites on the y-axis, and day and night joined by
a line. Flight height is shown by the row label.

Notes
-----
Flights that fall within the same station averaging interval share one
observation (e.g. several Spanish flights within one hourly AEMET
record). Instead of one marker per flight, the plot draws one point per
observation:

    * Heights sharing an observation both by day and by night are merged
      into one row, labelled with every height it covers (``75/100*``).
    * Heights sharing an observation only by day or only by night keep
      their own rows; the shared points are drawn hollow and joined by a
      thin grey vertical bracket.

Every site of the table with weather values is plotted.

The observation time is read from ``utc_met_observation`` (filled
for the Spanish AEMET records). Where it is empty (Canadian records),
flights of the same site and time of day are considered to share an
observation when wind speed, temperature and relative humidity are all
identical.
"""
from pathlib import Path

import matplotlib.pyplot as plt
import pandas as pd
from matplotlib.lines import Line2D

from flights import MISSIONS_PATH, SITES, TIMES, check_sites

ROOT = Path(__file__).resolve().parent.parent
OUTPUT_DIR = ROOT / "results" / "met"

VARIABLE_TITLES = {
    "wind_speed_ms": "Wind speed (m/s)",
    "temperature_c": "Temperature (°C)",
    "relative_humidity_perct": "Relative humidity (%)",
}
VALUE_COLS = list(VARIABLE_TITLES)

TIME_COLORS = {"day": "#f9f0a1", "night": "#867493"}
# Darker outlines of the same hues, so the pale day fill and the hollow
# shared markers stay visible on a white background
TIME_EDGES = {"day": "#b3a536", "night": "#5c4d69"}
MARKER_SIZE = 60

# Vertical distances, in y-axis units
ROW_GAP = 1.0
SITE_GAP = 2.0
COUNTRY_GAP = 0.6  # Added to SITE_GAP
HEADER_OFFSET = 1  # From the first row of a site up to its header

HEADER_INDENT = 30  # Points to the left of the height labels


def load_met() -> pd.DataFrame:
    """
    Read the flight table and assign an observation id to each flight.

    Returns
    -------
    pd.DataFrame
        One row per flight with its site, time, height, observation id
        and shared variables.

    Raises
    ------
    ValueError
        If there are unknown sites, or if flights sharing an observation
        have different values.
    """
    df = pd.read_csv(MISSIONS_PATH)
    check_sites(df["site"], MISSIONS_PATH)
    df = df.dropna(subset=VALUE_COLS)

    # Without a time, identical values identify the observation
    values = df[VALUE_COLS].astype(str).agg("/".join, axis=1)
    df["observation"] = df["utc_met_observation"].fillna(values)
    df = df[["site", "time", "height", "observation", *VALUE_COLS]]

    observations = df.groupby(["site", "time", "observation"])
    if (observations[VALUE_COLS].nunique() > 1).any().any():
        raise ValueError(
            "Flights sharing an observation have different values"
        )
    return df


def format_heights(heights: list[int]) -> str:
    """Label a row with its flight heights, e.g. ``40/75/100*``."""
    label = "/".join(str(height) for height in heights)
    return label + "*" if len(heights) > 1 else label


def build_rows(df: pd.DataFrame) -> pd.DataFrame:
    """
    Group the flights of each site into plotting rows.

    Heights sharing the same observation both by day and by night form a
    single row. Each row keeps the observation id and values per time.

    Parameters
    ----------
    df : pd.DataFrame
        Flights, as returned by ``load_met``.

    Returns
    -------
    pd.DataFrame
        One row per plotting row with its site, heights, y position,
        and ``{time}_observation`` / ``{time}_{variable}`` columns.
    """
    wide = df.pivot(index=["site", "height"], columns="time",
                    values=["observation", *VALUE_COLS])
    wide.columns = [f"{time}_{column}" for column, time in wide.columns]
    wide = wide.reset_index()

    obs_cols = [f"{time}_observation" for time in TIMES]
    rows = []
    y = 0.0
    previous_country = None
    for site, info in SITES.items():
        site_wide = wide[wide["site"] == site]
        if site_wide.empty:
            continue
        if previous_country is not None:
            y -= SITE_GAP
            if info.country != previous_country:
                y -= COUNTRY_GAP
        previous_country = info.country

        groups = site_wide.fillna({col: "" for col in obs_cols}).groupby(
            obs_cols, sort=False)
        site_rows = [group for _, group in groups]
        site_rows.sort(key=lambda group: group["height"].min())
        for i, group in enumerate(site_rows):
            if i:
                y -= ROW_GAP
            row = group.iloc[0].to_dict()
            row.update({
                "label": info.label,
                "country": info.country,
                "heights": sorted(group["height"]),
                "y": y,
            })
            rows.append(row)
    return pd.DataFrame(rows)


def draw_day_night_connectors(
    ax: plt.Axes, rows: pd.DataFrame, variable: str
) -> None:
    """Join the day and night values of each row."""
    for _, row in rows.iterrows():
        xs = [row[f"{time}_{variable}"] for time in TIMES]
        ax.plot(xs, [row["y"]] * 2, color="0.8", lw=2.5,
                solid_capstyle="round", zorder=1)


def draw_shared_brackets(
    ax: plt.Axes, shared_rows: pd.DataFrame, obs_col: str, value_col: str
) -> None:
    """Join the rows of each site that share one observation."""
    for _, group in shared_rows.groupby(["site", obs_col]):
        x = group[value_col].iloc[0]
        ax.plot([x, x], [group["y"].min(), group["y"].max()],
                color="0.6", lw=1, zorder=2)


def draw_panel(ax: plt.Axes, rows: pd.DataFrame, variable: str) -> None:
    """
    Draw the dumbbells of one variable.

    Parameters
    ----------
    ax : plt.Axes
        Axes to draw on.
    rows : pd.DataFrame
        Plotting rows, as returned by ``build_rows``.
    variable : str
        Column of the variable, one of ``VALUE_COLS``.
    """
    draw_day_night_connectors(ax, rows, variable)

    for time in TIMES:
        color = TIME_COLORS[time]
        edge = TIME_EDGES[time]
        obs_col = f"{time}_observation"
        value_col = f"{time}_{variable}"
        shared = rows.groupby(["site", obs_col])["y"].transform("size") > 1
        draw_shared_brackets(ax, rows[shared], obs_col, value_col)

        for (_, row), is_shared in zip(rows.iterrows(), shared):
            if pd.isna(row[value_col]):
                continue
            ax.scatter(row[value_col], row["y"], s=MARKER_SIZE, marker="o",
                       facecolors="white" if is_shared else color,
                       edgecolors=edge, linewidths=1.5, zorder=3)


def add_site_labels(fig: plt.Figure, ax: plt.Axes, rows: pd.DataFrame) -> None:
    """
    Write the site names and the heading of the height labels.

    Site names are placed above their rows, ``HEADER_INDENT`` points to
    the left of the height labels. The axis limits and tick labels must
    be final, as the position depends on the width of the labels.
    """
    pad = ax.yaxis.get_major_ticks()[0].get_pad() or 0.0
    fig.canvas.draw()
    renderer = fig.canvas.get_renderer()
    tick_width = max(label.get_window_extent(renderer).width
                     for label in ax.get_yticklabels())
    offset = -(tick_width * 72 / fig.dpi + pad + HEADER_INDENT)

    for label, group in rows.groupby("label", sort=False):
        ax.annotate(str(label),
                    xy=(0, group["y"].max() + HEADER_OFFSET),
                    xycoords=ax.get_yaxis_transform(),
                    xytext=(offset, 0), textcoords="offset points",
                    ha="left", va="center", fontweight="bold")

    ax.annotate("Height (m)", xy=(0, 1), xycoords="axes fraction",
                xytext=(-pad, 6), textcoords="offset points",
                ha="right", va="bottom", fontsize=9, color="0.35")


def legend_handles() -> list[Line2D]:
    """Build the legend entries for times and shared observations."""
    def handle(label, face, edge):
        return Line2D([], [], ls="none", marker="o", markersize=8,
                      markerfacecolor=face, markeredgecolor=edge,
                      markeredgewidth=1.5, label=label)

    handles = [handle(time.capitalize(), TIME_COLORS[time], TIME_EDGES[time])
               for time in TIMES]
    handles.append(handle("Shared by rows", "white", "0.4"))
    return handles


def plot(rows: pd.DataFrame) -> plt.Figure:
    """Draw one panel per shared variable."""
    span = rows["y"].max() + HEADER_OFFSET - rows["y"].min() + 1
    height = 1.2 + 0.32 * span
    fig, axes = plt.subplots(1, len(VARIABLE_TITLES), sharey=True,
                             figsize=(11, height))

    is_new_country = rows["country"] != rows["country"].shift()
    first_country_rows = rows.loc[is_new_country, "y"]
    for ax, (variable, title) in zip(axes, VARIABLE_TITLES.items()):
        draw_panel(ax, rows, variable)
        ax.set_title(title, fontsize=11)
        ax.grid(axis="x", color="0.92", lw=0.8, zorder=0)
        ax.tick_params(axis="y", length=0)
        ax.tick_params(axis="x", colors="0.35")
        for side in ["top", "right", "left"]:
            ax.spines[side].set_visible(False)
        ax.spines["bottom"].set_color("0.7")
        for y in first_country_rows.iloc[1:]:
            gap = ROW_GAP + SITE_GAP + COUNTRY_GAP
            ax.axhline(y + (HEADER_OFFSET + gap) / 2, color="0.75",
                       lw=0.8, ls="--", zorder=0)

    axes[0].set_yticks(rows["y"], [format_heights(h) for h in rows["heights"]])
    axes[0].set_ylim(rows["y"].min() - 0.7,
                     rows["y"].max() + HEADER_OFFSET + 0.5)

    fig.legend(handles=legend_handles(), loc="lower center",
               ncol=len(legend_handles()), frameon=False,
               bbox_to_anchor=(0.5, -0.02), handletextpad=0.3,
               columnspacing=1.2)
    fig.tight_layout(rect=(0, 0.06, 1, 1))
    add_site_labels(fig, axes[0], rows)
    return fig


def main() -> None:
    """Plot the weather of the flights and save the figure."""
    met = load_met()
    rows = build_rows(met)

    n_obs = met.groupby(["site", "time"])["observation"].nunique()
    print("Independent observations per site and time:")
    print(n_obs.unstack().to_string())
    print(f"Flights: {len(met)}, observations: {n_obs.sum()}")

    fig = plot(rows)
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    for suffix in ["png", "svg"]:
        path = OUTPUT_DIR / f"met_dumbbell.{suffix}"
        fig.savefig(path, dpi=300, bbox_inches="tight")
        print(f"Saved figure to {path}")


if __name__ == "__main__":
    main()
