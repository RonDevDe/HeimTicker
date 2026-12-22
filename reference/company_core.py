"""Spiegel der Rechenregeln aus lib/core/company.dart (Firmenbewertung, ab 0.10.0).

Dient zum Prüfen der Regeln ohne Flutter: python3 -m pytest -q test_company.py
"""
from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta

US_GAAP = {
    "revenue": ["Revenues", "RevenueFromContractWithCustomerExcludingAssessedTax", "SalesRevenueNet",
                "RevenueFromContractWithCustomerIncludingAssessedTax"],
    "opIncome": ["OperatingIncomeLoss"],
    "netIncome": ["NetIncomeLoss", "ProfitLoss"],
    "eps": ["EarningsPerShareDiluted", "EarningsPerShareBasic"],
    "assets": ["Assets"],
    "liabilities": ["Liabilities"],
    "equity": ["StockholdersEquity", "StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest"],
    "cash": ["CashAndCashEquivalentsAtCarryingValue"],
    "debt": ["LongTermDebt", "LongTermDebtNoncurrent"],
    "ocf": ["NetCashProvidedByUsedInOperatingActivities", "NetCashProvidedByOperatingActivities"],
    "capex": ["PaymentsToAcquirePropertyPlantAndEquipment"],
    "dps": ["CommonStockDividendsPerShareDeclared", "CommonStockDividendsPerShareCashPaid"],
    "shares": ["WeightedAverageNumberOfDilutedSharesOutstanding"],
}
DEI = {"sharesOut": ["EntityCommonStockSharesOutstanding"]}
IFRS = {
    "revenue": ["ifrs-full:Revenue", "ifrs-full:RevenueFromContractsWithCustomers"],
    "opIncome": ["ifrs-full:ProfitLossFromOperatingActivities"],
    "netIncome": ["ifrs-full:ProfitLossAttributableToOwnersOfParent", "ifrs-full:ProfitLoss"],
    "eps": ["ifrs-full:DilutedEarningsLossPerShare", "ifrs-full:BasicEarningsLossPerShare"],
    "assets": ["ifrs-full:Assets"],
    "liabilities": ["ifrs-full:Liabilities"],
    "equity": ["ifrs-full:EquityAttributableToOwnersOfParent", "ifrs-full:Equity"],
    "cash": ["ifrs-full:CashAndCashEquivalents"],
    "debt": ["ifrs-full:NoncurrentBorrowings", "ifrs-full:LongtermBorrowings", "ifrs-full:Borrowings"],
    "ocf": ["ifrs-full:CashFlowsFromUsedInOperatingActivities"],
    "capex": ["ifrs-full:PurchaseOfPropertyPlantAndEquipmentClassifiedAsInvestingActivities",
              "ifrs-full:PurchaseOfPropertyPlantAndEquipment"],
    "dps": ["ifrs-full:DividendsRecognisedAsDistributionsToOwnersPerShare"],
    "shares": ["ifrs-full:AdjustedWeightedAverageShares", "ifrs-full:WeightedAverageShares"],
}
INSTANT = {"assets", "liabilities", "equity", "cash", "debt", "sharesOut"}
PER_SHARE = {"eps", "dps"}


@dataclass
class Period:
    fy: int
    q: int
    end: date
    values: dict = field(default_factory=dict)
    derived: set = field(default_factory=set)

    @property
    def index(self):
        return self.fy * 4 + (4 if self.q == 0 else self.q)

    def get(self, key):
        if key == "fcf":
            o, c = self.values.get("ocf"), self.values.get("capex")
            return None if o is None else o - (c or 0)
        return self.values.get(key)


@dataclass
class Facts:
    source: str
    id: str
    name: str
    currency: str
    fy_end_month: int
    years: list
    quarters: list
    notes: list = field(default_factory=list)

    @property
    def last_end(self):
        ends = [p.end for p in self.years + self.quarters]
        return max(ends) if ends else None


@dataclass
class RawFact:
    key: str
    start: date | None
    end: date
    value: float
    filed: str
    rank: int = 0

    @property
    def days(self):
        return 0 if self.start is None else (self.end - self.start).days


