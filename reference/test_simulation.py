from datetime import date
import pytest
from simulation_core import *

# Beispiel aus Zeichenfläche 17: 40 Stück, Ø 118,40 € inkl. Gebühren; Nachkauf 20 Stück zu 100 € mit 6,90 €;
# Verkaufsgebühr 4,90 € + 0,25 %.
SELL = (4.90, 0.0025)
TX = [('KAUF', 15, 121.80, 6.90), ('KAUF', 15, 117.20, 6.90), ('KAUF', 10, 114.90, 6.90)]


def test_holding_avg_and_fees():
    h = holding_cost(TX)
    assert h.quantity == 40
    assert h.cost == pytest.approx(15 * 121.8 + 15 * 117.2 + 10 * 114.9 + 3 * 6.9)
    assert h.avg_buy_fee == pytest.approx(6.90)
    assert h.last_buy_fee == 6.90


def test_sell_reduces_cost_proportionally():
    h = holding_cost([('KAUF', 10, 100, 10), ('VERKAUF', 4, 150, 5)])
    assert h.quantity == 6
    assert h.cost == pytest.approx(1010 * 0.6)
    h = holding_cost([('KAUF', 10, 100, 10), ('VERKAUF', 10, 150, 5)])
    assert h.quantity == 0 and h.cost == 0


def test_mockup_numbers():
    h = Holding(40, 4736.0, 3, 20.7, 6.9)
    before, after, buys = simulate(h, 95, 105, 'MID', 0, 'STUECK', 20, 1, (6.90, 0))
    assert buys == [(100.0, 20.0, 6.90)]
    assert after == (60, pytest.approx(6742.90))
    assert after[1] / after[0] == pytest.approx(112.3816, abs=1e-3)
    assert break_even(*before, SELL) == pytest.approx(118.8195, abs=1e-3)
    assert break_even(*after, SELL) == pytest.approx(112.7452, abs=1e-3)
    g, pct = sell_at(*after, 157.5, SELL)
    assert g == pytest.approx(2678.575, abs=1e-2)
    assert pct == pytest.approx(0.397, abs=1e-3)
    # an der Gewinnschwelle ist das Ergebnis 0
    g0, _ = sell_at(*after, break_even(*after, SELL), SELL)
    assert g0 == pytest.approx(0, abs=1e-9)


def test_tranches_and_budget():
    assert tranche_prices(95, 105, 'MID', 0, 3) == [95, 100, 105]
    assert tranche_prices(105, 95, 'LOW', 0, 1) == [95]
    h = Holding(0, 0, 0, 0, None)
    _, after, buys = simulate(h, 95, 105, 'MID', 0, 'STUECK', 30, 3, (4.90, 0.0025))
    assert [b[1] for b in buys] == [10, 10, 10]
    assert len(buys) == 3 and all(b[2] == pytest.approx(4.90 + b[0] * 10 * 0.0025) for b in buys)
    # Betrag inkl. Gebühren wird genau ausgeschöpft
    _, after, buys = simulate(h, 100, 100, 'MID', 0, 'BETRAG', 1000, 1, (4.90, 0.0025))
    assert after[1] == pytest.approx(1000)
    _, after, buys = simulate(h, 100, 100, 'MID', 0, 'BETRAG', 1000, 1, (4.90, 0.0025), whole=True)
    assert buys[0][1] == 9


def test_future_days():
    d = future_trading_days(date(2026, 12, 18), date(2026, 12, 28))  # Fr → Mo 28.
    assert d == [date(2026, 12, 21), date(2026, 12, 22), date(2026, 12, 23), date(2026, 12, 24), date(2026, 12, 25), date(2026, 12, 28)]
