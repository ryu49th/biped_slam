#!/usr/bin/env bash
# Run the Humble container on the Xavier with GPU + host networking.
# host networking is REQUIRED so the container sees the Mid-360 on 192.168.1.x.
set -e

IMAGE="biped-slam:humble"

# Phase 1 (driver only) needs NO GPU, so --runtime nvidia is omitted (it would
# also hit the r32.7.1-container vs r32.4.4-host L4T mismatch). Add it back in
# Phase 3 when GPU elevation mapping is introduced.
# --network host is REQUIRED so the container can reach the Mid-360 on 192.168.24.x.
# msg_MID360_launch.py IGNORES user_config_path:= and reads the config baked into the
# package at BUILD time (its host IP was 192.168.24.10). Mount our corrected config
# (host = this machine, see config/MID360_config.json) OVER that baked path so the Livox
# SDK binds to a LOCAL address. Without this: "bind failed / Init lds lidar fail!".
BAKED_CONFIG="/ros2_ws/install/livox_ros_driver2/share/livox_ros_driver2/config/MID360_config.json"

sudo docker run -it --rm \
    --network host \
    --privileged \
    -v "$(pwd)/config:/ros2_ws/config:ro" \
    -v "$(pwd)/config/MID360_config.json:${BAKED_CONFIG}:ro" \
    -e ROS_DOMAIN_ID="${ROS_DOMAIN_ID:-0}" \
    "$IMAGE" \
    "$@"
