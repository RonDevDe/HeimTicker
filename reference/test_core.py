"""Tests des Referenzkerns. Gleiche Fälle stehen in test/core_test.dart."""
from datetime import date

import pytest

from hometicker_core import (DealerQuote, Instrument, chart_points_per_year, export_dealer_quotes,
                          import_dealer_quotes, position_result, ManualPrice, Settings, Transaction, export_history,
                          export_manual_prices, export_transactions, import_manual_prices,
                          import_transactions, interpolate, measurement_dates, parse_num,
                          portfolio_history, price_at, spot_eur_per_gram,
                          metal_curve, metal_warnings)

COIN = Instrument("muenze-1oz", "Goldmünze 1 oz", kind="EDELMETALL", metal="GOLD",
                  fine_grams=31.1035, valuation="METALL")
# Rechenbeispiel aus dem Konzept (erfundene Zahlen): Goldpreis in EUR je Gramm
SPOT = {"GOLD": [(date(2021, 3, 1), 50.0), (date(2025, 6, 15), 89.0), (date(2026, 11, 13), 100.0)]}
TXS = [Transaction(date(2021, 3, 1), "KAUF", COIN.id, 1, 1650.0)]
MANUAL = [ManualPrice(date(2025, 6, 15), COIN.id, "ANKAUF", 2700.0, "Händler"),
          ManualPrice(date(2025, 6, 15), COIN.id, "VERKAUF", 2850.0, "Händler")]


# ---------------------------------------------------------------- Edelmetall ab 0.6.0
F_SELL0 = 1650 / 31.1035 / 50          # Kauf 2021 = Händler verkauft
F_BUY1 = 2700 / 31.1035 / 89           # Stichtag 2025 Ankauf
F_SELL1 = 2850 / 31.1035 / 89
RATIO = 2700 / 2850                    # Spanne aus dem Stichtag mit beiden Seiten


def test_today_is_carried_forward_from_last_stichtag():
    p, m = price_at(COIN, date(2026, 11, 13), TXS, MANUAL, [], SPOT, Settings())
    assert p == pytest.approx(3033.71, abs=0.01)   # 2700 / 89 × 100
    assert m == "FORTGESCHRIEBEN"


def test_stichtag_exact():
    p, m = price_at(COIN, date(2025, 6, 15), TXS, MANUAL, [], SPOT, Settings())
    assert p == pytest.approx(2700.0)
    assert m == "STICHTAG"


def test_purchase_day_buy_side_from_spread_of_stichtage():
    p, m = price_at(COIN, date(2021, 3, 1), TXS, MANUAL, [], SPOT, Settings())
    assert p == pytest.approx(1650 * RATIO)
    assert m == "STICHTAG"


def test_verkauf_basis_interpolates_between_purchase_and_stichtag():
    t = date(2023, 4, 23)
    p, m = price_at(COIN, t, TXS, MANUAL, [], SPOT, Settings(metal_basis="VERKAUF"))
    frac = (t - date(2021, 3, 1)).days / (date(2025, 6, 15) - date(2021, 3, 1)).days
    assert p == pytest.approx((F_SELL0 + (F_SELL1 - F_SELL0) * frac) * 50 * 31.1035)
    assert m == "INTERPOLIERT"


def test_mitte_is_average_of_sides():
    p, _ = price_at(COIN, date(2025, 6, 15), TXS, MANUAL, [], SPOT, Settings(metal_basis="MITTE"))
    assert p == pytest.approx(2775.0)


def test_only_purchase_uses_pauschal_ratio():
    p, m = price_at(COIN, date(2021, 3, 1), TXS, [], [], SPOT, Settings())
    assert p == pytest.approx(1650 * 0.97 / 1.04)
    assert m == "STICHTAG"


def test_purchase_not_as_quote_gives_pauschal():
    tx = [Transaction(date(2021, 3, 1), "KAUF", COIN.id, 1, 1650.0, as_quote=False)]
    p, m = price_at(COIN, date(2026, 11, 13), tx, [], [], SPOT, Settings(pauschal_buy={"GOLD": 0.96}))
    assert p == pytest.approx(0.96 * 100 * 31.1035)
    assert m == "PAUSCHAL"


def test_before_first_anchor_is_pauschal():
    tx = [Transaction(date(2021, 3, 1), "KAUF", COIN.id, 1, 1650.0, as_quote=False)]
    p, m = price_at(COIN, date(2024, 1, 1), tx, MANUAL, [], SPOT, Settings())
    assert m == "PAUSCHAL"
    assert p == pytest.approx(0.97 * 50 * 31.1035)


def test_spot_basis():
    p, m = price_at(COIN, date(2026, 11, 13), TXS, MANUAL, [], SPOT, Settings(metal_basis="SPOT"))
    assert p == pytest.approx(100 * 31.1035)
    assert m == "SPOT"


def test_online_procurement_uses_online_price():
    konto = Instrument("konto", "Goldkonto", kind="EDELMETALL", metal="GOLD", fine_grams=1,
                       valuation="METALL", procurement="ONLINE")
    p, m = price_at(konto, date(2026, 11, 13), [], MANUAL, [], SPOT, Settings())
    assert p == pytest.approx(100.0)
    assert m == "ONLINE"


def test_stored_online_price_is_used_for_factor():
    mp = [ManualPrice(date(2025, 6, 15), COIN.id, "ANKAUF", 2700.0, online_eur_per_gram=90.0)]
    p, _ = price_at(COIN, date(2026, 11, 13), [], mp, [], SPOT, Settings())
    assert p == pytest.approx(2700 / 31.1035 / 90 * 100 * 31.1035)


def test_manual_price_with_own_weight_counts_per_gram():
    mp = [ManualPrice(date(2025, 6, 15), COIN.id, "ANKAUF", 85.0, fine_grams=1, article="Barren 1 g")]
    p, _ = price_at(COIN, date(2025, 6, 15), [], mp, [], SPOT, Settings())
    assert p == pytest.approx(85.0 * 31.1035)


def test_measurement_dates_quarterly():
    d = measurement_dates(date(2024, 2, 10), date(2025, 1, 15), 4)
    assert d == [date(2024, 2, 10), date(2024, 3, 31), date(2024, 6, 30), date(2024, 9, 30),
                 date(2024, 12, 31), date(2025, 1, 15)]


def test_measurement_dates_yearly_and_monthly():
    assert measurement_dates(date(2020, 5, 1), date(2022, 3, 1), 1) == [
        date(2020, 5, 1), date(2020, 12, 31), date(2021, 12, 31), date(2022, 3, 1)]
    assert len(measurement_dates(date(2024, 1, 1), date(2024, 12, 31), 12)) == 13  # 1.1., 11 Monatsenden Jan..Nov, 31.12.


def test_monthly_exact():
    d = measurement_dates(date(2024, 1, 1), date(2024, 12, 31), 12)
    assert d[0] == date(2024, 1, 1) and d[1] == date(2024, 1, 31) and d[-1] == date(2024, 12, 31)


