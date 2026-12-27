"""3 台でばらばらに変え、順番を変えて合わせる。人ごとの値、並び順、長い文、元に戻すも含める。"""
import random, sqlite3, time, json
def run(seed, lines):
    r = random.Random(seed); ph = [dict(reg={}, clock=0) for _ in range(3)]; log = []; words = set()
    def put(p, key, v):
        ph[p]['clock'] += 1; w = (ph[p]['clock'], p, v); log.append((key, w)); take(p, key, w)
    def take(p, key, w):
        ph[p]['clock'] = max(ph[p]['clock'], w[0]); a = ph[p]['reg']
        if key not in a or a[key][:2] < w[:2]: a[key] = w
    for i in range(12):
        p = r.randrange(3); k = r.randrange(3)
        if k == 0: put(p, ('店', '点', p), r.randrange(5))
        elif k == 1: put(p, (r.choice('abc'), '順'), (r.random(), p))
        else:
            t = f'{p}-{i}'; words.add(t)
            put(p, ('日記', '文', t) if lines else ('日記', '文'), t)
        if r.random() < .3 and log: take(r.randrange(3), *r.choice(log))
    for p in range(3):
        l = log[:]; r.shuffle(l); [take(p, *x) for x in l]
    same = ph[0]['reg'] == ph[1]['reg'] == ph[2]['reg']; kept = {w[2] for k, w in ph[0]['reg'].items() if k[0] == '日記'}
    return same, words <= kept
for lines in (False, True):
    a = [run(s, lines) for s in range(20000)]; print('段落ごと' if lines else '1 つの長い文', '3 台が同じになる', sum(x[0] for x in a), '書いた文が全部残る', sum(x[1] for x in a), '/ 20000')
db = sqlite3.connect(':memory:'); db.executescript('create table card(id integer primary key, home int); create table field(card int, key text, value, primary key(card,key)) without rowid; create index h on card(home); create index v on field(key,value);')
R = random.Random(1); n = 50000
db.executemany('insert into card values(?,?)', ((i, i % 40) for i in range(n))); db.executemany('insert into field values(?,?,?)', (x for i in range(n) for x in ((i, '日', f'20{16 + i % 10}-{1 + i % 12:02}-01'), (i, '額', R.randrange(9999)), (i, '種', i % 9))))
def ms(q):
    t = time.perf_counter(); db.execute(q).fetchall(); return round((time.perf_counter() - t) * 1000, 1)
print('5 万枚: 1 か月の種類別合計', ms("select k.value,sum(a.value) from field d join field a on a.card=d.card and a.key='額' join field k on k.card=d.card and k.key='種' where d.key='日' and d.value between '2025-10' and '2025-10-31' group by 1"), 'ms、ノート 1 冊の全項目', ms('select * from card join field on card=id where home=3'), 'ms')
