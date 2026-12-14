# zenoh #2835 reproductions

Reproductions for [eclipse-zenoh/zenoh#2835](https://github.com/eclipse-zenoh/zenoh/pull/2835), which reclaims expression ids to fix [#2825](https://github.com/eclipse-zenoh/zenoh/issues/2825), and for its interaction with [#2912](https://github.com/eclipse-zenoh/zenoh/pull/2912). Everything builds from public sources in containers.

| Folder | What it shows |
|---|---|
| [`a-wire-expr/`](a-wire-expr/) | Pure zenoh, one client and one router. With #2835, fast declare/drop cycles log `Unknown wire expr` / `Unknown token`, and near id exhaustion a reused id can resolve to the wrong key. With #2835 + #2912, neither happens. |
| [`b-ros-churn/`](b-ros-churn/) | Stock ROS 2 with rmw_zenoh, a node that creates and destroys entities in a loop. Router and process memory grow without #2835 and stay flat with it. |

Each folder's README has the exact commits, commands and results.
