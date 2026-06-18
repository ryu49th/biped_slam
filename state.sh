#!/usr/bin/env bash
# Print FAST-LIO motion state (linear+angular velocity, acceleration, gravity) as JSON.
# RUN ON THE XAVIER. Needs the driver + FAST-LIO already running so /Odometry and
# /livox/imu are being published (lidar connected).
#
# Usage:
#   ./state.sh                 # stream JSON lines to the terminal
#   ./state.sh --once          # print one sample and exit
#   ./state.sh --out state.json   # also append each line to ~/biped_slam/state.json
set -e

sudo docker run -it --rm --network host \
    -v "$HOME/biped_slam:/work" \
    biped-slam:humble \
    bash -lc "source /opt/ros/humble/install/setup.bash && \
              source /ros2_ws/install/setup.bash && \
              python3 /work/imu_state_json.py $*"
