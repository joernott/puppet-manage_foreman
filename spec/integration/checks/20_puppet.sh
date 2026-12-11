# shellcheck shell=sh
show hostgroups 'title = "Base/Web"' 'd["parent_id"] && d["puppetclasses"].map { |c| c["name"] } == ["profile::web"]'
show hostgroups 'title = Base' 'd["operatingsystem_name"] == "Debian 13" && d["parameters"].size == 2'
check smart_class_parameters 'puppetclass_name = ntp and key = servers' 'r["override"] == true'
