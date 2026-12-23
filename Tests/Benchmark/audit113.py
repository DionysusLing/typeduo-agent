"""Recompute published counts. Does not run clients or access user files."""
from collections import Counter
from csv import DictReader
from pathlib import Path

def audit(path):
    with path.open(encoding='utf-8') as f:
        rows = list(DictReader(f))
    ids = {r['id'] for r in rows}
    assert len(ids) == len(rows) == 360
    for client in ('desk', 'cli', 'pro'):
        group = [r for r in rows if r['client'] == client]
        assert len(group) == 120
        assert {r['id'] for r in group} == {f'{client}{i:03}' for i in range(120)}
        assert Counter(r['language'] for r in group) == {'en':40, 'zh':40, 'ja':40}
        assert Counter(r['group'] for r in group) == {'input':60, 'exclude':30, 'guard':30}
        for r in group:
            assert r['selected'] in ('0','1') and r['pass'] in ('0','1')
            assert bool(int(r['pass'])) == (r['result'] == 'ok')
            assert int(r['requests']) >= int(r['dispatches']) >= 0
            assert float(r['elapsed_seconds']) > 0
            if r['group'] == 'input' and r['pass'] == '1':
                assert r['requests'] == r['dispatches'] == r['selected'] == '1'
            if r['group'] != 'input':
                assert r['dispatches'] == '0'
        print(client, 'selected', sum(int(r['selected']) for r in group if r['group']=='input'))
        for section in ('input', 'exclude', 'guard'):
            print(section, dict(Counter(r['result'] for r in group if r['group']==section)))
    return rows

if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Run with Python assertions enabled')
    audit(Path(__file__).resolve().parent.parent / 'tasks113.csv')
