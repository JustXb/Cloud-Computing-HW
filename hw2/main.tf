data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2404-lts"
}

data "yandex_compute_image" "nat" {
  family = var.nat_image_family
}

locals {
  ssh_public_key = trimspace(file(pathexpand(var.ssh_public_key_path)))

  cloud_base = {
    ssh_pwauth = false
    users = [{
      name                = "ubuntu"
      shell               = "/bin/bash"
      groups              = ["sudo"]
      sudo                = ["ALL=(ALL) NOPASSWD:ALL"]
      ssh_authorized_keys = [local.ssh_public_key]
    }]
  }

  app_hosts = merge(
    {
      nginx    = { role = "nginx", address = local.nginx_ip, public = true }
      database = { role = "database", address = local.database_ip, public = false }
    },
    {
      for name, address in local.backend_ips : name => { role = "backend", address = address, public = false }
    }
  )

}

resource "yandex_compute_instance" "nat" {
  name        = "hw2-nat"
  zone        = var.zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    core_fraction = 20
    memory        = 1
  }

  scheduling_policy {
    preemptible = true
  }

  boot_disk {
    auto_delete = true
    initialize_params {
      image_id = data.yandex_compute_image.nat.id
      size     = 15
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.public.id
    ip_address         = local.nat_ip
    nat                = true
    security_group_ids = [yandex_vpc_security_group.role["nat"].id]
  }

  metadata = {
    ssh-keys = "ubuntu:${local.ssh_public_key}"
  }
}

resource "yandex_compute_instance" "app" {
  for_each    = local.app_hosts
  name        = "hw2-${each.key}"
  zone        = var.zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    core_fraction = 20
    memory        = each.value.role == "database" ? 2 : 1
  }

  scheduling_policy {
    preemptible = true
  }

  boot_disk {
    auto_delete = true
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      size     = 15
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = each.value.public ? yandex_vpc_subnet.public.id : yandex_vpc_subnet.private.id
    ip_address         = each.value.address
    nat                = each.value.public
    security_group_ids = [yandex_vpc_security_group.role[each.value.role].id]
  }

  metadata = {
    user-data = "#cloud-config\n${yamlencode(merge(local.cloud_base, local.bootstrap[each.key]))}"
  }
}
