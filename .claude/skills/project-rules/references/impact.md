# How far a change is checked, by place

A file matching any core line is core; one matching only light lines is light; a file no line
covers is judged by whoever builds the change. Core files that run are broken on purpose before
the merge; light logic is broken in the daily pass, as `project-rules` says.

## Core

- `Server/**` core — sign-in, personal data on its way to a model, and money
- `Packages/**/Storage/**` core — stored formats
- `Packages/**/Consent/**` core — what is sent out, booked, or shared only with a yes
- `scripts/check` core — decides what may merge
- `.github/workflows/**` core — decides what may merge, and deploys the server

## Light

- `App/**` light — the app's entrance and its settings
- `Packages/**` light — screens, and logic the daily pass breaks
- `**/*.md` light — documents
