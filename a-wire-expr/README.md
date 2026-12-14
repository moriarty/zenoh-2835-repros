# Unknown wire expr / Unknown token repro (eclipse-zenoh/zenoh PR #2835)

One router and one client session on loopback TCP. The client declares a liveliness
subscriber on `test/**`, then declares a liveliness token on one of 7 keys, keeps it for a
configurable time, drops it, and repeats 3000 times. The test counts the samples the
subscriber receives and `run.sh` counts the error lines in the log.

Error lines counted (log level `error`):

- `Unknown wire expr` (`zenoh::net::routing::dispatcher::face`, `expr.mapping=Receiver`)
- `Unknown token` (`zenoh::net::routing::hat::client::token`)

## Files

- `wire_expr_repro.rs`: the test, copied into `zenoh/src/tests/` by the script.
  Env: `REPRO_ITERS` (default 3000), `REPRO_HOLD_US` (token lifetime in microseconds, default
  500), `REPRO_KEYS` (distinct keys, default 7), `REPRO_LIVE` (default 0, see "Live keys").
- `run.sh`: builds and runs everything in containers, writes `results.md`.
- `results.md`: the tables below, as produced by the script.

## Run

    ./run.sh          # token lifetime matrix: 5 runs per cell, 0, 500 and 5000 microseconds
    ./run.sh 10       # 10 runs per cell
    HOLDS_US="0 100 500 5000" ./run.sh 5
    ./run.sh live     # live-key cases on the PR head (about 15 minutes per run), appends to results.md
    LIVE_CASES="65000:2 65533:3" ./run.sh live    # "<live tokens>:<runs>" list

Optional environment: `DOCKER_ARGS` (extra docker flags, e.g. `--cpus=8 --memory=16g`),
`ZENOH_REPO=<path to a local zenoh clone containing both commits>` (avoids the GitHub clone),
`CARGO_VOL` and `TARGET_VOL_PREFIX` (docker volume names, to reuse caches), `ITERS`.

## Pinned states

- image: `rust:1.97.1@sha256:b1b3c9c0d921d7fa0a6d1f9ec7e4eab87f8c8ec97644c3d791450f131dec813f`
- main: `ad7fd91dfb795b149d9a58c90f3be6a361c001e9`
- PR head: `2f6f3425e6925ad59abbd01878b2e4c80f68ca6a` (fetched by this SHA, or taken from
  `ZENOH_REPO`), merged onto main with `git merge` (clean, no conflicts). The merge commit id
  embeds a timestamp and differs per run (last run: `709fbd952d4bf4589049de00b3e5511bd9409f47`).
- All results below were produced with `ZENOH_REPO` pointing at a local clone that contains
  both commits. The default path (fetching both commits from GitHub by SHA inside the
  container) has not been tested.

Test command inside the container:
`cargo test --locked -p zenoh --lib --no-default-features --features unstable,transport_tcp,test wire_expr_repro -- --nocapture`

## Results: token lifetime (5 runs per cell, 3000 iterations, one machine)

`hold_us` is the time between declaring and dropping a token. `extra` is the number of
samples received beyond the 6000 expected (3000 Put + 3000 Delete); `missing` the number not
received; `undeclared_key` the number of samples whose key was never declared.

| tree | hold_us | run | Unknown wire expr | Unknown token | samples expected/got | extra | missing | undeclared_key |
|---|---|---|---|---|---|---|---|---|
| main | 0 | 1 | 0 | 0 | 6000/11056 | 5056 | 0 | 0 |
| main | 0 | 2 | 0 | 0 | 6000/11110 | 5110 | 0 | 0 |
| main | 0 | 3 | 0 | 0 | 6000/11056 | 5056 | 0 | 0 |
| main | 0 | 4 | 0 | 0 | 6000/11160 | 5160 | 0 | 0 |
| main | 0 | 5 | 0 | 0 | 6000/11135 | 5135 | 0 | 0 |
| main | 500 | 1 | 0 | 0 | 6000/6170 | 170 | 0 | 0 |
| main | 500 | 2 | 0 | 0 | 6000/6166 | 166 | 0 | 0 |
| main | 500 | 3 | 0 | 0 | 6000/6128 | 128 | 0 | 0 |
| main | 500 | 4 | 0 | 0 | 6000/6192 | 192 | 0 | 0 |
| main | 500 | 5 | 0 | 0 | 6000/6172 | 172 | 0 | 0 |
| main | 5000 | 1 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| main | 5000 | 2 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| main | 5000 | 3 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| main | 5000 | 4 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| main | 5000 | 5 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| pr | 0 | 1 | 3000 | 3000 | 6000/6000 | 0 | 0 | 0 |
| pr | 0 | 2 | 3000 | 3000 | 6000/6000 | 0 | 0 | 0 |
| pr | 0 | 3 | 3000 | 3000 | 6000/6000 | 0 | 0 | 0 |
| pr | 0 | 4 | 3000 | 3000 | 6000/6000 | 0 | 0 | 0 |
| pr | 0 | 5 | 3000 | 3000 | 6000/6000 | 0 | 0 | 0 |
| pr | 500 | 1 | 243 | 243 | 6000/6000 | 0 | 0 | 0 |
| pr | 500 | 2 | 247 | 247 | 6000/6000 | 0 | 0 | 0 |
| pr | 500 | 3 | 243 | 243 | 6000/6000 | 0 | 0 | 0 |
| pr | 500 | 4 | 249 | 249 | 6000/6000 | 0 | 0 | 0 |
| pr | 500 | 5 | 251 | 251 | 6000/6000 | 0 | 0 | 0 |
| pr | 5000 | 1 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| pr | 5000 | 2 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| pr | 5000 | 3 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| pr | 5000 | 4 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |
| pr | 5000 | 5 | 0 | 0 | 6000/6000 | 0 | 0 | 0 |

