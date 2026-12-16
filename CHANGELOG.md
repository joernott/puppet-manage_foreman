# Changelog

## 0.1.0 (unreleased)

* First version: 44 `foremanapi_*` types covering the non-Katello modules of
  the Ansible collection theforeman.foreman, for Foreman 3.19 and 5.0.
* Automatic ordering of the resources by the objects they reference, and
  reverse ordering for absent resources.
* Several Foreman servers through named connections.
* Refresh-only types for job invocations, smart proxy refreshes and template
  imports.
* Types and attributes named after the Foreman API instead of the Ansible
  collection (e.g. `foremanapi_common_parameter`, `foremanapi_ptable`, a
  subnet's `from` and `dhcp`); provisioning templates have `template_kind` and
  `snippet`. LDAP sources: `cacert` (Foreman 5.0) and `server_type => netiq`.
* Attributes and references the Foreman server does not know (older
  version, missing plugin) are not compared.
* Encrypted settings such as `root_pass` no longer change on every run.
* Users and external user groups are applied after the LDAP source they name.
* A setting that Foreman does not have (e.g. of a plugin that is not
  installed) fails with a clear error instead of "vanished".
* Parameter `config` of the class `manage_foreman`: Foreman objects from
  Hiera, keyed by type name without the `foremanapi_` prefix.
* `foremanapi_build_pxe_default`: builds the global PXE menus when a
  provisioning template or setting changes.
