---- MODULE Agents ----
\* Two people, each with an iPhone and an agent that works by itself. An agent reads, thinks for a while, then writes.
EXTENDS Naturals, FiniteSets, Sequences
CONSTANTS Scene, Fixed, MaxSays, MaxRuns
Phones == {1, 2}
Fields == CASE Scene = "fill" -> {"d", "c"}      \* d: said by a person. c: worked out from d, or said by a person.
            [] Scene = "make" -> {"m0", "m1", "m2"} \* today's chore, put in by a routine that both have
            [] Scene = "echo" -> {"d", "c"}
            [] Scene = "pair" -> {"x", "y"}      \* a trip and the plan in it, moved together
            [] Scene = "chat" -> {"x"}           \* the number is read, added to, and written
            [] Scene = "once" -> {"sent"}        \* something outside, that can't be taken back
VARIABLES reg, clock, sent, heard, says, runs, wake, job, outside, added
vars == <<reg, clock, sent, heard, says, runs, wake, job, outside, added>>
Nothing == [val |-> 0, at |-> 0, by |-> "none", basis |-> 0]
Idle == [on |-> FALSE, saw |-> [f \in Fields |-> Nothing], step |-> 0]

\* Which word stands. Fixed: a person's before any agent's, then the agent's that knew the later word of a person.
Rank(w) == IF ~Fixed THEN <<0, 0, w.at>>
           ELSE IF w.by = "person" THEN <<1, 0, w.at>> ELSE <<0, w.basis, w.at>>
Later(a, b) == LET x == Rank(a) y == Rank(b) IN
  \/ x[1] > y[1] \/ (x[1] = y[1] /\ x[2] > y[2]) \/ (x[1] = y[1] /\ x[2] = y[2] /\ x[3] > y[3])
Take(R, m) == [f \in Fields |-> IF f \in DOMAIN m.words /\ Later(m.words[f], R[f]) THEN m.words[f] ELSE R[f]]
Max(a, b) == IF a > b THEN a ELSE b
Last(m) == LET S == {m.words[f].at : f \in DOMAIN m.words} IN CHOOSE x \in S : \A y \in S : y <= x

Say(p, new, by, basis) ==
  LET at == 2 * (clock[p] + 1) + p - 1
      m == [words |-> [f \in DOMAIN new |-> [val |-> new[f], at |-> at, by |-> by, basis |-> basis]], by |-> by]
  IN /\ reg' = [reg EXCEPT ![p] = Take(@, m)] /\ clock' = [clock EXCEPT ![p] = @ + 1]
     /\ sent' = sent \cup {m} /\ heard' = [heard EXCEPT ![p] = @ \cup {m}]
Quiet == UNCHANGED <<reg, clock, sent, heard>>

Person(p) ==
  /\ says < MaxSays /\ says' = says + 1 /\ UNCHANGED <<runs, job, outside>>
  /\ CASE Scene \in {"fill", "echo"} ->
            /\ \/ Say(p, [f \in {"d"} |-> says + 1], "person", 0) /\ wake' = [wake EXCEPT ![p] = TRUE]
               \/ Scene = "fill" /\ Say(p, [f \in {"c"} |-> 9], "person", 0) /\ UNCHANGED wake
            /\ UNCHANGED added
       [] Scene = "make" -> /\ \E f \in Fields : reg[p][f].val = 1 /\ Say(p, [g \in {f} |-> 2], "person", 0)
                            /\ UNCHANGED <<wake, added>>
       [] Scene = "chat" -> /\ Say(p, [f \in {"x"} |-> reg[p]["x"].val + 1], "person", 0)
                            /\ added' = added + 1 /\ UNCHANGED wake
       [] OTHER -> FALSE

Start(p) ==
  /\ ~job[p].on /\ wake[p] /\ runs[p] < MaxRuns
  /\ job' = [job EXCEPT ![p] = [on |-> TRUE, saw |-> reg[p], step |-> 0]]
  /\ runs' = [runs EXCEPT ![p] = @ + 1]
  /\ wake' = [wake EXCEPT ![p] = Scene \in {"make", "once"}]  \* a routine can be woken twice
  /\ Quiet /\ UNCHANGED <<says, outside, added>>
Done(p) == job' = [job EXCEPT ![p] = Idle]
Changed(p) == \E f \in Fields : reg[p][f] # job[p].saw[f]

