"""Referenz-Implementierung des HeimTicker-Rechenkerns.

Dient als Prüfstein für den Dart-Kern (lib/core): Gleiche Regeln, gleiche Testfälle.
Keine externen Abhängigkeiten.
"""
from __future__ import annotations

import calendar
import csv
import io
import re
from dataclasses import dataclass, field
from datetime import date, timedelta

TROY_OUNCE_G = 31.1034768

# ---------------------------------------------------------------- Modelle


@dataclass
class Instrument:
    id: str
    name: str
    kind: str = "AKTIE"            # AKTIE, ETF, ETC, FONDS, EDELMETALL, SONSTIGES
    isin: str = ""
    symbol: str = ""               # Yahoo-Symbol
    currency: str = "EUR"
    metal: str = ""                # GOLD, SILBER, PLATIN, PALLADIUM
    fine_grams: float = 0.0
    valuation: str = "KURS"        # KURS, METALL, MANUELL
    favorite: bool = False
    asset_class: str = ""          # ab 0.5.1: Assetkategorie (leer = aus der Art)
    procurement: str = ""          # ab 0.6.0: LOKAL oder ONLINE (leer = aus Art/Bewertung)


@dataclass
class Transaction:
    date: date
    type: str                      # KAUF, VERKAUF, DIVIDENDE, GEBUEHR
    instrument_id: str
    quantity: float
    price: float                   # je Einheit, in Basiswährung
    fees: float = 0.0
    note: str = ""
    article: str = ""              # Edelmetall: Artikelbezeichnung beim Kauf/Verkauf
    fine_grams: float = 0.0        # Edelmetall: Feingewicht je Stück laut Buchung (0 = aus Position)
    source: str = ""               # ab 0.5.1: Verkäufer/Herkunft
    as_quote: bool = True          # ab 0.6.0: Kaufpreis zählt als Stichtag "Händler verkauft"


@dataclass
class DealerQuote:
    """Händlerkurs am Stichtag; gilt je Metall, optional nur für eine Position."""
    date: date
    metal: str
    article: str
    fine_grams: float              # Feingewicht je Artikel
    buy: float | None = None       # Ankauf: Händler kauft (was ich bekomme)
    sell: float | None = None      # Verkauf: Händler verkauft (was ich zahle)
    dealer: str = ""
    instrument_id: str = ""
    online_eur_per_gram: float = 0.0   # ab 0.6.0: Online-Preis €/g am Erfassungstag


@dataclass
class ManualPrice:
    date: date
    instrument_id: str
    kind: str                      # ANKAUF, VERKAUF, MITTE, KURS
    price: float                   # je Einheit
    source: str = ""
    fine_grams: float = 0.0        # ab 0.6.0: Feingewicht des bepreisten Artikels (0 = aus Position)
    article: str = ""
    online_eur_per_gram: float = 0.0


@dataclass
class Settings:
    points_per_year: int = 4       # 1, 2, 4, 12, 52, 365 (= täglich)
    metal_basis: str = "ANKAUF"    # ANKAUF, VERKAUF, MITTE, SPOT
    pauschal_sell: dict = field(default_factory=dict)  # ab 0.6.0: Metall -> Faktor Händler verkauft
    pauschal_buy: dict = field(default_factory=dict)   # ab 0.6.0: Metall -> Faktor Händler kauft
    sale_fee_fixed: float = 0.0    # ab 0.9.0 (Z2): Verkaufsgebühr je Position in EUR (nur Börsenwerte)
    sale_fee_pct: float = 0.0      # ab 0.9.0 (Z2): Verkaufsgebühr in Prozent vom Kurswert (0,0025 = 0,25 %)


@dataclass
class PositionValue:
    instrument_id: str
    quantity: float
    price: float | None
    value: float
    method: str                    # KURS, MANUELL, STICHTAG, ABGELEITET, GESCHAETZT, SPOT, FEHLT


@dataclass
class HistoryPoint:
    date: date
    value: float
    invested: float
    income: float
    positions: list = field(default_factory=list)
    bought: float = 0.0            # kumulierte Käufe inkl. Gebühren
    sold: float = 0.0              # kumulierte Verkaufserlöse nach Gebühren
    held_cost: float = 0.0         # ab 0.9.0: Einstand der gehaltenen Stücke (Ø-Kosten)
    realized: float = 0.0          # ab 0.9.0: kumulierter realisierter Gewinn/Verlust
    replacement: float | None = None  # ab 0.9.0: Wiederbeschaffungswert (nur auf Anforderung)

    @property
    def gain(self) -> float:
        return self.value - self.invested + self.income


# ---------------------------------------------------------------- Messpunkte


def _month_end(y: int, m: int) -> date:
    return date(y, m, calendar.monthrange(y, m)[1])


def measurement_dates(start: date, end: date, points_per_year: int) -> list[date]:
    """Messpunkte: Periodenenden zwischen start und end, dazu start und end."""
    if end < start:
        return [start]
    out = {start, end}
    if points_per_year >= 365:
        d = start
        while d <= end:
            out.add(d)
            d += timedelta(days=1)
    elif points_per_year == 52:
        d = start + timedelta(days=7)
        while d < end:
            out.add(d)
            d += timedelta(days=7)
    else:
        step = 12 // points_per_year
        y, m = start.year, start.month
        while True:
            me = _month_end(y, m)
            if me >= end:
                break
            if m % step == 0 and me > start:
                out.add(me)
            m += 1
            if m > 12:
                m, y = 1, y + 1
    return sorted(out)


# ---------------------------------------------------------------- Hilfen


def last_on_or_before(series: list[tuple[date, float]], t: date):
    """Letzter Wert mit Datum <= t (series sortiert). None, wenn keiner."""
    lo, hi = 0, len(series) - 1
    best = None
    while lo <= hi:
        mid = (lo + hi) // 2
        if series[mid][0] <= t:
            best = series[mid]
            lo = mid + 1
        else:
            hi = mid - 1
    return best


def spot_at(series: list[tuple[date, float]], t: date):
    """Metallpreis (EUR/g) am oder vor t; vor Reihenbeginn der erste Wert."""
    if not series:
        return None
    hit = last_on_or_before(series, t)
    return hit[1] if hit else series[0][1]


def interpolate(anchors: list[tuple[date, float]], t: date):
    """Lineare Interpolation über Tage, außerhalb nächster Wert."""
    if not anchors:
        return None
    if t <= anchors[0][0]:
        return anchors[0][1]
    if t >= anchors[-1][0]:
        return anchors[-1][1]
    for (d0, f0), (d1, f1) in zip(anchors, anchors[1:]):
        if d0 <= t <= d1:
            span = (d1 - d0).days
            if span == 0:
                return f1
            return f0 + (f1 - f0) * (t - d0).days / span
    return anchors[-1][1]


def _merge_same_day(points: list[tuple[date, float]]) -> list[tuple[date, float]]:
    acc: dict[date, list[float]] = {}
    for d, v in points:
        acc.setdefault(d, []).append(v)
    return sorted((d, sum(v) / len(v)) for d, v in acc.items())


# ---------------------------------------------------------------- Edelmetall (ab 0.6.0)
#
# Grundlage ist der Online-Preis in EUR je Gramm (Börse USD/Feinunze ÷ 31,1034768 ÷ EZB-Kurs).
# Jeder Stichtag liefert Faktoren: (Preis ÷ Feingramm) ÷ Online-€/g, getrennt für
# "Händler verkauft" (sell, Wiederbeschaffung) und "Händler kauft" (buy, Portfoliowert).

DEFAULT_PAUSCHAL_SELL = {"GOLD": 1.04, "SILBER": 1.22, "PLATIN": 1.12, "PALLADIUM": 1.12, "KUPFER": 3.0}
DEFAULT_PAUSCHAL_BUY = {"GOLD": 0.97, "SILBER": 0.95, "PLATIN": 0.90, "PALLADIUM": 0.88, "KUPFER": 0.85}
WEIGHT_TOLERANCE = 0.05


@dataclass
class MetalAnchor:
    date: date
    sell: float | None             # Faktor Händler verkauft
    buy: float | None              # Faktor Händler kauft
    kinds: tuple = ()              # KAUF, VERKAUF, MANUELL, HAENDLER
    filled: str = ""               # "", "SELL" oder "BUY": diese Seite wurde über das Verhältnis ergänzt


@dataclass
class MetalCurve:
    anchors: list                  # MetalAnchor, sortiert, je Tag zusammengefasst, beide Seiten gefüllt
    pauschal_sell: float
    pauschal_buy: float
    ratio: float                   # buy/sell für fehlende Seiten
    ratio_source: str              # STICHTAGE, METALL oder PAUSCHAL
    online: bool = False           # Online-Beschaffung: Faktor 1
    trend: list = field(default_factory=list)   # ab 0.9.1: Kurven anderer Größen mit neueren Stichtagen

    def trend_ratio(self, t: date):
        """Ab 0.9.1: mittlere Veränderung (sell, buy) der anderen Größen seit dem letzten eigenen Stichtag."""
        last = self.anchors[-1].date
        rs, rb = [], []
        for c in self.trend:
            s0, b0, _ = c.at(last)
            s1, b1, _ = c.at(t)
            if s0 > 0 and b0 > 0:
                rs.append(s1 / s0)
                rb.append(b1 / b0)
        if not rs:
            return None
        return sum(rs) / len(rs), sum(rb) / len(rb)

    def at(self, t: date):
        """(sell, buy, Methode) am Tag t."""
        if self.online:
            return 1.0, 1.0, "ONLINE"
        a = self.anchors
        if not a or t < a[0].date:
            return self.pauschal_sell, self.pauschal_buy, "PAUSCHAL"
        for x in a:
            if x.date == t:
                return x.sell, x.buy, "STICHTAG"
        if t > a[-1].date:
            r = self.trend_ratio(t) if self.trend else None
            if r is not None:
                return a[-1].sell * r[0], a[-1].buy * r[1], "UEBERTRAGEN"
            return a[-1].sell, a[-1].buy, "FORTGESCHRIEBEN"
        for x0, x1 in zip(a, a[1:]):
            if x0.date < t < x1.date:
                frac = (t - x0.date).days / (x1.date - x0.date).days
                return (x0.sell + (x1.sell - x0.sell) * frac,
                        x0.buy + (x1.buy - x0.buy) * frac, "INTERPOLIERT")
        return a[-1].sell, a[-1].buy, "FORTGESCHRIEBEN"


