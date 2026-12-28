---- MODULE Sight ----
\* What the other person comes to know. "p" is a note only for me, "s" one that both see. Two cards move between them.
EXTENDS Naturals, FiniteSets
CONSTANTS Rules, MaxActs
Cards == {"c1", "c2"}
VARIABLES home, holds, shown, points, joined, job, known, agreed, acts
vars == <<home, holds, shown, points, joined, job, known, agreed, acts>>
\* holds: whose private words the content of a card gives away, however they came there.
Seen(c) == home[c] = "s"
Other(c) == IF c = "c1" THEN "c2" ELSE "c1"
Idle == [on |-> FALSE, to |-> "c1", read |-> {}, took |-> {}, was |-> [c \in Cards |-> {}]]
Init == /\ home = [c \in Cards |-> "p"] /\ holds = [c \in Cards |-> {c}]
        /\ shown = {} /\ points = {} /\ joined = FALSE /\ job = Idle
        /\ known = {} /\ agreed = {} /\ acts = 0
Act == acts < MaxActs /\ acts' = acts + 1

\* The person moves a card, and is shown what is on it when more people will see it.
Move(c) == /\ Act /\ home' = [home EXCEPT ![c] = IF @ = "p" THEN "s" ELSE "p"]
           /\ agreed' = IF home[c] = "p" THEN agreed \cup holds[c] ELSE agreed
           /\ joined' = (joined /\ "same" \notin Rules) /\ UNCHANGED <<holds, shown, points, job, known>>
\* The person takes a private word off a card, to share the rest.
Clean(c) == /\ Act /\ ~Seen(c) /\ holds' = [holds EXCEPT ![c] = {}] /\ UNCHANGED <<home, shown, points, joined, job, known, agreed>>
ShowInMine(c) == /\ Act /\ shown' = shown \cup {c} /\ UNCHANGED <<home, holds, points, joined, job, known, agreed>>
Point(c) == /\ Act /\ points' = points \cup {c} /\ UNCHANGED <<home, holds, shown, joined, job, known, agreed>>
Join == /\ Act /\ ~joined /\ ("same" \in Rules => Seen("c1") = Seen("c2")) /\ joined' = TRUE
        /\ UNCHANGED <<home, holds, shown, points, job, known, agreed>>
\* A private word written on what looks like the private card, and goes to the one that stands for both.
Note == /\ Act /\ ~Seen("c1") /\ LET to == IF joined THEN "c2" ELSE "c1" IN holds' = [holds EXCEPT ![to] = @ \cup {"memo"}]
        /\ UNCHANGED <<home, shown, points, joined, job, known, agreed>>

Start(c, R) == /\ Act /\ ~job.on
               /\ job' = [on |-> TRUE, to |-> c, read |-> R, took |-> UNION {holds[r] : r \in R}, was |-> holds]
               /\ UNCHANGED <<home, holds, shown, points, joined, known, agreed>>
Finish == /\ job.on /\ job' = Idle /\ UNCHANGED <<home, shown, points, joined, known, agreed, acts>>
          /\ LET may == /\ "reads" \in Rules => (Seen(job.to) => \A r \in job.read : Seen(r))
                        /\ "still" \in Rules => \A r \in job.read : holds[r] = job.was[r]
             IN holds' = IF may THEN [holds EXCEPT ![job.to] = @ \cup job.took] ELSE holds
\* An agent puts a card where more people see it, with nobody to say yes.
File(c) == /\ Act /\ "widen" \notin Rules /\ home' = [home EXCEPT ![c] = "s"]
           /\ UNCHANGED <<holds, shown, points, joined, job, known, agreed>>

Tell == /\ known' = known \cup UNION {holds[c] : c \in {d \in Cards : Seen(d)}}
             \cup (IF "slots" \notin Rules /\ \E c \in shown : Seen(c) THEN {"my note"} ELSE {})
             \cup (IF "slots" \notin Rules /\ \E c \in points : Seen(c) /\ ~Seen(Other(c)) THEN {"my card"} ELSE {})
        /\ UNCHANGED <<home, holds, shown, points, joined, job, agreed, acts>>
Next == \/ \E c \in Cards : Move(c) \/ Clean(c) \/ ShowInMine(c) \/ Point(c) \/ File(c) \/ \E R \in SUBSET Cards : Start(c, R)
        \/ Join \/ Note \/ Finish \/ Tell
Spec == Init /\ [][Next]_vars
NothingSlips == known \subseteq agreed
====