def test_twenty_years_quarterly_is_small():
    d = measurement_dates(date(2006, 1, 15), date(2026, 11, 14), 4)
    assert len(d) <= 4 * 21 + 2


def test_interpolate():
    a = [(date(2020, 1, 1), 1.0), (date(2020, 1, 11), 2.0)]
    assert interpolate(a, date(2020, 1, 6)) == pytest.approx(1.5)
    assert interpolate(a, date(2019, 1, 1)) == 1.0
    assert interpolate(a, date(2021, 1, 1)) == 2.0


def test_stock_price_last_known_and_manual_override():
    aktie = Instrument("abc", "ABC AG", symbol="ABC.DE")
    series = [(date(2024, 1, 2), 10.0), (date(2024, 3, 28), 12.0)]
    txs = [Transaction(date(2024, 1, 2), "KAUF", "abc", 10, 10.0, 1.0)]
    manual = [ManualPrice(date(2024, 6, 30), "abc", "KURS", 15.0)]
    assert price_at(aktie, date(2024, 3, 31), txs, manual, series, {}, Settings()) == (12.0, "KURS")
    assert price_at(aktie, date(2024, 6, 30), txs, manual, series, {}, Settings()) == (15.0, "MANUELL")


def test_portfolio_with_sale_and_dividend():
    aktie = Instrument("abc", "ABC AG", symbol="ABC.DE")
    inst = {"abc": aktie}
    series = {"abc": [(date(2024, 1, 2), 10.0), (date(2024, 6, 28), 15.0), (date(2024, 12, 30), 20.0)]}
    txs = [Transaction(date(2024, 1, 2), "KAUF", "abc", 10, 10.0, 1.0),
           Transaction(date(2024, 7, 1), "VERKAUF", "abc", 4, 15.0, 1.0),
           Transaction(date(2024, 8, 1), "DIVIDENDE", "abc", 1, 3.0)]
    h = portfolio_history(inst, txs, [], series, {}, Settings(points_per_year=2), date(2025, 1, 10))
    assert [p.date for p in h] == [date(2024, 1, 2), date(2024, 6, 30), date(2024, 12, 31), date(2025, 1, 10)]
    last = h[-1]
    assert last.value == pytest.approx(6 * 20.0)
    assert last.invested == pytest.approx(101 - 59)        # 10*10+1 - (4*15-1)
    assert last.income == pytest.approx(3.0)
    assert last.gain == pytest.approx(120 - 42 + 3)


def test_csv_roundtrip():
    inst = {COIN.id: COIN}
    text = export_transactions(inst, TXS)
    assert text.startswith("﻿datum;typ;position_id")
    assert "1650" in text
    inst2 = {}
    txs2 = import_transactions(text, inst2)
    assert [(t.date, t.type, t.quantity, t.price) for t in txs2] == [(t.date, t.type, t.quantity, t.price) for t in TXS]
    assert txs2[0].fine_grams == pytest.approx(31.1035)
    assert inst2[COIN.id].fine_grams == pytest.approx(31.1035)
    assert inst2[COIN.id].valuation == "METALL"
    mp = import_manual_prices(export_manual_prices(MANUAL))
    assert mp == MANUAL


def test_history_export_has_total_rows():
    inst = {COIN.id: COIN}
    h = portfolio_history(inst, TXS, MANUAL, {}, SPOT, Settings(points_per_year=1), date(2026, 11, 13))
    text = export_history(inst, h)
    assert text.count("GESAMT") == len(h)
    assert "3033,71" in text


def test_parse_num():
    assert parse_num("1.234,56") == pytest.approx(1234.56)
    assert parse_num("1234.56") == pytest.approx(1234.56)
    assert parse_num("") == 0.0


def test_spot_conversion():
    s = spot_eur_per_gram([(date(2024, 1, 2), 2063.0)], [(date(2024, 1, 2), 1.1)])
    assert s[0][1] == pytest.approx(2063 / 1.1 / 31.1034768)


# ---------------------------------------------------------------- 0.2


BAR = Instrument("ag-100g", "Silberbarren 100 g", kind="EDELMETALL", metal="SILBER", fine_grams=100, valuation="METALL")
AG_SPOT = {"SILBER": [(date(2024, 1, 2), 2.5), (date(2025, 1, 2), 2.6), (date(2026, 11, 13), 3.0)]}
AG_TX = [Transaction(date(2024, 1, 2), "KAUF", BAR.id, 3, 290.0, 5.0, article="Barren 100 g", fine_grams=100)]
COIN_Q = DealerQuote(date(2024, 1, 2), "SILBER", "Maple Leaf 1 oz", 31.1035, buy=70.0, sell=90.0, dealer="Händler B")


def test_other_weight_class_only_gives_ratio():
    p, m = price_at(BAR, date(2026, 11, 13), AG_TX, [], [], AG_SPOT, Settings(), [COIN_Q])
    assert p == pytest.approx(290 / 100 / 2.5 * (70 / 90) * 3.0 * 100)
    assert m == "FORTGESCHRIEBEN"


def test_own_quote_beats_metal_quote_same_day():
    own = DealerQuote(date(2025, 1, 2), "SILBER", "Barren 100 g", 100, buy=240.0, instrument_id=BAR.id)
    met = DealerQuote(date(2025, 1, 2), "SILBER", "Barren 100 g", 100, buy=250.0, dealer="X")
    p, _ = price_at(BAR, date(2026, 11, 13), AG_TX, [], [], AG_SPOT, Settings(), [met, own])
    assert p == pytest.approx(240 / 260 * 3.0 * 100)


def test_weight_class_quotes_from_two_dealers_are_averaged():
    q1 = DealerQuote(date(2025, 1, 2), "SILBER", "Barren 100 g", 100, buy=240.0, sell=300.0, dealer="A")
    q2 = DealerQuote(date(2025, 1, 2), "SILBER", "Barren 100 g", 102, buy=250.0, sell=310.0, dealer="B")
    c = metal_curve(BAR, [], [], [q1, q2], AG_SPOT["SILBER"], Settings())
    assert len(c.anchors) == 1
    a = c.anchors[0]
    assert a.buy == pytest.approx((240 / 100 + 250 / 102) / 2 / 2.6)
    assert c.ratio_source == "STICHTAGE"


def test_metal_warnings():
    gc = Instrument("gc", "Gold", kind="EDELMETALL", symbol="GC=F", metal="GOLD", valuation="KURS")
    assert not metal_warnings(gc, [], [], [], metal_curve(gc, [], [], [], [], Settings()))   # nur Beobachtung
    gtx = [Transaction(date(2024, 1, 2), "KAUF", "gc", 1, 2000.0)]
    assert metal_warnings(gc, gtx, [], [], metal_curve(gc, gtx, [], [], [], Settings()))
    c = metal_curve(COIN, TXS, [], [], SPOT["GOLD"], Settings())
    w = metal_warnings(COIN, TXS, [], [], c)
    assert any("Ankauf" in x for x in w)
    assert not metal_warnings(COIN, TXS, MANUAL, [], metal_curve(COIN, TXS, MANUAL, [], SPOT["GOLD"], Settings()))


