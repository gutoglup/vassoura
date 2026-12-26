# Which jobs make the disk grow?

Investigation for [issue #74](https://github.com/gutoglup/vassoura/issues/74),
2026-12-26. Nothing here removes anything.

## Recommendation

**Do not build per-job attribution.** The app can measure *what grew* well, but
only *when*, never *who*. With one job on a quiet Mac the two look the same;
otherwise the number is wrong, and nothing in the measurement says so.

If something is built, make it smaller: **"what grew since the last scan"**,
folder by folder, with the jobs that ran in that period listed beside it, never
as its cause. It works in any language and needs no rule per tool.

## How it was measured

An Apple M1 with 16 GB, macOS 26.6.1. No runner is installed on it, so the jobs
were **made up**: shell scripts that write below one temporary folder. None
downloaded anything. A temporary test ran them and used the app's own scanner,
index and FSEvents reading: scan, save, run the job, update the index from the
history, scan again. The test is not part of the repository.

## Growth of one job

Second of two runs; the folder growth was the same in both.

| Job | Took | Growth by scan and by index | Fall in free space | Index update |
| --- | --- | --- | --- | --- |
| `swift build`, 40 files | 7.5 s | 70.7 MB | 73.2 MB (83.7 in the first run) | 0.52 s, 804 folders |
| `clang`, 120 files | 3.6 s | 1.0 MB | 1.2 MB | 0.07 s, 4 folders |
| `python3 -m venv` | 2.2 s | 19.5 MB | 20.5 MB | 0.18 s, 204 folders |
| A tool no rule knows | 0.5 s | 150.0 MB | 150.1 MB | 0.03 s, 6 folders |
| APFS clone of a 200 MB file | 0.01 s | **200.0 MB** | **0.1 MB** | 0.03 s, 4 folders |

- The updated index agreed with a new scan in every case.
- The update was run after each job had ended: the history kept what changed
  while nothing was watching.
- The folder of the unknown tool came out as the one that grew, with no rule.
- A clone counts in full and takes almost no space. The scanner already marks
  such sizes as approximate; a ranking of jobs would have to say it too.

## Where attribution fails

| Case | Real growth of the job | What a time window gives it |
| --- | --- | --- |
| `swift build` while the unknown tool runs | 70.7 MB | 220.7 MB, and the other job gets the same |
| `clang` while a 120 MB file is saved by hand | 1.0 MB | 121.0 MB |

- **The Mac in use.** The error is whatever else was written, with no limit.
  Sampled for four minutes in light use, with no experiment running, free space
  moved by 6.6 MB in all, and by up to 4.3 MB in 30 seconds. That is small only
  because nothing large was being written.
- **Two jobs at once.** Their folders can be told apart only where each job has
  its own. What they share, such as package caches, can't be split. FSEvents, as
  the app reads it, names folders, not processes.
- **The app closed.** The history still names what changed, but the sizes to
  compare with are those of the last index, not of the moment the job started.
  The growth then covers everything since. The hooks only leave a note, and
  making them measure would slow every job down.
- **Deletions.** A job that removes 1 GB and writes 1 GB shows no growth.

## Cost

- Updating the index took between 0.03 and 0.54 seconds here.
- A full scan of `Xcode.app` (137,466 files, 30,088 folders, 4.3 GB) took 0.5 to
  0.7 seconds, probably with the file system cache warm. A home folder was not
  scanned, so its time is not known.
- Above 5,000 changed folders the index asks for a full scan. A 40-file
  `swift build` already changed 804, so a large build may well pass the limit.

## What the smaller feature would need

- Keep the folder sizes of an earlier moment: today an update overwrites them.
- A list of the folders that grew most, with approximate sizes marked.
- The jobs from the runner notes in that period, labelled as "ran in this
  period".

## Not measured

- A real runner, `xcodebuild`, Gradle, npm, Docker (which grows inside its disk
  image, where a folder scan sees one file).
- A busy Mac, and a period of days.
