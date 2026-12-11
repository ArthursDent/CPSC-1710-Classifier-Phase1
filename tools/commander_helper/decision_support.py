"""Factual decision support shared by all commander models. No simulation mutations."""
import copy
import math

ASSIGNMENTS = {'scout_area', 'attack_objective', 'defend_position', 'withdraw', 'hold', 'flank',
               'suppress', 'build_work', 'build_structure', 'build_pipeline', 'breach', 'board',
               'paradrop', 'return_to_base', 'land'}


def feedback(results, actions):
    """Keep execution results indexed and machine-readable; alternatives are current offers, not repairs."""
    rows = []
    for index, (order, execution) in enumerate(results):
        reason = execution.get('reason', '')
        field = None
        if 'site' in reason.lower(): field = 'site'
        elif reason.startswith('Unit ') or 'Select only' in reason: field = 'units'
        elif 'queue' in reason.lower(): field = 'product'
        entries = [a for a in actions.get('orders', []) if a['type'] == order.get('type')]
        row = dict(index=index, order=order, status=execution['status'], reason=reason)
        if execution['status'] == 'rejected':
            row.update(field=field, current_offers=entries)
        rows.append(row)
    return rows


def validate_batch(orders, observation, actions, initial_issues=()):
    """Sequential reservation of known costs/slots. The game remains authoritative for live rules."""
    economy = observation.get('own', {}).get('economy', {})
    gold = economy.get('gold')
    population = economy.get('population', {}).get('available')
    stock = dict(economy.get('stockpiles', {}))
    local = copy.deepcopy(economy.get('production_limits', []))
    slots = {}
    for entry in actions.get('orders', []):
        if entry['type'] == 'build_unit': slots.update(entry.get('queue_slots', {}))
    assigned, works, issues, checks = {}, {}, [], []
    miners_bought = economy.get('mining',{}).get('miners_bought',0)
    for index, order in enumerate(orders):
        kind = order.get('type')
        entries = [a for a in actions.get('orders', []) if a['type'] == kind]
        errors = [issue for issue in initial_issues if issue['index'] == index]
        def fail(field, code, reason, legal=None):
            issue = dict(index=index, field=field, code=code, reason=reason)
            if legal is not None: issue['legal_values'] = legal
            errors.append(issue)
        cost, materials, crew, producer, store_index = {}, {}, 0, None, None
        units = order.get('units', [])
        if not entries:
            fail('type', 'unavailable', 'Order type is not currently offered', sorted({a['type'] for a in actions.get('orders', [])}))
        elif not isinstance(units, list) or any(not isinstance(u, str) for u in units) or len(set(units)) != len(units):
            fail('units', 'invalid_units', 'Use distinct unit IDs')
        else:
            eligible = {u for a in entries for u in a.get('units', [])}
            if eligible and (not units or not set(units) <= eligible):
                fail('units', 'unavailable_units', 'Select currently offered units', sorted(eligible))
            if kind in ASSIGNMENTS:
                for unit in units:
                    if unit in assigned:
                        fail('units', 'conflicting_assignment', 'Unit already assigned by order %d' % assigned[unit])
            if kind == 'build_unit':
                products = [p for a in entries for p in a['products']]
                product = next((p for p in products if p['product'] == order.get('product')), None)
                if product is None:
                    fail('product', 'invalid_product', 'Choose an offered product', [p['product'] for p in products])
                else:
                    producer = product['building']
                    cost = product['cost']
                    prices = economy.get('mining',{}).get('miner_prices',[])
                    if product['product'] == 'miner' and prices:
                        cost = dict(cost,gold=prices[min(miners_bought,len(prices)-1)])
                    crew = product.get('personnel', 0)
                    materials = product.get('materials', {})
                    if producer in slots and slots[producer] < 1:
                        fail('product', 'queue_full', 'Earlier orders used the shared %s queue slots' % producer)
                    stores = [(i, p) for i, p in enumerate(local) if p['kind'] == producer and p.get('operational', True)]
                    if stores:
                        usable = [(i, p) for i, p in stores if p['slots'] > 0 and
                                  all((p.get('materials', {}) if p.get('local',False) else stock).get(k, 0) >= v for k, v in materials.items())]
                        if not usable: fail('product', 'producer_resources', 'No observed producer has both a slot and the required materials')
                        else: store_index = usable[0][0]
            elif kind == 'build_work':
                sites = [s for a in entries for s in a['sites']]
                site = next((s for s in sites if s['site'] == order.get('site')), None)
                if site is None:
                    fail('site', 'invalid_site', 'Copy the site ID exactly; do not add a prefix', [s['site'] for s in sites])
                elif order.get('work') not in site['works']:
                    fail('work', 'invalid_work', 'Choose an offered work type', site['works'])
                else:
                    previous = works.get(site['site'])
                    if previous is not None and previous != order['work']:
                        fail('work', 'conflicting_work', 'A different work was assigned to this site earlier in the batch')
                    if previous is None:
                        cost = next((c for c in site['cost'] if c['work'] == order['work']), {})
            elif kind == 'build_structure':
                structures = [s for a in entries for s in a['structures']]
                structure = next((s for s in structures if s['kind'] == order.get('kind')), None)
                if structure is None: fail('kind', 'invalid_structure', 'Choose an offered structure', [s['kind'] for s in structures])
                elif not order.get('rejoin'):
                    cost = structure['cost']
                    crew = structure.get('personnel', 0)
                    sites = structure.get('sites', [])
                    if order.get('site') and order['site'] not in [s['id'] if isinstance(s, dict) else s for s in sites]:
                        fail('site', 'invalid_site', 'Choose an offered construction site', sites)
            elif kind == 'equip_unit':
                offered = [o for a in entries for o in a['offers'] if o['unit'] in units]
                item = next((i for o in offered for i in o['items'] if i['item'] == order.get('item')), None)
                if len(units) != 1 or item is None: fail('item', 'invalid_equipment', 'Choose one offered squad and its equipment')
                else: cost = {'gold': item['price']}
            elif kind in ('upgrade_uav_factory', 'upgrade_vehicle_factory', 'subsidize_birthrate', 'resupply'):
                selected = next((a for a in entries if not order.get('factory') or a.get('factory') == order['factory']), None)
                if selected is None: fail('factory', 'invalid_factory', 'Choose an offered factory')
                else: cost = selected.get('cost', {})
            elif kind == 'select_research':
                projects = [p['id'] for a in entries for p in a['projects']]
                if order.get('project') not in projects: fail('project', 'invalid_project', 'Choose an offered project', projects)
            elif kind == 'trade':
                deals = [d for a in entries for d in a['actions'] if d['action'] == order.get('action') and d['supplier'] == order.get('supplier')
                         and (not d.get('product') or d['product'] == order.get('product'))]
                if not deals: fail('action', 'invalid_deal', 'Choose an offered supplier/action/product combination')
                else:
                    cost = dict(deals[0].get('cost', {}))
                    if 'gold_per_unit' in cost:
                        quantity = order.get('quantity', 0)
                        minimum, multiple = deals[0].get('minimum_order', 1), deals[0].get('order_multiple', 1)
                        if isinstance(quantity, bool) or not isinstance(quantity, (int, float)) or not math.isfinite(quantity) or quantity < minimum or quantity != int(quantity) or quantity % multiple:
                            fail('quantity', 'invalid_quantity', 'Quantity must meet minimum %s and multiple %s' % (minimum, multiple))
                        else: cost['gold'] = cost.pop('gold_per_unit') * quantity
            else:
                cost = entries[0].get('cost', {})
            targets = {t for a in entries for t in a.get('targets', [])}
            if targets and kind not in ('build_structure','build_pipeline') and order.get('target') is None:
                fail('target','missing_target','Choose an offered target',sorted(targets))
            if any('targets' in a for a in entries) and kind not in ('build_structure', 'build_pipeline', 'hold', 'lay_guns', 'recover_guns') and order.get('target') is not None:
                target = order['target']
                coordinate = isinstance(target, str) and target.startswith('point:')
                if coordinate:
                    spec = actions.get('position_targets', {})
                    try:
                        xy = [float(v) for v in target[6:].split(',')]
                        x, y, w, h = spec['bounds']
                        valid = len(xy) == 2 and all(math.isfinite(v) for v in xy) and x <= xy[0] < x+w and y <= xy[1] < y+h
                    except (ValueError, KeyError, TypeError): valid = False
                    if kind not in spec.get('types', []) or not valid: fail('target', 'invalid_position', 'Coordinate target is unsupported or outside map bounds')
                elif target not in targets: fail('target', 'invalid_target', 'Choose an offered target', sorted(targets))
            if gold is not None and cost.get('gold', 0) > gold: fail('gold', 'insufficient_gold', 'Earlier orders leave only %s gold' % gold)
            if population is not None and crew > population: fail('population', 'insufficient_population', 'Earlier orders leave only %s recruitable workers' % population)
            required = {**materials}
            for key, value in cost.items():
                if key not in ('gold','seconds','work','gold_per_unit'): required[key] = required.get(key,0)+value
            for key, amount in required.items():
                if store_index is None and amount > stock.get(key, 0): fail(key, 'insufficient_materials', 'Earlier orders leave only %s %s' % (stock.get(key,0),key))
            if not errors:
                if gold is not None: gold -= cost.get('gold', 0)
                if population is not None: population -= crew
                if producer in slots: slots[producer] -= 1
                if kind == 'build_unit' and order['product'] == 'miner': miners_bought += 1
                if store_index is not None:
                    local[store_index]['slots'] -= 1
                    if local[store_index].get('local', False):
                        for key, amount in materials.items(): local[store_index]['materials'][key] -= amount
                    else:
                        for key, amount in materials.items(): stock[key] = stock.get(key,0)-amount
                else:
                    for key, amount in required.items(): stock[key] = stock.get(key,0)-amount
                if kind in ASSIGNMENTS:
                    for unit in units: assigned[unit] = index
                if kind == 'build_work': works[order['site']] = order['work']
        issues.extend(errors)
        checks.append(dict(index=index, valid=not errors))
    return dict(valid=not issues, checks=checks, issues=issues,
                remaining=dict(gold=gold,population=population,queue_slots=slots,stockpiles=stock),
                scope='Request-time offers and known shared budgets only; game validates pathfinding, timing, range and all live rules.')


