# shellcheck shell=sh
check settings 'name = entries_per_page' 'r["value"] == 30'
show organizations 'name = "Example Org"' 'd["description"] == "Changed by Puppet" && d["parameters"].map { |p| p["name"] } == ["org_param"]'
show ptables 'name = "Example LVM"' 'd["locked"] == true && d["layout"].include?("regular")'
show subnets 'name = servers' 'd["cidr"] == 23'
show operatingsystems 'title = "Debian 13"' 'd["provisioning_templates"].size == 1'
