"""Tests der Firmenbewertung (Spiegel von test/company_test.dart)."""
import json
from datetime import date, datetime

import pytest

from company_core import (RawFact, aggregate_candles, build_facts, cagr, company_source_for, fiscal_quarter_of,
                          fiscal_year_of, fibonacci, metrics, parse_xbrl_json, rating_balance, rating_dividend,
                          rating_growth, rating_valuation, sec_raw_facts, ttm, wiki_query_name)


def test_geschaeftsjahr_und_quartal():
    # NVIDIA-artig: Geschäftsjahr endet Ende Januar
    assert fiscal_year_of(date(2025, 4, 27), 1) == 2026
    assert fiscal_quarter_of(date(2025, 4, 27), 1) == 1
    assert fiscal_quarter_of(date(2025, 7, 27), 1) == 2
    assert fiscal_quarter_of(date(2025, 10, 26), 1) == 3
    assert fiscal_year_of(date(2026, 1, 25), 1) == 2026
    assert fiscal_quarter_of(date(2026, 1, 25), 1) == 4
    # Kalenderjahr
    assert fiscal_quarter_of(date(2025, 3, 31), 12) == 1
    assert fiscal_quarter_of(date(2025, 12, 31), 12) == 4
    assert fiscal_year_of(date(2025, 12, 31), 12) == 2025
    # Apple-artig: Jahr endet am letzten Samstag im September, manchmal am 1. Oktober
    assert fiscal_year_of(date(2023, 9, 30), 9) == 2023
    assert fiscal_year_of(date(2022, 10, 1), 9) == 2022
    assert fiscal_quarter_of(date(2022, 10, 1), 9) == 4
    assert fiscal_quarter_of(date(2022, 12, 31), 9) == 1


def _row(val, end, start=None, filed="2025-03-01", form="10-K"):
    r = {"val": val, "end": end, "filed": filed, "form": form}
    if start:
        r["start"] = start
    return r


SEC = {
    "entityName": "Beispiel Corp",
    "facts": {
        "us-gaap": {
            "Revenues": {"units": {"USD": [
                _row(100, "2024-01-28", "2023-01-30", "2024-02-20"),
                _row(160, "2025-01-26", "2024-01-29", "2025-02-20"),
                _row(30, "2024-04-28", "2024-01-29", "2024-05-20", "10-Q"),
                _row(40, "2024-07-28", "2024-04-29", "2024-08-20", "10-Q"),
                _row(42, "2024-10-27", "2024-07-29", "2024-11-20", "10-Q"),
                _row(50, "2025-04-27", "2025-01-27", "2025-05-20", "10-Q"),
                # 6-Monats-Wert wird ignoriert
                _row(70, "2024-07-28", "2024-01-29", "2024-08-20", "10-Q"),
            ]}},
            "NetIncomeLoss": {"units": {"USD": [
                _row(20, "2024-01-28", "2023-01-30", "2024-02-20"),
                _row(64, "2025-01-26", "2024-01-29", "2025-02-20"),
                _row(10, "2024-04-28", "2024-01-29", "2024-05-20", "10-Q"),
                _row(15, "2024-07-28", "2024-04-29", "2024-08-20", "10-Q"),
                _row(17, "2024-10-27", "2024-07-29", "2024-11-20", "10-Q"),
                _row(25, "2025-04-27", "2025-01-27", "2025-05-20", "10-Q"),
            ]}},
            "EarningsPerShareDiluted": {"units": {"USD/shares": [
                _row(0.8, "2024-01-28", "2023-01-30", "2024-02-20"),
                _row(2.56, "2025-01-26", "2024-01-29", "2025-02-20"),
            ]}},
            "StockholdersEquity": {"units": {"USD": [
                _row(200, "2025-01-26", None, "2025-02-20"),
                _row(220, "2025-04-27", None, "2025-05-20", "10-Q"),
            ]}},
            "Assets": {"units": {"USD": [_row(400, "2025-04-27", None, "2025-05-20", "10-Q")]}},
        },
        "dei": {
            "EntityCommonStockSharesOutstanding": {"units": {"shares": [
                _row(25, "2025-02-15", None, "2025-02-20"),
                _row(25, "2025-05-15", None, "2025-05-20", "10-Q"),
            ]}},
        },
    },
}


def facts():
    return build_facts("SEC", "BSPL", "Beispiel Corp", "USD", sec_raw_facts(SEC))


def test_jahre_quartale_q4():
    f = facts()
    assert f.fy_end_month == 1
    assert [p.fy for p in f.years] == [2024, 2025]
    labels = [(p.fy, p.q) for p in f.quarters]
    assert labels == [(2025, 1), (2025, 2), (2025, 3), (2025, 4), (2026, 1)]
    q4 = f.quarters[3]
    assert q4.values["revenue"] == 160 - 30 - 40 - 42
    assert "revenue" in q4.derived
    assert "eps" not in q4.values          # je Aktie wird Q4 nicht abgeleitet


def test_stichtage_und_deckblatt():
    f = facts()
    y25 = f.years[-1]
    assert y25.values["equity"] == 200
    assert y25.values["sharesOut"] == 25          # Deckblatt 20 Tage nach Abschluss
    assert f.quarters[-1].values["equity"] == 220


