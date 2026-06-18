# Terrain SLAM for a Biped Robot — Work Summary

**Author:** ryu49th@gmail.com · **Platform:** Jetson AGX Xavier · **Sensor:** Livox Mid-360 LiDAR

## Objective
Work with the **Livox Mid-360** LiDAR — a compact 360° LiDAR with a built-in IMU — to bring it
up on embedded hardware and build a working LiDAR-inertial pipeline: from raw sensor data, to
live ROS 2 point-cloud and IMU streams, to real-time odometry.

## What I Did

**1. Direct sensor readout (no middleware).**
Brought up the Livox Mid-360 and read its raw IMU stream two ways: (a) via the official
**Livox-SDK2** C++ sample, and (b) with a self-written **Python UDP socket** that binds to the
LiDAR's IMU port (`56401`) and decodes the packet format directly (36-byte header + 6×float32:
gyro x/y/z, acc x/y/z). This confirmed the sensor and network were healthy without any ROS dependency.

**2. ROS 2 environment on legacy hardware (the hard part).**
The Xavier runs JetPack 4.4 (Ubuntu 18.04), which has **no native ROS 2**. I containerized
**ROS 2 Humble in Docker** (dusty-nv L4T image) and authored a reproducible `Dockerfile` that
builds the full stack. Diagnosed and fixed ~10 build/runtime issues, including an expired apt
GPG key, a malformed PCL macro definition, a Python 2/3 header clash in the message bindings,
and a missing Git submodule.

**3. LiDAR driver + odometry (Phases 1 & 2).**
- **Phase 1:** `livox_ros_driver2` publishing `/livox/lidar` (point cloud) and `/livox/imu`. ✅ Built & validated on real hardware.
- **Phase 2:** **FAST-LIO2** LiDAR-inertial odometry producing `/Odometry` and a registered point cloud. ✅ Built.

**4. Documentation.**
Wrote a full handoff document (`PROJECT.md`) capturing the architecture, every solved gotcha,
and exact run commands so the work is reproducible by the next person.

## Result
A working, reproducible LiDAR-inertial odometry system on constrained legacy robot hardware,
with raw-sensor verification tools and complete documentation.
