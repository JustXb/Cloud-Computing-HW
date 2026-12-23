locals {
  public_cidr  = "10.128.10.0/24"
  private_cidr = "10.128.20.0/24"
  nat_ip       = cidrhost(local.public_cidr, 10)
  nginx_ip     = cidrhost(local.public_cidr, 11)
  database_ip  = cidrhost(local.private_cidr, 10)
  backend_ips = {
    for i in range(var.backend_count) : "logbroker-${i + 1}" => cidrhost(local.private_cidr, i + 11)
  }
  initial_backend_ips = [local.backend_ips["logbroker-1"], local.backend_ips["logbroker-2"]]

  ingress_rules = {
    nat = [
      { protocol = "TCP", port = 22, cidrs = [var.admin_cidr] },
      { protocol = "ANY", port = null, cidrs = [local.private_cidr] },
    ]
    nginx = [
      { protocol = "TCP", port = 80, cidrs = ["0.0.0.0/0"] },
      { protocol = "TCP", port = 22, cidrs = ["${local.nat_ip}/32"] },
    ]
    backend = [
      { protocol = "TCP", port = 22, cidrs = ["${local.nat_ip}/32"] },
      { protocol = "TCP", port = 8080, cidrs = ["${local.nginx_ip}/32"] },
    ]
    database = concat(
      [{ protocol = "TCP", port = 22, cidrs = ["${local.nat_ip}/32"] }],
      [for ip in values(local.backend_ips) : { protocol = "TCP", port = 8123, cidrs = ["${ip}/32"] }]
    )
  }
}

resource "yandex_vpc_network" "hw2" {
  name = "hw2-network"
}

resource "yandex_vpc_subnet" "public" {
  name           = "hw2-public"
  zone           = var.zone
  network_id     = yandex_vpc_network.hw2.id
  v4_cidr_blocks = [local.public_cidr]
}

resource "yandex_vpc_subnet" "private" {
  name           = "hw2-private"
  zone           = var.zone
  network_id     = yandex_vpc_network.hw2.id
  v4_cidr_blocks = [local.private_cidr]
  route_table_id = yandex_vpc_route_table.private.id
}

resource "yandex_vpc_route_table" "private" {
  name       = "hw2-private-egress"
  network_id = yandex_vpc_network.hw2.id

  static_route {
    destination_prefix = "0.0.0.0/0"
    next_hop_address   = yandex_compute_instance.nat.network_interface[0].ip_address
  }
}

resource "yandex_vpc_security_group" "role" {
  for_each   = local.ingress_rules
  name       = "hw2-${each.key}-sg"
  network_id = yandex_vpc_network.hw2.id

  dynamic "ingress" {
    for_each = each.value
    content {
      protocol       = ingress.value.protocol
      port           = ingress.value.port
      v4_cidr_blocks = ingress.value.cidrs
    }
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}
