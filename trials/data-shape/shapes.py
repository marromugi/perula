"""変わった構造を、カードの形に実際に入れて、聞きたいことに答えさせる。前の案と、足した案の 2 回。"""
import collections, datetime as dt, sys
KINDS = {'ノート', 'もの', '予定', 'やること', '記録', '場所'}
TYPES = {'文字', '数', '金額', '日付', '日時', '期間', '場所', '人', '選択', 'オンオフ', '写真', 'リンク'}
class Cannot(Exception): pass
class Book:
    def __init__(s, new): s.new, s.c, s.n = new, {}, 0
    def need(s, what):
        if not s.new: raise Cannot(what)
    def add(s, kind, name, home=None, order=None, **f):
        if kind not in KINDS: s.need(f'種類「{kind}」')
        if order is not None: s.need('並び順')
        if home is not None:
            assert s.c[home]['kind'] == 'ノート'
            if s.c[home]['home'] is not None and s.c[home]['kind'] == kind == 'ノート': s.need('3 段目のノート')
        s.n += 1; s.c[s.n] = dict(kind=kind, name=name, home=home, order=order, f={}, mine={}, shown=set(), only=None)
        for k, v in f.items(): s.set(s.n, k, v)
        return s.n
    def set(s, i, k, v, by=None):
        t, x = v
        if t not in TYPES: s.need(f'型「{t}」')
        if t == '数' and isinstance(x, tuple): s.need('数の単位')
        if t == '日付' and len(x) < 10: s.need('あいまいな日付')
        if t == '日時' and '[' in x: s.need('日時の時差')
        if by: s.need('人ごとの値'); s.c[i]['mine'][k, by] = v
        else: s.c[i]['f'][k] = v
    def get(s, i, k): return s.c[i]['f'].get(k, (None, None))[1]
    def inside(s, n, deep=True):
        r = []
        for i, c in s.c.items():
            h = c['home']
            while h is not None and h != n and deep: h = s.c[h]['home']
            if h == n or n in c['shown']: r.append(i)
        return sorted(r, key=lambda i: (s.c[i]['order'] is None, s.c[i]['order'] or 0, i))
    def names(s, ids): return [s.c[i]['name'] for i in ids]
    def seen(s, i, who):
        while i is not None:
            c = s.c[i]
            if c['only'] and who != c['only']: return False
            i = c['home']
        return True
    def sum(s, ids, k):
        t = collections.Counter()
        for i in ids:
            v = s.get(i, k)
            if v: t[v[1]] += v[0]
        return dict(t)
T = lambda x: ('文字', x); N = lambda x, u=None: ('数', (x, u) if u else x); Y = lambda x, c='JPY': ('金額', (x, c)); D = lambda x: ('日付', x); M = lambda x: ('日時', x); C = lambda x: ('選択', x); R = lambda i: ('カード', i); P = lambda x: ('人', x)

def seating(b):
    w = b.add('ノート', '結婚式'); t = [b.add('もの', x, w) for x in ('松', '竹')]; g = [b.add('もの', x, w, 卓=R(t[i])) for x, i in (('伯父', 0), ('友人', 1), ('伯母', 0))]
    return b.names(i for i in g if b.get(i, '卓') == t[0]) == ['伯父', '伯母']
def family(b):
    k = b.add('ノート', '家系'); a = b.add('もの', '祖母', k); m = b.add('もの', '母', k, 母=R(a)); c = b.add('もの', '私', k, 母=R(m)); return b.c[b.get(b.get(c, '母'), '母')]['name'] == '祖母'
def league(b):
    l = b.add('ノート', '草野球'); x, y = (b.add('もの', q, l) for q in 'XY'); [b.add('記録', '', l, 先=R(p), 後=R(q), 先点=N(i), 後点=N(j)) for p, q, i, j in ((x, y, 3, 1), (y, x, 2, 5))]
    w = collections.Counter(b.get(i, '先') if b.get(i, '先点') > b.get(i, '後点') else b.get(i, '後') for i in b.inside(l) if b.c[i]['kind'] == '記録'); return w[x] == 2
def moving(b):
    h = b.add('ノート', '引っ越し'); r = b.add('ノート', '台所', h); x = b.add('ノート', '箱3', r); b.add('もの', '鍋', x); return '鍋' in b.names(b.inside(h))
