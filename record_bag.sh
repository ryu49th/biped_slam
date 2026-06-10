#!/usr/bin/env bash
# Record a short rosbag of /livox/lidar + /livox/imu.
# RUN THIS ON THE XAVIER with the Mid-360 connected (eth0 = 192.168.24.10).
# Usage: ./record_bag.sh [seconds]   (default 40)
set -e
DUR="${1:-40}"
mkdir -p "$HOME/biped_slam/bags"
# fresh output dir name each run
OUT="mid360_$(date +%Y%m%d_%H%M%S)"

echo "=== Recording ${DUR}s to ~/biped_slam/bags/${OUT} ==="
echo "=== Move the lidar around (rotate/translate) during recording ==="

sudo docker run -it --rm \
    --network host --privileged \
    -v "$HOME/biped_slam/bags:/bags" \
    biped-slam:humble \
    bash -c "
        source /opt/ros/humble/install/setup.bash
        source /ros2_ws/install/setup.bash
        # start the Mid-360 driver in the background
        ros2 launch livox_ros_driver2 msg_MID360_launch.py >/tmp/driver.log 2>&1 &
        sleep 6
        echo '--- driver up, starting recording ---'
        timeout ${DUR} ros2 bag record -o /bags/${OUT} /livox/lidar /livox/imu
        echo '--- recording finished ---'
    "

echo "=== Done. Bag saved at ~/biped_slam/bags/${OUT} ==="
echo "=== Reconnect the dev box cable and tell Claude the bag name: ${OUT} ==="
ls -la "$HOME/biped_slam/bags/${OUT}" 2>/dev/null || true