Finish(p) ==
  /\ job[p].on /\ UNCHANGED <<says, runs>>
  /\ CASE Scene = "fill" ->
            LET d == job[p].saw["d"] IN
            /\ Say(p, [f \in {"c"} |-> d.val], "agent", d.at) /\ Done(p) /\ UNCHANGED <<wake, outside, added>>
       [] Scene = "echo" ->
            /\ Say(p, [f \in {"c"} |-> job[p].saw["c"].val + 1], "agent", job[p].saw["d"].at)
            /\ Done(p) /\ UNCHANGED <<wake, outside, added>>
       [] Scene = "make" ->
            LET f == IF Fixed THEN "m0" ELSE IF p = 1 THEN "m1" ELSE "m2" IN
            /\ Say(p, [g \in {f} |-> 1], "agent", 0) /\ Done(p) /\ UNCHANGED <<wake, outside, added>>
       [] Scene = "pair" ->
            LET to == job[p].saw["x"].val + p IN
            IF Fixed THEN Say(p, [f \in Fields |-> to], "agent", 0) /\ Done(p) /\ UNCHANGED <<wake, outside, added>>
            ELSE /\ UNCHANGED <<wake, outside, added>>
                 /\ IF job[p].step = 0
                    THEN Say(p, [f \in {"x"} |-> to], "agent", 0) /\ job' = [job EXCEPT ![p].step = 1]
                    ELSE Say(p, [f \in {"y"} |-> to], "agent", 0) /\ Done(p)
       [] Scene = "chat" ->  \* asked for by the person, so it counts as theirs
            IF Fixed /\ Changed(p)
            THEN Quiet /\ job' = [job EXCEPT ![p].saw = reg[p]] /\ UNCHANGED <<wake, outside, added>>
            ELSE /\ Say(p, [f \in {"x"} |-> job[p].saw["x"].val + 1], "person", 0)
                 /\ added' = added + 1 /\ Done(p) /\ UNCHANGED <<wake, outside>>
       [] Scene = "once" ->
            IF ~Fixed
            THEN /\ UNCHANGED <<wake, added>>
                 /\ IF job[p].saw["sent"].val = 1 THEN Quiet /\ Done(p) /\ UNCHANGED outside
                    ELSE IF job[p].step = 0
                    THEN Quiet /\ outside' = outside + 1 /\ job' = [job EXCEPT ![p].step = 1]
                    ELSE Say(p, [f \in {"sent"} |-> 1], "agent", 0) /\ Done(p) /\ UNCHANGED outside
            \* Only where the person said yes, and written down before it is done.
            ELSE /\ UNCHANGED <<wake, added>>
                 /\ IF p = 2 \/ (job[p].step = 0 /\ reg[p]["sent"].val = 1) THEN Quiet /\ Done(p) /\ UNCHANGED outside
                    ELSE IF job[p].step = 0
                    THEN Say(p, [f \in {"sent"} |-> 1], "agent", 0) /\ job' = [job EXCEPT ![p].step = 1] /\ UNCHANGED outside
                    ELSE Quiet /\ outside' = outside + 1 /\ Done(p)
\* iOS stops what works in the background whenever it likes. What was not finished is tried again.
Killed(p) == /\ job[p].on /\ Done(p) /\ wake' = [wake EXCEPT ![p] = TRUE] /\ Quiet /\ UNCHANGED <<says, runs, outside, added>>

Hear(p, m) ==
  /\ m \notin heard[p] /\ reg' = [reg EXCEPT ![p] = Take(@, m)]
  /\ clock' = [clock EXCEPT ![p] = Max(@, Last(m) \div 2)] /\ heard' = [heard EXCEPT ![p] = @ \cup {m}]
  /\ wake' = [wake EXCEPT ![p] = @ \/ (Scene = "echo" /\ (m.by = "person" \/ ~Fixed))]
  /\ UNCHANGED <<sent, says, runs, job, outside, added>>

Init == /\ reg = [p \in Phones |-> [f \in Fields |-> Nothing]] /\ clock = [p \in Phones |-> 0]
        /\ sent = {} /\ heard = [p \in Phones |-> {}] /\ says = 0 /\ runs = [p \in Phones |-> 0]
        /\ wake = [p \in Phones |-> Scene \in {"make", "pair", "chat", "once"}]
        /\ job = [p \in Phones |-> Idle] /\ outside = 0 /\ added = 0
Next == \E p \in Phones : Person(p) \/ Start(p) \/ Finish(p) \/ Killed(p) \/ \E m \in sent : Hear(p, m)
\* One iPhone alone, for what goes on inside it.
Alone == Person(1) \/ Start(1) \/ Finish(1) \/ Killed(1)
Spec == Init /\ [][IF Scene = "chat" THEN Alone ELSE Next]_vars

Rest == heard[1] = heard[2] /\ \A p \in Phones : ~job[p].on
Settled == Rest /\ \A p \in Phones : ~wake[p]
Agree == heard[1] = heard[2] => reg[1] = reg[2]
\* What a person said is never written over by an agent.
PersonStands == Scene \in {"fill", "make"} => \A p \in Phones : \A m \in heard[p] : \A f \in DOMAIN m.words :
  m.words[f].by = "person" => reg[p][f].by = "person"
\* Only the iPhone where it was said works it out. When all is quiet, what was worked out is from the last thing said.
UpToDate == Scene = "fill" /\ Settled /\ reg[1]["c"].by = "agent" => reg[1]["c"].val = reg[1]["d"].val
NoTwins == Scene = "make" => Cardinality({f \in Fields : reg[1][f].val = 1}) <= 1
\* Agents answer people, not each other.
Ends == Scene = "echo" => Cardinality({m \in sent : m.by = "agent"}) <= 2 * says
Whole == Scene = "pair" /\ Rest => \A p \in Phones : reg[p]["x"].val = reg[p]["y"].val
WholeAlways == Scene = "pair" => \A p \in Phones : reg[p]["x"].val = reg[p]["y"].val
Counted == Scene = "chat" => reg[1]["x"].val = added
Once == Scene = "once" => outside <= 1
====
