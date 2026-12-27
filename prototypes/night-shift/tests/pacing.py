"""Estimate active campaign time from resource data. Run from the project root."""
from pathlib import Path
import json
from math import ceil
import re

# Room, fleet, share of first model, tool changes (first car on each tool),
# estimated seconds per car spent on handling and trips, parallel arm share.
route = [
    ('workshop', 'hatchback', 1, {1:'spanner', 3:'dual_spanners', 7:'ratchet'}, 44, 0),
    ('back_lot', 'saloon ute', .62, {1:'ratchet', 4:'dual_ratchets'}, 58, 0),
    ('wash_bay', 'estate pickup', .60, {1:'dual_ratchets', 9:'rattle_gun'}, 33, .17),
    ('undercroft', 'old_saloon old_ute', .55, {1:'rattle_gun'}, 25, 0),
    ('records', 'old_saloon old_ute', .72, {1:'rattle_gun'}, 23, 0),
    ('departures', 'line_saloon line_ute', .75, {1:'rattle_gun'}, 24, 0),
    ('assembly', 'line_saloon line_ute', .60, {1:'rattle_gun', 5:'dual_rattle_guns'}, 19, .26),
]
base = float(re.search(r'BASE_BOLT_TIME := ([\d.]+)', Path('scripts/autoload/game_state.gd').read_text())[1])

def estimate(entry, pace):
    room, fleet, share, changes, hauling, auto = entry
    models = [Path('data/cars', f+'.tres').read_text() for f in fleet.split()]
    def average(metric):
        return share * metric(models[0]) + (1-share) * metric(models[-1])
    value = average(lambda car: sum(map(int,re.findall(r'value = (\d+)',car))))
    goals = json.loads(Path('data/quotas',room+'.json').read_text())['sets']
    tasks = [t for q in goals for t in q['tasks']]
    def target(suffix):
        return max([t.get('stretch', t['target']) for t in tasks if t['stat'].endswith(suffix)], default=0)
    cars = max(target('crushed'),target('shipped'),ceil(target('earned') / value))
    work = 0
    for i in range(1,cars+1):
        if i in changes:
            tool = Path('data/tools',changes[i]+'.tres').read_text()
            speed = float(re.search(r'speed = ([\d.]+)',tool)[1])
            pair = int(re.search(r'bolts_at_once = (\d+)',tool)[1])
        def strip(car):
            parts = re.findall(r'bolts = PackedVector3Array\((.*)\)',car)
            cycles = sum(ceil(len(b.split(','))/3/pair) for b in parts)
            # Aim and move between parts, then re-aim between unchained turns.
            aim = len(parts)*2.6 + (0 if 'chains = true' in tool else (cycles-len(parts))*.39)
            return base*cycles/speed*(1.35 if room=='wash_bay' else 1) + pace*(aim+hauling+8)
        work += average(strip)
    # Overlapping arm labour. Three base-speed arms installed halfway through Wash.
    work *= 1-auto
    if target('arm_bolts'):
        work = max(work, work/2 + target('arm_bolts')*7*1.35/3)
    # 30 seconds per four minutes for clock, catalogue and navigation plus exploration.
    return cars, (work + 30*ceil(work/240) + pace*240)/60

if __name__ == '__main__':
    total = 0
    print('Room            cars   minutes    +25% manual time')
    for row in route:
        cars, minutes = estimate(row,1)
        total += minutes
        print(f'{row[0]:15} {cars:3} {minutes:8.1f} {estimate(row,1.25)[1]:14.1f}')
    print(f'Model total {total/60:.2f} hours')
