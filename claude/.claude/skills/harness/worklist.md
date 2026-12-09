# The worklist

`.agent/worklist.json` is the single answer to "what is left, and how would I
know it was done".

JSON rather than Markdown on purpose: Anthropic found models markedly less
willing to quietly edit or overwrite a JSON file than a prose checklist. Keep it
machine-shaped for the same reason — a runner script needs to count the
remaining items without a model in the loop.

## Shape

```json
{
  "goal": "One sentence: what done looks like for this whole effort.",
  "verify": "make check && ./scripts/dev --smoke",
  "items": [
    {
      "id": "auth-login-form",
      "category": "functional",
      "priority": 1,
      "description": "A user with valid credentials can log in from /login and lands on /dashboard.",
      "steps": [
        "Start the app with the verify command",
        "Visit /login and submit a seeded email and password",
        "Assert the browser is on /dashboard and the header shows the user's name"
      ],
      "passing": false
    }
  ]
}
```

| Field | Notes |
| --- | --- |
| `goal` | One sentence. If it needs a paragraph, it is more than one harness. |
| `verify` | The exact shell command from step 3 of the session protocol. One command. |
| `id` | Kebab-case, stable. It goes in commit messages and progress entries. |
| `category` | Free, but keep the set small — `functional`, `ux`, `perf`, `infra`. Only for sorting. |
| `priority` | Lower runs first. Ties broken by position in the array. |
| `description` | The observable behaviour, in one sentence, from outside the code. |
| `steps` | The acceptance test. See below. |
| `passing` | Starts `false`. Flipped only by a session that ran `steps` end to end. |

## Decomposing

- **One item is one observable behaviour**, verifiable without reading the
  source. "Refactor the auth module" is not an item; "a logged-out user hitting
  /dashboard is redirected to /login" is.
- **Size it to one session, generously.** If an item plausibly needs two, it is
  two items. Erring small costs a handoff; erring large costs a half-finished
  feature nobody can see the state of.
- **`steps` must be followable by a stranger** with no memory of the plan —
  because that is exactly who runs them. Name routes, fixtures, and the thing to
  assert on. If you cannot write the steps, the item is not understood well
  enough to start.
- **Do not encode ordering as prose.** If B needs A, give A the lower priority
  and say so in A's description.

200+ items is normal for a greenfield build. A migration or a backlog in an
existing repo is usually 10–40, and only the outstanding work belongs in it.

## Reading it from a script

```sh
jq -r '[.items[] | select(.passing == false)] | length' .agent/worklist.json
jq -r '[.items[] | select(.passing == false)] | sort_by(.priority)[0]' .agent/worklist.json
jq -r '.verify' .agent/worklist.json
```

The second is the next item, and is exactly what step 4 of the session protocol
selects.
