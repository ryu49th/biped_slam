#!/usr/bin/env bash
# Run the Humble container on the Xavier with GPU + host networking.
# host networking is REQUIRED so the container sees the Mid-360 on 192.168.1.x.
set -e

IMAGE="biped-slam:humble"

docker run -it --rm \
    --runtime nvidia \
    --network host \
    --privileged \
    -v "$(pwd)/config:/ros2_ws/config:ro" \
    -e ROS_DOMAIN_ID="${ROS_DOMAIN_ID:-0}" \
    "$IMAGE" \
    "$@"
