# Biped SLAM — Mid-360 on Jetson AGX Xavier (Phase 1: data flow)

Goal: ground/terrain SLAM for biped foot placement.
Target: Jetson AGX Xavier, JetPack 4.x (Ubuntu 18.04, L4T R32.7.1, CUDA 10.2),
ROS2 **Humble in Docker**.

This phase only brings up the **Livox Mid-360 driver** so ROS2 topics flow:
- `/livox/lidar`  (sensor_msgs/PointCloud2)
- `/livox/imu`    (sensor_msgs/Imu)

SLAM (Point-LIO) and elevation mapping come in later phases, once topics are verified.

---

## 0. Network — already set, just bring up the NIC
Lidar IP is **192.168.24.92** (subnet 192.168.24.0/24). Config is already filled in
(`lidar_configs[].ip` = 192.168.24.92, host = 192.168.24.50 — matches the existing
~/livox_ws setup).

Set the Xavier's wired NIC to the host IP on that subnet:
```bash
sudo ip addr add 192.168.24.50/24 dev eth0   # must match host_net_info IPs in the config
sudo ip link set eth0 up
ping 192.168.24.92                           # confirm the lidar answers before launching
```

## 1. Copy this folder to the Xavier
USB stick or git. End state: `~/biped_slam/` on the Xavier.

## 2. Build the image (ON THE XAVIER — it is ARM/CUDA, can't build on x86)
```bash
cd ~/biped_slam
docker build -t biped-slam:humble .
```
(Needs internet on the Xavier for the base image + git clones. First build is large/slow.)

## 3. Run the driver
```bash
cd ~/biped_slam
chmod +x run.sh
./run.sh   # drops into a shell inside the container
```
Inside the container:
```bash
ros2 launch livox_ros_driver2 msg_MID360_launch.py \
    user_config_path:=/ros2_ws/config/MID360_config.json
```

## 4. Verify topics (new shell, into the same container or another ./run.sh)
```bash
ros2 topic list
ros2 topic echo /livox/imu --once
ros2 topic hz /livox/lidar
```
If you see IMU values and a steady point-cloud rate, Phase 1 is done.

---

## Next phases (after topics verified)
- **Phase 2 — odometry:** Point-LIO (preferred for a bouncing biped base) → robot pose.
- **Phase 3 — terrain map:** elevation_mapping_cupy (cupy-cuda102) → height map for foot planner.

## Notes / gotchas
- `--network host` is required (in run.sh) so the container reaches the lidar.
- Driver config schema here is the **livox_ros_driver2** format, which differs from the
  plain Livox-SDK2 sample `mid360_config.json`. Don't mix them up.
- CUDA 10.2 pins you to older package versions in Phase 3; expect to pin `cupy-cuda102`.