def _shift(d):
    return d - timedelta(days=10)


def fiscal_year_of(end, fy_end_month):
    s = _shift(end)
    return s.year + 1 if s.month > fy_end_month else s.year


def fiscal_quarter_of(end, fy_end_month):
    s = _shift(end)
    m = (s.month - fy_end_month - 1) % 12
    return m // 3 + 1


def _annual(f):
    return f.start is not None and 340 <= f.days <= 390


def _quarter(f):
    return f.start is not None and 80 <= f.days <= 100


def build_facts(source, id_, name, currency, raw, max_years=10):
    annuals = sorted([f for f in raw if _annual(f)], key=lambda f: f.end)
    fy_end = _shift(annuals[-1].end).month if annuals else 12
    years, quarters, pick = {}, {}, {}

    def put(into, k, fy, q, end, f):
        p = into.setdefault(k, Period(fy, q, end))
        pk = f"{'Y' if q == 0 else 'Q'}{k}|{f.key}"
        prev = pick.get(pk)
        if prev is not None:
            if prev[0] < f.rank:
                return
            if prev[0] == f.rank and prev[1] >= f.filed:
                return
        pick[pk] = (f.rank, f.filed)
        p.values[f.key] = f.value

    for f in raw:
        if f.key in INSTANT or f.start is None:
            continue
        fy = fiscal_year_of(f.end, fy_end)
        if _annual(f):
            put(years, fy, fy, 0, f.end, f)
        elif _quarter(f):
            q = fiscal_quarter_of(f.end, fy_end)
            put(quarters, fy * 4 + q, fy, q, f.end, f)
    for y in list(years.values()):
        q1, q2, q3 = (quarters.get(y.fy * 4 + i) for i in (1, 2, 3))
        if not (q1 and q2 and q3):
            continue
        q4 = quarters.setdefault(y.fy * 4 + 4, Period(y.fy, 4, y.end))
        for k, v in y.values.items():
            if k in PER_SHARE or k in INSTANT or k == "shares" or k in q4.values:
                continue
            a, b, c = q1.values.get(k), q2.values.get(k), q3.values.get(k)
            if a is None or b is None or c is None:
                continue
            q4.values[k] = v - a - b - c
            q4.derived.add(k)
        if not q4.values:
            del quarters[y.fy * 4 + 4]
    periods = list(years.values()) + list(quarters.values())
    ipick = {}
    for f in raw:
        if f.key not in INSTANT or f.start is not None:
            continue
        for p in periods:
            diff = (f.end - p.end).days
            exact = abs(diff) <= 7
            cover = f.key == "sharesOut" and 7 < diff <= 100
            if not exact and not cover:
                continue
            pk = (p.q, p.fy, f.key)
            prev = ipick.get(pk)
            dist = abs(diff)
            if prev is not None:
                if prev[0] < f.rank:
                    continue
                if prev[0] == f.rank and prev[1] < dist:
                    continue
                if prev[0] == f.rank and prev[1] == dist and prev[2] >= f.filed:
                    continue
            ipick[pk] = (f.rank, dist, f.filed)
            p.values[f.key] = f.value
    ys = sorted([p for p in years.values() if "revenue" in p.values or "netIncome" in p.values], key=lambda p: p.end)
    if max_years > 0 and len(ys) > max_years:
        ys = ys[-max_years:]
    first = ys[0].fy if ys else 0
    qs = sorted([p for p in quarters.values() if p.fy >= first and p.values], key=lambda p: p.index)
    facts = Facts(source, id_, name, currency, fy_end, ys, qs)
    adjust_splits(facts)
    return facts


def adjust_splits(f):
    for lst in (f.years, f.quarters):
        for key in ("shares", "sharesOut"):
            for i in range(len(lst) - 1, 0, -1):
                a, b = lst[i - 1].values.get(key), lst[i].values.get(key)
                if a is None or b is None or a <= 0:
                    continue
                r = b / a
                k = float(round(r))
                if r < 1.8 or abs(r - k) > 0.12 * k:
                    continue
                for p in lst[:i]:
                    for s in ("shares", "sharesOut"):
                        if p.values.get(s) is not None:
                            p.values[s] *= k
                    for s in PER_SHARE:
                        if p.values.get(s) is not None:
                            p.values[s] /= k
                    p.derived.add("split")
                f.notes.append(f"Aktiensplit {k:.0f}:1")