def procurement_of(inst) -> str:
    if inst.procurement:
        return inst.procurement
    return "LOKAL" if inst.valuation == "METALL" else "ONLINE"


def same_weight_class(a: float, b: float) -> bool:
    return a > 0 and b > 0 and abs(a - b) / b <= WEIGHT_TOLERANCE


def _online(d, stored, spot):
    if stored and stored > 0:
        return stored
    return spot_at(spot, d)


def _f(price, grams, d, stored, spot):
    o = _online(d, stored, spot)
    if not price or price <= 0 or grams <= 0 or not o:
        return None
    return price / grams / o


def metal_curve(inst, txs, manual, quotes, spot, settings, grams: float | None = None,
                trend: bool = True) -> MetalCurve:
    """Stichtage einer Edelmetallposition.
    Quellen: Käufe (wenn als Stichtag) = Händler verkauft, Verkäufe = Händler kauft,
    Stichtagspreise der Position, Händlerpreise der Position, Händlerpreise des Metalls
    in derselben Gewichtsklasse (±5 %). Am selben Tag gehen eigene Werte vor; mehrere
    gleichrangige Werte werden gemittelt."""
    p_sell = settings.pauschal_sell.get(inst.metal, DEFAULT_PAUSCHAL_SELL.get(inst.metal, 1.05))
    p_buy = settings.pauschal_buy.get(inst.metal, DEFAULT_PAUSCHAL_BUY.get(inst.metal, 0.95))
    online = procurement_of(inst) == "ONLINE"
    # ab 0.7.0: Kurve je Gewichtsklasse; ohne Angabe die der Position
    g0 = grams if grams and grams > 0 else inst.fine_grams
    # rank 1 = eigene Werte, rank 0 = Metall-Händlerpreise der Gewichtsklasse
    raw = []                       # (date, side, factor, rank, kind)
    raw_other = []                 # eigene Werte anderer Gewichtsklassen (nur wenn die Klasse sonst leer ist)
    for t in txs:
        if t.instrument_id != inst.id:
            continue
        g = t.fine_grams if t.fine_grams > 0 else inst.fine_grams
        other = not same_weight_class(g, g0)
        if t.type == "KAUF" and t.as_quote:
            f = _f(t.price, g, t.date, 0, spot)
            if f: (raw_other if other else raw).append((t.date, "sell", f, 1, "KAUF"))
        elif t.type == "VERKAUF":
            f = _f(t.price, g, t.date, 0, spot)
            if f: (raw_other if other else raw).append((t.date, "buy", f, 1, "VERKAUF"))
    for p in manual:
        if p.instrument_id != inst.id or p.kind not in ("ANKAUF", "VERKAUF"):
            continue
        g = p.fine_grams if p.fine_grams > 0 else inst.fine_grams
        f = _f(p.price, g, p.date, p.online_eur_per_gram, spot)
        if f: (raw if same_weight_class(g, g0) else raw_other).append(
            (p.date, "buy" if p.kind == "ANKAUF" else "sell", f, 1, "MANUELL"))
    met_pairs = []
    for q in quotes:
        own = q.instrument_id == inst.id
        if not own and (q.instrument_id or q.metal != inst.metal
                        or not same_weight_class(q.fine_grams, g0)):
            if not q.instrument_id and q.metal == inst.metal and q.buy and q.sell:
                met_pairs.append(q.buy / q.sell)
            continue
        if q.buy and q.sell:
            met_pairs.append(q.buy / q.sell)
        for side, price in (("sell", q.sell), ("buy", q.buy)):
            f = _f(price, q.fine_grams, q.date, q.online_eur_per_gram, spot)
            if f: raw.append((q.date, side, f, 1 if own else 0, "HAENDLER"))
    own_class = bool(raw)
    if not raw and trend:
        raw = raw_other            # keine Werte dieser Größe: Werte anderer Größen der Position
    by_day: dict = {}
    for d, side, f, rank, kind in raw:
        by_day.setdefault(d, []).append((side, f, rank, kind))
    anchors = []
    for d in sorted(by_day):
        items = by_day[d]
        vals = {}
        for side in ("sell", "buy"):
            s = [x for x in items if x[0] == side]
            if s:
                top = max(x[2] for x in s)
                s = [x[1] for x in s if x[2] == top]
                vals[side] = sum(s) / len(s)
        kinds = tuple(sorted({x[3] for x in items}))
        anchors.append(MetalAnchor(d, vals.get("sell"), vals.get("buy"), kinds))
    pairs = [a.buy / a.sell for a in anchors if a.buy and a.sell]
    if pairs:
        ratio, src = sum(pairs) / len(pairs), "STICHTAGE"
    elif met_pairs:
        ratio, src = sum(met_pairs) / len(met_pairs), "METALL"
    else:
        ratio, src = p_buy / p_sell, "PAUSCHAL"
    for a in anchors:
        if a.sell is None:
            a.sell, a.filled = a.buy / ratio, "SELL"
        elif a.buy is None:
            a.buy, a.filled = a.sell * ratio, "BUY"
    curve = MetalCurve(anchors, p_sell, p_buy, ratio, src, online)
    # ab 0.9.1: nach dem letzten eigenen Stichtag die Entwicklung anderer Größen im Bestand übertragen
    if trend and own_class and anchors and not online:
        last = anchors[-1].date
        others = []
        for g in sorted(metal_sizes_of(inst, txs)):
            if same_weight_class(g, g0) or any(same_weight_class(g, o) for o in others):
                continue
            others.append(g)
        for g in others:
            c = metal_curve(inst, txs, manual, quotes, spot, settings, grams=g, trend=False)
            if c.anchors and c.anchors[0].date <= last < c.anchors[-1].date:
                curve.trend.append(c)
    return curve


def metal_sizes_of(inst, txs) -> set:
    """Ab 0.9.1: Größen (Feingewicht je Stück) einer Edelmetallposition aus Stammdaten und Buchungen."""
    out = {inst.fine_grams} if inst.fine_grams > 0 else set()
    return out | {t.fine_grams for t in txs if t.instrument_id == inst.id and t.fine_grams > 0}


def metal_grams(inst, txs, t: date) -> float:
    """Feingewicht des Bestands am Tag t (Summe der Käufe mit Restmenge)."""
    return sum(l.qty * l.grams for l in metal_lots(inst, txs, t))


def metal_lot_values(inst, t, txs, manual, quotes, spot, settings):
    """Bewertung je Kauf: (Los, Ankauf je Stück, Wiederbeschaffung je Stück, Methode)."""
    s = spot_at(spot, t)
    out = []
    for l in metal_lots(inst, txs, t):
        if l.qty <= 1e-12 or s is None:
            continue
        sell, buy, m = metal_curve(inst, txs, manual, list(quotes), spot, settings, l.grams).at(t)
        out.append((l, buy * s * l.grams, sell * s * l.grams, m))
    return out


def metal_eur_per_gram(curve: MetalCurve, t: date, spot):
    """(online, sell, buy, Methode) in EUR je Feingramm am Tag t."""
    o = spot_at(spot, t)
    if o is None:
        return None
    s, b, m = curve.at(t)
    return o, s * o, b * o, m


def metal_warnings(inst, txs, manual, quotes, curve: MetalCurve) -> list[str]:
    """Plausibilitätshinweise einer Edelmetallposition."""
    out = []
    if (inst.kind in ("EDELMETALL", "ROHSTOFF") and inst.valuation == "KURS"
            and inst.symbol.upper() in ("GC=F", "SI=F", "PL=F", "PA=F", "HG=F")
            and any(t.instrument_id == inst.id for t in txs)):
        out.append("Bewertung mit Börsenkurs je Unze statt Metallpreis je Gramm")
    if inst.valuation != "METALL" or curve.online:
        return out
    lo, hi = metal_factor_range(inst.metal)
    for a in curve.anchors:
        for side, f in (("Verkauf", a.sell), ("Ankauf", a.buy)):
            if f < lo or f > hi:
                out.append(f"Faktor {side} {f:.2f} am {a.date:%d.%m.%Y} außerhalb {lo:.2f}–{hi:.2f}")
    if curve.anchors and not any(a.filled != "BUY" and a.buy is not None for a in curve.anchors):
        out.append("Kein Ankaufspreis erfasst – Ankauf aus Spanne geschätzt")
    return out


# ---------------------------------------------------------------- Preis je Position


def observations(inst: Instrument, txs, manual, series):
    """Zusammengeführte Preisbeobachtungen (sortiert). Gleicher Tag: manuell > Buchung > Reihe."""
    rank = {}
    for d, v in series:
        rank[d] = (0, v, "KURS")
    for t in txs:
        if t.instrument_id == inst.id and t.type in ("KAUF", "VERKAUF"):
            if rank.get(t.date, (-1,))[0] <= 1:
                rank[t.date] = (1, t.price, "MANUELL" if inst.valuation == "MANUELL" else "KURS")
    for p in manual:
        if p.instrument_id == inst.id:
            rank[p.date] = (2, p.price, "MANUELL")
    return sorted((d, r[1], r[2]) for d, r in rank.items())