def yearly(b):
    y = b.add('ノート', '2026年の旅'); t = b.add('ノート', '岬', y); c = b.add('ノート', '費用', t); b.add('記録', '宿', c, 額=Y(18000)); return b.sum(b.inside(y), '額') == {'JPY': 18000}
def votes(b):
    n = b.add('ノート', '忘年会'); s = b.add('もの', '寿司', n)
    for who, v in (('私', 5), ('ハル', 2)): b.set(s, '点', N(v), by=who)
    return sum(v[1] for (k, _), v in b.c[s]['mine'].items() if k == '点') == 7
def dates(b):
    n = b.add('ノート', '日程'); ds = [b.add('予定', x, n, 日=D(x)) for x in ('2026-08-01', '2026-08-02')]
    for d, who, v in ((0, '私', '○'), (0, 'ハル', '×'), (1, '私', '○'), (1, 'ハル', '○')): b.set(ds[d], '返事', C(v), by=who)
    return [b.c[d]['name'] for d in ds if all(v[1] == '○' for v in b.c[d]['mine'].values())] == ['2026-08-02']
def packing(b):
    t = b.add('ノート', '持ち物のひな形'); src = [b.add('やること', x, t) for x in ('充電器', '歯ブラシ')]; trips = [b.add('ノート', x) for x in ('春', '夏')]
    copies = [[b.add('やること', b.c[i]['name'], n, 済=('オンオフ', False), 元=R(i)) for i in src] for n in trips]; b.set(copies[0][0], '済', ('オンオフ', True)); return [b.get(c[0], '済') for c in copies] == [True, False]
def recipe(b):
    n = b.add('ノート', '料理'); egg = b.add('もの', '卵', n); a, c = (b.add('もの', x, n) for x in ('親子丼', 'プリン')); [b.add('記録', '材料', n, 料理=R(d), 物=R(egg), 量=N(q, '個')) for d, q in ((a, 2), (c, 3))]
    return sum(b.get(i, '量')[0] for i in b.inside(n) if b.get(i, '物') == egg) == 5
def medicine(b):
    n = b.add('ノート', '薬'); m = b.add('やること', '朝の薬', n, 繰り返し=('繰り返し', 'FREQ=DAILY')); [b.add('記録', '', n, もと=R(m), 日=D(f'2026-07-{d:02}')) for d in (1, 2, 4)]
    done = {b.get(i, '日') for i in b.inside(n) if b.get(i, 'もと') == m}; return [d for d in range(1, 5) if f'2026-07-{d:02}' not in done] == [3]
def itinerary(b):
    n = b.add('ノート', '旅程'); b.add('もの', '昼食', n, 2); b.add('もの', '城', n, 1); b.add('もの', '茶屋', n, 1.5); return b.names(b.inside(n)) == ['城', '茶屋', '昼食']
def flight(b):
    n = b.add('ノート', '海外'); f = b.add('予定', '便', n, 発=M('2026-08-01T10:00[+09:00]'), 着=M('2026-08-01T09:00[-04:00]')); p = lambda s: dt.datetime.fromisoformat(s.replace('[', '').replace(']', '')); return (p(b.get(f, '着')) - p(b.get(f, '発'))).total_seconds() == 12 * 3600
def vague(b):
    n = b.add('ノート', '思い出'); b.add('記録', '引っ越し', n, 日=D('1998')); b.add('記録', '入学', n, 日=D('1997-04')); b.add('記録', '式', n, 日=D('1998-10-03')); return b.names(sorted(b.inside(n), key=lambda i: b.get(i, '日'))) == ['入学', '引っ越し', '式']
def health(b):
    n = b.add('ノート', '体'); b.add('記録', '', n, 体重=N(60.5, 'kg'), 上=N(120, 'mmHg')); i = b.inside(n)[0]; return b.get(i, '体重')[1] != b.get(i, '上')[1]
def budget(b):
    n = b.add('ノート', '式の費用', 予算=Y(100), 残り=('計算', '予算-合計(額)')); [b.add('記録', '', n, 額=Y(x)) for x in (30, 20)]; return b.get(n, '予算')[0] - b.sum(b.inside(n), '額')['JPY'] == 50
def people(b):
    w = b.add('ノート', '式'); u = b.add('人', '伯父', w, 苦手=T('貝')); g = b.add('ノート', '年賀状'); b.c[u]['shown'].add(g); return b.get(b.inside(g)[0], '苦手') == '貝'
