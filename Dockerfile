# ROS2 Humble for Jetson AGX Xavier (JetPack 4.x / L4T R32.7.1 / CUDA 10.2)
# Base image from dusty-nv/jetson-containers: Humble + CUDA-aware userspace.
FROM dustynv/ros:humble-ros-base-l4t-r32.7.1

SHELL ["/bin/bash", "-c"]
ENV DEBIAN_FRONTEND=noninteractive

# Build tooling (git, cmake, make, gcc/g++, colcon) is already present in the
# dusty-nv base image, so no apt-get step is needed. This also avoids the
# expired Open Robotics apt key (EXPKEYSIG) that breaks `apt-get update` on
# this old bionic-based image.

# --- 1. Livox-SDK2 (required by the ROS2 driver) ---
RUN git clone https://github.com/Livox-SDK/Livox-SDK2.git /opt/Livox-SDK2 \
    && cd /opt/Livox-SDK2 \
    && mkdir build && cd build \
    && cmake .. && make -j"$(nproc)" \
    && make install \
    && ldconfig

# --- 2. PCL deps (not in the ros-base image) ---
# System PCL: drop the expired-key ROS apt repo first so `apt-get update`
# succeeds on the Ubuntu repos (the ROS repo's GPG key is expired in this image).
RUN rm -f /etc/apt/sources.list.d/ros2.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends libpcl-dev \
    && rm -rf /var/lib/apt/lists/*

# Sanitize PCL_DEFINITIONS at the source (PCLConfig.cmake) so every consumer
# (pcl_conversions AND the driver, via ament transitive deps) gets clean defs.
# Fixes the malformed "-D" -> "error: macro names must be identifiers".
COPY pcl_defs_fix.cmake /tmp/pcl_defs_fix.cmake
RUN cat /tmp/pcl_defs_fix.cmake >> /usr/lib/aarch64-linux-gnu/cmake/pcl/PCLConfig.cmake \
    && rm -rf /usr/include/python2.7
# ^ Remove Python 2.7 dev headers: PCL's VTK component puts -I/usr/include/python2.7
# on the compile line, which makes the Python-3 rosidl message bindings grab
# Python 2.7's Python.h (Py_hash_t undefined). Nothing here needs Python 2.7,
# so removing the headers forces the compiler to use the python3.6m headers.

# --- 3. livox_ros_driver2 + its ROS source deps (pcl_msgs, pcl_conversions) ---
# pcl_msgs/pcl_conversions aren't in ros-base and aren't apt-installable (Humble
# was built from source), so build them from source in the same workspace.
# pcl_ros (from perception_pcl) is not needed -> COLCON_IGNORE it.
WORKDIR /ros2_ws
RUN git clone https://github.com/Livox-SDK/livox_ros_driver2.git src/livox_ros_driver2 \
    && git clone -b ros2 https://github.com/ros-perception/pcl_msgs.git src/pcl_msgs \
    && git clone -b humble https://github.com/ros-perception/perception_pcl.git src/perception_pcl \
    && touch src/perception_pcl/pcl_ros/COLCON_IGNORE \
    && sed -i '/PCL_DEFINITIONS/d' src/livox_ros_driver2/CMakeLists.txt \
    && source /opt/ros/humble/install/setup.bash \
    && cd src/livox_ros_driver2 \
    && ./build.sh humble

# --- 4. FAST-LIO2 (LiDAR-inertial odometry, Phase 2) ---
# FAST-LIO needs pcl_ros (un-ignore it now) and the livox CustomMsg interface
# (reuse our already-built livox_ros_driver2 -> clone WITHOUT its submodule).
# Build only the new packages in Release; the rest of the workspace is already built.
WORKDIR /ros2_ws
# --recursive pulls the ikd-Tree submodule (include/ikd-Tree) that FAST-LIO needs.
# livox_ros_driver2 is NOT a submodule here (resolved via find_package from our overlay).
RUN rm -f src/perception_pcl/pcl_ros/COLCON_IGNORE \
    && git clone --recursive -b ros2 https://github.com/Ericsii/FAST_LIO_ROS2.git src/fast_lio \
    && source /opt/ros/humble/install/setup.bash \
    && source /ros2_ws/install/setup.bash \
    && colcon build --packages-select pcl_ros fast_lio \
        --cmake-args -DCMAKE_BUILD_TYPE=Release

# Bake our network config (correct lidar 192.168.24.92 / host 192.168.24.10 IPs)
# into the path the launch files actually read. The msg_MID360_launch.py hardcodes
# user_config_path to <install>/share/livox_ros_driver2/config/MID360_config.json
# (it is NOT a launch argument), so overwrite that file directly.
COPY config/MID360_config.json /ros2_ws/install/livox_ros_driver2/share/livox_ros_driver2/config/MID360_config.json

# Source the overlay on every shell
RUN echo "source /opt/ros/humble/install/setup.bash" >> /root/.bashrc \
    && echo "source /ros2_ws/install/setup.bash" >> /root/.bashrc

WORKDIR /ros2_ws
CMD ["bash"]
