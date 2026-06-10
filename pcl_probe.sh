#!/bin/bash
# Probe how PCL exports its CMake vars under different find_package invocations.
set -e
cd /tmp && rm -rf probe && mkdir probe && cd probe

cat > CMakeLists.txt <<'EOF'
cmake_minimum_required(VERSION 3.10)
project(probe)
find_package(PCL REQUIRED COMPONENTS common io)
message(STATUS "WITH_COMPONENTS INC=[${PCL_INCLUDE_DIRS}]")
message(STATUS "WITH_COMPONENTS DEFS=[${PCL_DEFINITIONS}]")
EOF
echo "===== find_package(PCL REQUIRED COMPONENTS common io) ====="
cmake . 2>&1 | grep -E "WITH_COMPONENTS"

cd /tmp && rm -rf probe2 && mkdir probe2 && cd probe2
cat > CMakeLists.txt <<'EOF'
cmake_minimum_required(VERSION 3.10)
project(probe2)
find_package(PCL REQUIRED)
message(STATUS "NO_COMPONENTS INC=[${PCL_INCLUDE_DIRS}]")
message(STATUS "NO_COMPONENTS DEFS=[${PCL_DEFINITIONS}]")
EOF
echo "===== find_package(PCL REQUIRED) ====="
cmake . 2>&1 | grep -E "NO_COMPONENTS"
