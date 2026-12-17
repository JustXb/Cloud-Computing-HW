output "vm_public_ip" {
  value = yandex_compute_instance.hw1.network_interface[0].nat_ip_address
}

output "vm_internal_ip" {
  value = yandex_compute_instance.hw1.network_interface[0].ip_address
}

output "ssh_command" {
  value = "ssh -o IdentitiesOnly=yes -i ${trimsuffix(var.ssh_public_key_path, ".pub")} ubuntu@${yandex_compute_instance.hw1.network_interface[0].nat_ip_address}"
}

output "ssh_tunnel_command" {
  value = "ssh -N -L 8080:127.0.0.1:8080 -o IdentitiesOnly=yes -i ${trimsuffix(var.ssh_public_key_path, ".pub")} ubuntu@${yandex_compute_instance.hw1.network_interface[0].nat_ip_address}"
}

output "code_server_url" {
  value = "http://127.0.0.1:8080"
}
