# Biped SLAM — Project Handoff (Mid-360 → FAST-LIO → terrain map on Jetson AGX Xavier)

> Context doc for resuming with Claude in a new session. Read this first.

## 1. Goal
Ground/terrain SLAM for a **biped robot** (foot-placement during walking) using a
**Livox Mid-360** LiDAR. Pipeline: lidar → LiDAR-inertial odometry → terrain/elevation
height map → (future) footstep planner. ROS2 is acceptable for SLAM; the user also
wanted a plain non-ROS IMU readout early on (done via Livox-SDK2 sample).

## 2. Hardware & OS (FIXED — user will not reflash)
- **Robot compute:** Jetson **AGX Xavier** (NOT Orin), hostname `agx4`, user `group4`.
- **OS:** JetPack **4.4** / Ubuntu **18.04** / L4T **R32.4.4** / **CUDA 10.2**.
  - JetPack 6 (Ubuntu 22.04) does NOT support Xavier; max is JetPack 5.1.x — user declined reflash, so we stay on 4.4.
- **Docker** 19.03.6 present; `nvidia-container-toolkit` present (CSV cuda 10.2).
- **Dev box** (separate, where Claude runs): x86_64 **Ubuntu 24.04**, repo at `/home/ryu/Livox-SDK2`, project at `/home/ryu/biped_slam`. Livox-SDK2 already built+installed here.

