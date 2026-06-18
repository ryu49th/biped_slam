#!/usr/bin/env python3
"""Emit FAST-LIO motion state as JSON: linear & angular velocity, acceleration, gravity.

Subscribes to:
  /Odometry   (nav_msgs/Odometry)   -> pose + orientation  (FAST-LIO output)
  /livox/imu  (sensor_msgs/Imu)     -> gyro + accel         (Livox driver)

Per odom message it prints one JSON object (newline-delimited / JSON-lines):
  linear_velocity      m/s    world frame  (d position / d time from /Odometry)
  angular_velocity     rad/s  body frame   (gyro from /livox/imu)
  linear_acceleration  m/s^2  body frame   (accel from /livox/imu)
  gravity              m/s^2  body frame   (world [0,0,-g] rotated by orientation)

Usage (inside the biped-slam container, ROS overlay sourced):
    python3 imu_state_json.py                       # stream JSON lines to stdout
    python3 imu_state_json.py --out state.json      # also append each line to a file
    python3 imu_state_json.py --once                # print one sample and exit
    python3 imu_state_json.py --udp 192.168.2.10:6700   # also send each line as a UDP datagram
    python3 imu_state_json.py --udp 127.0.0.1:6700 --udp 192.168.2.10:6700  # fan out to several consumers

Each emitted JSON object additionally carries (beyond the documented fields):
    linear_velocity_body  m/s   body frame  (linear_velocity rotated into the body frame via orientation)
    orientation                 (x,y,z,w) FAST-LIO quaternion, body->world
    seq                         monotonically increasing sample counter
so a UDP consumer is self-sufficient (sim digital twin or Simple_ctrl observation).
"""
import argparse
import json
import socket
import sys

import rclpy
from rclpy.node import Node
from nav_msgs.msg import Odometry
from sensor_msgs.msg import Imu

G = 9.80665  # standard gravity, m/s^2


def quat_conj_rotate(q, v):
    """Rotate vector v by the conjugate of quaternion q = (x,y,z,w).
    Used to map a world-frame vector into the body frame (q is body->world)."""
    x, y, z, w = q
    # conjugate
    x, y, z = -x, -y, -z
    vx, vy, vz = v
    # t = 2 * cross(q_vec, v)
    tx = 2.0 * (y * vz - z * vy)
    ty = 2.0 * (z * vx - x * vz)
    tz = 2.0 * (x * vy - y * vx)
    # v' = v + w*t + cross(q_vec, t)
    rx = vx + w * tx + (y * tz - z * ty)
    ry = vy + w * ty + (z * tx - x * tz)
    rz = vz + w * tz + (x * ty - y * tx)
    return [rx, ry, rz]


def quat_rotate(q, v):
    """Rotate vector v by quaternion q = (x,y,z,w) (forward; maps body -> world)."""
    x, y, z, w = q
    vx, vy, vz = v
    tx = 2.0 * (y * vz - z * vy)
    ty = 2.0 * (z * vx - x * vz)
    tz = 2.0 * (x * vy - y * vx)
    rx = vx + w * tx + (y * tz - z * ty)
    ry = vy + w * ty + (z * tx - x * tz)
    rz = vz + w * tz + (x * ty - y * tx)
    return [rx, ry, rz]


