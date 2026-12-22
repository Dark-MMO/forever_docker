# Patches applied to ForeverCore

Put `*.patch` files (git diffs against the TrinityCore tree) here and the Dockerfile applies them, in name order,
right after fetching the source. Keep this folder in the repository (it holds a `.gitkeep`): the Dockerfile copies it.

For every patch, the build does one of three things:

- the patch applies cleanly: it is applied;
- the patch is already in the source (a reverse apply works): it is skipped, with `SKIP (already in source)` in the log;
- neither: the build stops with `FAILED (conflicts with source): <file>`. ForeverCore probably fixed the same thing in
  its own way, so check its source, then delete the patch or rebase it.

**There are no active patches.** The three this project used (surname handling and party invites, the 1.60 contact
list request, 360 action bar slots) are all in ForeverCore now.