def test_position_result_fees_and_gain():
    aktie = Instrument("abc", "ABC AG", symbol="ABC.DE")
    series = [(date(2024, 1, 2), 10.0), (date(2024, 12, 30), 20.0)]
    txs = [Transaction(date(2024, 1, 2), "KAUF", "abc", 10, 10.0, 2.0),
           Transaction(date(2024, 7, 1), "VERKAUF", "abc", 4, 15.0, 1.5),
           Transaction(date(2024, 8, 1), "DIVIDENDE", "abc", 1, 3.0, 0.5)]
    r = position_result(aktie, date(2025, 1, 10), txs, [], series, {}, Settings())
    assert (r.buy_net, r.buy_gross, r.sale_gross, r.sale_net) == (100, 102, 60, 58.5)
    assert r.value == pytest.approx(120)
    assert r.gain == pytest.approx(120 + 58.5 + 2.5 - 102)
    assert r.gain_pct == pytest.approx(79 / 102)


def test_history_has_bought_and_sold_lines():
    aktie = Instrument("abc", "ABC AG", symbol="ABC.DE")
    txs = [Transaction(date(2024, 1, 2), "KAUF", "abc", 10, 10.0, 1.0),
           Transaction(date(2024, 7, 1), "VERKAUF", "abc", 4, 15.0, 1.0)]
    h = portfolio_history({"abc": aktie}, txs, [], {"abc": [(date(2024, 1, 2), 10.0)]}, {}, Settings(),
                          date(2025, 1, 10), start=date(2024, 6, 1), points_per_year=12)
    assert h[0].date == date(2024, 6, 1)
    assert (h[-1].bought, h[-1].sold) == (101, 59)
    assert h[-1].invested == 42


def test_chart_points_per_year():
    assert chart_points_per_year("1M", 4) == 365
    assert chart_points_per_year("1J", 4) == 52
    assert chart_points_per_year("5J", 4) == 12
    assert chart_points_per_year("10J", 4) == 4


def test_dealer_quote_csv_roundtrip():
    q = [COIN_Q, DealerQuote(date(2025, 1, 2), "SILBER", "Barren 100 g", 100, buy=240.0, instrument_id=BAR.id)]
    assert import_dealer_quotes(export_dealer_quotes(q)) == q


def test_detect_csv_kind():
    from hometicker_core import detect_csv_kind
    assert detect_csv_kind("﻿datum;position_id;preisart;preis;quelle\n") == "STICHTAG"
    assert detect_csv_kind("datum;metall;artikel;feingewicht_g;ankauf;verkauf;haendler;position_id\n") == "HAENDLER"
    assert detect_csv_kind("\n\ndatum;typ;position_id;menge;preis\n") == "BUCHUNGEN"
    assert detect_csv_kind("foo;bar\n") == "UNBEKANNT"


# ---------------------------------------------------------------- 0.3.0
import math
from datetime import datetime as _dt

import hometicker_core as tc

RSS = """<?xml version="1.0"?><rss><channel><title>x</title>
<item><title>SAP hebt Prognose an - Handelsblatt</title><link>https://news.google.com/a1</link>
<pubDate>Wed, 18 Nov 2026 10:15:00 GMT</pubDate><source url="https://hb.de">Handelsblatt</source>
<description>&lt;a href="x"&gt;SAP hebt Prognose an&lt;/a&gt;</description></item>
<item><title><![CDATA[EQS-Adhoc: Muster AG &amp; Co senkt Ausblick]]></title><link>https://eqs-news.com/b</link>
<pubDate>Tue, 17 Nov 2026 18:00:00 +0100</pubDate></item>
<item><title>ohne Link</title></item>
</channel></rss>"""

ATOM = """<feed><entry><title>Atom-Titel</title><link href="https://x.org/a?b=1&amp;c=2"/>
<updated>2026-11-18T08:00:00Z</updated><summary>Kurz</summary></entry></feed>"""


def test_parse_rss():
    e = tc.parse_feed(RSS)
    assert len(e) == 2
    assert e[0]["source"] == "Handelsblatt"
    assert tc.strip_source_suffix(e[0]["title"], e[0]["source"]) == "SAP hebt Prognose an"
    assert e[0]["published"] == _dt(2026, 11, 18, 10, 15)
    assert e[1]["title"] == "EQS-Adhoc: Muster AG & Co senkt Ausblick"
    assert e[1]["published"] == _dt(2026, 11, 17, 17, 0)
    assert tc.is_adhoc(e[1]["title"])
    assert not tc.is_adhoc(e[0]["title"])


def test_parse_atom():
    e = tc.parse_feed(ATOM)
    assert e[0]["link"] == "https://x.org/a?b=1&c=2"
    assert e[0]["published"] == _dt(2026, 11, 18, 8, 0)


def test_news_key_dedup():
    assert tc.news_key("SAP hebt Prognose an!") == tc.news_key("sap hebt prognose an")


def test_tradingview_symbol():
    assert tc.tradingview_symbol("SAP.DE") == "XETR:SAP"
    assert tc.tradingview_symbol("BRK-B") == "BRK.B"
    assert tc.tradingview_symbol("SI=F") == "COMEX:SI1!"
    assert tc.tradingview_symbol("AAPL") == "AAPL"
    assert tc.tradingview_symbol("BTC-USD") == "COINBASE:BTCUSD"


def test_sma_ema():
    v = [1, 2, 3, 4, 5]
    assert tc.sma(v, 3) == [None, None, 2, 3, 4]
    e = tc.ema(v, 3)
    assert e[2] == 2 and abs(e[3] - 3) < 1e-12 and abs(e[4] - 4) < 1e-12


def test_rsi_extremes():
    up = [float(i) for i in range(30)]
    assert tc.rsi(up)[-1] == 100
    down = [float(30 - i) for i in range(30)]
    assert tc.rsi(down)[-1] == 0
    zig = [10 + (1 if i % 2 else -1) for i in range(40)]
    assert abs(tc.rsi(zig)[-1] - 50) < 5


def test_macd_constant_zero():
    m, s, h = tc.macd([5.0] * 60)
    assert abs(m[-1]) < 1e-12 and abs(s[-1]) < 1e-12 and abs(h[-1]) < 1e-12
    assert m[24] is None and m[25] is not None and s[33] is not None and s[32] is None


def test_bollinger():
    mid, up, lo = tc.bollinger([1.0, 2.0, 3.0] * 10, n=3)
    assert abs(mid[-1] - 2) < 1e-12
    assert abs(up[-1] - (2 + 2 * math.sqrt(2 / 3))) < 1e-12


