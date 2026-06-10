# ROS2 Humble for Jetson AGX Xavier (JetPack 4.x / L4T R32.7.1 / CUDA 10.2)
# Base image from dusty-nv/jetson-containers: Humble + CUDA-aware userspace.
FROM dustynv/ros:humble-ros-base-l4t-r32.7.1

SHELL ["/bin/bash", "-c"]
ENV DEBIAN_FRONTEND=noninteractive

# --- Build tooling + deps ---
RUN apt-get update && apt-get install -y --no-install-recommends \
        git cmake build-essential \
        python3-colcon-common-extensions \
    && rm -rf /var/lib/apt/lists/*

# --- 1. Livox-SDK2 (required by the ROS2 driver) ---
RUN git clone https://github.com/Livox-SDK/Livox-SDK2.git /opt/Livox-SDK2 \
    && cd /opt/Livox-SDK2 \
    && mkdir build && cd build \
    && cmake .. && make -j"$(nproc)" \
    && make install \
    && ldconfig

# --- 2. livox_ros_driver2 (publishes /livox/lidar + /livox/imu) ---
WORKDIR /ros2_ws
RUN git clone https://github.com/Livox-SDK/livox_ros_driver2.git src/livox_ros_driver2 \
    && source /opt/ros/humble/setup.bash \
    && cd src/livox_ros_driver2 \
    && ./build.sh humble

# Source the overlay on every shell
RUN echo "source /opt/ros/humble/setup.bash" >> /root/.bashrc \
    && echo "source /ros2_ws/install/setup.bash" >> /root/.bashrc

WORKDIR /ros2_ws
CMD ["bash"]
