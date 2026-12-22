import pytest
from statements_core import income_flow, altman_z, _split

BASE = dict(revenue=100.0, cogs=42.0, rnd=14.0, sga=22.0, opIncome=20.0, tax=4.0, netIncome=15.0)


def balanced(nodes, links):
    """Jeder Knoten: Zufluss = Abfluss bzw. = eigener Wert (Quelle/Ziel)."""
    val = {n[0]: n[1] for n in nodes}
    inflow, outflow = {}, {}
    for a, b, x in links:
        outflow[a] = outflow.get(a, 0) + x
        inflow[b] = inflow.get(b, 0) + x
    for k, v in val.items():
        i, o = inflow.get(k, 0), outflow.get(k, 0)
        if i and o:
            assert i == pytest.approx(o, rel=1e-9), k
            assert i == pytest.approx(v, rel=1e-9), k
        elif i:
            assert i == pytest.approx(v, rel=1e-9), k
        elif o:
            assert o == pytest.approx(v, rel=1e-9), k
    return val


def test_mockup_example():
    mode, nodes, links = income_flow(BASE)
    assert mode == 'FUNKTION'
    val = balanced(nodes, links)
    assert val['gp'] == 58 and val['oth'] == pytest.approx(2) and val['fin'] == pytest.approx(1)
    assert ('op', 'ni', 15.0) in [(a, b, round(x, 9)) for a, b, x in links]


def test_operating_loss_and_other_income():
    v = dict(BASE, opIncome=-5.0, netIncome=-8.0, tax=1.0)
    mode, nodes, links = income_flow(v)
    val = balanced(nodes, links)
    assert val['op'] == 5 and [n for n in nodes if n[0] == 'op'][0][2] == 'loss'
    v = dict(BASE, rnd=10.0, sga=20.0, opIncome=30.0)  # 58 − 30 − 30 = −2 → sonstige Erträge
    mode, nodes, links = income_flow(v)
    val = balanced(nodes, links)
    assert val['othInc'] == pytest.approx(2)


def test_net_loss_with_positive_ebit():
    v = dict(BASE, netIncome=-3.0, tax=2.0)  # Finanzaufwand 21
    mode, nodes, links = income_flow(v)
    val = balanced(nodes, links)
    assert val['fin'] == pytest.approx(21)
    assert [n for n in nodes if n[0] == 'ni'][0][2:] == ('loss', 2)


def test_nature_and_simple():
    v = dict(revenue=100.0, material=40.0, personnel=30.0, da=5.0, opIncome=12.0, netIncome=8.0, tax=3.0)
    mode, nodes, links = income_flow(v)
    assert mode == 'ART'
    val = balanced(nodes, links)
    assert val['oth'] == pytest.approx(13)
    mode, nodes, links = income_flow(dict(revenue=50.0, opIncome=10.0, netIncome=7.0))
    assert mode == 'EINFACH'
    balanced(nodes, links)
    mode, nodes, links = income_flow(dict(revenue=50.0, netIncome=-4.0))
    balanced(nodes, links)
    assert income_flow(dict(revenue=0.0, netIncome=1.0)) is None


def test_gross_profit_only():
    mode, nodes, links = income_flow(dict(revenue=100.0, grossProfit=60.0, opIncome=10.0, netIncome=6.0))
    val = balanced(nodes, links)
    assert val['cogs'] == 40 and val['oth'] == pytest.approx(50)


def test_split_proportional():
    l = _split([('a', 6), ('b', 4)], [('x', 5), ('y', 5)])
    assert sum(x for *_, x in l) == pytest.approx(10)
    assert ('a', 'x', 3.0) in l


def test_altman():
    v = dict(assets=100.0, curAssets=40.0, curLiab=20.0, retained=30.0, opIncome=15.0, revenue=120.0, liabilities=50.0)
    z = altman_z(v, 200.0)
    assert z == pytest.approx(1.2 * .2 + 1.4 * .3 + 3.3 * .15 + 0.6 * 4 + 1.2)
    assert altman_z(dict(v, curAssets=None), 200.0) is None
