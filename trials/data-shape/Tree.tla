---- MODULE Tree ----
\* 2 台の iPhone が、つながらない間に別々にノートを動かし、消し、後で合わせる。
EXTENDS Naturals, FiniteSets, Sequences
CONSTANTS Nodes, MaxOps, Deepest, Repair
Phones == {1, 2}
Rank == [x \in Nodes |-> CHOOSE i \in 1..4 : x = <<"a","b","c","d">>[i]]
Top == "top"
VARIABLES reg, dead, box, clock, ops
vars == <<reg, dead, box, clock, ops>>

Later(a, b) == a.t > b.t \/ (a.t = b.t /\ a.by > b.by)

RECURSIVE Up(_, _, _)
Up(par, x, n) == IF x = Top \/ n = 0 THEN {} ELSE {x} \cup Up(par, par[x], n - 1)
Loops(par, x) == par[x] # Top /\ x \in Up(par, par[x], Cardinality(Nodes) + 1)

\* そのままの読み方と、直した読み方。直した方は、古い順に当てはめ、輪になるものと消えた親は一番上に出す。
Raw(p) == [x \in Nodes |-> reg[p][x].to]
RECURSIVE Build(_, _, _)
Build(p, left, par) ==
  IF left = {} THEN par ELSE
  LET x == CHOOSE a \in left : \A b \in left \ {a} :
             Later(reg[p][b], reg[p][a]) \/ (~Later(reg[p][a], reg[p][b]) /\ a \in Nodes /\ Rank[a] < Rank[b])
      y == reg[p][x].to
      ok == IF y = Top THEN FALSE ELSE ~dead[p][y] /\ x \notin Up(par, y, Cardinality(Nodes) + 1)
  IN Build(p, left \ {x}, [par EXCEPT ![x] = IF ok THEN y ELSE Top])
View(p) == IF Repair THEN Build(p, Nodes, [x \in Nodes |-> Top]) ELSE Raw(p)

Depth(par, x) == Cardinality(Up(par, x, Cardinality(Nodes) + 1))
Under(par, x) == {y \in Nodes : x \in Up(par, y, Cardinality(Nodes) + 1)}
Alive(p, x) == ~dead[p][x]
Fits(par) == Deepest = 0 \/ \A x \in Nodes : Depth(par, x) <= Deepest

Init == /\ reg = [p \in Phones |-> [x \in Nodes |-> [to |-> Top, t |-> 0, by |-> 0]]]
        /\ dead = [p \in Phones |-> [x \in Nodes |-> FALSE]]
        /\ box = [p \in Phones |-> {}] /\ clock = [p \in Phones |-> 0] /\ ops = 0

Move(p, x, y) ==
  LET par == View(p) w == [to |-> y, t |-> clock[p] + 1, by |-> p] IN
  /\ ops < MaxOps /\ Alive(p, x) /\ y # par[x]
  /\ IF y = Top THEN TRUE ELSE Alive(p, y) /\ y \notin Under(par, x) /\ x # y
  /\ Fits([par EXCEPT ![x] = y])
  /\ reg' = [reg EXCEPT ![p][x] = w]
  /\ clock' = [clock EXCEPT ![p] = @ + 1]
  /\ box' = [box EXCEPT ![3 - p] = @ \cup {[kind |-> "move", x |-> x, w |-> w]}]
  /\ ops' = ops + 1 /\ UNCHANGED dead

Delete(p, x) ==
  LET all == Under(View(p), x) IN
  /\ ops < MaxOps /\ Alive(p, x)
  /\ dead' = [dead EXCEPT ![p] = [y \in Nodes |-> @[y] \/ y \in all]]
  /\ box' = [box EXCEPT ![3 - p] = @ \cup {[kind |-> "gone", all |-> all]}]
  /\ ops' = ops + 1 /\ UNCHANGED <<reg, clock>>

Hear(p) == \E m \in box[p] :
  /\ box' = [box EXCEPT ![p] = @ \ {m}] /\ UNCHANGED ops
  /\ IF m.kind = "gone"
     THEN dead' = [dead EXCEPT ![p] = [y \in Nodes |-> @[y] \/ y \in m.all]] /\ UNCHANGED <<reg, clock>>
     ELSE /\ reg' = IF Later(m.w, reg[p][m.x]) THEN [reg EXCEPT ![p][m.x] = m.w] ELSE reg
          /\ clock' = [clock EXCEPT ![p] = IF m.w.t > @ THEN m.w.t ELSE @] /\ UNCHANGED dead

Next == \E p \in Phones : Hear(p) \/ (\E x \in Nodes : Delete(p, x) \/ \E y \in Nodes \cup {Top} : Move(p, x, y))
Spec == Init /\ [][Next]_vars

Quiet == \A p \in Phones : box[p] = {}
Same == Quiet => View(1) = View(2) /\ dead[1] = dead[2]
NoLoop == \A p \in Phones : \A x \in Nodes : Alive(p, x) => ~Loops(View(p), x)
NoLost == \A p \in Phones : \A x \in Nodes : Alive(p, x) /\ View(p)[x] # Top => Alive(p, View(p)[x])
NotTooDeep == \A p \in Phones : Fits(View(p))
====
