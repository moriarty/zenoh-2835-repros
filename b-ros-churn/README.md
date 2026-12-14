# ROS 2 entity churn vs rmw_zenoh router memory (eclipse-zenoh/zenoh#2825, fix in #2835)

Minimal reproduction on the stock `ros:lyrical` image. A node with one publisher and one
subscription is created and destroyed every 2 s (unique node name and topic each time), next
to a long-lived listener node, with `rmw_zenohd` as the router. RssAnon + VmSwap of the
router, the churn process and the listener are sampled every 15 s.

Everything here is public: upstream zenoh, upstream rmw_zenoh, the Ubuntu/ROS apt packages.

## Results (30 min after a 3 min warm-up, period 2 s, 991 churn cycles per run including the warm-up)

Slope = least-squares fit of RssAnon + VmSwap vs time after warm-up, +-1 standard error.

| variant | rmw_zenohd MiB/h | rmw_zenohd MiB (warm-up end / end) | churn process MiB/h | churn MiB (warm-up end / end) | listener MiB/h | listener MiB (warm-up end / end) |
|---|---|---|---|---|---|---|
| 1 apt `ros-lyrical-rmw-zenoh-cpp` 0.10.8 | 130.42 (+-0.02) | 8.1 / 73.4 | 139.02 (+-0.06) | 10.0 / 79.5 | 121.43 | 9.2 / 69.9 |
| 2 source, same upstream commits, unpatched | 130.36 (+-0.02) | 8.1 / 73.4 | 139.00 (+-0.06) | 10.0 / 79.5 | 121.40 | 9.3 / 70.0 |
| 3 source, zenoh with #2835 applied | 0.06 (+-0.00) | 1.9 / 2.0 | 1.53 (+-0.01) | 3.4 / 4.2 | 0.18 | 3.6 / 3.7 |

Variants 1 and 2 are indistinguishable, as expected (same zenoh commit; the slopes differ only in
the second decimal, from separate runs). The listener column is computed from the same CSVs with
the same fit (no standard error shown). In variant 3 the router
is flat after the first minutes and the churn process grows about 0.8 MiB over the run (3.40 to 4.17 MiB)
(1.5 MiB/h by the fit, small compared with the unpatched run). VmSwap was 0 throughout.
`results/plot.png` shows the curves, `results/*.csv` the raw samples, `results/summary.md`
the router and churn columns of the table above (the listener columns were added afterwards from
the same CSVs). The listener logs every 10th message; its last log line shows at least 990 of 991 published
messages received in every run; the router
log had 0 `ERROR` lines in every run.

Not measured: one run per variant (no repeats), one machine, a single churn rate (2 s),
no heap profiler, so the growth is attributed to the zenoh change only by the A/B difference.
The patched variant also includes two follow-up fixes that are part of the PR.

## Pinned versions

- rmw_zenoh: tag 0.10.8, `6bc70ae5a7d0138133b456b188f429fa124054b1`
- vendored by its `zenoh_cpp_vendor`: zenoh-c `07b0d432121933cb368528153df000463292635d`
  (1.10.1 + fixes), zenoh-cpp `1e343e61b92a73af3bc247c178214bcc1042c34c`, and zenoh
  `9fcd9cb5d364192c3e8a27e66de76f4bc750d1d5` (from zenoh-c's `Cargo.lock`)
- apt (variant 1), in image `ros:lyrical`: `ros-lyrical-rmw-zenoh-cpp 0.10.8-1resolute.20261124.140026`,
  `ros-lyrical-zenoh-cpp-vendor 0.10.8-1resolute.20261103.145446`. Its `libzenohc.so` carries
  the path of a `9fcd9cb` zenoh checkout, which suggests the same zenoh commit as variants 2 and 3
  (the near-identical slopes of stock and source-unpatched agree).
- PR eclipse-zenoh/zenoh#2835 head `2f6f3425e6925ad59abbd01878b2e4c80f68ca6a`: three commits
  (`296ca98a3`, `d17be5c89`, `2f6f3425e`) on top of `74051d0`. They cherry-pick cleanly onto
  `9fcd9cb`; the resulting diff is identical to the PR's own three-commit diff and is saved as
  `patches/zenoh-pr2835-on-9fcd9cb5.patch`. Not the whole PR-head tree: main moved between
  `9fcd9cb` and the PR base, and only the PR's own changes are applied here.
- Toolchain in the image: cargo/rustc 1.93.1 (`versions/`). Host: 24 cores, Docker, 8 CPU and
  16 GB limits per container.

## Run it

Note: `build.sh` and `run.sh` were edited after the measured runs and have not been re-run end
to end since (see Caveats). The commands below are what the edited scripts do.

Needs Docker with network access to GitHub (shallow fetches of pinned commits only: depth 1, and
depth 60 for the PR head so the cherry-pick parents exist), crates.io and apt.

    ./build.sh source-unpatched      # about 6 min (zenoh-c compile dominates)
    ./build.sh patched               # about 6 min
    ./build.sh stock                 # about 1 min (apt)
    ./run-all.sh                     # source-unpatched, patched, stock; about 100 min
    # or one variant:  ./run.sh <variant> [warmup_s=180] [duration_s=1800] [period_s=2] [tag]
    python3 analyze.py 180 results/stock.csv results/source-unpatched.csv results/patched.csv

`analyze.py` needs numpy and matplotlib. A higher churn rate (not run for the results above): `./run.sh patched 180 1800 0.5 fast`.

Every container, network and volume gets the Docker label `$LABEL` (default `repro=zenoh-churn`), so
`docker ps -a --filter label=repro=zenoh-churn` finds them for cleanup. Each container is capped at
8 CPUs and 16 GB (`CAPS` in `env.sh`).

## Layout

- `churn_pkg/`: `churn` (create/destroy a node with a publisher, a subscription and a publisher
  to `/listen` every period) and `listener` (long-lived, subscribes `/listen`, `/listen_b`).
- `run.sh`: starts `rmw_zenohd` in one container, then the listener and the churn node in
  separate containers that share the router container's network namespace (a single-host
  layout: peers reach the router on localhost:7447, stock rmw_zenoh configs, no overrides),
  with `ROS_DOMAIN_ID=77` and `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST`. The container
  network is private; no host networking.