def diary(b):
    n = b.add('ノート', '日記'); [b.add('文', x, n, o) for x, o in (('朝は雨。', 1), ('夜は晴れ。', 3), ('昼に出かけた。', 2))]; return ''.join(b.names(b.inside(n))) == '朝は雨。昼に出かけた。夜は晴れ。'
def money(b):
    n = b.add('ノート', '旅費'); [b.add('記録', '', n, 額=Y(*x)) for x in ((3000, 'JPY'), (20, 'USD'), (1000, 'JPY'))]; return b.sum(b.inside(n), '額') == {'JPY': 4000, 'USD': 20}
def lending(b):
    n = b.add('ノート', '立て替え'); [b.add('記録', '', n, 誰=P(p), 額=Y(x)) for p, x in (('ハル', 1000), ('ハル', -400), ('母', 300))]; return b.sum([i for i in b.inside(n) if b.get(i, '誰') == 'ハル'], '額') == {'JPY': 600}
def growth(b):
    n = b.add('ノート', '成長'); [b.add('記録', '', n, 日=D(d), 身長=N(h)) for d, h in (('2026-01-01', 80), ('2026-07-01', 85))]; a = [b.get(i, '身長') for i in b.inside(n)]; return a[-1] - a[0] == 5
def timetable(b):
    n = b.add('ノート', '時間割'); b.add('予定', '国語', n, 曜=C('月'), 限=N(1)); b.add('予定', '理科', n, 曜=C('火'), 限=N(1)); return [b.c[i]['name'] for i in b.inside(n) if (b.get(i, '曜'), b.get(i, '限')) == ('火', 1)] == ['理科']
def stock(b):
    n = b.add('ノート', '備蓄'); [b.add('記録', '水', n, 数=N(x)) for x in (12, -3, -2)]; return sum(b.get(i, '数') for i in b.inside(n)) == 7
def surprise(b):
    n = b.add('ノート', '誕生日'); b.add('記録', '会場', n, 額=Y(5000)); s = b.add('記録', '指輪', n, 額=Y(90000)); b.c[s]['only'] = '私'; f = lambda w: b.sum([i for i in b.inside(n) if b.seen(i, w)], '額')['JPY']; return (f('私'), f('ハル')) == (95000, 5000)
def rent(b):
    n = b.add('ノート', '部屋探し'); r = b.add('もの', '角部屋', n); [b.add('記録', '家賃', n, 額=Y(x), 日=D(d)) for x, d in ((90000, '2026-05-01'), (85000, '2026-07-01'))]; return max(b.inside(n), key=lambda i: b.get(i, '日') or '') and b.get(max(b.inside(n), key=lambda i: b.get(i, '日') or ''), '額')[0] == 85000
def memo_grows(b):
    m = b.add('もの', '家を直したい'); b.need('種類の変更'); b.c[m]['kind'] = 'ノート'; b.add('やること', '見積もり', m); return b.names(b.inside(m)) == ['見積もり']
def view(b):
    n = b.add('ノート', '本', 見え方=('見え方', {'絞る': ('状態', '未読'), '並べる': '題'})); [b.add('もの', x, n, 状態=C(s)) for x, s in (('い', '未読'), ('ろ', '読了'), ('あ', '未読'))]; v = b.get(n, '見え方'); return sorted(b.names(i for i in b.inside(n) if b.get(i, v['絞る'][0]) == v['絞る'][1])) == ['あ', 'い']
ALL = dict(席次=seating, 家系図=family, 草野球の勝敗=league, 引っ越しの箱=moving, 年ごとの旅=yearly, 店の投票=votes, 日程調整=dates, 使い回す持ち物表=packing, レシピの材料=recipe, 毎朝の薬=medicine, 旅程の順番=itinerary, 時差のある便=flight, 昔の思い出=vague, 体の記録=health, 予算の残り=budget, 人の苦手なもの=people, 長い日記=diary, 複数の通貨=money, 立て替え=lending, 子どもの成長=growth, 時間割=timetable, 備蓄の残り=stock, サプライズ=surprise, 家賃の移り変わり=rent, メモが計画に育つ=memo_grows, 未読の本だけ見る=view)
fit = 0
for name, f in ALL.items():
    try: ok, why = f(Book(False)), ''
    except Cannot as e: ok, why = False, str(e)
    after = f(Book(True)); assert after, name
    fit += ok; print('○' if ok else '×', name, why)
print(len(ALL), '場面のうち、前の案', fit, '足した案', len(ALL))
