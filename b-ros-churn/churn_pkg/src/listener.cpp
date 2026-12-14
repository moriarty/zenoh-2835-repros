// Long-lived node: keeps subscribers on the router face for the whole run.
#include <atomic>
#include <cstdio>
#include <memory>
#include "rclcpp/rclcpp.hpp"
#include "std_msgs/msg/string.hpp"

int main(int argc, char ** argv)
{
  rclcpp::init(argc, argv);
  auto node = std::make_shared<rclcpp::Node>("listener");
  // Prints a running count so a run log shows the churn node's messages arrive.
  auto sub = node->create_subscription<std_msgs::msg::String>(
    "/listen", 10, [](std_msgs::msg::String::ConstSharedPtr) {
      static std::atomic<unsigned long> n{0};
      if (++n % 10 == 0) {std::printf("received %lu\n", n.load()); std::fflush(stdout);}
    });
  auto sub2 = node->create_subscription<std_msgs::msg::String>(
    "/listen_b", 10, [](std_msgs::msg::String::ConstSharedPtr) {});
  rclcpp::spin(node);
  rclcpp::shutdown();
  return 0;
}
