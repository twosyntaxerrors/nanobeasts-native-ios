#!/usr/bin/env python3
"""Summarizes Scripts/perf_benchmark.sh results, one column per label (medians).

usage: Scripts/perf_summary.py before after         launch, screen and scroll timings
       Scripts/perf_summary.py --profile label [step ...]   main-thread profile of a `profile` run
"""
import glob, json, re, statistics, subprocess, sys
from pathlib import Path

RESULTS = Path(__file__).resolve().parents[1] / 'outputs/perf'

def events(label):
    for f in sorted(glob.glob(str(RESULTS / label / '*.log'))):
        for line in open(f):
            if '[PERF] ' in line:
                yield f, json.loads(line.split('[PERF] ', 1)[1])

def timings(labels):
    data = {}
    for label in labels:
        marks, results = {}, {}
        for _, d in events(label):
            if d['event'] == 'mark': marks.setdefault(d['name'], []).append(d['ms'])
            elif d['event'] == 'result' and 'error' not in d:
                for k in ('latencyMs', 'hitchMs', 'worstMs', 'hitchMsPerSec'):
                    if k in d: results.setdefault((d['name'], k), []).append(d[k])
        data[label] = (marks, results)
    med = lambda v: statistics.median(v) if v else None
    fmt = lambda v: '-' if v is None else f'{v:8.0f}'
    print(f"{'launch milestone (ms since process start)':44s}" + ''.join(f'{l[:12]:>14s}' for l in labels))
    for m in ['store.init', 'app.init', 'root.appear', 'first.frame', 'bootstrap.end', 'interactive']:
        print(f'{m:44s}' + ''.join(f'{fmt(med(data[l][0].get(m, []))):>14s}' for l in labels))
    keys = []
    for l in labels:
        keys += [k for k in data[l][1] if k not in keys]
    print(f"\n{'step / metric (median)':44s}" + ''.join(f'{l[:12]:>14s}' for l in labels))
    for name, metric in keys:
        if metric == 'hitchMsPerSec' and not name.startswith('scroll'): continue
        if metric == 'hitchMs' and name.startswith('scroll'): continue
        print(f'{name + " " + metric:44s}' + ''.join(f'{fmt(med(data[l][1].get((name, metric), []))):>14s}' for l in labels))
    for label in labels:
        loads = {}
        for _, d in events(label):
            if d['event'] == 'load': loads.setdefault(f"{d['name']} {d['source'].split(':')[0] if d['name'] == 'webp' else d['source']}", []).append(d['dur'])
        print(f'\ncontent loads, {label}:')
        for kind, v in sorted(loads.items()):
            v.sort()
            print(f'  {kind:16s} n={len(v):4d} median={statistics.median(v):6.0f}ms p90={v[int(len(v) * 0.9)]:6.0f}ms max={v[-1]:6.0f}ms')

def profile(label, steps):
    data = [d for _, d in events(label) if d['event'] == 'profile' and (not steps or d['name'] in steps)]
    names = set()
    for d in data:
        for e in d['app'] + d.get('appLeaf', []):
            names.add(e.split('\t', 1)[1].split('`', 1)[-1])
    names = sorted(names)
    out = subprocess.run(['xcrun', 'swift-demangle', '--simplified', '--compact'], input='\n'.join(names),
                         capture_output=True, text=True).stdout.split('\n')
    demangled = dict(zip(names, out))
    def short(entry):
        image, _, symbol = entry.partition('`')
        text = re.sub(r'\s+', ' ', demangled.get(symbol, symbol))[:150]
        return f"{image.replace('.debug.dylib', '')}: {text}"
    for d in data:
        print(f"=== {d['name']}  main thread busy {d['busy'] * 2}ms of {d['samples'] * 2}ms")
        for e in d['app'][:30]:
            count, entry = e.split('\t', 1)
            print(f'  {int(count) * 2:5d}ms  {short(entry)}')
        for e in d.get('chains', [])[:12]:
            count, chain = e.split('\t', 1)
            print(f'  {int(count) * 2:5d}ms  frameworks: {chain}')

if __name__ == '__main__':
    args = sys.argv[1:]
    if not args: sys.exit(__doc__)
    if args[0] == '--profile': profile(args[1], args[2:])
    else: timings(args)
