import pandas as pd
import pytest

from clean_trips import COLUMNS, clean


def trips(pickups, totals):
    df = pd.DataFrame({c: [1] * len(pickups) for c in COLUMNS})
    df["tpep_pickup_datetime"] = pd.to_datetime(pickups)
    df["total_amount"] = totals
    return df


def test_deja_solo_el_mes_del_archivo_y_quita_negativos_y_duplicados():
    df = trips(["2024-04-01 08:00", "2024-04-01 08:00", "2024-04-30 23:59", "2024-03-31 23:00", "2024-04-10 12:00"],
               [10.0, 10.0, 5.0, 7.0, -3.0])

    out = clean(df, "2024-04")

    assert len(out) == 2
    assert list(out.columns) == [c.lower() for c in COLUMNS]


def test_falla_si_faltan_columnas():
    with pytest.raises(ValueError, match="total_amount"):
        clean(trips(["2024-04-01"], [1.0]).drop(columns="total_amount"), "2024-04")