def _point(value):
    if (isinstance(value, (list, tuple)) and len(value) == 2 and
            all(isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) for v in value)):
        return value
    return None


def position_status(unit):
    """Distances describe observed movement, never infer arrival from order acceptance or notes."""
    out = dict(stopped=not unit.get('moving', False) and unit.get('destination') is None)
    deployment = unit.get('gun_deployment')
    if unit.get('role') == 'artillery' and isinstance(deployment, (int, float)) and math.isfinite(deployment):
        out['fully_deployed'] = deployment >= 1.0
    position = _point(unit.get('position'))
    order = unit.get('order') or {}
    goal = order.get('goal', (order.get('goals') or {}).get(unit.get('id'), order.get('point')))
    for name, point in [('destination', unit.get('destination')), ('order_goal', goal)]:
        if position is not None and _point(point) is not None:
            out['distance_to_%s_map_units' % name] = round(math.dist(position, point), 2)
    return out


def position_regions(observation):
    """Occupancy/distances for explicit public scenario circles; no prose parsing or hidden scoring state."""
    out = []
    for region in observation.get('position_regions') or []:
        if not isinstance(region, dict): continue
        centre, radius = _point(region.get('centre')), region.get('radius')
        if (not isinstance(region.get('id'), str) or centre is None or isinstance(radius, bool) or
                not isinstance(radius, (int, float)) or not math.isfinite(radius) or radius < 0): continue
        units = []
        for unit in observation.get('own', {}).get('units', []):
            position = _point(unit.get('position'))
            if position is None or unit.get('hp', 0) <= 0: continue
            distance = math.dist(position, centre)
            status = position_status(unit)
            units.append(dict(id=unit['id'], unit=unit.get('product') or unit.get('kind'),
                              distance_map_units=round(distance, 2), inside=distance <= radius,
                              **{k: status[k] for k in ('stopped', 'fully_deployed') if k in status}))
        out.append(dict(id=region['id'], centre=list(centre), radius=radius, units=units))
    return out