## 3. Software stack decision
- **ROS2 Humble in Docker** on the Xavier. Base image: `dustynv/ros:humble-ros-base-l4t-r32.7.1`
  (dusty-nv only ships r32.7.1 — no r32.4 build; it runs fine on the r32.4.4 host **without** `--runtime nvidia**).
- Our image tag: **`biped-slam:humble`** (built on the Xavier from `~/biped_slam/Dockerfile`).
- **Phase 1:** `livox_ros_driver2` → `/livox/lidar` (CustomMsg) + `/livox/imu`.  ✅ DONE+VALIDATED
- **Phase 2:** **FAST-LIO2** (`Ericsii/FAST_LIO_ROS2` branch `ros2`, pkg `fast_lio`) → `/Odometry`.  ✅ BUILT (live test skipped)
  - Chose FAST-LIO2 over Point-LIO: Point-LIO ROS2 ports are immature. Revisit Point-LIO later if biped aggressive-motion handling needs it.
- **Phase 3 (TODO):** terrain/elevation map (`elevation_mapping_cupy`, needs GPU/cupy-cuda102) → footstep planner.
  - This is the HARD part: GPU/CUDA-in-Docker on JetPack 4.4 (the deferred L4T-mismatch problem). Needs `--runtime nvidia`.
  - Cannot be fully tested without Phase 2 odometry (needs robot pose).

## 4. Network & connectivity (the painful part)
- Subnet **192.168.24.0/24**. Lidar = **192.168.24.92**. Xavier eth0 = **192.168.24.10**. Dev box enp44s0 = **192.168.24.50**.
- **Xavier has ONE Ethernet port (eth0)** → cannot have lidar AND dev box at once. Every cable swap loses BOTH ends' IP/route config.
- **Xavier has no internet of its own** (no WiFi). Internet is shared from the dev box via NAT (dev box has WiFi `wlp0s20f3`).
- **Strongly recommended:** a Gigabit switch (lidar+Xavier+devbox together) to end cable-juggling. User has resisted so far.

### Connection states
- **Build / Claude-driven work:** cable dev box ↔ Xavier. Gives SSH + internet to Xavier.
- **Live lidar test:** cable Xavier ↔ lidar. Dev box (and Claude SSH) disconnected → user runs on Xavier console.
- **Bridge between them:** a **rosbag** of `/livox/lidar`+`/livox/imu` (record with lidar, replay with dev box). See §7.

### SSH (passwordless sudo enabled on Xavier)
```bash
ssh group4@192.168.24.10            # key already installed; sudo is NOPASSWD on Xavier
```
Avoid link-local IPv6 (`fe80::9faf:8d68:e40e:261e%enp44s0`) — flaky.

### Restore dev-box side after a cable swap (run ON dev box with `!`, sudo needs password)
```bash
sudo ip addr add 192.168.24.50/24 dev enp44s0
sudo iptables -t nat -A POSTROUTING -o wlp0s20f3 -j MASQUERADE
sudo iptables -A FORWARD -i wlp0s20f3 -o enp44s0 -m state --state RELATED,ESTABLISHED -j ACCEPT
sudo iptables -A FORWARD -i enp44s0 -o wlp0s20f3 -j ACCEPT
```
### Restore Xavier side if eth0 lost its IP/route (run ON Xavier)
```bash
sudo ip addr add 192.168.24.10/24 dev eth0 && sudo ip link set eth0 up
sudo ip route replace default via 192.168.24.50 dev eth0     # internet via dev box
echo "nameserver 8.8.8.8" | sudo tee /etc/resolv.conf
```
(IPs are NOT persistent — re-add after reboot/swap, or make persistent via nmcli.)

## 5. Build system
- Authoritative `Dockerfile` + configs live on the **dev box** at `/home/ryu/biped_slam/`,
  `scp`'d to `~/biped_slam/` on the Xavier, built there (ARM/CUDA — can't build on x86).
- `group4` is in the `docker` group (effective next login); for now use `sudo docker`.
- Build detached + monitor by PID (don't pgrep "docker build" — it self-matches the bash wrapper; and the setsid wrapper PID exits immediately, watch the real `docker build` child PID):
```bash
cd ~/biped_slam && sudo bash -c "setsid docker build -t biped-slam:humble . </dev/null >/tmp/docker_build.log 2>&1 &"
# then watch: sudo kill -0 <child_pid>; tail /tmp/docker_build.log
```
- **`build.sh humble` (livox driver) returns 0 even when colcon FAILS** — verify real success with
  `ros2 pkg list` (after sourcing overlay), never trust "Successfully tagged".

### Dockerfile sections (current)
1. Livox-SDK2 (clone, cmake/make/install).
2. System PCL: `rm /etc/apt/sources.list.d/ros2.list` (expired ROS GPG key breaks apt) then `apt install libpcl-dev`.
   Then append `pcl_defs_fix.cmake` to PCLConfig.cmake **and `rm -rf /usr/include/python2.7`** (see gotchas).
3. livox_ros_driver2 + pcl_msgs (`ros2` branch) + perception_pcl (`humble`), `./build.sh humble`. Bake our `config/MID360_config.json` over the installed one.
4. FAST-LIO: un-ignore pcl_ros, `git clone --recursive` FAST_LIO_ROS2 (ikd-Tree submodule!), `colcon build --packages-select pcl_ros fast_lio --cmake-args -DCMAKE_BUILD_TYPE=Release`.

## 6. Gotchas already solved (do NOT re-hit these)
- **Base image already has** git/cmake/make/gcc/g++/colcon → no apt for build tools (and the ROS apt key is expired → `apt-get update` fails on the ROS repo; remove `ros2.list` first).
- ROS source path is `/opt/ros/humble/install/setup.bash` (merge-install; `ls install/` shows no per-pkg dirs — use `ros2 pkg list`). `bash -c` is non-interactive → overlay NOT auto-sourced; source `/ros2_ws/install/setup.bash` manually or use interactive shell.
- **PCL 1.8 `PCL_DEFINITIONS` has a leading empty element** → malformed `-D` → "macro names must be identifiers". Fix: `pcl_defs_fix.cmake` strips it (appended to PCLConfig.cmake).
- **PCL's VTK pulls `/usr/include/python2.7`** into the Python-3 rosidl message bindings → `Py_hash_t` undefined. Fix: `rm -rf /usr/include/python2.7` (python3.6m headers remain).
- **livox driver config:** `msg_MID360_launch.py` HARDCODES `user_config_path` to `<install>/share/livox_ros_driver2/config/MID360_config.json` (NOT a launch arg) → we COPY our config over it in the Dockerfile.
- **FAST-LIO needs `git clone --recursive`** (ikd-Tree submodule at `include/ikd-Tree`, branch `fast_lio`) — else CMake "Cannot find ikd_Tree.cpp / No SOURCES for fastlio_mapping". `livox_ros_driver2` is NOT a submodule (resolved via find_package from our overlay).
- **rosbag record hang:** `timeout` default SIGTERM is ignored by `ros2 bag record` → use `timeout -s INT <sec>`. Ctrl-C doesn't forward through `docker -it` + bg job; kill via 2nd terminal: `sudo docker kill $(sudo docker ps -q)`.
- **rviz2 is NOT in the ros-base image.** For rviz: either rebuild on `humble-desktop-l4t-r32.7.1` (run on Xavier monitor, software GL, slow) OR run rviz on the dev box over the network (needs a switch). Not done yet.

## 7. How to run things
All on the Xavier. `~/biped_slam/run.sh` = `sudo docker run -it --rm --network host --privileged -v config ... biped-slam:humble` (NO `--runtime nvidia` in Phase 1/2; add it for Phase 3 GPU).

### Phase 1 — driver (publishes topics) — needs lidar connected
```bash
cd ~/biped_slam && ./run.sh
# inside: ros2 launch livox_ros_driver2 msg_MID360_launch.py
```
### Phase 2 — FAST-LIO (needs driver running too)
```bash
# inside a container: ros2 launch fast_lio mapping.launch.py rviz:=false
# defaults to mid360.yaml (already correct: lid_topic /livox/lidar, imu_topic /livox/imu, lidar_type 1)
# publishes: /Odometry (nav_msgs/Odometry), /path, /cloud_registered
```
### Record a rosbag (lidar connected; use timeout -s INT!)
```bash
sudo docker run -it --rm --network host --privileged -v ~/biped_slam/bags:/bags biped-slam:humble bash -c '
source /opt/ros/humble/install/setup.bash; source /ros2_ws/install/setup.bash
rm -rf /bags/run1
ros2 launch livox_ros_driver2 msg_MID360_launch.py >/tmp/driver.log 2>&1 &
sleep 6
timeout -s INT 40 ros2 bag record -o /bags/run1 /livox/lidar /livox/imu
echo DONE'
```
### Replay a bag through FAST-LIO (dev box connected, no lidar needed)
```bash
# terminal A: ros2 launch fast_lio mapping.launch.py rviz:=false
# terminal B: ros2 bag play /bags/run1
# terminal C: ros2 topic echo /Odometry --once ; ros2 topic hz /Odometry
```
There is also `~/biped_slam/record_bag.sh` (NOTE: currently uses plain `timeout` → hangs; needs `timeout -s INT`. Prefer the inline command above, or fix the script).

## 8. Current state (as of this handoff)
- ✅ Phase 1 built + validated (topics confirmed by user).
- ✅ Phase 2 (FAST-LIO) built; "Init lds lidar success" path validated; **NOT yet run on real data** (live test skipped per user).
- ⏭️ **NEXT: Phase 3** — build `elevation_mapping_cupy` (GPU/cupy-cuda102) for the terrain height map. This is the hard GPU-in-Docker phase. Will need `--runtime nvidia` and resolving the r32.7.1-container/r32.4.4-host CUDA situation. Full test needs Phase 2 odometry (record one rosbag).
- 🔧 Outstanding niceties: get a switch (end cable-juggling), make IPs persistent, fix `record_bag.sh` (timeout -s INT), decide rviz approach, eventually record a good rosbag to test the full chain.

## 9. Files in this project (`/home/ryu/biped_slam/`)
- `Dockerfile` — the full build (sections above).
- `config/MID360_config.json` — driver network config (lidar .92 / host .10).
- `pcl_defs_fix.cmake` — PCL_DEFINITIONS + python2.7 include sanitizer (appended to PCLConfig in build).
- `run.sh` — interactive container launcher.
- `record_bag.sh` — bag recorder (needs the timeout -s INT fix).
- `bags/` — recorded rosbags.

There are also Claude memory files under `~/.claude/projects/-home-ryu-Livox-SDK2/memory/` mirroring much of this.
