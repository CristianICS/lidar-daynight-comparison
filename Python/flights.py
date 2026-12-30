"""
Sites and flights shared by the Python scripts.

Flights are listed in ``data/metadata/flights.csv``, the only file to
edit when a flight is added or its times change. Sites are described in
``SITES``.
"""
from dataclasses import dataclass
from pathlib import Path

import pandas as pd

DATA_DIR = Path(__file__).resolve().parent.parent / "data"
FLIGHTS_PATH = DATA_DIR / "metadata" / "flights.csv"
MISSIONS_PATH = DATA_DIR / "metadata" / "missions_meteorological_data.csv"

FLIGHT_KEY = ["site", "time", "height"]
TIMES = ["day", "night"]


@dataclass(frozen=True)
class Site:
    """
    Description of a study site.

    Attributes
    ----------
    label : str
        Name shown in the figures.
    country : str
        Country code.
    timezone : str
        IANA time zone of the local flight times.
    weather : str
        Source of the weather records: ``"station"`` (15-minute records
        of the station at the site) or ``"aemet"`` (hourly records of
        Daroca).
    lon, lat : float
        Approximate site centre in decimal degrees.
    """

    label: str
    country: str
    timezone: str
    weather: str
    lon: float
    lat: float


# In plotting order (Canada first, then Spain)
SITES = {
    "alfred": Site(
        "Alfred", "CA", "America/Toronto", "station", -74.7952, 45.4938
    ),
    "alfred_loff": Site(
        "Alfred LOff", "CA", "America/Toronto", "station", -74.7952, 45.4938
    ),
    "quinces": Site(
        "Quinces", "CA", "America/Halifax", "station", -61.7069, 45.1505
    ),
    "encinacorba_s1": Site(
        "Encinacorba S1", "ES", "Europe/Madrid", "aemet", -1.2932, 41.2535
    ),
    "encinacorba_s2": Site(
        "Encinacorba S2", "ES", "Europe/Madrid", "aemet", -1.2932, 41.2535
    ),
}


def check_sites(sites: pd.Series, path: Path) -> None:
    """Raise an error if any site is not described in ``SITES``."""
    unknown = sorted(set(sites) - set(SITES))
    if unknown:
        raise ValueError(
            f"Sites of {path.name} missing in SITES (flights.py): {unknown}"
        )


def to_utc(local: pd.Series, sites: pd.Series) -> pd.Series:
    """
    Convert the local times of each site to UTC.

    Parameters
    ----------
    local : pd.Series
        Local times, without time zone.
    sites : pd.Series
        Site of each time, as named in ``SITES``.

    Returns
    -------
    pd.Series
        UTC times, without time zone, with the index of ``local``.
    """
    return pd.Series(
        [
            time.tz_localize(SITES[site].timezone)
            .tz_convert("UTC")
            .tz_localize(None)
            for time, site in zip(local, sites)
        ],
        index=local.index,
    )


def read_flights() -> pd.DataFrame:
    """
    Read and validate the flights.

    Returns
    -------
    pd.DataFrame
        One row per flight with its site, time, height (m), and start
        and end in local time and UTC (``local_start``, ``local_end``,
        ``utc_start`` and ``utc_end``).

    Raises
    ------
    ValueError
        If there are unknown sites, missing values, invalid times of
        day, duplicated flights or flights that end before they start.
    """
    flights = pd.read_csv(FLIGHTS_PATH)
    for column in ("local_start", "local_end"):
        flights[column] = pd.to_datetime(
            flights[column], format="%Y-%m-%d %H:%M"
        )

    check_sites(flights["site"], FLIGHTS_PATH)
    problems = {
        "Missing values": flights.isna().any(axis=1),
        f"Time not in {TIMES}": ~flights["time"].isin(TIMES),
        "Duplicated flights": flights.duplicated(FLIGHT_KEY, keep=False),
        "End before start": flights["local_end"] < flights["local_start"],
    }
    for problem, rows in problems.items():
        if rows.any():
            raise ValueError(
                f"{problem} in {FLIGHTS_PATH.name}:\n"
                f"{flights[rows].to_string(index=False)}"
            )

    for moment in ("start", "end"):
        flights[f"utc_{moment}"] = to_utc(
            flights[f"local_{moment}"], flights["site"]
        )
    return flights
