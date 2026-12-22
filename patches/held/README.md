# Proof-of-concept patches (mkxp-z 720334e)

These patches against mkxp-z PR #255 at commit 720334e (and its libsndfile and PhysFS subprojects) are what
first got RPG Maker games running and playable on a real Xbox Series X: Pokémon Reborn (including online trading)
and Pokémon Insurgence, plus The Witch's House and Ao Oni in headless tests. Several of the problems they fixed
were reported upstream and fixed by mkxp-z's maintainer.

On 2026-12-22 we moved to the maintainer's latest code (f68346c) and started fresh, so the build no longer
applies these. They stay here unchanged, as a record and for reference. If a problem one of them fixed still
shows up on the new code, rebase that patch and move the new version into patches/common/.

What each patch does, in plain English: docs/upstream/patch-guide.md.
