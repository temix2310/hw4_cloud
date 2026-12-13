output "subnet_cidr" {
  value = yandex_vpc_subnet.subnet.v4_cidr_blocks[0]
}

output "vm_internal_ip" {
  value = yandex_compute_instance.bastion.network_interface[0].ip_address
}

output "vm_external_ip" {
  value = yandex_compute_instance.bastion.network_interface[0].nat_ip_address
}

output "web_internal_ips" {
  value = yandex_compute_instance.web[*].network_interface[0].ip_address
}

output "nlb_ip" {
  value = one(flatten([
    for l in yandex_lb_network_load_balancer.nlb.listener :
    [for a in l.external_address_spec : a.address]
  ]))
}
