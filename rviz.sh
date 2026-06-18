#!/usr/bin/env bash
# Launch rviz2 on the Xavier's own monitor (desktop image has rviz2).
# RUN THIS ON THE XAVIER, from a terminal on its physical display (echo $DISPLAY -> :0).
# It visualizes FAST-LIO output: /cloud_registered (map), /Odometry, /path.
#
# First time per login, allow the container to draw on the screen:
#   xhost +local:root
#
# Uses --runtime nvidia so the container gets the host's NVIDIA GL/GLX libs.
# (Software GL fails on Jetson with "unable to create glx visual" because the
#  X server is the NVIDIA one and needs a matching GLX visual.)
set -e

xhost +local:root 2>/dev/null || true

sudo docker run -it --rm --network host \
    --runtime nvidia \
    -e NVIDIA_VISIBLE_DEVICES=all \
    -e NVIDIA_DRIVER_CAPABILITIES=all \
    -e DISPLAY="${DISPLAY:-:0}" \
    -v /tmp/.X11-unix:/tmp/.X11-unix \
    dustynv/ros:humble-desktop-l4t-r32.7.1 \
    bash -lc "source /opt/ros/humble/install/setup.bash && rviz2"
