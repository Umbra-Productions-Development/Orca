# Triage Labels

The skills speak in terms of five canonical triage roles. This file maps those roles to this repo's issue tracker. Only the first two are labels; the "Orca Ticket Tracker" board and the close reason carry the rest.

| Role in the skills | In our tracker                                          | Meaning                                      |
| ------------------ | ------------------------------------------------------- | -------------------------------------------- |
| `needs-triage`     | label `needs-triage`; no milestone and no Priority      | Not checked yet: may be planned or discarded |
| `needs-info`       | label `needs-info`                                      | Waiting on reporter for more information     |
| `ready-for-agent`  | board Status `Ready`, without `needs-triage`            | Fully specified: can be picked up            |
| `ready-for-human`  | board Status `Ready`, with a comment saying why a human | Fully specified, needs a human               |
| `wontfix`          | closed as not planned                                   | Will not be worked on                        |

The labels `ready-for-agent`, `ready-for-human` and `wontfix` don't exist here; don't create them.
