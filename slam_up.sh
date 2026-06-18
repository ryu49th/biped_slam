#!/usr/bin/env bash
# slam_up.sh — bring up the Livox driver + FAST-LIO SLAM and stream motion state to the controller.
#
# Starts three Docker containers (host networking, ROS_DOMAIN_ID=0):
#   slam_driver : livox_ros_driver2  -> /livox/lidar, /livox/imu   (Mid360 @ 192.168.24.92)
#   slam_lio    : fast_lio mapping   -> /Odometry                  (mid360.yaml, rviz off)
#   state_feed  : imu_state_json.py  -> UDP JSON to the controller (default 127.0.0.1:7777)
#
# Usage:
#   ./slam_up.sh                       # loopback, 200 Hz IMU-rate feed (defaults)
#   ./slam_up.sh 192.168.24.10:7777    # feed a controller on another host
#   ./slam_up.sh 127.0.0.1:7777 odom   # 2nd arg = feed rate: imu (default) | odom
#
# Stop everything:  ./slam_down.sh   (or: sudo docker rm -f slam_driver slam_lio state_feed)
set -euo pipefail

IMAGE="biped-slam:humble"
DEST="${1:-127.0.0.1:7777}"
# Feed rate: "imu" = ~200 Hz (fresh orientation/gyro/gravity every ~5 ms, low latency for the
# control loop; linear velocity still from 10 Hz odom). "odom" = one sample per /Odometry (~10 Hz).
RATE="${2:-imu}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# msg_MID360_launch.py ignores user_config_path:= and reads the config baked into the
# package, so we mount our corrected config (host IP = this Pi) OVER that baked path.
BAKED=/ros2_ws/install/livox_ros_driver2/share/livox_ros_driver2/config/MID360_config.json
SRC="source /opt/ros/humble/install/setup.bash && source /ros2_ws/install/setup.bash"

echo "[slam_up] removing any previous containers (avoids Livox port 'bind failed')..."
sudo docker rm -f slam_driver slam_lio state_feed >/dev/null 2>&1 || true

echo "[slam_up] 1/3 Livox driver..."
sudo docker run -d --name slam_driver --network host --privileged \
  -v "$HERE/config:/ros2_ws/config:ro" \
  -v "$HERE/config/MID360_config.json:$BAKED:ro" \
  -e ROS_DOMAIN_ID=0 "$IMAGE" \
  bash -lc "$SRC && ros2 launch livox_ros_driver2 msg_MID360_launch.py" >/dev/null

echo "[slam_up] 2/3 FAST-LIO mapping..."
sudo docker run -d --name slam_lio --network host \
  -e ROS_DOMAIN_ID=0 "$IMAGE" \
  bash -lc "$SRC && ros2 launch fast_lio mapping.launch.py rviz:=false" >/dev/null

echo "[slam_up] 3/3 state feeder -> $DEST (rate=$RATE) ..."
sudo docker run -d --name state_feed --network host \
  -v "$HERE:/work" -e ROS_DOMAIN_ID=0 "$IMAGE" \
  bash -lc "$SRC && python3 /work/imu_state_json.py --udp $DEST --rate $RATE" >/dev/null

echo "[slam_up] waiting ~12s for lidar bind + odometry..."
sleep 12

echo "----- driver init -----"
sudo docker logs slam_driver 2>&1 | grep -iE "init lds|bind|fail" | tail -3 || true
echo "----- /Odometry rate -----"
sudo docker exec slam_lio bash -lc "$SRC && timeout 6 ros2 topic hz /Odometry 2>&1 | head -2" 2>/dev/null | grep -v ttyname || true
echo "----- state feeder (last line) -----"
sudo docker logs state_feed 2>&1 | tail -1 || true

echo
echo "[slam_up] running: slam_driver, slam_lio, state_feed (feeding $DEST)"
echo "[slam_up] start the controller with:"
echo "          sudo python3 ~/hanunoid/source/Hanunoid_V04b/Simple_ctrl_universal/simple_hanunoid_controller.py --hal-platform pi5"
