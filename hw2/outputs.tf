output "load_balancer_url" {
  value = "http://${yandex_compute_instance.app["nginx"].network_interface[0].nat_ip_address}"
}

output "nat_public_ip" {
  value = yandex_compute_instance.nat.network_interface[0].nat_ip_address
}

output "instances" {
  value = merge(
    {
      nat = {
        private_ip = yandex_compute_instance.nat.network_interface[0].ip_address
        public_ip  = yandex_compute_instance.nat.network_interface[0].nat_ip_address
      }
    },
    {
      for name, vm in yandex_compute_instance.app : name => {
        private_ip = vm.network_interface[0].ip_address
        public_ip  = local.app_hosts[name].public ? vm.network_interface[0].nat_ip_address : null
      }
    }
  )
}

output "ssh_jump_example" {
  value = "ssh -J ubuntu@${yandex_compute_instance.nat.network_interface[0].nat_ip_address} ubuntu@${local.backend_ips["logbroker-1"]}"
}

locals {
  ansible_jump_args = "-o ProxyJump=ubuntu@${yandex_compute_instance.nat.network_interface[0].nat_ip_address} -o StrictHostKeyChecking=accept-new"
}

output "ansible_inventory" {
  value = {
    all = {
      vars = {
        ansible_user               = "ubuntu"
        ansible_python_interpreter = "/usr/bin/python3"
      }
      children = {
        load_balancers = {
          hosts = {
            nginx = {
              ansible_host            = local.nginx_ip
              ansible_ssh_common_args = "${local.ansible_jump_args} -o HostKeyAlias=hw2-${yandex_compute_instance.app["nginx"].id}"
            }
          }
        }
        clickhouse = {
          hosts = {
            database = {
              ansible_host            = local.database_ip
              ansible_ssh_common_args = "${local.ansible_jump_args} -o HostKeyAlias=hw2-${yandex_compute_instance.app["database"].id}"
            }
          }
        }
        logbrokers = {
          hosts = {
            for name, ip in local.backend_ips : name => {
              ansible_host            = ip
              ansible_ssh_common_args = "${local.ansible_jump_args} -o HostKeyAlias=hw2-${yandex_compute_instance.app[name].id}"
            }
          }
        }
      }
    }
  }
}
