---
name: check-git-outpost-before-pr-review-ci-push-or-sync
description: 用户明确要求使用 Git Outpost 或 gop，或需要从本地分支定位当前 PR、查 CI 和 review、同步或发布分支时，判断是否加载 Git Outpost Skill。
---

仅在以下两种情况下加载同级安装的 `$using-git-outpost`。

1. 用户明确要求使用 Git Outpost 或 gop，直接加载。
2. 目标工作区是 outpost，且当前操作依赖它与源仓库的关系。例如，从本地分支定位当前 PR 及其 CI 或 review，或经源仓库同步、发布分支。

第二种情况下，若工作区角色未知，先运行一次 `gop --no-color -C <checkout> status`。仅在结果为 `context: outpost` 时加载，并复用这份报告。

普通文件读写、运行命令或本地 commit 本身无需判断工作区角色。其他情况由 Agent 自行选择工作方式。
