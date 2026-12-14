# Pinned inputs. Everything is public upstream.
RMW_ZENOH_TAG=0.10.8
RMW_ZENOH_SHA=6bc70ae5a7d0138133b456b188f429fa124054b1
# zenoh_cpp_vendor at 0.10.8 pins these (see zenoh_cpp_vendor/CMakeLists.txt):
ZENOH_C_SHA=07b0d432121933cb368528153df000463292635d
ZENOH_SHA=9fcd9cb5d364192c3e8a27e66de76f4bc750d1d5
# PR eclipse-zenoh/zenoh#2835 head; its 3 commits cherry-pick cleanly on ZENOH_SHA
ZENOH_PR_SHA=2f6f3425e6925ad59abbd01878b2e4c80f68ca6a
PR_COMMITS="296ca98a3 d17be5c89 2f6f3425e"
WORK=${WORK:-$(cd "$(dirname "$0")" && pwd)/work}
# Docker label put on every container, network and volume this repro creates (for cleanup).
LABEL=${LABEL:-repro=zenoh-churn}
CAPS="--cpus=8 --memory=16g --label $LABEL"
