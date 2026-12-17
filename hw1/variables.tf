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
    condition     = contains(["ru-central1-a", "ru-central1-d", "ru-central1-e"], var.zone)
    error_message = "Выберите зону ru-central1-a, ru-central1-d или ru-central1-e."
  }
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/hse-cloud-2026.pub"
}

variable "student_prefix" {
  description = "Префикс имён ресурсов стенда."
  type        = string
  default     = "hw1-tf-khamidullin"
}

variable "subnet_cidr" {
  description = "Диапазон IPv4 для подсети стенда."
  type        = string
  default     = "10.10.0.0/24"
}