def test_signal_trend():
    rising = [100 * 1.002 ** i + (0.3 if i % 2 else -0.3) for i in range(260)]
    v, score, reasons = tc.technical_signal(rising)
    assert v == "KAUFEN" and score >= 2
    falling = [100 * 0.998 ** i + (0.3 if i % 2 else -0.3) for i in range(260)]
    v2, score2, r2 = tc.technical_signal(falling)
    assert score2 < 0 and dict(r2)["200"] == -1 and dict(r2)["50/200"] == -1
    crash = [200 - 0.003 * i * i + (0.3 if i % 2 else -0.3) for i in range(260)]
    assert tc.technical_signal(crash)[0] == "VERKAUFEN"
    assert tc.technical_signal([1.0] * 10)[0] == "ZU_WENIG_DATEN"


def test_risk():
    assert tc.max_drawdown([100, 120, 60, 90]) == -0.5
    assert tc.volatility([100, 100, 100]) == 0
    a = [0.01, -0.02, 0.03, 0.01]
    assert abs(tc.correlation(a, [2 * x for x in a]) - 1) < 1e-12
    assert abs(tc.beta([2 * x for x in a], a) - 2) < 1e-12


def test_twr_ignores_cashflows():
    h = [
        {"value": 1000, "bought": 1000, "sold": 0, "income": 0},
        {"value": 3100, "bought": 3000, "sold": 0, "income": 0},  # +2000 Zukauf, +10 % auf 1000
        {"value": 1550, "bought": 3000, "sold": 1550, "income": 0},  # Hälfte verkauft, Kurs gleich
    ]
    idx = tc.twr_index(h)
    assert abs(idx[1] - 110) < 1e-9 and abs(idx[2] - 110) < 1e-9


def test_seasonality():
    pts = [(_dt(2025, m, 28), 100.0 * (1.1 if m % 2 else 1.0)) for m in range(1, 13)]
    s = tc.seasonality(pts)
    assert s[0] is None and abs(s[1] - (1 / 1.1 - 1)) < 1e-12 and abs(s[2] - 0.1) < 1e-12


def test_equal_weight_group():
    d = lambda m: _dt(2026, m, 1)
    a = [(d(1), 10.0), (d(2), 20.0), (d(3), 20.0)]   # +100 %
    b = [(d(2), 50.0), (d(3), 25.0)]                  # startet später, −50 %
    start = tc.common_start([a, b], d(1))
    assert start == d(2)
    idx = tc.equal_weight_index([a, b], start, [d(1), d(2), d(3)])
    assert idx == [(d(2), 100.0), (d(3), 75.0)]
    assert tc.common_start([a, []], d(1)) is None


def test_lists_csv():
    import pathlib
    text = (pathlib.Path(__file__).parent.parent / "docs" / "beispiele" / "listen_beispiel.csv").read_text(encoding="utf-8")
    rows = tc.parse_lists_csv(text)
    lists = {r["liste"] for r in rows}
    assert lists == {"Rohstoffe", "ETF-Portfolio", "KI-Aktien", "Krypto"}
    by = {r["symbol"]: r for r in rows if r["symbol"]}
    assert by["GC=F"]["art"] == "ROHSTOFF" and by["BTC-EUR"]["art"] == "KRYPTO" and by["EUNL.DE"]["art"] == "ETF"
    assert any(r["name"] == "OpenAI" and r["symbol"] == "" for r in rows)
    assert tc.detect_csv_kind(text) == "LISTEN"


# ---------------------------------------------------------------- 0.5.1

from datetime import timedelta
import hometicker_core as c

def test_asset_class_from_kind():
    assert c.asset_class_from_kind("AKTIE") == "Aktien"
    assert c.asset_class_from_kind("ETF") == "ETF/Fonds"
    assert c.asset_class_from_kind("ETC", metal="GOLD") == "Edelmetalle"
    assert c.asset_class_from_kind("ETC") == "Rohstoffe"
    assert c.asset_class_from_kind("SONSTIGES", valuation="METALL") == "Edelmetalle"
    i = c.Instrument("x", "X", kind="AKTIE", asset_class="Tech")
    assert c.asset_class_of(i) == "Tech"


def test_tx_csv_roundtrip_with_source():
    inst = {"ag": c.Instrument("ag", "Silber Maple Leaf", kind="EDELMETALL", metal="SILBER", fine_grams=31.1035,
                               valuation="METALL", asset_class="Edelmetalle")}
    txs = [c.Transaction(date(2026, 1, 10), "KAUF", "ag", 20, 88.14, 0, "", "Maple Leaf 1 oz", 31.1035, "Ophirium")]
    text = c.export_transactions(inst, txs)
    assert "herkunft" in text.splitlines()[0] and "Ophirium" in text
    back = c.import_transactions(text, {})
    assert back[0].source == "Ophirium"


def test_period_change():
    pts = [(date(2025, 11, 20) + timedelta(days=i), 100 + i) for i in range(366)]
    now = date(2026, 11, 20)
    assert abs(c.period_change(pts, "1T", now) - (465 / 464 - 1)) < 1e-12
    assert abs(c.period_change(pts, "1W", now) - (465 / 458 - 1)) < 1e-12
    assert abs(c.period_change(pts, "1J", now) - (465 / 100 - 1)) < 1e-12
    assert c.period_change(pts[-10:], "1M", now) is None  # Reihe zu kurz


def test_avg_cost_ledger_like_mockup():
    # AMD: Kauf 20 zu 95 + 9,90 Gebühr, Verkauf 20 zu 165 − 9,90 (Entwurf Entwicklungsbericht)
    T = c.Transaction
    txs = [T(date(2025, 3, 3), "KAUF", "amd", 20, 95.0, 9.9), T(date(2026, 8, 14), "VERKAUF", "amd", 20, 165.0, 9.9)]
    hold, sales = c.avg_cost_ledger(txs, date(2026, 11, 20))
    assert hold["amd"]["qty"] == 0
    s = sales[0]
    assert abs(s["cost"] - 1909.9) < 1e-9 and abs(s["proceeds"] - 3290.1) < 1e-9
    assert abs((s["proceeds"] - s["cost"]) - 1380.2) < 1e-9


def test_avg_cost_partial_sale():
    T = c.Transaction
    txs = [T(date(2020, 1, 1), "KAUF", "x", 10, 10.0, 0), T(date(2021, 1, 1), "KAUF", "x", 10, 20.0, 0),
           T(date(2022, 1, 1), "VERKAUF", "x", 5, 30.0, 0)]
    hold, sales = c.avg_cost_ledger(txs, date(2023, 1, 1))
    assert abs(sales[0]["cost"] - 75.0) < 1e-9          # Ø 15 €
    assert abs(hold["x"]["cost"] - 225.0) < 1e-9 and hold["x"]["qty"] == 15
    assert sales[0]["since"] == date(2020, 1, 1)


