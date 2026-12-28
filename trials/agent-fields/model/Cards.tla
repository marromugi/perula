---- MODULE Cards ----
\* Book.swift: cards with fields, two iPhones, changes heard in any order.
EXTENDS Naturals, FiniteSets, Sequences, TLC
CONSTANTS N, MaxOps, Fixed, Ops
Cards == 1..N
Phones == {1, 2}
None == 0
Fields == {"home", "same", "gone", "v"}
VARIABLES reg, clock, sent, heard, ops, ok
vars == <<reg, clock, sent, heard, ops, ok>>

Blank == [c \in Cards |-> [f \in Fields |-> [val |-> None, at |-> 0]]]
Alive(R, c) == R[c]["gone"].val = None

RECURSIVE Up(_, _)
Up(p, c) == IF p[c] = None THEN c ELSE Up(p, p[c])
RECURSIVE Has(_, _, _)
Has(p, from, c) == IF from = c THEN TRUE ELSE IF p[from] = None THEN FALSE ELSE Has(p, p[from], c)

\* Pointers from the oldest on; one that would close a circle is left out.
RECURSIVE Build(_, _)
Build(todo, p) ==
  IF todo = {} THEN p
  ELSE LET t == CHOOSE x \in todo : \A y \in todo : x.at <= y.at
       IN Build(todo \ {t}, IF Has(p, t.to, t.from) THEN p ELSE [p EXCEPT ![t.from] = t.to])