@dataclass
class MetalLot:
    """Ab 0.7.0: ein Kauf einer Edelmetallposition mit eigenem Gewicht und Restmenge."""
    date: date
    article: str
    grams: float                   # Feingewicht je Stück
    qty: float                     # Restmenge am Stichtag
    bought: float                  # gekaufte Menge
    price: float                   # Kaufpreis je Stück
    source: str = ""
    note: str = ""


def metal_lots(inst, txs, t: date) -> list[MetalLot]:
    """Käufe bis t mit Restmenge. Ein Verkauf baut den ältesten Kauf gleichen Gewichts ab,
    reicht das nicht, die ältesten übrigen."""
    lots: list[MetalLot] = []
    for x in sorted((x for x in txs if x.instrument_id == inst.id and x.date <= t), key=lambda x: x.date):
        g = x.fine_grams if x.fine_grams > 0 else inst.fine_grams
        if x.type == "KAUF":
            lots.append(MetalLot(x.date, x.article or inst.name, g, x.quantity, x.quantity, x.price, x.source, x.note))
        elif x.type == "VERKAUF":
            rest = x.quantity
            for pool in ([l for l in lots if same_weight_class(l.grams, g)], lots):
                for l in pool:
                    take = min(l.qty, rest)
                    l.qty -= take
                    rest -= take
                    if rest <= 1e-12:
                        break
                if rest <= 1e-12:
                    break
    return lots


def metal_factor_at(inst, grams, t, txs, manual, quotes, spot, settings):
    """(Faktor nach Basis, sell, buy, Methode) für die Gewichtsklasse grams."""
    sell, buy, method = metal_curve(inst, txs, manual, list(quotes), spot, settings, grams).at(t)
    f = {"ANKAUF": buy, "VERKAUF": sell, "SPOT": 1.0}.get(settings.metal_basis, (sell + buy) / 2)
    return f, sell, buy, method


def price_at(inst: Instrument, t: date, txs, manual, series, spot_series, settings: Settings, quotes=()):
    if inst.valuation == "METALL" and spot_series.get(inst.metal):
        spot = spot_series[inst.metal]
        s = spot_at(spot, t)
        if s is None:
            return None, "FEHLT"
        lots = [l for l in metal_lots(inst, txs, t) if l.qty > 1e-12]
        if not lots:
            if settings.metal_basis == "SPOT":
                return s * inst.fine_grams, "SPOT"
            f, _, _, method = metal_factor_at(inst, inst.fine_grams, t, txs, manual, quotes, spot, settings)
            return f * s * inst.fine_grams, method
        # ab 0.7.0: je Kauf mit eigenem Gewicht; Preis je Stück = Wert ÷ Stückzahl
        value = qty = 0.0
        weight_by_method: dict[str, float] = {}
        cache = {}
        for l in lots:
            key = round(l.grams, 6)
            if key not in cache:
                cache[key] = metal_factor_at(inst, l.grams, t, txs, manual, quotes, spot, settings)
            f, _, _, method = cache[key]
            if settings.metal_basis == "SPOT":
                method = "SPOT"
            value += l.qty * l.grams * f * s
            qty += l.qty
            weight_by_method[method] = weight_by_method.get(method, 0) + l.qty * l.grams
        return value / qty, max(weight_by_method, key=weight_by_method.get)
    obs = observations(inst, txs, manual, series if inst.valuation == "KURS" else [])
    hit = None
    for d, v, m in obs:
        if d <= t:
            hit = (v, m)
        else:
            break
    if hit is None:
        return None, "FEHLT"
    return hit


# ---------------------------------------------------------------- Portfolio


def value_at(t, instruments, txs, manual, series, spot_series, settings, quotes=(), replacement=False):
    qty: dict[str, float] = {}
    cost: dict[str, float] = {}
    bought = sold = income = realized = 0.0
    for x in txs:
        if x.date > t:
            break
        q0, c0 = qty.get(x.instrument_id, 0.0), cost.get(x.instrument_id, 0.0)
        if x.type == "KAUF":
            qty[x.instrument_id] = q0 + x.quantity
            cost[x.instrument_id] = c0 + x.quantity * x.price + x.fees
            bought += x.quantity * x.price + x.fees
        elif x.type == "VERKAUF":
            avg = c0 / q0 if abs(q0) > 1e-12 else 0.0
            take = min(x.quantity, q0) if q0 > 0 else x.quantity
            realized += x.quantity * x.price - x.fees - avg * take
            qty[x.instrument_id] = q0 - x.quantity
            cost[x.instrument_id] = 0.0 if abs(q0 - x.quantity) < 1e-9 else c0 - avg * take
            sold += x.quantity * x.price - x.fees
        elif x.type == "DIVIDENDE":
            income += x.quantity * x.price - x.fees
        elif x.type == "GEBUEHR":
            income -= x.quantity * x.price + x.fees
    pos, total, repl, held_cost = [], 0.0, 0.0, 0.0
    for iid, q in sorted(qty.items()):
        if abs(q) < 1e-12:
            continue
        inst = instruments[iid]
        held_cost += cost.get(iid, 0.0)
        p, method = price_at(inst, t, txs, manual, series.get(iid, []), spot_series, settings, quotes)
        gross = q * p if p is not None else 0.0
        metal = inst.valuation == "METALL" and bool(spot_series.get(inst.metal))
        v = gross if metal else gross - sale_fee(gross, settings)
        total += v
        if replacement:
            if metal:
                repl += sum(l.qty * s_ for l, _, s_, _ in
                            metal_lot_values(inst, t, txs, manual, quotes, spot_series[inst.metal], settings))
            else:
                repl += gross
        pos.append(PositionValue(iid, q, p, v, method))
    return HistoryPoint(t, total, bought - sold, income, pos, bought, sold, held_cost, realized,
                        repl if replacement else None)


def portfolio_history(instruments: dict[str, Instrument], txs: list[Transaction],
                      manual: list[ManualPrice], series: dict[str, list[tuple[date, float]]],
                      spot_series: dict[str, list[tuple[date, float]]], settings: Settings,
                      today: date, quotes=(), start: date | None = None,
                      points_per_year: int | None = None) -> list[HistoryPoint]:
    txs = sorted(txs, key=lambda x: x.date)
    if not txs:
        return []
    first = txs[0].date if start is None or start < txs[0].date else start
    dates = measurement_dates(first, today, points_per_year or settings.points_per_year)
    return [value_at(t, instruments, txs, manual, series, spot_series, settings, quotes) for t in dates]


RANGE_MIN_POINTS = {"1T": 365, "1W": 365, "1M": 365, "1J": 52, "5J": 12, "10J": 1, "MAX": 1}


def chart_points_per_year(rng: str, configured: int) -> int:
    """Kurze Zeiträume brauchen dichtere Messpunkte; lange folgen der Einstellung."""
    return max(configured, RANGE_MIN_POINTS.get(rng, 1))


@dataclass
class PositionResult:
    quantity: float
    buy_net: float                 # Invest ohne Gebühren
    buy_fees: float
    sale_gross: float              # Verkaufserlös vor Gebühren
    sale_fees: float
    income: float
    price: float | None
    method: str
    value: float                   # Wert heute (Edelmetall zur gewählten Basis, Standard Ankauf)

    @property
    def buy_gross(self):           # Invest mit Gebühren
        return self.buy_net + self.buy_fees

    @property
    def sale_net(self):            # Verkaufserlös nach Gebühren
        return self.sale_gross - self.sale_fees

    @property
    def gain(self):                # Gewinn/Verlust, wenn heute alles verkauft würde
        return self.value + self.sale_net + self.income - self.buy_gross

    @property
    def gain_pct(self):
        return self.gain / self.buy_gross if self.buy_gross > 0 else None


def position_result(inst, t, txs, manual, series, spot_series, settings, quotes=()) -> PositionResult:
    q = bn = bf = sg = sf = inc = 0.0
    for x in txs:
        if x.instrument_id != inst.id or x.date > t:
            continue
        if x.type == "KAUF":
            q += x.quantity; bn += x.quantity * x.price; bf += x.fees
        elif x.type == "VERKAUF":
            q -= x.quantity; sg += x.quantity * x.price; sf += x.fees
        elif x.type == "DIVIDENDE":
            inc += x.quantity * x.price - x.fees
        elif x.type == "GEBUEHR":
            inc -= x.quantity * x.price + x.fees
    p, m = price_at(inst, t, sorted(txs, key=lambda x: x.date), manual, series, spot_series, settings, quotes)
    v = q * p if (p is not None and abs(q) > 1e-12) else 0.0
    return PositionResult(q, bn, bf, sg, sf, inc, p, m, v)


POUND_G = 453.59237   # ab 0.6.1: Kupfer (HG=F) in USD je Pfund


def metal_unit_g(metal: str) -> float:
    return POUND_G if metal == "KUPFER" else TROY_OUNCE_G


def metal_factor_range(metal: str):
    return {"SILBER": (0.8, 2.0), "KUPFER": (0.5, 8.0)}.get(metal, (0.8, 1.5))


def spot_eur_per_gram(usd_per_oz: list[tuple[date, float]], usd_per_eur: list[tuple[date, float]],
                      unit_g: float = TROY_OUNCE_G):
    """USD je Feinunze (Kupfer: je Pfund) -> EUR je Gramm mit EZB-Kurs (1 EUR = x USD)."""
    out = []
    for d, usd in usd_per_oz:
        fx = last_on_or_before(usd_per_eur, d)
        if fx is None:
            if not usd_per_eur:
                continue
            fx = usd_per_eur[0]
        out.append((d, usd / fx[1] / unit_g))
    return out