def spatial_facts(observation):
    """Deterministic public terrain landmarks; never inspect opponent/evaluation state."""
    spatial = observation.get('spatial') or {}
    columns, rows = spatial.get('columns',0), spatial.get('rows',0)
    if not isinstance(columns,int) or not isinstance(rows,int) or not 0 < columns <= 64 or not 0 < rows <= 64: return {}
    terrain = []
    for value, count in spatial.get('terrain', []):
        if not isinstance(count,int) or count < 1 or len(terrain)+count > columns*rows: return {}
        terrain.extend([value]*count)
    if len(terrain) != columns*rows: return {}
    if any(not isinstance(v,int) or not 0 <= v < len(spatial.get('terrain_types',[])) for v in terrain): return {}
    x,y,w,h = spatial['bounds']
    names = spatial['terrain_types']
    remaining = set(range(len(terrain)))
    groups = {}
    while remaining:
        seed = min(remaining)
        remaining.remove(seed)
        component, pending = [seed], [seed]
        while pending:
            cell = pending.pop()
            for other in (cell-columns, cell+columns, cell-1 if cell%columns else -1, cell+1 if cell%columns != columns-1 else -1):
                if other in remaining and terrain[other] == terrain[seed]:
                    remaining.remove(other); component.append(other); pending.append(other)
        name = names[terrain[seed]]
        if name not in ('Woods','Hills','River','Mountain','Town'): continue
        groups.setdefault(name,[]).append(component)
    landmarks = []
    for name, components in sorted(groups.items()):
        for index, cells in enumerate(sorted(components,key=lambda c:(-len(c),min(c)))[:4]):
            cx = sum(c%columns for c in cells)/len(cells)
            cy = sum(c//columns for c in cells)/len(cells)
            cell = min(cells,key=lambda c:((c%columns-cx)**2+(c//columns-cy)**2,c))
            landmarks.append(dict(id='%s:%d'%(name.lower(),index+1),terrain=name,cells=len(cells),
                                  at=[round(x+(cell%columns+.5)*w/columns,2),round(y+(cell//columns+.5)*h/rows,2)]))
    return dict(bounds=spatial['bounds'],cell_size=[w/columns,h/rows],landmarks=landmarks,
                note='Up to four largest connected regions per terrain type; sampled cell centres, not guaranteed passable or safe. Use point:x,y, not landmark IDs, as targets.')
