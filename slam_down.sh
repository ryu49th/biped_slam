#!/usr/bin/env bash
# slam_down.sh — stop the SLAM + state-feeder containers started by slam_up.sh.
set -uo pipefail
sudo docker rm -f slam_driver slam_lio state_feed 2>/dev/null && echo "[slam_down] stopped." || echo "[slam_down] nothing running."