# ---------------------------------------------------------------- CSV

TX_HEADER = ["datum", "typ", "position_id", "name", "art", "isin", "symbol", "waehrung",
             "metall", "feingewicht_g", "bewertung", "menge", "preis", "gebuehren", "notiz", "artikel",
             "herkunft", "kategorie", "beschaffung", "als_stichtag"]
DQ_HEADER = ["datum", "metall", "artikel", "feingewicht_g", "ankauf", "verkauf", "haendler", "position_id",
             "online_eur_g"]
MP_HEADER = ["datum", "position_id", "preisart", "preis", "quelle", "feingewicht_g", "artikel", "online_eur_g"]


DEFAULT_ASSET_CLASSES = ["Aktien", "ETF/Fonds", "Edelmetalle", "Rohstoffe", "Krypto", "Sonstiges"]


def asset_class_from_kind(kind: str, valuation: str = "", metal: str = "") -> str:
    if valuation == "METALL" or kind == "EDELMETALL":
        return "Edelmetalle"
    if kind == "ETC":
        return "Edelmetalle" if metal else "Rohstoffe"
    return {"AKTIE": "Aktien", "ETF": "ETF/Fonds", "FONDS": "ETF/Fonds", "ROHSTOFF": "Rohstoffe",
            "KRYPTO": "Krypto"}.get(kind, "Sonstiges")


def asset_class_of(i) -> str:
    return i.asset_class.strip() or asset_class_from_kind(i.kind, i.valuation, i.metal)


def detect_csv_kind(text: str) -> str:
    """Erkennt das HeimTicker-CSV-Format an der Kopfzeile (Spiegel von detectCsvKind)."""
    first = next((l for l in text.lstrip("\ufeff").splitlines() if l.strip()), "")
    cols = {c.strip().replace('"', "").lower() for c in first.split(";")}
    if {"preisart", "preis"} <= cols:
        return "STICHTAG"
    if "metall" in cols and ({"ankauf", "verkauf"} & cols):
        return "HAENDLER"
    if {"typ", "menge"} <= cols:
        return "BUCHUNGEN"
    if {"bewertungsart", "wert"} <= cols:
        return "VERLAUF"
    if {"liste", "symbol"} <= cols:
        return "LISTEN"
    return "UNBEKANNT"
HIST_HEADER = ["datum", "position_id", "name", "menge", "preis", "wert", "bewertungsart",
               "investiert", "ertraege", "gewinn", "kaeufe", "verkaeufe"]


def fmt_num(x) -> str:
    if x is None or x == "":
        return ""
    s = repr(float(x))
    if s.endswith(".0"):
        s = s[:-2]
    if "e" in s or "E" in s:
        s = f"{float(x):.10f}".rstrip("0").rstrip(".")
    return s.replace(".", ",")


def parse_num(s: str) -> float:
    s = (s or "").strip().replace(" ", "")
    if not s:
        return 0.0
    if "," in s:
        s = s.replace(".", "").replace(",", ".")
    return float(s)


# ab 0.7.1: Sicherheitshelfer, Spiegel von lib/core/security.dart
_NEG_NUMBER = re.compile(r"^-\d[\d.,]*$")


def csv_safe_cell(v: str) -> str:
    """Schutz vor Formel-Einschleusung beim Öffnen in Excel/LibreOffice."""
    if not v:
        return v
    c = v[0]
    if c in "=+@\t\r":
        return "'" + v
    if c == "-" and not _NEG_NUMBER.match(v):
        return "'" + v
    return v


def csv_unprotect(v: str) -> str:
    return v[1:] if len(v) > 1 and v[0] == "'" and v[1] in "=+-@\t\r" else v


def char_from_code(digits: str, radix: int = 10) -> str:
    try:
        n = int(digits, radix) if len(digits) <= 8 else None
    except ValueError:
        n = None
    if n is None or n <= 0 or n > 0x10FFFF or 0xD800 <= n <= 0xDFFF:
        return "\ufffd"
    return chr(n)


def safe_symbol(s: str) -> str:
    return re.sub(r"[^A-Za-z0-9.^=_\-:&]", "", s.strip())[:40]


def json_for_script(j: str) -> str:
    return j.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")


def redact_secrets(s: str) -> str:
    return re.sub(r"((?:token|apikey|api_key)=)[^&\s]+", r"\1***", s, flags=re.I)


def safe_web_uri(url: str):
    from urllib.parse import urlparse
    try:
        u = urlparse(url.strip())
    except ValueError:
        return None
    return u if u.scheme in ("http", "https") and u.hostname else None


def _write(header, rows) -> str:
    buf = io.StringIO()
    w = csv.writer(buf, delimiter=";", lineterminator="\r\n")
    w.writerow([csv_safe_cell(str(h)) for h in header])
    for r in rows:
        w.writerow([csv_safe_cell(str(x)) for x in r])
    return "\ufeff" + buf.getvalue()


def _read(text: str):
    text = text.lstrip("﻿")
    first = text.splitlines()[0] if text else ""
    delim = ";" if first.count(";") >= first.count(",") else ","
    rows = list(csv.DictReader(io.StringIO(text), delimiter=delim))
    return [{(k or "").strip().lower(): csv_unprotect((v or "").strip()) for k, v in r.items()} for r in rows]


def export_transactions(instruments, txs) -> str:
    rows = []
    for t in sorted(txs, key=lambda x: x.date):
        i = instruments[t.instrument_id]
        g = t.fine_grams if t.fine_grams > 0 else i.fine_grams
        rows.append([t.date.isoformat(), t.type, i.id, i.name, i.kind, i.isin, i.symbol, i.currency,
                     i.metal, fmt_num(g) if g else "", i.valuation,
                     fmt_num(t.quantity), fmt_num(t.price), fmt_num(t.fees), t.note, t.article,
                     t.source, i.asset_class, i.procurement, "" if t.as_quote else "nein"])
    return _write(TX_HEADER, rows)


def import_transactions(text: str, instruments: dict):
    txs = []
    for r in _read(text):
        iid = r.get("position_id") or r.get("isin") or r.get("symbol") or r.get("name")
        if iid not in instruments:
            instruments[iid] = Instrument(
                id=iid, name=r.get("name") or iid, kind=r.get("art") or "AKTIE",
                isin=r.get("isin", ""), symbol=r.get("symbol", ""), currency=r.get("waehrung") or "EUR",
                metal=r.get("metall", ""), fine_grams=parse_num(r.get("feingewicht_g", "")),
                valuation=r.get("bewertung") or ("METALL" if r.get("metall") else "KURS"),
                asset_class=r.get("kategorie", ""), procurement=r.get("beschaffung", "").upper())
        g = parse_num(r.get("feingewicht_g", ""))
        txs.append(Transaction(date.fromisoformat(r["datum"]), r["typ"].upper(), iid,
                               parse_num(r.get("menge")), parse_num(r.get("preis")),
                               parse_num(r.get("gebuehren")), r.get("notiz", ""),
                               r.get("artikel", ""), g if instruments[iid].metal else 0.0,
                               r.get("herkunft") or r.get("verkaeufer", ""),
                               r.get("als_stichtag", "").lower() not in ("nein", "0", "false")))
    return txs


def export_manual_prices(prices) -> str:
    return _write(MP_HEADER, [[p.date.isoformat(), p.instrument_id, p.kind, fmt_num(p.price), p.source,
                               fmt_num(p.fine_grams) if p.fine_grams else "", p.article,
                               fmt_num(p.online_eur_per_gram) if p.online_eur_per_gram else ""]
                              for p in sorted(prices, key=lambda x: x.date)])


def import_manual_prices(text: str):
    return [ManualPrice(date.fromisoformat(r["datum"]), r["position_id"], r["preisart"].upper(),
                        parse_num(r["preis"]), r.get("quelle", ""), parse_num(r.get("feingewicht_g", "")),
                        r.get("artikel", ""), parse_num(r.get("online_eur_g", ""))) for r in _read(text)]


def export_history(instruments, history) -> str:
    rows = []
    for h in history:
        for p in h.positions:
            rows.append([h.date.isoformat(), p.instrument_id, instruments[p.instrument_id].name,
                         fmt_num(p.quantity), fmt_num(None if p.price is None else round(p.price, 4)),
                         fmt_num(round(p.value, 2)), p.method, "", "", "", "", ""])
        rows.append([h.date.isoformat(), "GESAMT", "Portfolio gesamt", "", "", fmt_num(round(h.value, 2)),
                     "", fmt_num(round(h.invested, 2)), fmt_num(round(h.income, 2)),
                     fmt_num(round(h.gain, 2)), fmt_num(round(h.bought, 2)), fmt_num(round(h.sold, 2))])
    return _write(HIST_HEADER, rows)


def export_dealer_quotes(quotes) -> str:
    return _write(DQ_HEADER, [[q.date.isoformat(), q.metal, q.article, fmt_num(q.fine_grams),
                               fmt_num(q.buy) if q.buy else "", fmt_num(q.sell) if q.sell else "",
                               q.dealer, q.instrument_id,
                               fmt_num(q.online_eur_per_gram) if q.online_eur_per_gram else ""] for q in sorted(quotes, key=lambda x: x.date)])


