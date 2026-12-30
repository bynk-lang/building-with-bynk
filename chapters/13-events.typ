#import "../template.typ": code-listing, compiler-message, lead-in

// Lines from..to of a snippet file, without the leading tabs they all
// share, so an excerpt from inside a handler isn't printed far to the right.
#let source-lines(path, from, to) = {
  let lines = read(path).split("\n").slice(from, to)
  let depth(l) = l.len() - l.trim("\t", at: start).len()
  let shared = calc.min(..lines.filter(l => l.trim() != "").map(depth))
  lines.map(l => if l.trim() == "" { l } else { l.slice(shared) }).join("\n")
}

#let ledger = "../snippets/chapter-13/shop/src/shop/ledger.bynk"

= Events <events>

Every conversation between the shop's contexts so far has been a call. Orders
asks inventory to reserve stock and waits for the answer; it asks payments to
charge a card and waits for that too. A call is right when the caller needs
the answer.

The shop now wants a ledger: how many orders stand, how many units, and what
they come to. Orders doesn't need anything back from the ledger. It shouldn't
even need to know there is one. That is an _event_: a fact one context
announces, for any number of others to act on.

This chapter adds the ledger, fed by two events from orders, and then looks
closely at what delivering an event actually involves, because it isn't
what the word "event" might lead you to expect.

== The fan-out you would write <ix-guide-13-the-fan-out-you-would-write>

#lead-in[
By hand, orders sends a message to a Cloudflare Queue, and the ledger consumes
it, remembering which messages it has already counted:
]

#code-listing(
  [A queue between two Workers, by hand],
  read("../snippets/chapter-13/conventional.ts"),
  lang: "typescript",
  breakable: true,
)

This is a reasonable design, and the queue retries a message whose consumer
fails. But the message's shape is a type each Worker declares for itself, the
queue is configured in both Workers' `wrangler.toml`, and nothing checks that
the ledger understands what orders sends. Add a field on one side and the
other finds out in production. The Bynk version below is this same design,
with the compiler writing both halves.

== An event is a fact <ix-guide-13-an-event-is-a-fact>

#lead-in[
Orders declares its two events, exports them, and emits each where the fact
becomes true:
]

#code-listing(
  [`orders.bynk`, chapter 12 to chapter 13],
  read("../snippets/chapter-13/orders.diff"),
  lang: "diff",
  breakable: true,
)

An `event` is a record type with a meaning: something that happened. Its
fields are ordinary types, so `OrderPlaced` carries an `OrderId`, a `Sku`, a
`Quantity` and a `Cents`, each with its rules from chapter 2. `exports
transparent` lets other contexts name the events, and `consumes bynk { Events
}` brings in the capability that emits them.#footnote[
  The Bynk Book, “Understand events”.
]

`Events.emit[OrderPlaced](…)` names the event's type explicitly, as every
generic capability operation does. It returns `Effect[()]`: orders learns
nothing about who listened, or how it went. And an emission is held until the
handler finishes. The events a handler emits are released after its body has
run, so an event can't escape from a handler that faulted partway through.

An agent can emit too, and its emissions are released only when its state
commits, so `confirm` emitting `OrderPlaced` would tie the event to the state
change exactly. The shop emits from the route handler instead, right after
`confirm`, beside the other cross-context steps that handler coordinates.
Either is sound; the agent is the tighter of the two.

== Subscribing <ix-guide-13-subscribing>

#lead-in[
The ledger is a context of its own. It consumes orders, but only to name the
events:
]

#code-listing(
  [The ledger's context],
  source-lines(ledger, 0, 5),
  lang: "bynk",
)

#lead-in[
Its state is one agent, the books:
]

#code-listing(
  [The books],
  source-lines(ledger, 30, 62),
  lang: "bynk",
)

#lead-in[
And a subscriber for each event:
]

#code-listing(
  [Counting a placed order],
  source-lines(ledger, 63, 77),
  lang: "bynk",
)

`from Events(OrderPlaced)` is a service protocol, beside `http`, `call` and the
others. The service has exactly one handler, `on event`, and nothing calls it;
it runs when an `OrderPlaced` arrives. The optional second parameter is the
envelope: the event's id, the context that emitted it, when, and its schema
version. `OnCancelled` is the same, and calls `cancelled`. The ledger also has
an `api` service with one route, `GET /totals`, for an `Admin`.

The order's total isn't on the event. It is `qty * cents`, worked out by the
subscriber. Orders announces what happened, and each listener derives what it
needs.

`Idempotency` is the first-party capability for at-least-once delivery, and
`claim` is its one-step answer to "have I seen this id?". The first call for a
key returns `Claimed`, and every later call within `expiresAfter` (here seven
days) returns `AlreadyClaimed`. The handler binds the `Claimed` case with
chapter 8's `let … else`, so a repeat takes the `else` arm, which does nothing,
and the order is counted once. Keys are scoped to the handler that uses them,
so `OnPlaced` and `OnCancelled` can't collide even if they see the same id.

`claim` replaces a pair of calls the capability also has, `dedup` to look a
key up and `remember` to store it afterwards. Those two are check-then-act:
two deliveries of the same event that arrive together can both look, both find
nothing, and both count the order. `claim` looks and records as one step, so
only one of two concurrent deliveries is told it is first. If the handler
fails, whether by a fault, a returned `Err` or a 5xx `HttpResult`, the claim is
released so that a redelivery can claim again. Otherwise it is held for the
full seven days. Until the handler settles, the claim is held for 30 seconds
only.

