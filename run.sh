#!/usr/bin/env bash
# Run the Humble container on the Xavier with GPU + host networking.
# host networking is REQUIRED so the container sees the Mid-360 on 192.168.1.x.
set -e

IMAGE="biped-slam:humble"

# Phase 1 (driver only) needs NO GPU, so --runtime nvidia is omitted (it would
# also hit the r32.7.1-container vs r32.4.4-host L4T mismatch). Add it back in
# Phase 3 when GPU elevation mapping is introduced.
# --network host is REQUIRED so the container can reach the Mid-360 on 192.168.24.x.
sudo docker run -it --rm \
    --network host \
    --privileged \
    -v "$(pwd)/config:/ros2_ws/config:ro" \
    -e ROS_DOMAIN_ID="${ROS_DOMAIN_ID:-0}" \
    "$IMAGE" \
    "$@"
