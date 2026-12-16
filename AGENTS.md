# Notes for agents and contributors

This repository holds the D1MiniDev board's documentation, enclosure models, sample ESPHome
configurations and QC test firmware. There is no build or test suite.

## Commits and attribution

- No AI attribution anywhere: not in commit messages, pull request, issue or release text,
  code comments or workflow comments. That means no co-author trailers naming an assistant,
  no "generated with" footers and no session links.
- Commits use GitHub's noreply address (the configured identity), never a personal address.
- Turn the hooks on once in every new clone: `git config core.hooksPath .githooks`. The
  `commit-msg` and `pre-push` hooks run `scripts/attribution-check.sh`.
- The Attribution workflow (`.github/workflows/attribution.yml`) runs the same check on every
  push and pull request.