def test_ttm_und_kennzahlen():
    f = facts()
    v, end = ttm(f, "revenue")
    assert v == 40 + 42 + 48 + 50 and end == date(2025, 4, 27)
    # EPS hat keine Quartale → letztes Geschäftsjahr
    assert ttm(f, "eps")[0] == 2.56
    m = metrics(f, price=51.2)
    assert m["market_cap"] == pytest.approx(51.2 * 25)
    assert m["pe"] == pytest.approx(20.0)
    assert m["net_margin"] == pytest.approx((15 + 17 + 22 + 25) / 180)
    assert m["pb"] == pytest.approx(51.2 * 25 / 220)
    assert m["equity_ratio"] == pytest.approx(220 / 400)


def test_split_erkannt():
    raw = [RawFact("revenue", date(2020 + i, 1, 1), date(2020 + i, 12, 31), 100.0, "x") for i in range(4)]
    raw += [RawFact("shares", date(2020 + i, 1, 1), date(2020 + i, 12, 31), s, "x") for i, s in enumerate([10, 10, 40, 40])]
    raw += [RawFact("eps", date(2020 + i, 1, 1), date(2020 + i, 12, 31), e, "x") for i, e in enumerate([8, 9, 2.5, 3])]
    f = build_facts("SEC", "X", "X", "USD", raw)
    assert [p.values["shares"] for p in f.years] == [40, 40, 40, 40]
    assert [p.values["eps"] for p in f.years] == [2, 2.25, 2.5, 3]
    assert f.notes


def test_cagr():
    raw = [RawFact("revenue", date(2015 + i, 1, 1), date(2015 + i, 12, 31), 100 * 1.1 ** i, "x") for i in range(12)]
    f = build_facts("SEC", "X", "X", "USD", raw, max_years=10)
    assert len(f.years) == 10
    assert cagr(f, "revenue", 5) == pytest.approx(0.10)
    f_all = build_facts("SEC", "X", "X", "USD", raw, max_years=0)
    assert len(f_all.years) == 12


def test_xbrl_json_esef():
    body = json.dumps({"facts": {
        "f1": {"value": "1000", "dimensions": {"concept": "ifrs-full:Revenue", "entity": "lei:X",
                                                 "period": "2023-01-01T00:00:00/2024-01-01T00:00:00", "unit": "iso4217:EUR"}},
        "f2": {"value": "400", "dimensions": {"concept": "ifrs-full:Revenue", "entity": "lei:X",
                                                "period": "2023-01-01T00:00:00/2024-01-01T00:00:00", "unit": "iso4217:EUR",
                                                "ifrs-full:SegmentsAxis": "x:A"}},
        "f3": {"value": "5000", "dimensions": {"concept": "ifrs-full:Equity", "entity": "lei:X",
                                                 "period": "2024-01-01T00:00:00", "unit": "iso4217:EUR"}},
        "f4": {"value": "4800", "dimensions": {"concept": "ifrs-full:EquityAttributableToOwnersOfParent",
                                                 "entity": "lei:X", "period": "2024-01-01T00:00:00", "unit": "iso4217:EUR"}},
    }})
    raw = parse_xbrl_json(body, "2024-03-01")
    assert len(raw) == 3                         # Segmentwert ohne
    f = build_facts("ESEF", "X", "X", "EUR", raw)
    y = f.years[0]
    assert y.fy == 2023 and y.end == date(2023, 12, 31)
    assert y.values["revenue"] == 1000
    assert y.values["equity"] == 4800            # bevorzugter Begriff (Anteil der Eigentümer)


def test_ampel():
    assert rating_growth(0.12) == "G" and rating_growth(0.02) == "Y" and rating_growth(-0.01) == "R"
    assert rating_valuation(35, 48) == "G"       # unter dem eigenen Mittel
    assert rating_valuation(60, 48) == "Y"       # +25 %
    assert rating_valuation(80, 48) == "R"       # +67 %
    assert rating_valuation(14, None) == "G" and rating_valuation(40, None) == "R"
    assert rating_balance(0.5) == "G" and rating_balance(0.25) == "Y" and rating_balance(0.1) == "R"
    assert rating_dividend(0.03, 0.5) == "G" and rating_dividend(0.005, 0.1) == "Y"
    assert rating_dividend(0.05, 1.3) == "R" and rating_dividend(0, None) == "N"


def test_fibonacci():
    up, lv = fibonacci([10, 8, 12, 20, 18])
    assert up is True
    assert lv[2] == (0.5, pytest.approx(14))
    up, lv = fibonacci([20, 15, 10, 12])
    assert up is False and lv[0][1] == pytest.approx(10 + 10 * 0.236)


def test_vier_stunden_kerzen():
    h = [(datetime(2026, 12, 7, 14 + i, 30), 10 + i, 11 + i, 9 + i, 10.5 + i) for i in range(7)]
    out = aggregate_candles(h)
    assert len(out) == 2
    assert out[0] == (h[0][0], 10, 14, 9, 13.5)
    assert out[1][4] == 16.5


def test_wikipedia_name_und_quelle():
    assert wiki_query_name("NVIDIA Corp") == "NVIDIA"
    assert wiki_query_name("Muster Holding AG") == "Muster"
    assert wiki_query_name("Apple Inc.") == "Apple"
    assert company_source_for("DE0007164600", None) == "ESEF"
    assert company_source_for("US67066G1040", "NVDA") == "SEC"
    assert company_source_for("CH0012032048", None) == "MANUELL"