#lead-in[
Consuming orders lets the ledger subscribe to its events. It doesn't let the
ledger announce them:
]

#code-listing(
  [A ledger that emits an orders event],
  source-lines(
    "../snippets/chapter-13/foreign-emit/src/shop/ledger.bynk",
    55,
    64,
  ),
  lang: "bynk",
)

#compiler-message[
[bynk.event.emit_outside_owner] Error: `OrderPlaced` is not declared in this
context — only the context that declares an event may emit it
]

Only the context that owns an event can say it happened. Seeing a type isn't
permission to forge one.

== Running it <ix-guide-13-running-it>

`bynk dev` now serves four contexts, on ports in the order of their names, so
the ledger is on 8788 and orders moves up to 8789:

#code-listing(
  [Placing an order, and reading the books],
  read("../snippets/chapter-13/responses.txt"),
  lang: "text",
  breakable: true,
)

The books count the order a moment after it is placed, and take it off when it
is cancelled; the transcript waits for each delivery before it asks. A
customer without the `admin` claim is `403`.

== What delivery means <ix-guide-13-what-delivery-means>

The books were up to date a moment later, and the design shows why.

#lead-in[
After a handler's body has run, orders hands its events to a dispatcher the
compiler adds, which sends each one to the queue of every subscriber:
]

#code-listing(
  [In orders' `handlers.ts`],
  read("../snippets/chapter-13/emitted/dispatch.ts"),
  lang: "typescript",
)

Each `from Events(E)` service gets an event queue of its own, which the
compiler owns, and its Worker consumes it. The message is signed with the key
for that pair of contexts, as a call between them is signed, and the
subscriber's Worker verifies it, claims the event's id, runs the handler, and
retries a handler that faults before dead-lettering it. Three things follow,
and none of them is obvious from the source.

- *Orders waits for the hand-off, not for the ledger.* The `PUT` that places
  an order answers once the event is on the ledger's queue. A slow or failing
  subscriber doesn't slow or fail the order, but it also means the books may
  not have counted it yet when the `PUT` returns.
- *Delivery is at least once.* A faulting handler is run again, three times by
  default, and then the message goes to a dead-letter queue of its own, which
  Bynk creates and a person can read and redrive. A subscriber's
  `delivery { }` section tunes the retries.
- *`Idempotency` is only as durable as its provider.* On Cloudflare it is
  backed by D1, so claims survive an isolate being recycled and are shared
  between isolates. Under `bynk dev` on Node, and in the browser, it is in
  memory, and a restart forgets every claim.

The subscriber's Worker already skips an event id it has seen, so a redelivery
doesn't double-apply, and the shop's `claim` is the same guard written where
the handler can see it, which an effectful subscriber on the Bundle target
still wants. What delivery doesn't give you is a log to replay from, so a
ledger that had to be right would need another way to recover what it missed.
This one is a running total for the shop's staff, and it can afford to be
approximately right.

#lead-in[
Chapter 12 deployed three Workers. Now there are four:
]

#code-listing(
  [The shop's deploy plan, with the ledger],
  read("../snippets/chapter-13/plan.txt"),
  lang: "text",
  breakable: true,
)

The ledger is the first context here to need a database of its own. Its
`Idempotency` is backed by D1 on Cloudflare, so the plan creates one, named
for the ledger, and applies its two migrations before the Worker is pushed.
Each of the ledger's two subscribers gets an event queue and a dead-letter
queue, created before the ledger is pushed, and the ledger's Worker is
registered as the consumer of the event queues. The ledger deploys before
orders, because a message waits in a queue only as long as its retention, and
the compiler won't let orders send to a queue nothing consumes yet. Orders
creates nothing of its own for them: it only sends, so the plan names the
queues again under it. The ledger's `consumes shop.orders` is there only to
name the events, and a context that only subscribes gets no binding back.
Orders gains a key for the ledger, `BYNK_CALL_TO_SHOP__LEDGER`, which signs
each delivery. The note at the end of the plan is about cost: on Workers Free
the queues' daily allowance caps delivery, so a production event workload
wants Workers Paid.

== What it costs <ix-guide-13-what-it-costs>

An event decouples the emitter from its listeners, and that cuts both ways.
Orders can't tell whether the ledger counted an order, and nothing reconciles
the two. If the books are wrong, the evidence is a message in the ledger's
dead-letter queue.

Nor is order promised. On Workers each event is a message of its own, and a
queue doesn't promise to deliver its messages in the order they were sent, not
even two that one handler emitted. A customer who cancels soon after placing an
order could have the ledger see the cancellation first, and the books would dip
below zero for a moment. The ledger doesn't refuse that with an invariant,
because refusing the cancellation would lose it. A subscriber that needs the
order has to carry it, as a sequence number in the event.

And there is still no log to replay from. A dead-lettered event can be
redriven by hand, but an event the ledger never received can't be reconstructed.

== Where this leaves the shop <ix-guide-13-where-this-leaves-the-shop>

Orders announces what happens to an order, and a ledger keeps the books from
those announcements, with the event's type checked on both sides of the wire
and each delivery signed. Orders doesn't know the ledger exists.

The next chapter puts time into the shop: a sweeper that runs on a schedule and
releases stock held by orders that never finished.
