---
name: github-push-is-release
description: crdc-arrests work goes on Gitea branches with manually merged PRs; pushing main to GitHub is a release
metadata:
  type: feedback
---

Do all work on feature branches pushed to Gitea (`origin`), open a Gitea PR per branch, and never merge PRs yourself or commit to `main`. Pushing `main` to GitHub (`git push github`) is a release, and only happens when Jared asks.

**Why:** Jared, 2026-09-29: "I don't want to be pushing live to Github during this work until we have merged the local dev work into main. Consider pushing to Github main as a 'release'… PRs that get manually merged and serve as human review points." GitHub is the public copy.

**How to apply:** Remotes were reconfigured on efron and euler the same day. `origin` is now Gitea only (the GitHub push URL was removed), and `github` has `remote.github.push = refs/heads/main:refs/heads/main`. On a new machine, `ncdata clone` does not recreate the `github` remote, so check `git remote -v` before pushing. Branch naming is `<type>/<issue>-<slug>`. See [[pm-vs-docs]].