- `sampler.sh`: reads `RssAnon` and `VmSwap` from `/proc/<pid>/status` of each main process.
- `build.sh`, `mk-mirror.sh`, `env.sh`, `Dockerfile`: build recipes (below).

## Build recipe for the patched variant

1. Fetch the pinned commits with depth-1 fetches: rmw_zenoh 0.10.8, zenoh `9fcd9cb`, and the
   PR head `2f6f342` (depth 60 so the cherry-pick parents exist).
2. In a zenoh checkout at `9fcd9cb`: `git cherry-pick 296ca98a3 d17be5c89 2f6f3425e`.
3. Mount that checkout in the build container and add `/ws/.cargo/config.toml` with a
   `[patch."https://github.com/eclipse-zenoh/zenoh.git"]` table that maps every workspace crate
   (`zenoh`, `zenoh-buffers`, ... `zenoh-util`) to its path in the checkout. `build.sh` generates it.
   Cargo applies a config found in any parent directory of the build dir (`/ws/build/...`).
4. zenoh-c's build runs a second cargo project with `--offline`, which needs zenoh in cargo's
   git cache. `build.sh` seeds it with a throw-away crate that depends on
   `zenoh` (git, branch `main`) while git `insteadOf` points GitHub's zenoh URL at the checkout
   (branch `main` is set to the checkout's HEAD).
5. `colcon build --symlink-install --packages-up-to rmw_zenoh_cpp churn_repro` in
   `ros:lyrical` plus build tools. `zenoh_cpp_vendor` builds zenoh-c with the patched crates.
   The build log shows `Compiling zenoh v1.10.1 (/zenoh/zenoh)` and `face.rs` of the patched
   checkout contains the new `ExprIdAllocator`.
6. Variant 2 uses the identical recipe with no cherry-pick, so both source variants go
   through the same cargo patch path.
7. `mk-mirror.sh` creates depth-1 local mirrors of zenoh-c and zenoh-pico (the commits
   `zenoh_cpp_vendor` and the zenoh-cpp submodules ask for) and `build.sh` redirects the GitHub
   URLs to them with git `insteadOf` and `protocol.file.allow=always`. This only avoids slow
   full clones; the content is the same pinned commits.

## Caveats

- `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST` and the shared network namespace follow the
  stock single-host layout. Separate namespaces without a router that brokers between peers
  did not deliver messages in a trial, so that layout was not used.
- The churn node sleeps 200 ms before and after publishing so discovery can happen; the
  period is therefore bounded below by about 0.5 s.
- After the runs that produced these numbers, `build.sh` was edited (mirror step moved into
  `mk-mirror.sh`), and `build.sh` and `run.sh` were edited to rename the package, images and
  Docker label (package `churn_repro`, images `zenoh-churn-*`, label `repro=zenoh-churn`). The edited
  scripts were syntax-checked and `mk-mirror.sh` was run alone, but nothing was re-run end to end.