def import_dealer_quotes(text: str):
    out = []
    for r in _read(text):
        buy = parse_num(r.get("ankauf", "")) or None
        sell = parse_num(r.get("verkauf", "")) or None
        out.append(DealerQuote(date.fromisoformat(r["datum"]), r["metall"].upper(), r.get("artikel", ""),
                               parse_num(r.get("feingewicht_g")), buy, sell, r.get("haendler", ""),
                               r.get("position_id", ""), parse_num(r.get("online_eur_g", ""))))
    return out


# ====================================================================== ab 0.3.0
# Nachrichten (reine Funktionen) – Spiegel von lib/core/news.dart

import html as _html
import math as _math
import re as _re
from datetime import datetime, timedelta as _td, timezone as _tz

_ADHOC_RE = _re.compile(r"ad[\s-]?hoc|insiderinformation|inside information|art\.? 17 mar", _re.I)
_MONTHS = {m: i + 1 for i, m in enumerate("jan feb mar apr may jun jul aug sep oct nov dec".split())}
_ZONES = {"EST": -5, "EDT": -4, "CST": -6, "CDT": -5, "PST": -8, "PDT": -7, "CET": 1, "CEST": 2}


def news_key(title: str) -> str:
    t = _re.sub(r"[^a-z0-9äöüß]+", "", title.lower())
    return t[:80]


def is_adhoc(title: str, source: str = "") -> bool:
    return bool(_ADHOC_RE.search(title) or _ADHOC_RE.search(source))


def _decode(s: str) -> str:
    t = s.strip()
    m = _re.match(r"^<!\[CDATA\[([\s\S]*?)\]\]>$", t)
    if m:
        t = m.group(1)
    t = _re.sub(r"<[^>]+>", " ", t)
    t = _html.unescape(t)
    return _re.sub(r"\s+", " ", t).strip()


def _tag(block: str, name: str):
    m = _re.search(rf"<{name}(?:\s[^>]*)?>([\s\S]*?)</{name}>", block, _re.I)
    return None if m is None else _decode(m.group(1))


def parse_feed_date(s):
    if not s or not s.strip():
        return None
    try:
        d = datetime.fromisoformat(s.strip().replace("Z", "+00:00"))
        return d.astimezone(_tz.utc).replace(tzinfo=None) if d.tzinfo else d
    except ValueError:
        pass
    m = _re.search(r"(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Z]{1,4})?", s)
    if not m:
        return None
    mon = _MONTHS.get(m.group(2).lower())
    if not mon:
        return None
    d = datetime(int(m.group(3)), mon, int(m.group(1)), int(m.group(4)), int(m.group(5)), int(m.group(6) or 0))
    z = m.group(7)
    if z and z[0] in "+-":
        sign = -1 if z[0] == "-" else 1
        d -= _td(minutes=sign * (int(z[1:3]) * 60 + int(z[3:5])))
    elif z in _ZONES:
        d -= _td(hours=_ZONES[z])
    return d


def parse_feed(xml: str):
    """RSS 2.0 und Atom -> Liste von dicts (title, link, source, summary, published)."""
    out = []
    for m in _re.finditer(r"<(item|entry)(?:\s[^>]*)?>([\s\S]*?)</\1>", xml, _re.I):
        b = m.group(2)
        title = _tag(b, "title") or ""
        link = _tag(b, "link") or ""
        if not link:
            h = _re.search(r"""<link[^>]*href=["']([^"']+)["']""", b, _re.I)
            if h:
                link = h.group(1).replace("&amp;", "&")
        if not title or not link:
            continue
        out.append({
            "title": title, "link": link, "source": _tag(b, "source") or "",
            "summary": _tag(b, "description") or _tag(b, "summary") or "",
            "published": parse_feed_date(_tag(b, "pubDate") or _tag(b, "published") or _tag(b, "updated")),
        })
    return out


def strip_source_suffix(title: str, source: str) -> str:
    suffix = f" - {source}"
    return title[: -len(suffix)].strip() if source and title.endswith(suffix) else title


_TV_EX = {"DE": "XETR", "F": "FWB", "AS": "EURONEXT", "PA": "EURONEXT", "L": "LSE", "MI": "MIL", "SW": "SIX", "VI": "VIE"}
_TV_SPECIAL = {"GC=F": "COMEX:GC1!", "SI=F": "COMEX:SI1!", "^GDAXI": "XETR:DAX", "^GSPC": "SP:SPX"}


def tradingview_symbol(yahoo: str) -> str:
    y = yahoo.strip().upper()
    if y in _TV_SPECIAL:
        return _TV_SPECIAL[y]
    if "." in y:
        base, suf = y.rsplit(".", 1)
        if suf in _TV_EX:
            return f"{_TV_EX[suf]}:{base.replace('-', '.')}"
    if y.endswith("-USD"):
        return "COINBASE:" + y.replace("-", "")
    return y.replace("-", ".")


# Analysen – Spiegel von lib/core/analysis.dart

def sma(v, n):
    out, s = [None] * len(v), 0.0
    for i, x in enumerate(v):
        s += x
        if i >= n:
            s -= v[i - n]
        if i >= n - 1:
            out[i] = s / n
    return out


def ema(v, n):
    out = [None] * len(v)
    if len(v) < n:
        return out
    k = 2 / (n + 1)
    e = sum(v[:n]) / n
    out[n - 1] = e
    for i in range(n, len(v)):
        e = v[i] * k + e * (1 - k)
        out[i] = e
    return out


def rsi(v, n=14):
    out = [None] * len(v)
    if len(v) <= n:
        return out
    g = sum(max(v[i] - v[i - 1], 0) for i in range(1, n + 1)) / n
    l = sum(max(v[i - 1] - v[i], 0) for i in range(1, n + 1)) / n
    val = lambda g, l: 100.0 if l == 0 else 100 - 100 / (1 + g / l)
    out[n] = val(g, l)
    for i in range(n + 1, len(v)):
        d = v[i] - v[i - 1]
        g = (g * (n - 1) + max(d, 0)) / n
        l = (l * (n - 1) + max(-d, 0)) / n
        out[i] = val(g, l)
    return out


def macd(v, fast=12, slow=26, sig=9):
    f, s = ema(v, fast), ema(v, slow)
    m = [a - b if a is not None and b is not None else None for a, b in zip(f, s)]
    signal = [None] * len(v)
    start = next((i for i, x in enumerate(m) if x is not None), None)
    if start is not None:
        for i, e in enumerate(ema(m[start:], sig)):
            signal[start + i] = e
    hist = [a - b if a is not None and b is not None else None for a, b in zip(m, signal)]
    return m, signal, hist


def bollinger(v, n=20, k=2.0):
    mid = sma(v, n)
    up, lo = [None] * len(v), [None] * len(v)
    for i in range(n - 1, len(v)):
        sd = _math.sqrt(sum((x - mid[i]) ** 2 for x in v[i - n + 1:i + 1]) / n)
        up[i], lo[i] = mid[i] + k * sd, mid[i] - k * sd
    return mid, up, lo


def technical_signal(c):
    if len(c) < 60:
        return "ZU_WENIG_DATEN", 0, []
    last, reasons = c[-1], []
    s50, s200 = sma(c, 50), sma(c, 200)
    if s200[-1] is not None:
        reasons.append(("200", 1 if last > s200[-1] else -1))
        reasons.append(("50/200", 1 if s50[-1] > s200[-1] else -1))
    else:
        reasons.append(("50", 1 if last > s50[-1] else -1))
    r = rsi(c)[-1]
    if r is not None:
        reasons.append(("RSI", 1 if r < 30 else (-1 if r > 70 else 0)))
    m, s, _ = macd(c)
    if m[-1] is not None and s[-1] is not None:
        reasons.append(("MACD", 1 if m[-1] > s[-1] else -1))
    _, up, lo = bollinger(c)
    if up[-1] is not None:
        reasons.append(("BB", 1 if last < lo[-1] else (-1 if last > up[-1] else 0)))
    score = sum(p for _, p in reasons)
    return ("KAUFEN" if score >= 2 else "VERKAUFEN" if score <= -2 else "NEUTRAL"), score, reasons


def simple_returns(v):
    return [v[i] / v[i - 1] - 1 for i in range(1, len(v)) if v[i - 1] != 0]


def volatility(v, periods_per_year=252):
    r = simple_returns(v)
    if len(r) < 2:
        return None
    m = sum(r) / len(r)
    return _math.sqrt(sum((x - m) ** 2 for x in r) / (len(r) - 1)) * _math.sqrt(periods_per_year)


def max_drawdown(v):
    peak, best = v[0], 0.0
    for x in v:
        peak = max(peak, x)
        best = min(best, x / peak - 1 if peak else 0)
    return best


def correlation(a, b):
    n = min(len(a), len(b))
    if n < 3:
        return None
    ma, mb = sum(a[:n]) / n, sum(b[:n]) / n
    cov = sum((a[i] - ma) * (b[i] - mb) for i in range(n))
    va = sum((a[i] - ma) ** 2 for i in range(n))
    vb = sum((b[i] - mb) ** 2 for i in range(n))
    return None if va == 0 or vb == 0 else cov / _math.sqrt(va * vb)


def beta(asset, bench):
    n = min(len(asset), len(bench))
    if n < 3:
        return None
    ma, mb = sum(asset[:n]) / n, sum(bench[:n]) / n
    cov = sum((asset[i] - ma) * (bench[i] - mb) for i in range(n))
    vb = sum((bench[i] - mb) ** 2 for i in range(n))
    return None if vb == 0 else cov / vb


def twr_index(history):
    """history: Liste von dicts mit value, bought, sold, income (zeitlich sortiert)."""
    out, idx, prev = [], 100.0, None
    for p in history:
        if prev is None or prev["value"] <= 0:
            if p["value"] > 0:
                out.append(idx)
                prev = p
            continue
        r = (p["value"] + (p["sold"] - prev["sold"]) + (p["income"] - prev["income"]) - (p["bought"] - prev["bought"])) / prev["value"]
        if r > 0:
            idx *= r
        out.append(idx)
        prev = p
    return out


