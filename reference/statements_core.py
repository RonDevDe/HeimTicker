"""Spiegel von lib/core/statements.dart (ab 0.13.0): Fluss Umsatz → Gewinn, Wasserfälle, Scores."""


def _abs(v):
    return None if v is None else abs(v)


def _div(a, b):
    return None if a is None or b is None or b == 0 else a / b


def _split(sources, targets):
    s = [x for x in sources if x[1] > 1e-9]
    t = [x for x in targets if x[1] > 1e-9]
    total = sum(x[1] for x in s)
    if total <= 0:
        return []
    return [(a[0], b[0], a[1] * b[1] / total) for a in s for b in t if a[1] * b[1] / total > total * 1e-6]


def _to_net(nodes, links, op, ni, tax, col):
    t = tax or 0
    fin = ni + t - op
    if op < 0:
        nodes.append(('ni', abs(ni), 'result' if ni >= 0 else 'loss', col))
        if tax is not None and t != 0:
            nodes.append(('tax', abs(t), 'cost' if t > 0 else 'income', col))
        if abs(fin) > 1e-9:
            nodes.append(('fin', abs(fin), 'cost' if fin < 0 else 'income', col))
        return
    sources, targets = [('op', op)], []
    if ni >= 0:
        nodes.append(('ni', ni, 'result', col)); targets.append(('ni', ni))
    else:
        nodes.append(('ni', -ni, 'loss', col - 1)); sources.append(('ni', -ni))
    if tax is not None and abs(t) > 1e-9:
        if t > 0:
            nodes.append(('tax', t, 'cost', col)); targets.append(('tax', t))
        else:
            nodes.append(('tax', -t, 'income', col - 1)); sources.append(('tax', -t))
    if abs(fin) > 1e-9:
        if fin < 0:
            nodes.append(('fin', -fin, 'cost', col)); targets.append(('fin', -fin))
        else:
            nodes.append(('fin', fin, 'income', col - 1)); sources.append(('fin', fin))
    links.extend(_split(sources, targets))


def income_flow(v):
    rev, op, ni = v.get('revenue'), v.get('opIncome'), v.get('netIncome')
    if rev is None or rev <= 0 or (op is None and ni is None):
        return None
    nodes, links = [('rev', rev, 'revenue', 0)], []
    cogs, gp = _abs(v.get('cogs')), v.get('grossProfit')
    if gp is None and cogs is not None:
        gp = rev - cogs
    if gp is not None and cogs is None:
        cogs = rev - gp
    material, personnel, da = _abs(v.get('material')), _abs(v.get('personnel')), _abs(v.get('da'))
    if gp is not None and cogs is not None and gp > 0 and cogs >= 0:
        mode = 'FUNKTION'
    elif op is not None and (material is not None or personnel is not None):
        mode = 'ART'
    else:
        mode = 'EINFACH'
    if mode == 'FUNKTION':
        nodes += [('gp', gp, 'result', 1), ('cogs', cogs, 'cost', 1)]
        links += [('rev', 'gp', gp), ('rev', 'cogs', cogs)]
        if op is None:
            return mode, nodes, links
        items = []
        if (_abs(v.get('rnd')) or 0) > 0:
            items.append(('rnd', abs(v['rnd'])))
        if (_abs(v.get('sga')) or 0) > 0:
            items.append(('sga', abs(v['sga'])))
        else:
            for k in ('sm', 'ga'):
                if (_abs(v.get(k)) or 0) > 0:
                    items.append((k, abs(v[k])))
        rest = gp - op - sum(x[1] for x in items)
        for k, x in items:
            nodes.append((k, x, 'cost', 2))
        sources, targets = [('gp', gp)], list(items)
        if rest > gp * 1e-4:
            nodes.append(('oth', rest, 'cost', 2)); targets.append(('oth', rest))
        elif rest < -gp * 1e-4:
            nodes.append(('othInc', -rest, 'income', 1)); sources.append(('othInc', -rest))
        if op >= 0:
            nodes.append(('op', op, 'result', 2)); targets.append(('op', op))
        else:
            nodes.append(('op', -op, 'loss', 1)); sources.append(('op', -op))
        links += _split(sources, targets)
        if ni is not None:
            _to_net(nodes, links, op, ni, v.get('tax'), 3)
    elif mode == 'ART':
        items = [(k, x) for k, x in (('mat', material), ('pers', personnel), ('da', da)) if x]
        rest = rev - op - sum(x[1] for x in items)
        for k, x in items:
            nodes.append((k, x, 'cost', 1))
        sources, targets = [('rev', rev)], list(items)
        if rest > rev * 1e-4:
            nodes.append(('oth', rest, 'cost', 1)); targets.append(('oth', rest))
        elif rest < -rev * 1e-4:
            nodes.append(('othInc', -rest, 'income', 0)); sources.append(('othInc', -rest))
        if op >= 0:
            nodes.append(('op', op, 'result', 1)); targets.append(('op', op))
        else:
            nodes.append(('op', -op, 'loss', 0)); sources.append(('op', -op))
        links += _split(sources, targets)
        if ni is not None:
            _to_net(nodes, links, op, ni, v.get('tax'), 2)
    else:
        if op is not None:
            costs = rev - op
            if op >= 0:
                nodes += [('op', op, 'result', 1), ('oth', costs, 'cost', 1)]
                links += _split([('rev', rev)], [('op', op), ('oth', costs)])
            else:
                nodes += [('op', -op, 'loss', 0), ('oth', costs, 'cost', 1)]
                links += _split([('rev', rev), ('op', -op)], [('oth', costs)])
            if ni is not None:
                _to_net(nodes, links, op, ni, v.get('tax'), 2)
        else:
            if ni >= 0:
                nodes += [('ni', ni, 'result', 1), ('oth', rev - ni, 'cost', 1)]
                links += _split([('rev', rev)], [('ni', ni), ('oth', rev - ni)])
            else:
                nodes += [('ni', -ni, 'loss', 0), ('oth', rev - ni, 'cost', 1)]
                links += _split([('rev', rev), ('ni', -ni)], [('oth', rev - ni)])
    return mode, nodes, links


def altman_z(v, mcap):
    ta, ca, cl, re_, ebit, rev = (v.get(k) for k in ('assets', 'curAssets', 'curLiab', 'retained', 'opIncome', 'revenue'))
    tl = v.get('liabilities') or (None if v.get('equity') is None or ta is None else ta - v['equity'])
    if None in (ta, ca, cl, re_, ebit, rev, tl, mcap) or ta <= 0 or tl <= 0:
        return None
    return 1.2 * (ca - cl) / ta + 1.4 * re_ / ta + 3.3 * ebit / ta + 0.6 * mcap / tl + 1.0 * rev / ta
