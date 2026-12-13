data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2204-lts"
}

locals {
  ssh_key = trimspace(file(pathexpand(var.ssh_public_key_path)))

  # Весь IPv4, кроме внутренней сети 10.0.0.0/8:
  # клиенты из интернета (NLB сохраняет их IP) пройдут, ВМ из облачной сети — нет.
  public_cidrs = [
    "0.0.0.0/5", "8.0.0.0/7", "11.0.0.0/8", "12.0.0.0/6",
    "16.0.0.0/4", "32.0.0.0/3", "64.0.0.0/2", "128.0.0.0/1",
  ]
}

# ---------- Уровень 6: сеть, подсеть, ВМ ----------

resource "yandex_vpc_network" "net" {
  name = "hw4-net"
}

resource "yandex_vpc_subnet" "subnet" {
  name           = "hw4-subnet"
  zone           = var.zone
  network_id     = yandex_vpc_network.net.id
  v4_cidr_blocks = [var.subnet_cidr]
}

resource "yandex_vpc_security_group" "bastion" {
  name       = "hw4-sg-bastion"
  network_id = yandex_vpc_network.net.id

  ingress {
    description    = "SSH from anywhere"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "SSH on 443"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Any outbound"
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "bastion" {
  name        = "hw4-vm"
  hostname    = "hw4-vm"
  platform_id = "standard-v3"
  zone        = var.zone

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      size     = 10
      type     = "network-ssd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet.id
    nat                = true # публичный IP — только у этой ВМ
    security_group_ids = [yandex_vpc_security_group.bastion.id]
  }

  metadata = {
    user-data = <<-EOT
      #cloud-config
      users:
        - name: ${var.ssh_user}
          groups: sudo
          shell: /bin/bash
          sudo: "ALL=(ALL) NOPASSWD:ALL"
          ssh_authorized_keys:
            - ${local.ssh_key}
      write_files:
        - path: /etc/ssh/sshd_config.d/10-ports.conf
          content: |
            Port 22
            Port 443
      chpasswd:
        expire: false
        users:
          - name: student
            password: Hw4Serial2026
            type: text
      runcmd:
        - systemctl restart ssh
    EOT
    serial-port-enable = "1"
  }
}

# ---------- Уровень 8: две веб-ВМ за балансировщиком ----------

resource "yandex_vpc_security_group" "web" {
  name       = "hw4-sg-web"
  network_id = yandex_vpc_network.net.id

  ingress {
    description    = "App port from internet clients via NLB (internal 10.0.0.0/8 excluded)"
    protocol       = "TCP"
    port           = var.app_port
    v4_cidr_blocks = local.public_cidrs
  }

  ingress {
    description       = "NLB health checks"
    protocol          = "TCP"
    port              = var.app_port
    predefined_target = "loadbalancer_healthchecks"
  }

  ingress {
    description       = "SSH only from bastion"
    protocol          = "TCP"
    port              = 22
    security_group_id = yandex_vpc_security_group.bastion.id
  }

  egress {
    description    = "Any outbound (no NAT, so no internet anyway)"
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "web" {
  count       = var.web_count
  name        = "vm-${count.index + 1}"
  hostname    = "vm-${count.index + 1}"
  platform_id = "standard-v3"
  zone        = var.zone

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      size     = 10
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet.id
    nat                = false # без публичного IP
    security_group_ids = [yandex_vpc_security_group.web.id]
  }

  metadata = {
    user-data = templatefile("${path.module}/cloud-init-web.yaml.tftpl", {
      ssh_user      = var.ssh_user
      ssh_key       = local.ssh_key
      instance_name = "vm-${count.index + 1}"
      app_port      = var.app_port
      server_py     = file("${path.module}/server.py")
    })
  }
}

resource "yandex_lb_target_group" "web" {
  name = "hw4-tg"

  dynamic "target" {
    for_each = yandex_compute_instance.web
    content {
      subnet_id = yandex_vpc_subnet.subnet.id
      address   = target.value.network_interface[0].ip_address
    }
  }
}

resource "yandex_lb_network_load_balancer" "nlb" {
  name = "hw4-nlb"

  listener {
    name        = "http"
    port        = 80
    target_port = var.app_port
    external_address_spec {
      ip_version = "ipv4"
    }
  }

  attached_target_group {
    target_group_id = yandex_lb_target_group.web.id

    healthcheck {
      name                = "http"
      interval            = 2
      timeout             = 1
      unhealthy_threshold = 2
      healthy_threshold   = 2
      http_options {
        port = var.app_port
        path = "/health"
      }
    }
  }
}