def seasonality(points):
    """points: [(date, value)] -> 12 Ø-Monatsrenditen (None ohne Daten)."""
    ends = {}
    for d, v in points:
        ends[d.year * 12 + d.month - 1] = v
    sums, counts = [0.0] * 12, [0] * 12
    for k, v in ends.items():
        p = ends.get(k - 1)
        if p:
            sums[k % 12] += v / p - 1
            counts[k % 12] += 1
    return [s / c if c else None for s, c in zip(sums, counts)]


# Vergleichsgruppen (ab 0.4.0) – Spiegel von equalWeightIndex / commonStart

def _last_on_or_before(points, d):
    best = None
    for pd, v in points:
        if pd <= d:
            best = v
        else:
            break
    return best


def common_start(series, start):
    for s in series:
        if not s:
            return None
        start = max(start, s[0][0])
    return start


def compare_start(series, start):
    """Ab 0.9.0: gewählter Zeitraum; nur wenn keine Reihe so weit reicht, die früheste verfügbare."""
    firsts = [s[0][0] for s in series if s]
    if not firsts:
        return None
    return max(start, min(firsts))


def covers_from(s, start):
    """Reihe deckt den Zeitraum ab start ab (Toleranz 7 Tage)."""
    from datetime import timedelta
    return bool(s) and s[0][0] <= start + timedelta(days=7)


def equal_weight_index(series, start, dates):
    """series: Listen von (datum, wert); Ergebnis: [(datum, index)] mit Start 100, Kaufen und Halten."""
    bases = [_last_on_or_before(s, start) or (s[0][1] if s else None) for s in series]
    if not series or any(not b for b in bases):
        return []
    out = []
    for d in dates:
        if d < start:
            continue
        vals = [_last_on_or_before(s, d) for s in series]
        if any(v is None for v in vals):
            continue
        out.append((d, sum(v / b * 100 for v, b in zip(vals, bases)) / len(series)))
    return out


# Listen-CSV (ab 0.4.1) – Spiegel von parseKind / parseListsCsv

LISTS_HEADER = ["liste", "name", "symbol", "art", "isin", "notiz"]


def parse_kind(raw: str, symbol: str) -> str:
    k = raw.strip().upper()
    known = {"AKTIE", "ETF", "ETC", "FONDS", "ROHSTOFF", "KRYPTO", "EDELMETALL", "SONSTIGES"}
    if k in known:
        return k
    if k == "KRYPTOWÄHRUNG":
        return "KRYPTO"
    s = symbol.upper()
    if s.endswith("=F"):
        return "ROHSTOFF"
    if _re.search(r"-(EUR|USD)$", s):
        return "KRYPTO"
    return "AKTIE"


def parse_lists_csv(text: str):
    import csv, io
    text = text.lstrip("﻿")
    rows = list(csv.DictReader(io.StringIO(text), delimiter=";"))
    out = []
    for r in rows:
        r = {(k or "").strip().lower(): (v or "") for k, v in r.items()}
        if not r.get("liste", "").strip():
            continue
        sym = r.get("symbol", "").strip().upper()
        out.append({"liste": r["liste"].strip(), "name": r.get("name", "").strip(), "symbol": sym,
                    "art": parse_kind(r.get("art", ""), sym), "isin": r.get("isin", "").strip().upper(),
                    "notiz": r.get("notiz", "").strip()})
    return out


# ---------------------------------------------------------------- Listen (ab 0.5.1)

def period_change(points, period: str, now: date):
    """Spiegel von periodChange: 1T zum Vorkurs, sonst zum letzten Kurs am/vor dem Start."""
    if len(points) < 2:
        return None
    last = points[-1][1]
    if period == "1T":
        base = points[-2][1]
    else:
        if period == "1W":
            start = now - timedelta(days=7)
        elif period == "1M":
            y, m = (now.year - 1, 12) if now.month == 1 else (now.year, now.month - 1)
            start = date(y, m, 1) + timedelta(days=now.day - 1)  # wie DateTime.utc mit Überlauf
        else:
            start = date(now.year - 1, now.month, 1) + timedelta(days=now.day - 1)
        if points[0][0] > start:
            return None
        base = _last_on_or_before(points, start)
    if base is None or base == 0:
        return None
    return last / base - 1


# ---------------------------------------------------------------- Berichte (ab 0.5.1)

def avg_cost_ledger(txs, until: date):
    """Spiegel von avgCostLedger: Bestand, Einstand nach Durchschnittskosten inkl. Gebühren, Verkäufe."""
    hold = {}
    sales = []
    for x in sorted(txs, key=lambda t: t.date):
        if x.date > until:
            break
        h = hold.setdefault(x.instrument_id, {"qty": 0.0, "cost": 0.0, "income": 0.0, "since": None})
        if x.type == "KAUF":
            if abs(h["qty"]) < 1e-12:
                h["since"] = x.date
            h["qty"] += x.quantity
            h["cost"] += x.quantity * x.price + x.fees
        elif x.type == "VERKAUF":
            avg = h["cost"] / h["qty"] if abs(h["qty"]) > 1e-12 else 0.0
            q = min(x.quantity, h["qty"]) if h["qty"] > 0 else x.quantity
            cost = avg * q
            sales.append({"date": x.date, "id": x.instrument_id, "qty": x.quantity, "cost": cost,
                          "proceeds": x.quantity * x.price - x.fees, "since": h["since"] or x.date})
            h["qty"] -= x.quantity
            h["cost"] -= cost
            if abs(h["qty"]) < 1e-9:
                h["qty"] = 0.0
                h["cost"] = 0.0
        elif x.type == "DIVIDENDE":
            h["income"] += x.quantity * x.price - x.fees
        elif x.type == "GEBUEHR":
            h["income"] -= x.quantity * x.price + x.fees
    return hold, sales


def trade_marks(inst_id, fine_grams, txs):
    """Spiegel von tradeMarks (ab 0.7.3): Käufe und Verkäufe mit Preis > 0; Verkauf mit Ergebnis nach Ø-Kosten."""
    own = sorted([t for t in txs if t.instrument_id == inst_id], key=lambda t: t.date)
    _, sales = avg_cost_ledger(own, date(9999, 12, 31))
    out, k = [], 0
    for t in own:
        if t.type not in ("KAUF", "VERKAUF"):
            continue
        sale = None
        if t.type == "VERKAUF" and k < len(sales):
            sale = sales[k]
            k += 1
        if t.price <= 0:
            continue
        gain = None if sale is None else (sale["proceeds"] - sale["cost"]) >= 0
        out.append({"date": t.date, "buy": t.type == "KAUF", "price": t.price,
                    "grams": t.fine_grams or fine_grams, "gain": gain})
    return out


# ---------------------------------------------------------------- Portfolio-Werte (ab 0.9.0)


def sale_fee(gross: float, settings) -> float:
    """Z2: Verkaufsgebühr für Börsenwerte (fester Betrag + Prozent), höchstens der Kurswert."""
    if gross <= 0:
        return 0.0
    return min(gross, settings.sale_fee_fixed + gross * settings.sale_fee_pct)


def portfolio_worth(instruments, txs, manual, series, spot_series, settings, t: date, quotes=()):
    """Spiegel von portfolioWorth (F1/F2/Z3): je Position Investiert (Einstand der gehaltenen Stücke nach
    Durchschnittskosten inkl. Kaufgebühren), Verkaufswert (Metall: Händler kauft; Börsenwerte: Kurs − Gebühr),
    Wiederbeschaffungswert (Metall: Händler verkauft; Börsenwerte: Kurs) und realisierter Gewinn."""
    txs_s = sorted([x for x in txs if x.instrument_id in instruments], key=lambda x: x.date)
    hold, sales = avg_cost_ledger(txs_s, t)
    realized: dict[str, float] = {}
    for x in sales:
        realized[x["id"]] = realized.get(x["id"], 0.0) + x["proceeds"] - x["cost"]
    rows = []
    for iid in sorted(set(hold) | set(realized)):
        inst = instruments[iid]
        h = hold.get(iid, {"qty": 0.0, "cost": 0.0, "income": 0.0})
        q = h["qty"]
        sale = repl = fee = 0.0
        method = ""
        if q > 1e-12:
            spot = spot_series.get(inst.metal)
            if inst.valuation == "METALL" and spot:
                lv = metal_lot_values(inst, t, txs_s, manual, quotes, spot, settings)
                sale = sum(l.qty * b for l, b, _, _ in lv)
                repl = sum(l.qty * s_ for l, _, s_, _ in lv)
                method = lv[0][3] if lv else "FEHLT"
            else:
                p, method = price_at(inst, t, txs_s, manual, series.get(iid, []), spot_series, settings, quotes)
                gross = q * p if p is not None else 0.0
                fee = sale_fee(gross, settings)
                sale, repl = gross - fee, gross
        elif abs(realized.get(iid, 0.0)) < 1e-9 and abs(h["income"]) < 1e-9:
            continue
        rows.append({"id": iid, "qty": q, "invested": h["cost"] if q > 1e-12 else 0.0, "sale": sale,
                     "replacement": repl, "fee": fee, "realized": realized.get(iid, 0.0),
                     "income": h["income"], "method": method})
    return rows


def realized_by_year(txs, until: date):
    """Z3: realisierte Gewinne je Jahr (Durchschnittskosten, nach Gebühren)."""
    _, sales = avg_cost_ledger(txs, until)
    out: dict[int, float] = {}
    for x in sales:
        out[x["date"].year] = out.get(x["date"].year, 0.0) + x["proceeds"] - x["cost"]
    return out


