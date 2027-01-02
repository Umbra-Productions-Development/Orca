# Issue tracker: GitHub

Issues live in GitHub Issues; use the `gh` CLI for all operations. Specs don't: a spec is an OpenSpec change under `openspec/changes/`, usually named `orca-<issue>-<slug>`. Link it from its issue: comment the change's path there.

## Conventions

- **Create an issue**: `gh issue create --type <type> --label "area:<area>" --title "..." --body "..."`. Use a heredoc for multi-line bodies.
  - Type: `Bug`, `Feature`, `Task`, `Docs` or `Integration`.
  - Labels: at least one `area:*`, plus `platform:*` when only one platform is affected. `gh label list` has them all.
  - Not checked by a maintainer yet: add `needs-triage`, and set no milestone and no Priority.
  - Accepted, but what exactly to do still needs clarification: add `explore` and set the Priority, but no milestone.
  - Accepted and clear: set the milestone (`--milestone`) and the Priority.
  - Priority (`Urgent`, `High`, `Medium` or `Low`) is an organization issue field with no `gh issue` flag. Set it in the web UI, or with `gh api --method POST repos/{owner}/{repo}/issues/<number>/issue-field-values -F 'issue_field_values[][field_id]=<id>' -f 'issue_field_values[][value]=High'`, where `<id>` comes from `gh api orgs/{owner}/issue-fields --jq '.[] | select(.name == "Priority") | .id'`.
- **Read an issue**: `gh issue view <number> --json number,title,body,labels,comments`.
- **List issues**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'` with appropriate `--label` and `--state` filters.
- **Make an issue a sub-issue of a parent**: `gh issue create --parent <parent> ...`, or `gh issue edit <parent> --add-sub-issue <child>` afterwards (`gh` 2.94+). Older `gh`: `gh api --method POST repos/<owner>/<repo>/issues/<parent>/sub_issues -F sub_issue_id=<child-db-id>` (the child's numeric database id: `gh api repos/<owner>/<repo>/issues/<n> --jq .id`). Without sub-issues, put `Part of #<parent>` at the top of the child body.
- **Blocking**: `gh issue create --blocked-by <blocker>,<blocker> ...`, or `gh issue edit <number> --add-blocked-by <blocker>` afterwards.
- **Comment on an issue**: `gh issue comment <number> --body "..."`
- **Apply / remove labels**: `gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **Close**: `gh issue close <number> --comment "..."`. For `wontfix`, add `--reason "not planned"`; its board Status must then be `Closed`, not `Done`, which means merged. Check it after closing and correct it with the `gh project item-edit` command in `docs/agents/triage-labels.md`, using `--value Closed`.

Infer the repo from `git remote -v`; `gh` does this automatically when run inside a clone.

## Pull requests as a triage surface

**PRs as a request surface: no.** _(Set to `yes` if this repo treats external PRs as feature requests; `/triage` reads this flag.)_

GitHub shares one number space across issues and PRs, so a bare `#42` may be either: resolve with `gh pr view 42` and fall back to `gh issue view 42`.

## When a skill says "publish to the issue tracker"

Create a GitHub issue as in **Create an issue** above. For a spec, write the OpenSpec change instead and link it from the issue.

## When a skill says "fetch the relevant ticket"

Read it as in **Read an issue** above.
