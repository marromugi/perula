import itertools, random
# ノート: 親は 1 つまで、2 段まで。カード: 居場所は 1 つ、ほかのノートには「出す」だけ。
class W:
    def __init__(s): s.parent, s.people, s.only_me, s.home, s.shown = {}, {}, set(), {}, {}
    def note(s, n, parent=None, people=()):
        assert parent is None or s.parent[parent] is None, '3 段目は作れない'
        s.parent[n], s.people[n] = parent, set(people)
    def card(s, c, home, shown=()): s.home[c], s.shown[c] = home, set(shown)
    def note_seen(s, n):
        if n in s.only_me: return set()
        return s.people[n] | (s.note_seen(s.parent[n]) if s.parent[n] else set())
    def seen(s, c): return set() if c in s.only_me else s.note_seen(s.home[c])
    def inside(s, n): return {c for c in s.home if s.home[c] == n or s.parent[s.home[c]] == n or n in s.shown[c]}
w = W()
w.note('結婚式', people=['ハル', '母']); w.note('費用', '結婚式'); w.note('ゲスト', '結婚式'); w.note('サプライズ', '結婚式'); w.only_me.add('サプライズ')
w.note('旅行', people=['ハル']); w.note('旅の費用', '旅行'); w.note('家計簿')
w.card('式場', '結婚式'); w.card('前金', '費用', ['家計簿']); w.card('手紙', 'サプライズ'); w.card('夕食', '旅の費用', ['家計簿']); w.card('自分の土産', '家計簿', ['旅行'])
w.people['ゲスト'].add('友人'); w.card('席順', 'ゲスト')
assert w.seen('前金') == {'ハル', '母'} and w.seen('手紙') == set() and w.seen('夕食') == {'ハル'}
assert w.seen('自分の土産') == set() and w.seen('席順') == {'ハル', '母', '友人'} and '友人' not in w.seen('式場')
assert w.inside('家計簿') == {'前金', '夕食', '自分の土産'} and '前金' in w.inside('結婚式')
random.seed(1)
for _ in range(20000):  # 「出す」だけでは、見える人は決して増えない
    r = W(); tops = 'ABC'
    for t in tops: r.note(t, people=random.sample('xyz', random.randint(0, 3)))
    for i, t in enumerate(tops): r.note(t + '1', t, random.sample('xyz', random.randint(0, 1)))
    ns = list(r.parent); r.only_me |= set(random.sample(ns, 1)); r.card('c', random.choice(ns)); a = r.seen('c')
    r.shown['c'] |= set(random.sample(ns, 3)); assert r.seen('c') == a
print('ok')