class MotionStateJson(Node):
    def __init__(self, out_path=None, once=False, udp_targets=None, rate="odom",
                 vel_source="auto", twist_frame="world"):
        super().__init__("imu_state_json")
        self.out = open(out_path, "a") if out_path else None
        self.once = once
        self.rate = rate  # "odom" = one sample per /Odometry (~10 Hz); "imu" = per /livox/imu (~200 Hz)
        # velocity source: "twist" = FAST-LIO /Odometry twist (its own estimate),
        # "odom_diff" = finite-difference of position, "auto" = twist if non-zero else diff.
        self.vel_source = vel_source
        self.twist_frame = twist_frame  # frame of the twist velocity: "world" or "body"
        self.udp_targets = list(udp_targets or [])
        self.udp_sock = None
        if self.udp_targets:
            self.udp_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            self.get_logger().info(
                "sending JSON to UDP: "
                + ", ".join(f"{h}:{p}" for h, p in self.udp_targets)
            )
        self.seq = 0
        self.last_imu = None
        self.prev_pos = None
        self.prev_t = None
        # Latest odom-derived state, reused between odom updates when rate=="imu".
        self.last_quat = None              # (x, y, z, w)
        self.last_lin_vel = {"x": 0.0, "y": 0.0, "z": 0.0}
        self.create_subscription(Imu, "/livox/imu", self._imu_cb, 50)
        self.create_subscription(Odometry, "/Odometry", self._odom_cb, 50)
        self.get_logger().info(f"waiting for /Odometry and /livox/imu ... (rate={self.rate})")

    def _imu_cb(self, msg):
        self.last_imu = msg
        # In imu mode, emit on every IMU sample (~200 Hz) once odom has been seen,
        # reusing the latest orientation + velocity. This gives high-rate gyro/accel.
        if self.rate == "imu" and self.last_quat is not None:
            t = msg.header.stamp.sec + msg.header.stamp.nanosec * 1e-9
            self._emit(t, self.last_quat, self.last_lin_vel, msg)

    def _odom_cb(self, msg):
        t = msg.header.stamp.sec + msg.header.stamp.nanosec * 1e-9
        p = msg.pose.pose.position
        q = msg.pose.pose.orientation
        quat = (q.x, q.y, q.z, q.w)
        pos = [p.x, p.y, p.z]

        # candidate 1: FAST-LIO's own velocity estimate from the /Odometry twist field
        tw = msg.twist.twist.linear
        twist_vec = (tw.x, tw.y, tw.z)
        twist_speed = (tw.x * tw.x + tw.y * tw.y + tw.z * tw.z) ** 0.5
        twist_world = None
        if twist_speed > 1e-9:
            # express in the world frame (the wire convention for linear_velocity)
            twist_world = quat_rotate(quat, twist_vec) if self.twist_frame == "body" else list(twist_vec)

        # candidate 2: finite-difference of position (world frame). Reject unreliable dt
        # (a near-zero dt is what produced the huge bogus velocities).
        diff_world = None
        if self.prev_pos is not None and self.prev_t is not None:
            dt = t - self.prev_t
            if 2.0e-3 <= dt <= 1.0:
                diff_world = [
                    (pos[0] - self.prev_pos[0]) / dt,
                    (pos[1] - self.prev_pos[1]) / dt,
                    (pos[2] - self.prev_pos[2]) / dt,
                ]
        self.prev_pos, self.prev_t = pos, t

        if self.vel_source == "twist":
            chosen = twist_world
        elif self.vel_source == "odom_diff":
            chosen = diff_world
        else:  # auto: prefer FAST-LIO's twist, fall back to the (clamped) finite difference
            chosen = twist_world if twist_world is not None else diff_world

        # keep the last good value when no usable estimate is available this tick
        lin_vel = {"x": chosen[0], "y": chosen[1], "z": chosen[2]} if chosen is not None else self.last_lin_vel
        self.last_quat = quat
        self.last_lin_vel = lin_vel

        # In odom mode, emit once per odom message (~odom rate).
        if self.rate == "odom":
            self._emit(t, self.last_quat, lin_vel, self.last_imu)

    def _emit(self, t, quat, lin_vel, imu_msg):
        """Build and publish one motion-state record from cached odom + an IMU sample."""
        # angular velocity + linear acceleration from the supplied IMU sample
        ang_vel = {"x": 0.0, "y": 0.0, "z": 0.0}
        lin_acc = {"x": 0.0, "y": 0.0, "z": 0.0}
        if imu_msg is not None:
            av = imu_msg.angular_velocity
            la = imu_msg.linear_acceleration
            ang_vel = {"x": av.x, "y": av.y, "z": av.z}
            lin_acc = {"x": la.x, "y": la.y, "z": la.z}

        # linear velocity rotated from the world/odom frame into the body frame.
        # The policy observation expects base_lin_vel in the body frame.
        lv_body = quat_conj_rotate(quat, (lin_vel["x"], lin_vel["y"], lin_vel["z"]))

        # gravity vector expressed in the body frame
        gb = quat_conj_rotate(quat, (0.0, 0.0, -G))
        gravity = {"x": gb[0], "y": gb[1], "z": gb[2], "magnitude": G}

        rec = {
            "stamp": t,
            "seq": self.seq,
            "orientation": {"x": quat[0], "y": quat[1], "z": quat[2], "w": quat[3], "frame": "body_to_world"},
            "linear_velocity": {**lin_vel, "frame": "world", "units": "m/s"},
            "linear_velocity_body": {
                "x": lv_body[0], "y": lv_body[1], "z": lv_body[2],
                "frame": "body", "units": "m/s",
            },
            "angular_velocity": {**ang_vel, "frame": "body", "units": "rad/s"},
            "linear_acceleration": {**lin_acc, "frame": "body", "units": "m/s^2"},
            "gravity": {**gravity, "frame": "body", "units": "m/s^2"},
        }
        self.seq += 1
        line = json.dumps(rec)
        print(line, flush=True)
        if self.out:
            self.out.write(line + "\n")
            self.out.flush()
        if self.udp_sock is not None:
            payload = line.encode("utf-8")
            for target in self.udp_targets:
                try:
                    self.udp_sock.sendto(payload, target)
                except OSError as exc:
                    self.get_logger().warn(f"UDP send to {target[0]}:{target[1]} failed: {exc}")
        if self.once:
            rclpy.shutdown()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=None, help="append JSON lines to this file")
    ap.add_argument("--once", action="store_true", help="print one sample then exit")
    ap.add_argument(
        "--udp",
        action="append",
        default=None,
        metavar="HOST:PORT",
        help="also send each JSON line as a UDP datagram (repeat for multiple consumers)",
    )
    ap.add_argument(
        "--rate",
        choices=("odom", "imu"),
        default="odom",
        help="odom = one sample per /Odometry (~10 Hz); imu = per /livox/imu (~200 Hz, "
        "fresh gyro/accel/gravity, velocity reused from latest odom) to cut feed latency",
    )
    ap.add_argument(
        "--vel-source",
        choices=("auto", "twist", "odom_diff"),
        default="auto",
        help="velocity source: twist = FAST-LIO's /Odometry twist estimate (robust); "
        "odom_diff = finite-difference of position (clamped dt); auto = twist if present else diff",
    )
    ap.add_argument(
        "--twist-frame",
        choices=("world", "body"),
        default="world",
        help="frame of the /Odometry twist velocity (FAST-LIO state velocity is usually world)",
    )
    args = ap.parse_args()

    udp_targets = []
    for spec in args.udp or []:
        host, sep, port = spec.rpartition(":")
        if not sep or not host:
            ap.error(f"--udp expects HOST:PORT, got {spec!r}")
        try:
            udp_targets.append((host, int(port)))
        except ValueError:
            ap.error(f"--udp port must be an integer, got {spec!r}")

    rclpy.init()
    node = MotionStateJson(
        out_path=args.out, once=args.once, udp_targets=udp_targets, rate=args.rate,
        vel_source=args.vel_source, twist_frame=args.twist_frame,
    )
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    finally:
        if node.udp_sock is not None:
            node.udp_sock.close()
        if node.out:
            node.out.close()
        node.destroy_node()
        if rclpy.ok():
            rclpy.shutdown()


if __name__ == "__main__":
    main()