Reading the table:

- On main there are no error lines, but the subscriber receives extra samples at hold 0 and
  500 us (5056-5160 and 128-192 extra). Nothing is missing and no sample has an undeclared key,
  so every extra sample is a second copy of a sample for a declared key (mostly Deletes). Code
  reading suggests the router's echo of the client's own token reaches the client's subscriber
  in addition to the local delivery; this was not traced.
- On the PR head the client releases the key expression id when the token is dropped and sends
  `UndeclareKeyExpr`. The router's echo of the token can still be in flight and refer to that id
  (`mapping=Receiver`), so the client cannot resolve it and logs the two errors (seen in a local
  build with extra tracing, not included here). Every
  iteration fails at hold 0 (3000 of 3000), 243-251 of 3000 (8.1-8.4%) at 500 us, and none at 5 ms. The sample count is exactly 6000 in all PR runs.
- No sample was lost and no sample had an undeclared key in these runs.
- Numbers depend on timing and machine; compare shapes, not exact values.

## Live keys: wrong-key delivery when the id space is nearly full

`REPRO_LIVE=N` first declares N tokens that stay alive on distinct keys, discards their
samples, then runs the loop with a new key per iteration (`test/c0`, `test/c1`, ...). A
connection has 65535 ExprIds. The PR hands out never-used ids first and re-uses released ones
only when no fresh id is left, so reuse of a just-released id needs about 65535 live keys.
With N=65533 there are about 2
spare ids, so an id is re-used within a couple of iterations. In one traced run (a local build
with extra tracing, not included here), the late message from the router then resolved to
whatever key the client had just put on that id.

| tree | live tokens | run | Unknown wire expr | Unknown token | samples expected/got | extra | missing | positional mismatches | first mismatch | duplicated samples |
|---|---|---|---|---|---|---|---|---|---|---|
| pr | 65000 | 1 | 3000 | 3000 | 6000/6000 | 0 | 0 | 0 | `None` | `[]` |
| pr | 65000 | 2 | 3000 | 3000 | 6000/6000 | 0 | 0 | 0 | `None` | `[]` |
| pr | 65533 | 1 | 257 | 257 | 6000/9478 | 3478 | 0 | 5991 | `Some("#3 expected (false, \"test/c1\") got (true, \"test/c2\")")` | `[((false, "test/c100"), 2), ((false, "test/c1000"), 2), ((false, "test/c1001"), 2)]` |
| pr | 65533 | 2 | 251 | 251 | 6000/9392 | 3392 | 0 | 5993 | `Some("#3 expected (false, \"test/c1\") got (true, \"test/c2\")")` | `[((false, "test/c10"), 2), ((false, "test/c100"), 2), ((false, "test/c1006"), 2)]` |
| pr | 65533 | 3 | 236 | 236 | 6000/9509 | 3509 | 0 | 5993 | `Some("#3 expected (false, \"test/c1\") got (true, \"test/c2\")")` | `[((false, "test/c1000"), 2), ((false, "test/c1002"), 2), ((false, "test/c1004"), 2)]` |

Notes on the live table (PR head, hold 500 us, 3000 iterations, 6000 samples expected):

- N=65000 (2 runs): errors on every iteration, but exactly the expected samples: no extra,
  no missing, order preserved (0 positional mismatches in both runs). This is an observed
  result for these 2 runs, not a guarantee: a late message can arrive several hundred
  iterations after the id was released.
- N=65533 (3 of 3 runs reproduced): 3392-3509 extra samples, nothing missing, and about 5990 of
  6000 positions differ from the expected sequence. Each listed key was delivered twice
  although it was declared once (`duplicated samples` column, first three shown). `first
  mismatch` shows expected vs delivered at the first position that differs: the sequence is
  already out of order at its fourth sample (a Put of `test/c2` where the Delete of `test/c1`
  was expected). The columns do not show which key the router meant. In one run of a local build with
  extra tracing (not included here, and not one of the three runs above), the router's echo
  for a token on `test/c0` (client id 65535) was resolved by the client as `test/c624`,
  because the client had meanwhile re-used id 65535 for `test/c624`. In that run, of the 2918
  echoes that named a client id for the loop tokens, 1200 resolved to another key and 1718
  were unknown.
- Declaring the 65k tokens takes about 15 minutes per run.
- Samples are not lost in any run. Extra and duplicated samples are not by themselves a sign
  of wrong-key resolution: main has them too (see the matrix above), and in our tests main +
  #2835 + eclipse-zenoh/zenoh#2912 at 65533 live keys showed 4098-4250 extra samples per run (6 runs, 3 of them traced)
  while a traced build resolved every token declaration to the sender's key.
