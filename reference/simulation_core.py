"""Referenz für lib/core/simulation.dart (ab 0.12.0): Bestand nach Durchschnittsmethode, Gewinnschwelle, Simulation."""
from dataclasses import dataclass
from datetime import date, timedelta


@dataclass
class Holding:
    quantity: float
    cost: float
    buys: int
    buy_fees: float
    last_buy_fee: float | None

    @property
    def avg_buy_fee(self):
        return 0.0 if self.buys == 0 else self.buy_fees / self.buys


def holding_cost(txns):
    """txns: Liste (typ, stück, preis, gebühr) zeitlich sortiert."""
    q = c = fees = 0.0
    buys = 0
    last = None
    for typ, qty, price, fee in txns:
        if typ == 'KAUF':
            q += qty
            c += qty * price + fee
            buys += 1
            fees += fee
            last = fee
        elif typ == 'VERKAUF':
            if q > 1e-12:
                c *= 1 - min(qty, q) / q
            q = max(0.0, q - qty)
            if q < 1e-9:
                q = c = 0.0
    return Holding(q, c, buys, fees, last)


def fee(rule, gross):
    fixed, pct = rule
    return 0.0 if gross <= 0 else fixed + gross * pct


def tranche_prices(lo, hi, mode, own, n):
    a, b = min(lo, hi), max(lo, hi)
    if n <= 1:
        return [{'LOW': a, 'HIGH': b, 'OWN': own}.get(mode, (a + b) / 2)]
    return [a + (b - a) * k / (n - 1) for k in range(n)]


def break_even(q, cost, sell):
    fixed, pct = sell
    return None if q <= 1e-12 or pct >= 1 else (cost + fixed) / ((1 - pct) * q)


def sell_at(q, cost, price, sell):
    gross = q * price
    g = gross - min(gross, fee(sell, gross)) - cost
    return g, (g / cost if cost > 0 else None)


def simulate(h, lo, hi, mode, own, qty_mode, qty, n, buy, whole=False):
    buys = []
    if lo is not None and qty > 0:
        prices = tranche_prices(lo, hi if hi is not None else lo, mode, own, max(1, n))
        for p in prices:
            if p <= 0:
                continue
            if qty_mode == 'BETRAG':
                q = (qty / len(prices) - buy[0]) / (p * (1 + buy[1]))
            else:
                q = qty / len(prices)
            if whole:
                q = float(round(q) if abs(round(q) - q) <= min(1e-8, abs(q) * 1e-15) else int(q))
            if q <= 0:
                continue
            buys.append((p, q, fee(buy, p * q)))
    add_q = sum(b[1] for b in buys)
    add_c = sum(b[0] * b[1] + b[2] for b in buys)
    return (h.quantity, h.cost), (h.quantity + add_q, h.cost + add_c), buys


def future_trading_days(last, until):
    out, d = [], last + timedelta(days=1)
    while d <= until and len(out) < 2000:
        if d.weekday() < 5:
            out.append(d)
        d += timedelta(days=1)
    return out