def modified_dietz(start_value, end_value, flows, start: date, end: date):
    """Spiegel von modifiedDietz; flows: (Datum, Betrag), Käufe positiv, Erlöse/Erträge negativ."""
    t = (end - start).days
    if t <= 0:
        return None
    net = sum(a for _, a in flows)
    weighted = sum(a * (end - max(d, start)).days / t for d, a in flows)
    denom = start_value + weighted
    if abs(denom) < 1e-9:
        return None
    return (end_value - start_value - net) / denom


def annualize(r, days):
    if r is None or days <= 0 or r <= -1:
        return None
    return (1 + r) ** (365.25 / days) - 1


def luminance(hex_color: str) -> float:
    """WCAG-Leuchtdichte (Spiegel von style.dart)."""
    v = int(hex_color.lstrip("#"), 16)

    def ch(c):
        s = c / 255
        return s / 12.92 if s <= 0.03928 else ((s + 0.055) / 1.055) ** 2.4

    return 0.2126 * ch((v >> 16) & 255) + 0.7152 * ch((v >> 8) & 255) + 0.0722 * ch(v & 255)


def contrast_ratio(a: str, b: str) -> float:
    la, lb = luminance(a), luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def auto_text(bg: str) -> str:
    return "#FFFFFF" if contrast_ratio("#FFFFFF", bg) >= contrast_ratio("#111111", bg) else "#111111"


# ---------------------------------------------------------------- Geschäftszahlen SEC (ab 0.5.1)

FACT_CONCEPTS = {
    "revenue": ["Revenues", "RevenueFromContractWithCustomerExcludingAssessedTax", "SalesRevenueNet",
                "RevenueFromContractWithCustomerIncludingAssessedTax"],
    "opIncome": ["OperatingIncomeLoss"],
    "netIncome": ["NetIncomeLoss", "ProfitLoss"],
    "eps": ["EarningsPerShareDiluted", "EarningsPerShareBasic"],
    "assets": ["Assets"],
    "equity": ["StockholdersEquity", "StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest"],
    "cash": ["CashAndCashEquivalentsAtCarryingValue"],
}
INSTANT_CONCEPTS = {"assets", "equity", "cash"}


def parse_company_facts(data: dict, max_years: int = 6):
    """Spiegel von parseCompanyFacts: Jahr → Kennzahlen (nur ganze Geschäftsjahre aus 10-K/20-F)."""
    gaap = data.get("facts", {}).get("us-gaap", {})
    by_year = {}
    for key, concepts in FACT_CONCEPTS.items():
        for concept in concepts:
            cdef = gaap.get(concept)
            if not cdef:
                continue
            units = cdef.get("units", {})
            unit = next((k for k in units if k in ("USD", "USD/shares") or k.startswith("USD") or len(k) == 3), "")
            if not unit:
                continue
            found, filed = {}, {}
            for f in units[unit]:
                if not (f.get("form", "").startswith("10-K") or f.get("form", "").startswith("20-F")):
                    continue
                end = date.fromisoformat(f["end"])
                if key not in INSTANT_CONCEPTS:
                    if "start" not in f:
                        continue
                    days = (end - date.fromisoformat(f["start"])).days
                    if days < 340 or days > 390:
                        continue
                y = end.year
                fd = f.get("filed", "")
                if y in found and filed.get(y, "") >= fd:
                    continue
                found[y] = float(f["val"])
                filed[y] = fd
            for y, v in found.items():
                by_year.setdefault(y, {}).setdefault(key, v)
    years = sorted(y for y, v in by_year.items() if "revenue" in v or "netIncome" in v)
    return {y: by_year[y] for y in years[-max_years:]}


# ====================================================================== ab 0.6.0
# Händlerseiten auslesen – Spiegel von lib/core/dealer_import.dart

import json as _json

TROY_OUNCE = 31.1034768


@dataclass
class DealerOffer:
    name: str
    metal: str
    grams: float
    sell: float | None
    buy: float | None
    source: str
    estimated: str = ""            # ab 0.6.2: BUY/SELL = aus dem Aufschlag geschätzt


DEFAULT_IMPORT_MARKUP = {"GOLD": 0.16, "SILBER": 0.27, "PLATIN": 0.16, "PALLADIUM": 0.16, "KUPFER": 0.27}


def complete_offers(xs, markup=DEFAULT_IMPORT_MARKUP, buy_page=False):
    """Spiegel von completeOffers: fehlende Seite aus Aufschlag Verkauf über Ankauf."""
    out = []
    for x in xs:
        sell, buy = x.sell, x.buy
        if buy_page and buy is None:
            buy, sell = sell, None
        if sell is not None and buy is not None and buy > sell:
            sell, buy = buy, sell
        m = markup.get(x.metal, 0.16)
        if sell is not None and buy is None:
            out.append(DealerOffer(x.name, x.metal, x.grams, sell, sell / (1 + m), x.source, "BUY"))
        elif buy is not None and sell is None:
            out.append(DealerOffer(x.name, x.metal, x.grams, buy * (1 + m), buy, x.source, "SELL"))
        else:
            out.append(DealerOffer(x.name, x.metal, x.grams, sell, buy, x.source))
    return out


def detect_metal(name: str) -> str:
    n = name.lower()
    if "palladium" in n: return "PALLADIUM"
    if "kupfer" in n or "copper" in n: return "KUPFER"
    if "platin" in n: return "PLATIN"
    if "silber" in n or "silver" in n: return "SILBER"
    if "gold" in n: return "GOLD"
    return ""


def _frac(s):
    s = s.strip()
    if "/" in s:
        a, b = (x.strip() for x in s.split("/"))
        try:
            return float(a) / float(b) if float(b) else None
        except ValueError:
            return None
    try:
        return float(s.replace(",", "."))
    except ValueError:
        return None


_NUM = r"(\d+\s*/\s*\d+|\d+(?:[.,]\d+)?)"


def grams_from_name(name: str):
    n = name.lower().replace(" ", " ")
    mult = 1.0
    m0 = _re.search(r"(\d+)\s*[x×]\s*(?=\d)", n)
    if m0:
        mult = float(m0.group(1))

    def mul(v, f):
        return None if v is None or v <= 0 else v * f
    m = _re.search(_NUM + r"\s*(?:kg|kilo(?:gramm)?)\b", n)
    if m: return mul(_frac(m.group(1)), 1000 * mult)
    m = _re.search(_NUM + r"\s*(?:oz|unzen?|ounces?|feinunzen?)\b", n)
    if m: return mul(_frac(m.group(1)), TROY_OUNCE * mult)
    m = _re.search(_NUM + r"\s*(?:g|gr|gramm)\b", n)
    if m: return mul(_frac(m.group(1)), mult)
    return None


def parse_price(s: str):
    m = _re.search(r"(\d{1,3}(?:[.\s ]\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)", s)
    if not m:
        return None
    t = _re.sub(r"[\s ]", "", m.group(1))
    if "," in t:
        t = t.replace(".", "").replace(",", ".")
    elif _re.fullmatch(r"\d{1,3}(\.\d{3})+", t):
        t = t.replace(".", "")
    try:
        return float(t)
    except ValueError:
        return None


def _plausible(metal, g, price):
    pg = price / g
    if metal == "GOLD": return 20 < pg < 1000
    if metal == "SILBER": return 0.1 < pg < 40
    if metal == "KUPFER": return 0.003 < pg < 2
    return 5 < pg < 500


def _dq_decode(s):
    return _html.unescape(s)


def _offer(name, sell, buy, source):
    name = _re.sub(r"\s+", " ", _dq_decode(name)).strip()
    metal, g = detect_metal(name), grams_from_name(name)
    if not metal or g is None:
        return None
    if sell is not None and not _plausible(metal, g, sell): sell = None
    if buy is not None and not _plausible(metal, g, buy): buy = None
    if sell is None and buy is None:
        return None
    return DealerOffer(name, metal, g, sell, buy, source)


def order_prices(sell_hints, buy_hints):
    """ab 0.8.1: höherer Preis = Händler verkauft, niedrigerer = Händler kauft (Staffel < 1,5 %: nach Hinweis)."""
    all_ = [p for p in list(sell_hints) + list(buy_hints) if p > 0]
    if not all_:
        return None, None
    hi, lo = max(all_), min(all_)
    if 1.015 <= hi / lo <= 1.8:
        return hi, lo
    s = sell_hints[0] if sell_hints else None
    b = buy_hints[0] if buy_hints else None
    if s is not None and b is not None and b > s:
        s, b = b, s
    return s, b


def offer_key(o):
    return f"{o.metal}|{o.grams:.3f}|" + _re.sub(r"[^a-z0-9äöüß]", "", o.name.lower())


def merge_offers(xs):
    groups = {}
    for x in xs:
        groups.setdefault(offer_key(x), []).append(x)
    out = []
    for g in groups.values():
        if len(g) == 1:
            out.append(g[0])
            continue
        s, b = order_prices([x.sell for x in g if x.sell is not None and x.estimated != "SELL"],
                            [x.buy for x in g if x.buy is not None and x.estimated != "BUY"])
        sources = []
        for x in g:
            if x.source not in sources:
                sources.append(x.source)
        out.append(DealerOffer(g[0].name, g[0].metal, g[0].grams, s, b, "+".join(sources)))
    return out