def sec_raw_facts(j):
    facts = j.get("facts", {})
    out = []
    for ns, concepts in (("us-gaap", US_GAAP), ("dei", DEI)):
        nsd = facts.get(ns, {})
        for key, names in concepts.items():
            for rank, c in enumerate(names):
                if c not in nsd:
                    continue
                for unit, rows in nsd[c].get("units", {}).items():
                    for r in rows:
                        s = r.get("start")
                        out.append(RawFact(key, date.fromisoformat(s) if s else None, date.fromisoformat(r["end"]),
                                           float(r["val"]), r.get("filed", ""), rank))
    return out


def _oim_day(s, is_end=False):
    d = datetime.fromisoformat(s.strip())
    day = d.date()
    if is_end and "T" in s and d.hour == 0 and d.minute == 0 and d.second == 0:
        day -= timedelta(days=1)
    return day


def parse_xbrl_json(body, filed=""):
    j = json.loads(body)
    by = {c: (k, i) for k, names in IFRS.items() for i, c in enumerate(names)}
    plain = {"concept", "entity", "period", "unit", "language"}
    out = []
    for f in j.get("facts", {}).values():
        dims = f.get("dimensions", {})
        hit = by.get(dims.get("concept"))
        if hit is None or any(k not in plain for k in dims):
            continue
        try:
            v = float(f.get("value"))
        except (TypeError, ValueError):
            continue
        per = dims.get("period", "")
        if "/" in per:
            a, b = per.split("/")
            start, end = _oim_day(a), _oim_day(b, True)
        else:
            start, end = None, _oim_day(per, True)
        out.append(RawFact(hit[0], start, end, v, filed, hit[1]))
    return out


def ttm(f, key, as_of=None):
    def usable(p):
        return as_of is None or p.end <= as_of
    qs = [p for p in f.quarters if usable(p) and p.get(key) is not None]
    if len(qs) >= 4:
        last4 = qs[-4:]
        if all(last4[i].index - last4[i - 1].index == 1 for i in range(1, 4)):
            ys = [p for p in f.years if usable(p) and p.get(key) is not None]
            if not ys or ys[-1].end <= last4[-1].end:
                return sum(p.get(key) for p in last4), last4[-1].end
    ys = [p for p in f.years if usable(p) and p.get(key) is not None]
    if not ys:
        return None
    return ys[-1].get(key), ys[-1].end


def latest(f, key, as_of=None):
    best = None
    for p in f.years + f.quarters:
        v = p.get(key)
        if v is None or (as_of is not None and p.end > as_of):
            continue
        if best is None or p.end > best[1]:
            best = (v, p.end)
    return best


def cagr(f, key, n):
    ys = [p for p in f.years if p.get(key) is not None]
    if len(ys) < n + 1:
        return None
    a, b = ys[-1 - n].get(key), ys[-1].get(key)
    if a <= 0 or b <= 0:
        return None
    return (b / a) ** (1 / n) - 1


