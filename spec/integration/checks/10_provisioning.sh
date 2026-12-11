# shellcheck shell=sh
show operatingsystems 'title = "Debian 13"' 'd["name"] == "Debian" && d["provisioning_templates"].size == 2 && d["architectures"].size == 2 && d["media"].size == 1'
show provisioning_templates 'name = "Example provision"' 'd["template_kind_name"] == "provision"'
show provisioning_templates 'name = "Example snippet"' 'd["snippet"] == true'
show ptables 'name = "Example LVM"' 'd["locked"] == true'
show subnets 'name = servers' 'd["mask"] == "255.255.255.0" && d["vlanid"] == 42 && d["tftp"] && d["domains"].size == 1'
show subnets 'name = servers-v6' 'd["network_type"] == "IPv6"'
show smart_proxies 'name = proxy.example.com' 'd["features"].map { |f| f["name"] }.include?("Puppet")'