def _offer_price(o):
    if isinstance(o, list):
        for x in o:
            p = _offer_price(x)
            if p is not None: return p
        return None
    if isinstance(o, dict):
        for k in ("price", "lowPrice"):
            v = o.get(k)
            if isinstance(v, (int, float)): return float(v)
            if isinstance(v, str):
                try:
                    return float(v.replace(",", "."))
                except ValueError:
                    return parse_price(v)
        if o.get("priceSpecification") is not None:
            return _offer_price(o["priceSpecification"])
    return None


def _from_jsonld(html):
    out = []
    for m in _re.finditer(r"<script[^>]*application/ld\+json[^>]*>([\s\S]*?)</script>", html, _re.I):
        try:
            data = _json.loads(m.group(1).strip())
        except ValueError:
            continue

        def walk(o):
            if isinstance(o, list):
                for x in o: walk(x)
            elif isinstance(o, dict):
                t = o.get("@type")
                if (t == "Product" or (isinstance(t, list) and "Product" in t)) and isinstance(o.get("name"), str):
                    x = _offer(o["name"], _offer_price(o.get("offers")), None, "JSONLD")
                    if x: out.append(x)
                for k in ("@graph", "itemListElement", "item", "mainEntity"):
                    if o.get(k) is not None: walk(o[k])
        walk(data)
    return out


def _from_microdata(html):
    out = []
    for block in _re.split(r'itemtype="https?://schema\.org/Product"', html, flags=_re.I)[1:]:
        b = block[:6000]
        nm = _re.search(r'itemprop="name"[^>]*content="([^"]+)"', b) or _re.search(r'itemprop="name"[^>]*>([^<]+)<', b)
        pr = _re.search(r'itemprop="price"[^>]*content="([^"]+)"', b) or _re.search(r'itemprop="price"[^>]*>([^<]+)<', b)
        if nm and pr:
            x = _offer(nm.group(1), parse_price(pr.group(1)), None, "MICRODATA")
            if x: out.append(x)
    return out


def html_lines(html):
    s = _re.sub(r"<(script|style|noscript)[\s\S]*?</\1>", " ", html, flags=_re.I)
    s = _re.sub(r"<(br|/p|/div|/li|/tr|/td|/th|/h\d|/a|/span|/section|/article)[^>]*>", "\n", s, flags=_re.I)
    s = _re.sub(r"<[^>]+>", " ", s)
    s = _dq_decode(s)
    return [t for t in (_re.sub(r"\s+", " ", l).strip() for l in s.split("\n")) if t]


_PRICE_RE = _re.compile(r"(\d{1,3}(?:[.\s ]\d{3})*(?:,\d{2})|\d+,\d{2})\s*(?:€|eur)", _re.I)
_BUY_RE = _re.compile(r"ankauf|wir kaufen|rückkauf|sie verkaufen|an uns verkaufen|verkaufen sie")


def _from_text(html):
    lines = html_lines(html)
    out = []

    def is_name(l):
        return 5 <= len(l) <= 140 and detect_metal(l) and grams_from_name(l) is not None and not _PRICE_RE.search(l)
    for i, line in enumerate(lines):
        if not is_name(line):
            continue
        sells, buys = [], []
        for k in range(i + 1, min(len(lines), i + 13)):
            l = lines[k]
            if is_name(l):
                break
            m = _PRICE_RE.search(l)
            if not m:
                continue
            prev = lines[k - 1].lower() if k > i + 1 else ""
            buy_ctx = bool(_BUY_RE.search(l.lower()) or _BUY_RE.search(prev))
            p = parse_price(m.group(1))
            if p is None:
                continue
            (buys if buy_ctx else sells).append(p)
            if len(sells) + len(buys) >= 6:
                break
        sell, buy = order_prices(sells, buys)
        x = _offer(line, sell, buy, "TEXT")
        if x: out.append(x)
    return out


def _dedupe(r):
    seen, out = set(), []
    for x in r:
        key = (x.name.lower(), x.sell, x.buy)
        if key not in seen:
            seen.add(key)
            out.append(x)
    return out


def parse_dealer_page(html: str):
    structured = _from_jsonld(html) or _from_microdata(html)
    text = _from_text(html)
    if not structured:
        return _dedupe(text)
    by_key = {offer_key(t): t for t in text}
    extra = [by_key[offer_key(s)] for s in structured if offer_key(s) in by_key]
    return merge_offers(_dedupe(structured + extra))


# ---------------------------------------------------------------- Rastergrößen (ab 0.8.0), Spiegel von models.dart
ALL_CELLS = ["2x1", "2x2", "2x3", "2x4", "3x1", "3x2", "3x3", "3x4", "4x1", "4x2", "4x3", "4x4"]
TILE_MIN_CELLS = {"PORTFOLIO": "2x1", "PORTFOLIO_CHART": "3x3", "POSITIONEN": "2x2", "EINZELWERT": "2x1",
                  "KURSCHART": "3x3", "FAVORITEN": "2x2", "NACHRICHTEN": "3x2", "ANALYSE": "3x3",
                  "VERGLEICH": "3x3", "LISTE": "2x2", "PORTFOLIO_BENCH": "3x3", "KURS_BENCH": "3x3",
                  "AMPEL": "2x2", "FUNDAMENTAL": "2x2", "ONLINE": "3x3", "EDELMETALL": "2x2", "BERICHTE": "2x2",
                  "WISSEN": "2x2", "FIRMA": "3x3", "SPEZIAL": "3x3"}


def parse_cells(c: str):
    p = c.lower().split("x")
    try:
        w = int(p[0].strip())
    except ValueError:
        w = 2
    try:
        h = int(p[1].strip()) if len(p) > 1 else 2
    except ValueError:
        h = 2
    return min(max(w, 2), 4), min(max(h, 1), 4)


def cells_fit(t: str, c: str) -> bool:
    w, h = parse_cells(c)
    mw, mh = parse_cells(TILE_MIN_CELLS.get(t, "2x1"))
    return w >= mw and h >= mh


def fit_cells(t: str, c: str) -> str:
    w, h = parse_cells(c)
    mw, mh = parse_cells(TILE_MIN_CELLS.get(t, "2x1"))
    return f"{max(w, mw)}x{max(h, mh)}"


def size_for_cells(c: str) -> str:
    w, h = parse_cells(c)
    if h == 1:
        return "S"
    return "L" if w * h >= 9 else "M"


def tile_font_factor(font_size: str, c: str) -> float:
    if font_size in ("S", "M", "L"):
        return {"S": 0.88, "M": 1.0, "L": 1.15}[font_size]
    w, h = parse_cells(c)
    if h == 1:
        return 0.92
    if w * h >= 12:
        return 1.12
    if w * h >= 8:
        return 1.05
    return 1.0


def pack_tiles(sizes, cols: int):
    occ = []

    def free(x, y, w, h):
        for r in range(y, y + h):
            while len(occ) <= r:
                occ.append([False] * cols)
            for c in range(x, x + w):
                if occ[r][c]:
                    return False
        return True

    out = []
    for w0, h in sizes:
        w = min(w0, cols)
        y = 0
        while True:
            hit = next((x for x in range(0, cols - w + 1) if free(x, y, w, h)), None)
            if hit is not None:
                for r in range(y, y + h):
                    for c in range(hit, hit + w):
                        occ[r][c] = True
                out.append((hit, y, w, h))
                break
            y += 1
    return out


def extend_series(primary, secondary):
    """Spiegel von extendSeries (ab 0.8.1): neuere Punkte der Ersatzquelle anhängen, auf primary skaliert."""
    if not secondary:
        return primary
    if not primary:
        return secondary
    last = primary[-1][0]
    after = [p for p in secondary if p[0] > last]
    if not after:
        return primary
    before = [p for p in secondary if p[0] <= last]
    k = primary[-1][1] / before[-1][1] if before and before[-1][1] > 0 else 1.0
    return primary + [(d, v * k) for d, v in after]


# ---------------------------------------------------------------- Verschlüsselte Sicherung (ab 0.9.0)
# Gegenstück zu lib/core/backup_crypto.dart; damit lässt sich eine Sicherung auch ohne App entschlüsseln:
#   python3 -c "import hometicker_core as h, getpass, sys; print(h.decrypt_backup(open(sys.argv[1]).read(), getpass.getpass()))" datei.json
BACKUP_CRYPT_FORMAT = "heimticker-sicherung-verschluesselt-1"


def _backup_key(password: str, salt: bytes, iterations: int) -> bytes:
    import hashlib
    return hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, iterations, 32)


def encrypt_backup(plain: str, password: str, iterations: int = 600000, salt: bytes | None = None,
                   nonce: bytes | None = None) -> str:
    import base64, json, os
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    salt = salt or os.urandom(16)
    nonce = nonce or os.urandom(12)
    data = AESGCM(_backup_key(password, salt, iterations)).encrypt(nonce, plain.encode("utf-8"),
                                                                   BACKUP_CRYPT_FORMAT.encode())
    return json.dumps({"format": BACKUP_CRYPT_FORMAT, "kdf": "PBKDF2-HMAC-SHA256", "iterations": iterations,
                       "salt": base64.b64encode(salt).decode(), "cipher": "AES-256-GCM",
                       "nonce": base64.b64encode(nonce).decode(), "data": base64.b64encode(data).decode()}, indent=1)


def decrypt_backup(text: str, password: str) -> str:
    import base64, json
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    j = json.loads(text)
    if j.get("format") != BACKUP_CRYPT_FORMAT:
        raise ValueError("Keine verschlüsselte HeimTicker-Sicherung")
    key = _backup_key(password, base64.b64decode(j["salt"]), int(j["iterations"]))
    return AESGCM(key).decrypt(base64.b64decode(j["nonce"]), base64.b64decode(j["data"]),
                               BACKUP_CRYPT_FORMAT.encode()).decode("utf-8")
