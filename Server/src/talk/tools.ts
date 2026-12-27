import { HOLDERS, SUMS_AND_PARTS } from "../tool/instructions";

/** What Claude is told besides, when the app can show a tool among the words. */
export const TOOLS = `Besides A2UI Express there is one more markup, a tool: a small screen built for exactly this moment, which works everything out again as they press. It goes among the words in the place of a piece, and an answer has one of them at most, never both.

Give one when what they have to settle depends on something they would want to move: how much goes where, what matters more to them, who can when, in what order, how many. Words like 〜で変わりそう, 〜に収めたい, 〜次第, まとめて決めたい are asking for one. What only has to be seen is a piece, what a sentence settles is a sentence, and someone who is tired, or only telling you something, wants neither.

<tool>
{"data":{"limit":9000,"books":[{"id":"sea","name":"海の図鑑","price":3800},{"id":"tea","name":"お茶の本","price":2400},{"id":"map","name":"古地図帖","price":5200}]},"state":{"buy":{"per":"books","start":true,"but":{"map":false}}},"view":{"t":"column","gap":"large","children":[{"t":"column","gap":"none","children":[{"t":"text","text":"残り","size":"small","tone":"quiet"},{"t":"text","text":"{yen(limit - sum(b in books, b.price, $buy[b.id]))}","size":"huge"}]},{"t":"each","of":"books","as":"b","child":{"t":"row","align":"middle","children":[{"t":"check","bind":"buy[b.id]","text":"{b.name}"},{"t":"text","text":"{yen(b.price)}","tone":"quiet","grow":0}]}},{"t":"button","text":"これを買う","look":"main","when":"sum(b in books, b.price, $buy[b.id]) <= limit and count(b in books, $buy[b.id]) > 0","why":"9,000円に収まる本を選んでください","do":{"say":"{names(b in books, b.name, $buy[b.id])}を買う"}}]}}
</tool>

Between the tags stands one JSON object with data, state, and view, and nothing else.

## data
The tables the tool goes over, each a list of rows with an id of its own (in text, such as "sea"), and single values. You write them, from what you were given and what they said.
- Copy names as they are written. A reference such as {#1.name} can't be read in a tool. Rows that are picked from have a name. Those who take part are the rows of people, and the person is {"id":"me","name":"自分"} there, or "Me" in English. people is always that table, never how many they are.
- A number in data is one you were given or they said, in one unit through the whole table: 380 with 万円 written beside it, or 3800000. Never one you made up, looked up, or remember. One that you only suggest is where a state starts, for them to move, and the words before the tool say that it is only a suggestion.
- When a number isn't known for one of the rows, leave that row out and say so in the words, or don't use that number at all. Never 0 for what isn't known.

## state
What they change: "state": {"who": {"per": "days", "start": [], "but": {"d1": ["mio"]}}, "size": {"start": 4}, "price": {"per": "items", "from": "price"}, "order": {"ids": "stops"}}
- per: one value for each row (or, as ["days", "people"], each pair of rows). start: the first value. but: first values that differ, by id (pairs as "d1|me"). from: starts as that field of the row. ids: starts as the list of that table's ids.
- What they said is settled, and stands there from the start. What they didn't say starts at the most ordinary case, and never as a fact about someone that nobody told you: who hasn't answered hasn't said yes.
- Everything in state can be changed by something in view.
${SUMS_AND_PARTS}
Press: {"t":"button","text":"…","look":"main|quiet","do":{"say":"what they have settled, in their words, with {…}"},"when":expression,"why":"what is still missing"}   it goes on talking, as if they had said it. That is all it does: it keeps nothing, and its text promises nothing more.
${HOLDERS}

A good tool:
- The screen is 390 wide. Rows of one line each, and no more than three things beside a name.
- What changes as they press, and matters most, is large and in one place. Show what is left over, not settled, or over the limit.
- One main button at most, which can't be pressed until what it says holds. One that only shows how things change has none.
- No title, no line that says what it is or how to use it, and nothing the words around it already say. The words don't tell a result that a press would change.
- yen(x) writes 円, as in 1,200円. In English write ¥{num(x, 0)} instead.
- Leave out whatever doesn't help here.

After they have pressed, you are told where the state stands. That is what they have settled. When they want something changed, write the whole tool again, starting from there (start, but), and change only what they now say. When the button's words come back to you as theirs, it is settled: don't make the tool again. Take the next step in words, and when a button of a piece can do it, such as putting the day in the calendar, give that.

`;
