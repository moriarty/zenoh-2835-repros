// SPDX-License-Identifier: EPL-2.0 OR Apache-2.0
// Repro for "Unknown wire expr" / "Unknown token" error logs.
// One router, one client session that both subscribes to liveliness on `test/**` and
// declares/drops liveliness tokens. Error lines are counted by run.sh from the log output.
// Env: REPRO_ITERS (default 3000), REPRO_HOLD_US (token lifetime in microseconds, default 500),
//      REPRO_KEYS (number of distinct keys cycled, default 7).
//      REPRO_LIVE (default 0): number of extra tokens kept alive on distinct keys before the loop,
//      and the loop then uses a new key per iteration. With a value close to 65535 the client
//      has almost no free ExprId left, so released ids are re-allocated immediately.
use std::{collections::HashMap, time::Duration};

use zenoh_config::WhatAmI;

use crate::{sample::SampleKind, Config, Session};

async fn open(mode: WhatAmI, endpoint: &str) -> Session {
    let mut config = Config::default();
    config.set_mode(Some(mode)).unwrap();
    config.scouting.multicast.set_enabled(Some(false)).unwrap();
    config.scouting.gossip.set_enabled(Some(false)).unwrap();
    let endpoint = endpoint.parse().unwrap();
    if mode == WhatAmI::Router {
        config.listen.endpoints.set(vec![endpoint]).unwrap();
    } else {
        config.listen.endpoints.set(vec![]).unwrap();
        config
            .connect
            .endpoints
            .set(vec![zenoh_config::EndPoints::Single(endpoint)])
            .unwrap();
    }
    crate::open(config).await.unwrap()
}

fn env(name: &str, default: u64) -> u64 {
    std::env::var(name)
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(default)
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn wire_expr_repro() {
    zenoh_util::try_init_log_from_env();
    let iters = env("REPRO_ITERS", 3000);
    let hold_us = env("REPRO_HOLD_US", 500);
    let keys = env("REPRO_KEYS", 7);
    let live = env("REPRO_LIVE", 0);

    let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let endpoint = format!("tcp/127.0.0.1:{}", l.local_addr().unwrap().port());
    drop(l);
    let router = open(WhatAmI::Router, &endpoint).await;
    let client = open(WhatAmI::Client, &endpoint).await;
    let sub = client
        .liveliness()
        .declare_subscriber("test/**")
        .with(flume::unbounded())
        .await
        .unwrap();

    let mut held = Vec::new();
    for j in 0..live {
        held.push(
            client
                .liveliness()
                .declare_token(format!("test/live/{j}"))
                .await
                .unwrap(),
        );
    }
    // Discard the samples of the live tokens (local delivery and echoes).
    while let Ok(Ok(_)) = tokio::time::timeout(Duration::from_secs(3), sub.recv_async()).await {}

    let mut expected: Vec<(bool, String)> = Vec::new();
    let mut got: Vec<(bool, String)> = Vec::new();
    for i in 0..iters {
        let key = if live > 0 {
            format!("test/c{i}")
        } else {
            format!("test/{}", i % keys)
        };
        expected.push((true, key.clone()));
        expected.push((false, key.clone()));
        let token = client.liveliness().declare_token(key).await.unwrap();
        if hold_us > 0 {
            tokio::time::sleep(Duration::from_micros(hold_us)).await;
        }
        drop(token);
        while let Ok(s) = sub.try_recv() {
            got.push((s.kind() == SampleKind::Put, s.key_expr().to_string()));
        }
    }
    tokio::time::sleep(Duration::from_millis(1000)).await;
    while let Ok(s) = sub.try_recv() {
        got.push((s.kind() == SampleKind::Put, s.key_expr().to_string()));
    }

    let mut balance: HashMap<(bool, String), i64> = HashMap::new();
    for g in &got {
        *balance.entry(g.clone()).or_default() += 1;
    }
    for e in &expected {
        *balance.entry(e.clone()).or_default() -= 1;
    }
    let extra: i64 = balance.values().filter(|v| **v > 0).sum();
    let missing: i64 = -balance.values().filter(|v| **v < 0).sum::<i64>();
    let declared: std::collections::HashSet<_> = expected.iter().map(|e| &e.1).collect();
    let undeclared_key = got.iter().filter(|g| !declared.contains(&g.1)).count();
    let positional_mismatch = got.iter().zip(&expected).filter(|(g, e)| g != e).count();
    let first_mismatch = got
        .iter()
        .zip(&expected)
        .position(|(g, e)| g != e)
        .map(|i| format!("#{i} expected {:?} got {:?}", expected[i], got[i]));
    let mut counts: HashMap<&(bool, String), usize> = HashMap::new();
    for g in &got {
        *counts.entry(g).or_default() += 1;
    }
    let mut dups: Vec<_> = counts.into_iter().filter(|(_, c)| *c > 1).collect();
    dups.sort();
    eprintln!(
        "RESULT iters={iters} hold_us={hold_us} keys={keys} live={live} expected={} got={} \
         extra={extra} missing={missing} undeclared_key={undeclared_key} \
         positional_mismatch={positional_mismatch}",
        expected.len(),
        got.len()
    );
    eprintln!("FIRST_MISMATCH {first_mismatch:?}");
    eprintln!("DUPLICATED {:?}", &dups[..dups.len().min(3)]);

    drop(held);
    drop(sub);
    for s in [client, router] {
        let _ = tokio::time::timeout(Duration::from_secs(5), s.close()).await;
    }
}
