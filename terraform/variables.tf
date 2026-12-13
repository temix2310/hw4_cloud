variable "zone" {
  type    = string
  default = "ru-central1-a"
}

variable "subnet_cidr" {
  type    = string
  default = "10.10.0.0/24"
}

variable "ssh_user" {
  type    = string
  default = "student"
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "app_port" {
  type    = number
  default = 8080
}

variable "web_count" {
  type    = number
  default = 2
}