def metrics(f, price):
    sh = latest(f, "sharesOut") or latest(f, "shares")
    shares = sh[0] if sh else None
    mcap = None if price is None or shares is None else price * shares
    eps, rev, ni, op = (ttm(f, k) for k in ("eps", "revenue", "netIncome", "opIncome"))
    ocf, capex, dps = ttm(f, "ocf"), ttm(f, "capex"), ttm(f, "dps")
    eq, assets = (latest(f, k) for k in ("equity", "assets"))
    cash, debt = latest(f, "cash"), latest(f, "debt")
    eq = eq[0] if eq else None
    fcf = None if ocf is None else ocf[0] - (capex[0] if capex else 0)
    ev = None if mcap is None else mcap + (debt[0] if debt else 0) - (cash[0] if cash else 0)

    def div(a, b):
        return None if a is None or b is None or b == 0 else a / b
    return dict(
        market_cap=mcap,
        pe=None if price is None or eps is None or eps[0] <= 0 else price / eps[0],
        ps=div(mcap, rev[0] if rev else None),
        pb=None if eq is None or eq <= 0 else div(mcap, eq),
        fcf_yield=div(fcf, mcap),
        div_yield=div(dps[0] if dps else None, price),
        payout=None if eps is None or eps[0] <= 0 else div(dps[0] if dps else None, eps[0]),
        roe=None if eq is None or eq <= 0 else div(ni[0] if ni else None, eq),
        op_margin=div(op[0] if op else None, rev[0] if rev else None),
        net_margin=div(ni[0] if ni else None, rev[0] if rev else None),
        ev_ebit=None if op is None or op[0] <= 0 else div(ev, op[0]),
        equity_ratio=div(eq, assets[0] if assets else None),
        rev_cagr3=cagr(f, "revenue", 3),
        rev_cagr5=cagr(f, "revenue", 5),
    )


def rating_growth(g):
    return "N" if g is None else ("G" if g >= 0.10 else ("Y" if g >= 0 else "R"))


def rating_valuation(pe, pe_mean5):
    if pe is None:
        return "N"
    if pe_mean5:
        r = pe / pe_mean5 - 1
        return "G" if r <= 0.20 else ("Y" if r <= 0.50 else "R")
    return "G" if pe <= 15 else ("Y" if pe <= 30 else "R")


def rating_balance(er):
    return "N" if er is None else ("G" if er >= 0.40 else ("Y" if er >= 0.20 else "R"))


def rating_dividend(dy, po):
    if dy is None or dy <= 0:
        return "N"
    return "R" if po is not None and po > 1.0 else ("G" if dy >= 0.02 else "Y")


FIB = [0.236, 0.382, 0.5, 0.618, 0.786]


def fibonacci(values):
    hi, lo, hi_i, lo_i = float("-inf"), float("inf"), -1, -1
    for i, v in enumerate(values):
        if v is None:
            continue
        if v > hi:
            hi, hi_i = v, i
        if v < lo:
            lo, lo_i = v, i
    if hi_i < 0 or hi <= lo:
        return None
    up = lo_i < hi_i
    return up, [(r, hi - (hi - lo) * r if up else lo + (hi - lo) * r) for r in FIB]


def aggregate_candles(hourly, hours=4):
    """hourly: Liste (datetime, open, high, low, close) → 4-Stunden-Blöcke je Handelstag."""
    out, by, order = [], {}, []
    for c in hourly:
        k = c[0].date()
        if k not in by:
            order.append(k)
        by.setdefault(k, []).append(c)
    for k in order:
        cs = sorted(by[k], key=lambda c: c[0])
        for i in range(0, len(cs), hours):
            g = cs[i:i + hours]
            out.append((g[0][0], g[0][1], max(c[2] for c in g), min(c[3] for c in g), g[-1][4]))
    return out


def wiki_query_name(name):
    s = name.strip()
    forms = re.compile(r"[,\s]+(inc\.?|incorporated|corp\.?|corporation|co\.?|company|ltd\.?|limited|plc|ag|se|sa|"
                       r"s\.a\.|nv|n\.v\.|gmbh|kgaa|holding|holdings|group)$", re.I)
    for _ in range(3):
        n = forms.sub("", s).strip()
        if n == s:
            break
        s = n
    return s or name


ESEF_COUNTRIES = set("AT BE BG CY CZ DE DK EE ES FI FR GR HR HU IE IT LT LU LV MT NL PL PT RO SE SI SK IS LI NO".split())


def company_source_for(isin, us_ticker):
    if us_ticker:
        return "SEC"
    i = isin.strip().upper()
    if len(i) == 12 and i[:2] in ESEF_COUNTRIES:
        return "ESEF"
    if len(i) == 12 and i.startswith("US"):
        return "SEC"
    return "MANUELL"
