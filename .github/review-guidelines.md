# Review guidelines for *Building with Bynk*

These are the maintainers' notes for reviewing a pull request here. The
repository is the source of a print-first guide to Bynk for TypeScript and
Cloudflare developers, typeset with Typst. It teaches by building one service,
the shop (`bynk-lang/shop`), a chapter at a time. Most pull requests change
chapters, snippets or the notes, so a change is judged as teaching and as
evidence. `REVIEWING.md` says what readers are asked to look for; these notes
are the same priorities for a pull request.

Skip what CI already enforces. Every listing, diagnostic, test run, HTTP
transcript, deploy plan and excerpt of generated code is produced by the real
toolchain and held by the gates in the README ("Keeping the listings true"):
`bynk check` against `snippets/EXPECTATIONS.tsv`, `bynk fmt --check`, the emit
gate's `tsc --strict`, `bynk test`, `bynk dev` responses, generated files,
`bynk deploy --dry-run` plans, and the issues appendix. Read the diff for what
those gates can't see.

## The reader

An experienced TypeScript or Cloudflare developer who has written a Worker,
knows what a Durable Object and a Service Binding are for, and has used
`wrangler`, but need not have decided to adopt Bynk (`notes/brief.md`). The
book doesn't explain the platform; it maps each Bynk construct to what the
reader would otherwise write by hand.

## What matters most, in order

1. **Does it teach?** Flag where a reader would get lost: a construct used
   before it is shown, a step that skips what the chapter hasn't taught, or a
   term not explained where it first appears.
2. **Are the comparisons fair?** Each chapter opens with the TypeScript a
   reader would otherwise write. Flag hand-written code that is a straw man,
   or isn't what an experienced Workers developer would write.
3. **Are the costs honest?** Each chapter ends with *What it costs*. Flag one
   that is too kind or too harsh, or misses a real price of the construct.
4. **Is it accurate about Cloudflare?** Claims about Durable Objects, Service
   Bindings, Wrangler, `workers.dev`, queues and cron must be right; the deploy
   account in chapter 12 is checked by hand, not by CI.
5. **Pace.** A chapter that is too long for one concept, or in the wrong
   place in `notes/outline.md`.
6. **Prose.** Unclear sentences, jargon before it is defined, and anything
   that reads as marketing.

Exact Bynk syntax is the online Bynk Book's job; link there rather than
restating it.

## The shop and the listings

- **One evolving system.** Names, types and behaviour carry from chapter to
  chapter; `notes/source-map.md` says where each chapter's code lives. Flag a
  contradiction of an earlier chapter.
- **The deliberate bug.** From chapter 8 to chapter 14 the shop charges the
  unit price, not the order's total; chapter 15 finds and fixes it. Don't flag
  it, but do flag a change that fixes it early or breaks the setup.
- **Listings are printed from the snippets**, and several chapters slice them
  by hard-coded line ranges (`source-lines(path, start, end)`). A change that
  shifts a snippet's lines must re-derive every range that slices it in the
  same pull request: a shifted range prints the wrong lines while the build
  still passes.
- **Quoted output** (runs, responses, plans, generated code) is regenerated as
  `snippets/TRANSCRIPTS.tsv` says, never edited by hand. A chapter-to-chapter
  diff is made with `scripts/make-book-diffs.sh`.
- **Cited Bynk issues** appear in the issues appendix. When the pin moves, a
  fixed issue loses its workaround and its citation (`notes/brief.md`,
  "Moving the pin").

## The pin

`BYNK_VERSION`, `bynk-version` in `metadata.typ`, and the `bynk-pin` marks in
`REVIEWING.md` and the README move together, through the canary's pull request,
once the manuscript still describes the release. A hand-edited pin needs a
reason, and the prose that describes the old release (workarounds, cited
issues, chapter 12's deploy account) is swept in the same change.

## Prose and typesetting

- British English (`en-GB`), and sentence case for titles and headings.
- Chapter files describe meaning, not page geometry; a new visual component
  belongs in `template.typ`, shared in style with *Architecture that
  compiles*.
- `notes/` is editorial planning: hold it to accuracy, not to the book's style.
- The prose is all rights reserved and the code MIT or Apache-2.0
  (`RIGHTS.md`); flag prose or artwork copied in from elsewhere.

## Severity here

- **Blocking:** a false claim about Bynk or Cloudflare, a listing or quoted
  output that doesn't match what the toolchain produces, a shifted
  `source-lines` range, a hand-edited transcript, or a chapter that uses what
  it hasn't taught.
- **Should fix:** an unfair TypeScript comparison, a *What it costs* that
  isn't honest, a term used before it is explained, a pin moved without its
  prose, or a contradiction of an earlier chapter.
- **Nit:** wording, rhythm, typography and small style points. Keep these few.