def test_modified_dietz():
    # ohne Zahlungen = einfache Rendite
    assert abs(c.modified_dietz(100, 110, [], date(2026, 1, 1), date(2026, 12, 31)) - 0.10) < 1e-12
    # Kauf von 100 zur Hälfte des Zeitraums, Endwert 220: Ergebnis 20 / (100 + 50) = 13,3 %
    s, e = date(2026, 1, 1), date(2026, 12, 31)
    mid = s + timedelta(days=(e - s).days // 2)
    r = c.modified_dietz(100, 220, [(mid, 100)], s, e)
    assert abs(r - 20 / (100 + 100 * (e - mid).days / (e - s).days)) < 1e-12
    # Verkaufserlös (Abfluss) zählt als Ertrag
    r2 = c.modified_dietz(100, 0, [(e, -110)], s, e)
    assert abs(r2 - 0.10) < 1e-12
    assert abs(c.annualize(0.21, 730) - 0.1) < 1e-3


def test_contrast():
    assert abs(c.contrast_ratio("#FFFFFF", "#000000") - 21) < 1e-9
    assert c.auto_text("#0B1A2E") == "#FFFFFF"
    assert c.auto_text("#F3F2F1") == "#111111"
    # Designfarben gut lesbar (WCAG AA)
    assert c.contrast_ratio("#E6EDF5", "#132741") >= 4.5
    assert c.contrast_ratio("#201F1E", "#FFFFFF") >= 4.5
    assert c.contrast_ratio("#E4EFE7", "#10281C") >= 4.5


def test_parse_company_facts():
    def fy(start, end, val, filed, form="10-K"):
        return {"start": start, "end": end, "val": val, "filed": filed, "form": form}
    data = {"entityName": "Example Corp", "cik": 1, "facts": {"us-gaap": {
        "SalesRevenueNet": {"units": {"USD": [fy("2018-01-29", "2019-01-27", 100, "2019-03-01")]}},
        "Revenues": {"units": {"USD": [
            fy("2019-01-28", "2020-01-26", 110, "2020-03-01"),
            fy("2019-01-28", "2020-01-26", 111, "2021-03-01"),                 # berichtigt, jünger → gewinnt
            fy("2019-10-28", "2020-01-26", 30, "2020-03-01", "10-Q"),           # Quartal → ignoriert
            fy("2020-01-27", "2021-01-31", 160, "2021-03-01")]}},
        "NetIncomeLoss": {"units": {"USD": [fy("2020-01-27", "2021-01-31", 40, "2021-03-01")]}},
        "EarningsPerShareDiluted": {"units": {"USD/shares": [fy("2020-01-27", "2021-01-31", 1.5, "2021-03-01")]}},
        "Assets": {"units": {"USD": [{"end": "2021-01-31", "val": 500, "filed": "2021-03-01", "form": "10-K"}]}},
    }}}
    r = c.parse_company_facts(data)
    assert sorted(r) == [2019, 2020, 2021]
    # Geschäftsjahr nach Jahr des Periodenendes (NVIDIA: „Fiscal 2021“ endet am 31.01.2021)
    assert r[2019]["revenue"] == 100 and r[2020]["revenue"] == 111 and r[2021]["revenue"] == 160
    assert r[2021]["netIncome"] == 40 and r[2021]["eps"] == 1.5 and r[2021]["assets"] == 500


# ---------------------------------------------------------------- 0.6.0 Händlerseiten
from hometicker_core import grams_from_name, parse_dealer_page, parse_price


def test_grams_from_name():
    assert grams_from_name("Goldbarren 1 g Heraeus") == 1
    assert grams_from_name("2,5 Gramm Goldbarren") == 2.5
    assert grams_from_name("1/10 oz Krügerrand") == pytest.approx(3.11034768)
    assert grams_from_name("Maple Leaf Silbermünze 1 Unze") == pytest.approx(31.1034768)
    assert grams_from_name("Silberbarren 1 kg") == 1000
    assert grams_from_name("CombiBar 50 x 1 g Gold") == 50
    assert grams_from_name("Goldmünze Wiener Philharmoniker") is None


def test_parse_price():
    assert parse_price("2.345,67 €") == 2345.67
    assert parse_price("ab 129,90 EUR") == 129.9
    assert parse_price("2345.67") == 2345.67
    assert parse_price("1.234") == 1234


def test_dealer_page_jsonld():
    html = '''<script type="application/ld+json">{"@type":"ItemList","itemListElement":[
      {"@type":"ListItem","item":{"@type":"Product","name":"1 g Goldbarren Heraeus","offers":{"price":"138.50"}}},
      {"@type":"ListItem","item":{"@type":"Product","name":"Silberbarren 1 kg","offers":[{"price":1450}]}},
      {"@type":"Product","name":"Goldbarren 10 g","offers":{"price":"5.00"}}]}</script>'''
    r = parse_dealer_page(html)
    assert [(x.metal, x.grams, x.sell) for x in r] == [("GOLD", 1, 138.5), ("SILBER", 1000, 1450)]


def test_dealer_page_text_with_ankauf():
    html = """<div class="p"><a>Goldbarren 10 g Umicore</a><span>1.289,00 €</span>
              <span>Ankauf</span><span>1.218,40 €</span></div>
              <div><h3>Silbermünze Maple Leaf 1 oz</h3><div>Preis 44,90&nbsp;€</div></div>"""
    r = parse_dealer_page(html)
    assert r[0].grams == 10 and r[0].sell == 1289.0 and r[0].buy == 1218.4
    assert r[1].metal == "SILBER" and r[1].sell == 44.9 and r[1].buy is None


# ---------------------------------------------------------------- 0.6.1 Kupfer, Grenzen je Metall
from hometicker_core import metal_factor_range, spot_eur_per_gram as _spot


def test_copper_pound_to_gram():
    pts = _spot([(date(2026, 11, 2), 5.0)], [(date(2026, 11, 2), 1.25)], unit_g=453.59237)
    assert pts[0][1] == pytest.approx(5.0 / 1.25 / 453.59237)


def test_copper_dealer_page_and_ranges():
    r = parse_dealer_page("<div><a>Kupferbarren 1 kg</a><span>39,90 €</span></div>")
    assert r[0].metal == "KUPFER" and r[0].grams == 1000 and r[0].sell == 39.9
    assert metal_factor_range("KUPFER") == (0.5, 8.0)
    assert metal_factor_range("GOLD") == (0.8, 1.5)


def test_silver_factor_1_9_is_plausible():
    bar = Instrument("ag", "Silber 1 oz", kind="EDELMETALL", metal="SILBER", fine_grams=31.1035, valuation="METALL")
    tx = [Transaction(date(2024, 1, 2), "KAUF", "ag", 1, 31.1035 * 2.5 * 1.9)]
    c = metal_curve(bar, tx, [], [], [(date(2024, 1, 2), 2.5)], Settings())
    assert not any("außerhalb" in w for w in metal_warnings(bar, tx, [], [], c))


# ---------------------------------------------------------------- 0.6.2 Ankauf aus Aufschlag
from hometicker_core import complete_offers


def test_complete_offers_markup_and_buy_page():
    r = parse_dealer_page("<div><a>Goldbarren 10 g</a><span>1.160,00 €</span></div>"
                          "<div><a>Silberbarren 100 g</a><span>127,00 €</span></div>")
    c = complete_offers(r)
    assert c[0].buy == pytest.approx(1000.0) and c[0].estimated == "BUY"
    assert c[1].buy == pytest.approx(100.0)
    b = complete_offers(r, buy_page=True)
    assert b[0].buy == 1160.0 and b[0].sell == pytest.approx(1345.6) and b[0].estimated == "SELL"
    both = parse_dealer_page("<div><a>Goldbarren 10 g Umicore</a><span>1.289,00 €</span><span>Ankauf</span><span>1.218,40 €</span></div>")
    assert complete_offers(both)[0].estimated == "" and complete_offers(both)[0].buy == 1218.4


# ---------------------------------------------------------------- 0.7.0 Bewertung je Kauf
from hometicker_core import metal_lots, metal_grams, position_result

AUSP = {"GOLD": [(date(2019, 8, 15), 43.3), (date(2025, 5, 15), 93.7), (date(2026, 11, 20), 103.28)]}
AQ = [DealerQuote(date(2026, 11, 20), "GOLD", "10 g", 10, 1007.0, 1054.0),
      DealerQuote(date(2026, 11, 20), "GOLD", "5 g", 5, 501.0, 534.0)]


def _sep_and_mixed():
    a10 = Instrument("a10", "Gold 10 g", kind="EDELMETALL", metal="GOLD", fine_grams=10, valuation="METALL")
    a5 = Instrument("a5", "Gold 5 g", kind="EDELMETALL", metal="GOLD", fine_grams=5, valuation="METALL")
    mix = Instrument("mix", "Gold", kind="EDELMETALL", metal="GOLD", fine_grams=10, valuation="METALL")
    sep = [Transaction(date(2019, 8, 15), "KAUF", "a10", 1, 437.96, fine_grams=10),
           Transaction(date(2025, 5, 15), "KAUF", "a5", 2, 477.39, fine_grams=5)]
    mixed = [Transaction(t.date, t.type, "mix", t.quantity, t.price, fine_grams=t.fine_grams) for t in sep]
    return a10, a5, mix, sep, mixed


def test_mixed_position_equals_separate_positions():
    a10, a5, mix, sep, mixed = _sep_and_mixed()
    t = date(2026, 11, 20)
    v_sep = sum(position_result(i, t, sep, [], [], AUSP, Settings(), AQ).value for i in (a10, a5))
    v_mix = position_result(mix, t, mixed, [], [], AUSP, Settings(), AQ).value
    assert v_mix == pytest.approx(v_sep) == pytest.approx(1007.0 + 2 * 501.0)
    assert metal_grams(mix, mixed, t) == 20      # nicht 3 × 10 g


def test_sale_reduces_oldest_lot_of_same_weight():
    _, _, mix, _, mixed = _sep_and_mixed()
    mixed = mixed + [Transaction(date(2026, 1, 5), "VERKAUF", "mix", 1, 480.0, fine_grams=5)]
    lots = metal_lots(mix, mixed, date(2026, 11, 20))
    assert [(l.grams, l.qty) for l in lots] == [(10, 1), (5, 1)]
    assert metal_grams(mix, mixed, date(2026, 11, 20)) == 15


@pytest.mark.parametrize("metal,g1,g2", [("GOLD", 10, 5), ("SILBER", 1000, 31.1035), ("PLATIN", 31.1035, 10),
                                         ("PALLADIUM", 31.1035, 1), ("KUPFER", 1000, 31.1035)])
def test_all_metals_mixed_weights(metal, g1, g2):
    t = date(2026, 11, 20)
    sp = {metal: [(date(2019, 1, 1), 1.0), (t, 2.0)]}
    mix = Instrument("m", "x", kind="EDELMETALL", metal=metal, fine_grams=g1, valuation="METALL")
    a = Instrument("a", "a", kind="EDELMETALL", metal=metal, fine_grams=g1, valuation="METALL")
    b = Instrument("b", "b", kind="EDELMETALL", metal=metal, fine_grams=g2, valuation="METALL")
    tx = [Transaction(date(2020, 1, 1), "KAUF", "m", 1, 1.1 * g1, fine_grams=g1),
          Transaction(date(2021, 1, 1), "KAUF", "m", 2, 1.2 * g2, fine_grams=g2)]
    sep = [Transaction(date(2020, 1, 1), "KAUF", "a", 1, 1.1 * g1, fine_grams=g1),
           Transaction(date(2021, 1, 1), "KAUF", "b", 2, 1.2 * g2, fine_grams=g2)]
    assert metal_grams(mix, tx, t) == pytest.approx(g1 + 2 * g2)
    v = position_result(mix, t, tx, [], [], sp, Settings()).value
    assert v == pytest.approx(sum(position_result(i, t, sep, [], [], sp, Settings()).value for i in (a, b)))


# ---------------------------------------------------------------- ab 0.7.1: Sicherheitshelfer
def test_csv_formel_schutz():
    from hometicker_core import csv_safe_cell, csv_unprotect, _write, _read
    assert csv_safe_cell("=HYPERLINK(\"http://x\")") == "'=HYPERLINK(\"http://x\")"
    assert csv_safe_cell("+1") == "'+1"
    assert csv_safe_cell("@SUM(A1)") == "'@SUM(A1)"
    assert csv_safe_cell("-12,50") == "-12,50"
    assert csv_safe_cell("-cmd") == "'-cmd"
    assert csv_safe_cell("Goldbarren 5 g") == "Goldbarren 5 g"
    assert csv_unprotect("'=A1") == "=A1"
    assert csv_unprotect("'normal") == "'normal"
    rows = _read(_write(["a", "b"], [["=1+1", "-3,5"]]))
    assert rows == [{"a": "=1+1", "b": "-3,5"}]


def test_entitaeten_ohne_absturz():
    from hometicker_core import char_from_code
    assert char_from_code("8364") == "€"
    assert char_from_code("20AC", 16) == "€"
    assert char_from_code("99999999999999999999") == "�"
    assert char_from_code("1114112") == "�"
    assert char_from_code("55296") == "�"
    assert char_from_code("0") == "�"


def test_symbol_und_links():
    from hometicker_core import safe_symbol, safe_web_uri, json_for_script, redact_secrets
    assert safe_symbol(" GC=F ") == "GC=F"
    assert safe_symbol("^GDAXI") == "^GDAXI"
    assert safe_symbol("XETR:SAP") == "XETR:SAP"
    assert safe_symbol("../x?y=1#z") == "..xy=1z"
    assert safe_symbol("A" * 50) == "A" * 40
    assert safe_web_uri("https://example.com/a") is not None
    assert safe_web_uri("http://example.com") is not None
    for bad in ["file:///etc/passwd", "javascript:alert(1)", "intent://x#Intent;end", "smb://h/s", "nix"]:
        assert safe_web_uri(bad) is None, bad
    assert "</script>" not in json_for_script('{"s":"</script><script>x()</script>"}')
    assert redact_secrets("uri=https://finnhub.io/api?symbol=A&token=geheim123") == "uri=https://finnhub.io/api?symbol=A&token=***"
    assert redact_secrets("x?apikey=abc&f=1") == "x?apikey=***&f=1"


# ---------------------------------------------------------------- ab 0.7.3: Käufe und Verkäufe im Chart
def test_trade_marks_alle_kaeufe_und_verkaeufe_mit_ergebnis():
    from hometicker_core import trade_marks, Transaction as T
    txs = [
        T(date(2019, 3, 1), "KAUF", "gold", 1, 400.0, fine_grams=10),
        T(date(2025, 2, 1), "KAUF", "gold", 1, 450.0, fine_grams=5),
        T(date(2026, 1, 15), "KAUF", "gold", 1, 520.0, fine_grams=5),
        T(date(2026, 6, 1), "VERKAUF", "gold", 1, 600.0, fees=5),    # Ø-Kosten 456,67 → Gewinn
        T(date(2026, 7, 1), "VERKAUF", "gold", 1, 300.0),            # Verlust
        T(date(2026, 7, 2), "DIVIDENDE", "gold", 1, 0.0),
        T(date(2024, 1, 1), "KAUF", "andere", 1, 1.0),
    ]
    m = trade_marks("gold", 10, txs)
    assert [x["buy"] for x in m] == [True, True, True, False, False]
    assert [x["gain"] for x in m] == [None, None, None, True, False]
    assert [x["grams"] for x in m] == [10, 5, 5, 10, 10]


# ---------------------------------------------------------------- ab 0.8.0: Rastergrößen
def test_rastergroessen_mindestgroesse_und_packen():
    from hometicker_core import (ALL_CELLS, parse_cells, cells_fit, fit_cells, size_for_cells,
                                 tile_font_factor, pack_tiles)
    assert len(ALL_CELLS) == 12
    assert parse_cells("3x2") == (3, 2) and parse_cells("9x0") == (4, 1) and parse_cells("x") == (2, 2)
    for kind in ("KURSCHART", "PORTFOLIO_CHART", "PORTFOLIO_BENCH", "KURS_BENCH", "ANALYSE",
                 "VERGLEICH", "SPEZIAL", "FIRMA", "ONLINE"):
        for cells in ALL_CELLS:
            assert cells_fit(kind, cells) == (min(parse_cells(cells)) >= 3)
        assert fit_cells(kind, "2x2") == "3x3"
    assert not cells_fit("NACHRICHTEN", "2x4") and cells_fit("NACHRICHTEN", "3x2")
    assert fit_cells("NACHRICHTEN", "2x1") == "3x2" and fit_cells("EINZELWERT", "2x1") == "2x1"
    assert [size_for_cells(c) for c in ["4x1", "2x2", "4x2", "3x3", "4x4"]] == ["S", "M", "M", "L", "L"]
    assert tile_font_factor("AUTO", "2x1") == 0.92 and tile_font_factor("AUTO", "4x3") == 1.12
    assert tile_font_factor("L", "2x1") == 1.15
    # 4 Spalten: 2x1, 2x2, 2x1 → das dritte füllt die Lücke rechts neben dem ersten nicht, sondern unter dem ersten
    assert pack_tiles([(2, 1), (2, 2), (2, 1), (4, 2)], 4) == [(0, 0, 2, 1), (2, 0, 2, 2), (0, 1, 2, 1), (0, 2, 4, 2)]
    assert pack_tiles([(4, 1), (3, 1), (2, 1)], 4) == [(0, 0, 4, 1), (0, 1, 3, 1), (0, 2, 2, 1)]


# ---------------------------------------------------------------- 0.8.1 Händlerpreise nach Höhe geordnet
from hometicker_core import order_prices, merge_offers, DealerOffer


def test_dealer_prices_ordered_by_magnitude():
    # Shop beschriftet aus Kundensicht: „Kaufen“ (Händler verkauft) und „Verkaufen“ (Händler kauft)
    r = parse_dealer_page("<div><a>Goldbarren 10 g Heraeus</a><span>Verkaufen</span><span>1.218,40 €</span>"
                          "<span>Kaufen</span><span>1.289,00 €</span></div>")
    assert r[0].sell == 1289.0 and r[0].buy == 1218.4
    # Ankauf-Hinweis vor dem höheren Preis (verdreht) → trotzdem richtig
    r = parse_dealer_page("<div><a>Goldbarren 5 g</a><span>Ankauf</span><span>660,00 €</span><span>612,00 €</span></div>")
    assert r[0].sell == 660.0 and r[0].buy == 612.0
    # Staffelpreise (< 1,5 %): nur Verkauf
    r = parse_dealer_page("<div><a>Goldbarren 1 oz</a><span>3.990,00 €</span><span>ab 5 Stück 3.975,00 €</span></div>")
    assert r[0].sell == 3990.0 and r[0].buy is None
    assert order_prices([], [500.0]) == (None, 500.0)
    assert order_prices([100.0], [200.0]) == (200.0, 100.0)


def test_jsonld_price_completed_from_text_and_pages_merged():
    html = ('<script type="application/ld+json">{"@type":"Product","name":"Goldbarren 10 g Umicore",'
            '"offers":{"price":"1289.00"}}</script>'
            '<div><a>Goldbarren 10 g Umicore</a><span>1.289,00 €</span><span>Ankauf</span><span>1.218,40 €</span></div>')
    r = parse_dealer_page(html)
    assert len(r) == 1 and r[0].sell == 1289.0 and r[0].buy == 1218.4
    sell_page = DealerOffer("Goldbarren 10 g Umicore", "GOLD", 10, 1289.0, None, "JSONLD")
    buy_page = DealerOffer("Goldbarren 10 g  Umicore", "GOLD", 10, None, 1218.4, "TEXT")
    m = merge_offers([sell_page, buy_page])
    assert len(m) == 1 and (m[0].sell, m[0].buy) == (1289.0, 1218.4)


def test_extend_series_with_spot_fallback():
    from hometicker_core import extend_series
    fut = [(date(2026, 11, 26), 4200.0), (date(2026, 11, 27), 4210.0)]
    spot = [(date(2026, 11, 27), 4189.0), (date(2026, 11, 30), 4230.0), (date(2026, 12, 1), 4250.0)]
    e = extend_series(fut, spot)
    assert [d for d, _ in e] == [date(2026, 11, 26), date(2026, 11, 27), date(2026, 11, 30), date(2026, 12, 1)]
    assert e[2][1] == pytest.approx(4230.0 * 4210.0 / 4189.0)
    assert extend_series([], spot) == spot and extend_series(fut, []) == fut
    assert extend_series(fut, spot[:1]) == fut


def test_portfolio_worth_invested_sale_replacement():
    from hometicker_core import portfolio_worth, realized_by_year
    etf = Instrument("etf", "ETF", kind="ETF")
    txs = [Transaction(date(2024, 1, 10), "KAUF", "etf", 10, 100.0, fees=5.0),
           Transaction(date(2024, 6, 10), "KAUF", "etf", 10, 120.0, fees=5.0),
           Transaction(date(2025, 3, 1), "VERKAUF", "etf", 5, 150.0, fees=2.0),
           Transaction(date(2026, 1, 5), "KAUF", COIN.id, 2, 1650.0)]
    series = {"etf": [(date(2026, 11, 1), 130.0)]}
    st = Settings()
    rows = {r["id"]: r for r in portfolio_worth({"etf": etf, COIN.id: COIN}, txs + [], MANUAL, series, SPOT, st,
                                                date(2026, 11, 13))}
    e = rows["etf"]
    # Ø-Kosten (1000+5+1200+5)/20 = 110,5; 15 Stück gehalten
    assert e["qty"] == 15 and e["invested"] == pytest.approx(15 * 110.5)
    assert e["sale"] == pytest.approx(15 * 130.0) and e["replacement"] == pytest.approx(15 * 130.0)
    assert e["realized"] == pytest.approx(5 * 150.0 - 2.0 - 5 * 110.5)
    c = rows[COIN.id]
    assert c["invested"] == pytest.approx(3300.0)
    assert c["replacement"] > c["sale"] > 0          # Händler verkauft > Händler kauft
    # Z2: Gebühr nur auf Börsenwerte
    st2 = Settings(sale_fee_fixed=10.0, sale_fee_pct=0.01)
    rows2 = {r["id"]: r for r in portfolio_worth({"etf": etf, COIN.id: COIN}, txs, MANUAL, series, SPOT, st2,
                                                 date(2026, 11, 13))}
    assert rows2["etf"]["fee"] == pytest.approx(10.0 + 1950.0 * 0.01)
    assert rows2["etf"]["sale"] == pytest.approx(1950.0 - 29.5)
    assert rows2[COIN.id]["sale"] == pytest.approx(c["sale"])
    assert realized_by_year(txs, date(2026, 12, 31)) == {2025: pytest.approx(5 * 150.0 - 2.0 - 5 * 110.5)}


def test_value_at_held_cost_realized_replacement():
    from hometicker_core import value_at
    etf = Instrument("etf", "ETF", kind="ETF")
    txs = sorted([Transaction(date(2024, 1, 10), "KAUF", "etf", 10, 100.0, fees=5.0),
                  Transaction(date(2024, 6, 10), "KAUF", "etf", 10, 120.0, fees=5.0),
                  Transaction(date(2025, 3, 1), "VERKAUF", "etf", 5, 150.0, fees=2.0),
                  Transaction(date(2026, 1, 5), "KAUF", COIN.id, 2, 1650.0)], key=lambda x: x.date)
    series = {"etf": [(date(2026, 11, 1), 130.0)]}
    h = value_at(date(2026, 11, 13), {"etf": etf, COIN.id: COIN}, txs, MANUAL, series, SPOT,
                 Settings(sale_fee_fixed=10.0), replacement=True)
    assert h.held_cost == pytest.approx(15 * 110.5 + 3300.0)
    assert h.realized == pytest.approx(5 * 150.0 - 2.0 - 5 * 110.5)
    assert h.replacement > h.value
    etf_pos = [p for p in h.positions if p.instrument_id == "etf"][0]
    assert etf_pos.value == pytest.approx(1950.0 - 10.0)


def test_encrypted_backup_roundtrip_and_vector():
    from hometicker_core import decrypt_backup, encrypt_backup
    import json
    plain = '{"format":"heimticker-sicherung","x":"Gold 10 g – 1.234,56 €"}'
    e = encrypt_backup(plain, "Kennwort-123", iterations=100000, salt=bytes(range(16)), nonce=bytes(range(100, 112)))
    # gleicher Testvektor wie test/backup_crypto_test.dart
    assert json.loads(e)["data"] == ("H3zCBBdU19Zkpb3/+FHSFxwk7w4YvabDIiICv+WcXNxgYy91UgD9hyi3eggXnEIiH/P4PKpJdf9/"
                                     "uER7cDrGolvTEtfZ0Q05QkuyRMUr6sLhXw==")
    assert decrypt_backup(e, "Kennwort-123") == plain
    with pytest.raises(Exception):
        decrypt_backup(e, "falsch")


def test_compare_start_keeps_selected_range():
    from hometicker_core import compare_start, covers_from, equal_weight_index
    a = [(date(2021, 1, 4), 10.0), (date(2026, 1, 5), 20.0)]
    young = [(date(2025, 6, 2), 50.0), (date(2026, 1, 5), 75.0)]
    start = compare_start([a, young], date(2021, 12, 6))
    assert start == date(2021, 12, 6)                      # 5 Jahre bleiben 5 Jahre
    assert covers_from(a, start) and not covers_from(young, start)
    assert compare_start([young], date(1900, 1, 1)) == date(2025, 6, 2)   # „Max“: früheste verfügbare
    idx = equal_weight_index([a], start, [date(2021, 12, 6), date(2026, 1, 5)])
    assert [round(v, 6) for _, v in idx] == [100.0, 200.0]


# ---------------------------------------------------------------- ab 0.9.1: Entwicklung anderer Größen
def test_entwicklung_anderer_groessen_uebertragen():
    from hometicker_core import metal_curve, Transaction
    sp = [(date(2026, 1, 1), 1.0)]
    inst = Instrument("s", "Silber", kind="EDELMETALL", metal="SILBER", fine_grams=1000, valuation="METALL")
    tx = [Transaction(date(2026, 11, 15), "KAUF", "s", 1, 1100.0, fine_grams=1000),
          Transaction(date(2026, 11, 1), "KAUF", "s", 10, 40.0, fine_grams=31.1035)]
    q = [DealerQuote(date(2026, 11, 10), "SILBER", "1 oz", 31.1035, buy=31.1035 * 1.0, sell=31.1035 * 1.25),
         DealerQuote(date(2026, 12, 5), "SILBER", "1 oz", 31.1035, buy=31.1035 * 0.9, sell=31.1035 * 1.20)]
    c = metal_curve(inst, tx, [], q, sp, Settings(), grams=1000)
    assert [a.date for a in c.anchors] == [date(2026, 11, 15)]          # eigene Kurve bleibt rein
    s0, b0, m0 = c.at(date(2026, 11, 15))
    assert m0 == "STICHTAG" and s0 == pytest.approx(1.1)
    s, b, m = c.at(date(2026, 12, 8))
    assert m == "UEBERTRAGEN"
    # 1-oz-Kurve: am 15.11. interpoliert 1,25 → 1,20 (Anteil 5/25); Veränderung bis 05.12. übertragen
    s15 = 1.25 + (1.20 - 1.25) * 5 / 25
    assert s == pytest.approx(1.1 * 1.20 / s15)
    # ohne neuere Werte anderer Größen: wie bisher fortgeschrieben
    c2 = metal_curve(inst, tx, [], q[:1], sp, Settings(), grams=1000)
    assert c2.at(date(2026, 12, 8))[2] == "FORTGESCHRIEBEN"
