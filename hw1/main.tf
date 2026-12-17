data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2404-lts"
}

resource "yandex_vpc_network" "hw1" {
  name = "${var.student_prefix}-net"
}

resource "yandex_vpc_subnet" "hw1" {
  name           = "${var.student_prefix}-subnet"
  zone           = var.zone
  network_id     = yandex_vpc_network.hw1.id
  v4_cidr_blocks = [var.subnet_cidr]
}

resource "yandex_vpc_security_group" "hw1" {
  name       = "${var.student_prefix}-sg"
  network_id = yandex_vpc_network.hw1.id

  ingress {
    description    = "SSH"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "code-server"
    protocol       = "TCP"
    port           = 8080
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "hw1" {
  name        = "${var.student_prefix}-vm"
  zone        = var.zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    core_fraction = 20
    memory        = 2
  }

  scheduling_policy {
    preemptible = true
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-hdd"
      size     = 15
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.hw1.id
    security_group_ids = [yandex_vpc_security_group.hw1.id]
    nat                = true
  }

  metadata = {
    user-data = templatefile("${path.module}/cloud-init.yaml", {
      ssh_public_key = trimspace(file(pathexpand(var.ssh_public_key_path)))
    })
  }
}
