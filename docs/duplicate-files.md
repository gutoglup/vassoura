# Are duplicate files worth offering?

Investigation for [issue #232](https://github.com/gutoglup/vassoura/issues/232),
2026-12-31. Nothing here removes anything, and the app does not change.

## Recommendation

**Do not build duplicate-file detection.** The decision rule agreed in the issue
was: build only if, on most Macs tested, at least 5 GB really come back and
people know which copy to keep. Only one Mac was measured, and that Mac is a
development machine, not a Mac tested with its owner's consent, so the rule
cannot be met. Under the rule, the answer is to close it.

What the test did show is that APFS clones can be told apart, and that the
cost of hashing is low enough to be feasible. Neither is enough to build a
feature on, because the value (question 1) is still unknown.

## What was answered, and what was not

| # | Question | Answer |
| --- | --- | --- |
| 1 | How much would really come back? | **Not measured on real data.** Only on test files: see below. |
| 2 | How much is in files of 500 MB or more? | **Not measured.** The test files were 200 MB, and no real Mac was scanned. |
| 3 | Can clones be told apart? | **Yes, with `getattrlistbulk`**, on test files. See below. |
| 4 | How long does it take? | **Measured on test files only.** See below. |
| 5 | Could a person tell which copy to keep? | **Not measured.** Test copies are identical by construction. |

## How it was measured

- A development Mac with an APFS volume, macOS 26 (Darwin 25.6.0). No other
  Mac was scanned, and no owner was asked.
- Four test files of 200 MB were made in a temporary folder outside the
  repository, then deleted:
  - `orig.bin`: random data.
  - `clone_full.bin`: an APFS clone of it, unchanged.
  - `clone_changed.bin`: an APFS clone, then 10 MB of it overwritten.
  - `copy_data.bin`: an independent copy with the same bytes (not a clone).
- The read-only probe is `scripts/clone-probe/clone-probe.c`. It walks a folder
  with `getattrlistbulk`, and prints totals only.

## Clones: ATTR_CMNEXT_CLONEID and ATTR_CMNEXT_PRIVATESIZE

Results of the probe on the four test files:

| Measure | Value |
| --- | --- |
| Files | 4 |
| Files sharing a clone id with another file | 2 (`orig.bin`, `clone_full.bin`) |
| Clone groups | 1 |
| Private bytes (not shared with any other file) | 210 MiB: `copy_data.bin` 200 MiB, `clone_changed.bin` 10 MiB |

What this means:

- An unchanged clone shares its clone id with the file it was copied from, and
  its private size is 0. It is recognised as a clone, and it takes no space.
- A clone changed later **loses** the shared clone id. The probe did not group
  `clone_changed.bin` with `orig.bin`, even though most of its blocks are still
  shared. Its private size (10 MiB) is the exact amount it now takes on its own.
- A real copy has its own id and its full size as private bytes.
- So `ATTR_CMNEXT_PRIVATESIZE` is the reliable number for "what goes if this
  file goes". The clone id only says a group exists, and misses changed clones.

`getattrlist` rejects the `ATTR_CMNEXT_*` bits (`EINVAL`), so the probe uses
`getattrlistbulk`, which accepts them.

## Time, on the test files

Warm cache, one run each, on the same Mac. Figures are for these four files only.

| Step | Time |
| --- | --- |
| Walk and sizes, with the probe | 0.34 s (4 files) |
| First 1 MB of one file, SHA-256 | 0.06 s |
| Full SHA-256 of all four files (800 MB read, 200 MB of it twice) | 2.6 s |

A real folder is larger and colder, so these are a lower bound, not an estimate.
The comparison the issue asked for (sizes, then a small part, then everything)
was not run on a real folder, so the speed-up from the early steps is unknown.

## What is not measured

- Any real folder, and any Mac other than the development Mac.
- How much space comes back after removing duplicates, excluding clones, hard
  links and what Sweep already suggests (question 1).
- Large files of 500 MB or more on real data (question 2).
- Whether a person can choose the copy to keep, in real cases (question 5).
- Hard links, which the probe does not count.

## If this is reopened

Measure first, on Macs whose owners agree, with only totals kept. Start from
question 1, because the other answers depend on it. The probe is a starting
point; it does not compute the reclaimable total, so that step would also need
a hash of each size group.
