// Creates and destroys a node with a publisher and a subscription every
// period. Names and topics are unique per cycle so every cycle declares new
// key expressions and liveliness tokens on the one long-lived session.
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <string>
#include <thread>
#include "rclcpp/rclcpp.hpp"
#include "std_msgs/msg/string.hpp"

using namespace std::chrono_literals;

int main(int argc, char ** argv)
{
  rclcpp::init(argc, argv);
  const char * p = std::getenv("CHURN_PERIOD_S");
  const auto period = std::chrono::duration<double>(p ? std::atof(p) : 2.0);
  rclcpp::executors::SingleThreadedExecutor exec;
  unsigned long n = 0;
  while (rclcpp::ok()) {
    const auto start = std::chrono::steady_clock::now();
    {
      auto node = std::make_shared<rclcpp::Node>("churn_" + std::to_string(n));
      const std::string topic = "/churn/t_" + std::to_string(n);
      auto pub = node->create_publisher<std_msgs::msg::String>(topic, 10);
      auto sub = node->create_subscription<std_msgs::msg::String>(
        topic, 10, [](std_msgs::msg::String::ConstSharedPtr) {});
      auto pub_l = node->create_publisher<std_msgs::msg::String>("/listen", 10);
      exec.add_node(node);
      std::this_thread::sleep_for(200ms);
      exec.spin_some(50ms);
      std_msgs::msg::String m;
      m.data = "x";
      pub->publish(m);
      pub_l->publish(m);
      std::this_thread::sleep_for(200ms);
      exec.spin_some(50ms);
      exec.remove_node(node);
    }
    ++n;
    std::printf("cycle %lu\n", n);
    std::fflush(stdout);
    std::this_thread::sleep_until(start + std::chrono::duration_cast<std::chrono::steady_clock::duration>(period));
  }
  rclcpp::shutdown();
  return 0;
}
