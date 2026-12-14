# base: build tools + rclcpp, no rmw_zenoh. stock: adds the apt rmw_zenoh_cpp.
FROM ros:lyrical AS base
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential cmake git python3-colcon-common-extensions python3-rosdep \
      ros-lyrical-rclcpp ros-lyrical-std-msgs ros-lyrical-ament-cmake \
    && rm -rf /var/lib/apt/lists/*

FROM base AS stock
RUN apt-get update && apt-get install -y --no-install-recommends ros-lyrical-rmw-zenoh-cpp \
    && rm -rf /var/lib/apt/lists/* \
    && dpkg-query -W -f='${Package} ${Version}\n' ros-lyrical-rmw-zenoh-cpp ros-lyrical-zenoh-cpp-vendor
