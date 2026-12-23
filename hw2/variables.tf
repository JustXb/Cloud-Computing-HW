variable "cloud_id" {
  type = string
}

variable "folder_id" {
  type = string
}

variable "zone" {
  type    = string
  default = "ru-central1-a"

  validation {
    condition     = contains(["ru-central1-a", "ru-central1-d"], var.zone)
    error_message = "Выберите ru-central1-a или ru-central1-d."
  }
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/hse-cloud-2026.pub"
}

variable "admin_cidr" {
  type    = string
  default = "0.0.0.0/0"

  validation {
    condition     = can(cidrnetmask(var.admin_cidr))
    error_message = "Укажите CIDR IPv4."
  }
}

variable "nat_image_family" {
  type    = string
  default = "nat-instance-ubuntu-2204"
}

variable "backend_count" {
  type    = number
  default = 2

  validation {
    condition     = var.backend_count >= 2 && var.backend_count <= 5 && floor(var.backend_count) == var.backend_count
    error_message = "Задайте целое число бэкендов от 2 до 5."
  }
}