Forest(R, f, first) ==
  Build({[from |-> first[c], to |-> first[R[c][f].val], at |-> R[c][f].at] :
          c \in {d \in Cards : Alive(R, d) /\ R[d][f].val # None /\ Alive(R, R[d][f].val)}},
        [c \in Cards |-> None])

Read(R) ==
  LET same == Forest(R, "same", [c \in Cards |-> c])
      first == [c \in Cards |-> Up(same, c)]
      home == Forest(R, "home", first)
      group(c) == {d \in Cards : Alive(R, d) /\ first[d] = c}
      shown == {c \in Cards : Alive(R, c) /\ same[c] = None}
      v(c) == IF R[c]["v"].val # None THEN R[c]["v"].val
              ELSE LET with == {d \in group(c) : R[d]["v"].val # None}
                   IN IF with = {} THEN None ELSE R[CHOOSE d \in with : \A e \in with : d <= e]["v"].val
  IN [shown |-> shown, first |-> first, home |-> home,
      group |-> [c \in Cards |-> group(c)], v |-> [c \in Cards |-> IF c \in shown THEN v(c) ELSE None]]

Write(R, m) == IF R[m.card][m.field].at < m.at
               THEN [R EXCEPT ![m.card][m.field] = [val |-> m.val, at |-> m.at]] ELSE R
RECURSIVE WriteAll(_, _)
WriteAll(R, ms) == IF ms = <<>> THEN R ELSE WriteAll(Write(R, Head(ms)), Tail(ms))
RECURSIVE Listed(_)
Listed(S) == IF S = {} THEN <<>> ELSE LET x == CHOOSE x \in S : \A y \in S : x <= y IN <<x>> \o Listed(S \ {x})

\* The words a doing writes, as <<card, field, value>>, each with its own stamp.
Stamped(p, words) == [i \in 1..Len(words) |->
  [card |-> words[i][1], field |-> words[i][2], val |-> words[i][3], at |-> 2 * (clock[p] + i) + (p - 1)]]
Each(S, f, val) == [i \in 1..Cardinality(S) |-> <<Listed(S)[i], f, val>>]

\* Cards whose home changed though nobody touched them are told to stay where they were.
Still(p, words, touched) ==
  LET old == Read(reg[p])
      new == Read(WriteAll(reg[p], Stamped(p, words)))
      moved == {d \in old.shown \cap new.shown : d \notin touched /\ old.home[d] \in new.shown \cup {None}
                                                 /\ new.home[d] # old.home[d]}
  IN words \o [i \in 1..Cardinality(moved) |-> <<Listed(moved)[i], "home", old.home[Listed(moved)[i]]>>]

Do(p, words0, touched, Good(_, _)) ==
  LET words == IF Fixed THEN Still(p, words0, touched) ELSE words0
      ms == Stamped(p, words)
      R == WriteAll(reg[p], ms)
      new == {ms[i] : i \in 1..Len(ms)}
      a == Read(reg[p])
      b == Read(R)
  IN /\ ops < MaxOps
     /\ ops' = ops + 1
     /\ reg' = [reg EXCEPT ![p] = R]
     /\ clock' = [clock EXCEPT ![p] = @ + Len(ms)]
     /\ sent' = sent \cup new
     /\ heard' = [heard EXCEPT ![p] = @ \cup new]
     /\ ok' = (Good(a, b) /\ \A d \in (a.shown \cap b.shown) \ touched :
                 a.home[d] \in b.shown \cup {None} => b.home[d] = a.home[d])

Move(p, c, to) ==
  LET now == Read(reg[p]) IN
  /\ "move" \in Ops /\ c \in now.shown /\ (to = None \/ (to \in now.shown /\ ~Has(now.home, to, c)))
  /\ now.home[c] # to
  /\ LET words == IF Fixed /\ to = None THEN Each(now.group[c], "home", None) ELSE <<<<c, "home", to>>>>
         Good(a, b) == b.home[c] = to
     IN Do(p, words, {c}, Good)
Edit(p, c, x) ==
  LET now == Read(reg[p]) IN
  /\ "edit" \in Ops /\ c \in now.shown /\ now.v[c] # x
  /\ LET words == IF Fixed /\ x = None THEN Each(now.group[c], "v", None) ELSE <<<<c, "v", x>>>>
         Good(a, b) == b.v[c] = x
     IN Do(p, words, {}, Good)
Delete(p, c) ==
  LET now == Read(reg[p]) IN
  /\ "delete" \in Ops /\ c \in now.shown
  /\ LET words == IF Fixed THEN Each(now.group[c], "gone", 1) ELSE <<<<c, "gone", 1>>>>
         Good(a, b) == b.shown = a.shown \ {c}
     IN Do(p, words, {c}, Good)
Merge(p, c, d) ==
  LET now == Read(reg[p]) IN
  /\ "merge" \in Ops /\ c \in now.shown /\ d \in now.shown /\ c # d
  /\ LET Good(a, b) == b.first[c] = b.first[d] /\ Cardinality(b.shown) = Cardinality(a.shown) - 1
     IN Do(p, <<<<c, "same", d>>>>, {c, d} \cup {e \in Cards : now.home[e] \in {c, d}}, Good)
Split(p, c) ==
  LET now == Read(reg[p]) IN
  /\ "merge" \in Ops /\ c \in now.shown /\ Cardinality(now.group[c]) > 1
  /\ LET words == IF Fixed THEN Each(now.group[c], "same", None)
                  ELSE Each(now.group[c] \ {c}, "same", None)
         Good(a, b) == now.group[c] \subseteq b.shown
     IN Do(p, words, now.group[c] \cup {e \in Cards : now.home[e] = c}, Good)
Hear(p, m) ==
  /\ m \in sent \ heard[p]
  /\ reg' = [reg EXCEPT ![p] = Write(@, m)]
  /\ clock' = [clock EXCEPT ![p] = IF @ < m.at \div 2 THEN m.at \div 2 ELSE @]
  /\ heard' = [heard EXCEPT ![p] = @ \cup {m}]
  /\ UNCHANGED <<sent, ops, ok>>

Init == /\ reg = [p \in Phones |-> Blank] /\ clock = [p \in Phones |-> 0]
        /\ sent = {} /\ heard = [p \in Phones |-> {}] /\ ops = 0 /\ ok = TRUE
Next == \E p \in Phones :
          \/ \E c \in Cards : \/ \E d \in Cards : Move(p, c, d) \/ Merge(p, c, d)
                              \/ Move(p, c, None) \/ Delete(p, c) \/ Split(p, c)
                              \/ \E x \in 0..1 : Edit(p, c, x)
          \/ \E m \in sent : Hear(p, m)
Spec == Init /\ [][Next]_vars

\* What a person did is what they see.
AsDone == ok
\* Both know the same, both see the same.
Agree == heard[1] = heard[2] => Read(reg[1]) = Read(reg[2])
RECURSIVE Steps(_, _, _)
Steps(p, c, n) == IF p[c] = None THEN TRUE ELSE IF n = 0 THEN FALSE ELSE Steps(p, p[c], n - 1)
\* Every card that is there can be reached from the top, on its own or in the one it is the same as.
Reached == \A p \in Phones : LET now == Read(reg[p]) IN
  \A c \in Cards : Alive(reg[p], c) =>
    /\ now.first[c] \in now.shown /\ Steps(now.home, now.first[c], N)
    /\ now.home[now.first[c]] \in now.shown \cup {None}
\* A value someone put in is seen, unless someone emptied it.
Kept == \A p \in Phones : LET now == Read(reg[p]) IN
  \A c \in Cards : Alive(reg[p], c) /\ reg[p][c]["v"].val # None => now.v[now.first[c]] # None
====
