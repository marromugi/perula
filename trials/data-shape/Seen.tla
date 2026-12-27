---- MODULE Seen ----
\* a が入れたカードを、b のノートを通して、c が a の承知なしに見てしまわないか。
\* ノート M は b のもの。親は「なし」か T。T も b のもので、b は見える人を足せる。
EXTENDS Naturals, FiniteSets
CONSTANTS AskOwner, MaxOps
People == {"a", "b", "c"}
VARIABLES home, ok, askedFor, parent, mem, known, ops
\* home, ok: a の手元の本当。known: b の手元に届いた home と ok。askedFor: a が「見せてよい」と答えた相手。
\* parent, mem: b の手元の本当。a の手元に届いた分は known.parent、known.mem。
vars == <<home, ok, askedFor, parent, mem, known, ops>>
Init == /\ home = "own" /\ ok = {"a"} /\ askedFor = {"a"} /\ parent = "none"
        /\ mem = [M |-> {"b", "a"}, T |-> {"b"}]
        /\ known = [home |-> "own", ok |-> {"a"}, parent |-> "none", mem |-> [M |-> {"b", "a"}, T |-> {"b"}]] /\ ops = 0
Reach(note, par, m) == IF note = "M" THEN m["M"] \cup (IF par = "T" THEN m["T"] ELSE {}) ELSE IF note = "T" THEN m["T"] ELSE {"a"}
Step == ops < MaxOps /\ ops' = ops + 1
\* a がカードを移す。a の手元で見えている範囲を示し、a が承知する。
Put(n) == /\ Step /\ n # home /\ "a" \in Reach(n, known.parent, known.mem) /\ home' = n
          /\ ok' = Reach(n, known.parent, known.mem) \cup {"a"} /\ askedFor' = askedFor \cup ok' /\ UNCHANGED <<parent, mem, known>>
Agree == /\ Step /\ home # "own" /\ ok' = ok \cup Reach(home, known.parent, known.mem) /\ askedFor' = askedFor \cup ok'
         /\ UNCHANGED <<home, parent, mem, known>>
Invite(n, q) == /\ Step /\ q \notin mem[n] /\ mem' = [mem EXCEPT ![n] = @ \cup {q}] /\ UNCHANGED <<home, ok, askedFor, parent, known>>
Nest == /\ Step /\ parent' = (IF parent = "none" THEN "T" ELSE "none") /\ UNCHANGED <<home, ok, askedFor, mem, known>>
HearB == known' = [known EXCEPT !.home = home, !.ok = ok] /\ UNCHANGED <<home, ok, askedFor, parent, mem, ops>>
HearA == known' = [known EXCEPT !.parent = parent, !.mem = mem] /\ UNCHANGED <<home, ok, askedFor, parent, mem, ops>>
Next == (\E n \in {"own", "M", "T"} : Put(n)) \/ Agree \/ Nest \/ HearA \/ HearB \/ (\E n \in {"M", "T"}, q \in People : Invite(n, q))
Spec == Init /\ [][Next]_vars
\* b の iPhone が、いま c に送るもの。
Shown == LET all == IF known.home = "own" THEN {} ELSE Reach(known.home, parent, mem)
         IN (IF AskOwner THEN all \cap known.ok ELSE all) \ {"b"}
OnlyAgreed == Shown \subseteq askedFor
\* 承知した後は、ちゃんと見えるようになる道があるか(わざと破らせて確かめる)。
NeverShown == "c" \notin Shown
====
