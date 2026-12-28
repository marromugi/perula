---- MODULE Rules ----
\* Kinds of rule that uses put on data, each tried when two iPhones change things before they hear of each other.
EXTENDS Naturals, FiniteSets
CONSTANTS Rule
Phones == {1, 2}
VARIABLES word, cards, told, did
vars == <<word, cards, told, did>>
\* word: one field, the later stamp wins. cards: things put in, each on its own, so that all are kept.
Init == /\ word = [p \in Phones |-> [val |-> IF Rule = "count" THEN 3 ELSE 0, at |-> 0]]
        /\ cards = [p \in Phones |-> {}] /\ told = FALSE /\ did = [p \in Phones |-> 0]
Say(p, x) == word' = [word EXCEPT ![p] = [val |-> x, at |-> 2 * (@.at \div 2 + 1) + p - 1]]
Add(p, x) == cards' = [cards EXCEPT ![p] = @ \cup {<<p, did[p], x>>}]
Act(p) == /\ did[p] < 2 /\ did' = [did EXCEPT ![p] = @ + 1] /\ UNCHANGED told
  /\ CASE Rule = "one"      -> Say(p, p) /\ UNCHANGED cards              \* who does it: one name
       [] Rule = "count"    -> word[p].val > 0 /\ Say(p, word[p].val - 1) /\ UNCHANGED cards \* what is left, written over
       [] Rule = "records"  -> Cardinality(cards[p]) < 3 /\ Add(p, 1) /\ UNCHANGED word      \* what is left, from what was used
       [] Rule = "seats"    -> Cardinality(cards[p]) < 3 /\ Add(p, 1) /\ UNCHANGED word      \* three seats and no more
Hear == /\ told' = TRUE /\ UNCHANGED did
        /\ LET w == IF word[1].at > word[2].at THEN word[1] ELSE word[2] IN word' = [p \in Phones |-> w]
        /\ cards' = [p \in Phones |-> cards[1] \cup cards[2]]
Next == (\E p \in Phones : Act(p)) \/ Hear
Spec == Init /\ [][Next]_vars
Same == word[1] = word[2] /\ cards[1] = cards[2]
One == TRUE => (Same => word[1].val = word[2].val)
Left == Same => word[1].val = 3 - (did[1] + did[2])
LeftFromRecords == Same => 3 - Cardinality(cards[1]) = 3 - (did[1] + did[2])
Seats == Cardinality(cards[1]) <= 3
====
