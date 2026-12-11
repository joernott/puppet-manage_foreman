# shellcheck shell=sh
check hostgroups 'title ~ Base' 'd["results"].empty?'
check organizations 'name = "Example Org"' 'd["results"].empty?'
check operatingsystems 'title = "Debian 13"' 'd["results"].empty?'
